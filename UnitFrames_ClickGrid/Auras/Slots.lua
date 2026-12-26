local _, CG = ...
local UF = CG.UF
local AuraIcon = UF.AuraIcon
local Slots = UF.Component:Extend("FriendlyAuraSlots")
CG.Slots = Slots
Slots.schema = UF.Schema.Concat({ { key = "enabled", type = "toggle", label = "Enabled", default = true } },
	UF.Util.Copy(AuraIcon.schema), CG.SlotSchema)

function Slots.ParseIDs(text)
	local ids, count = {}, 0
	for token in text:gmatch("[^,%s]+") do
		local id = tonumber(token)
		if not id or id < 1 or id == math.huge or id ~= math.floor(id) then return nil, "Use positive numeric aura spell IDs" end
		ids[id], count = true, count + 1
	end
	return ids, count
end

function Slots.ResolveIDs(text)
	local ids, reason = Slots.ParseIDs(text)
	if not ids then return nil, reason end
	return UF.BuffSpells.Expand(ids)
end

function Slots:OnCreate(parent)
	self.frame = CreateFrame("Frame", nil, parent)
	self.frame:SetAllPoints(parent)
	self.container = CreateFrame("AuraContainer", nil, self.frame, "CustomAuraContainerTemplate")
	self.buttons = {}
	self.candidates = {}
	self.slotEnabled = {}
	for i = 1, 3 do
		local key = "slot" .. i
		self.buttons[i] = self.container:AddAuraSlot(key, "HELPFUL|PLAYER", {
			candidateFilters = { includeSpellIDs = {} },
			sortMethod = AuraContainerSortMethod.ExpirationOnly,
			sortDirection = AuraContainerSortDirection.Normal,
			initializeFrame = function(button) self:InitButton(button, key) end,
		})
	end
end

function Slots:InitButton(button, key, preview)
	AuraIcon.Create(button, key, preview, { clickThrough = true })
	button:SetMouseClickEnabled(false)
	button:SetMouseMotionEnabled(false)
	if self.resolved then self:StyleButton(button) end
end

function Slots:StyleButton(button)
	local size = self.resolved[button.ufKind].size
	AuraIcon.Apply(button, self.resolved, size, size)
end

function Slots:OnApply(cfg)
	self.errors = {}
	for i = 1, 3 do
		local key, button = "slot" .. i, self.buttons[i]
		local slot = cfg[key]
		local ids, reason = Slots.ResolveIDs(slot.spell)
		if not ids then self.errors[#self.errors + 1] = key .. ": " .. reason end
		self.container:SetAuraSlotFilterString(key, slot.own and "HELPFUL|PLAYER" or "HELPFUL")
		-- Unlike filter strings, the native candidate setter always rebuilds
		-- auras and event registrations. Compare the effective plain ID set,
		-- including disabled/invalid slots, rather than the entered text.
		local candidates = slot.enabled and ids or {}
		if not UF.Util.Equals(self.candidates[key], candidates) then
			self.container:SetAuraSlotCandidateFilters(key, { includeSpellIDs = candidates })
			self.candidates[key] = candidates
			UF.Perf:Count("auraSlotCandidates")
		end
		-- Even an empty ID filter registers unit events and reads every aura:
		-- a slot that can match nothing is switched off, after its new filter.
		local enabled = next(candidates) ~= nil
		if self.slotEnabled[key] ~= enabled then
			self.container:SetAuraSlotEnabled(key, enabled)
			self.slotEnabled[key] = enabled
			UF.Perf:Count("auraSlotEnabled")
		end
	end
	self:RestyleButtons()
	if self.previewData then self:RenderSamples() end
end

-- Native slot buttons deny addon access while aura data is secret: restyle
-- them at the next combat end then, like Auras:RestyleButtons.
local function Restyle(slots)
	for i = 1, 3 do
		local slot, button = slots.resolved["slot" .. i], slots.buttons[i]
		slots:StyleButton(button)
		button:ClearAllPoints()
		button:SetPoint(slot.anchor, slots.frame, slot.anchor, slot.offsetX, slot.offsetY)
	end
end

function Slots:RestyleButtons()
	if InCombatLockdown() then
		UF.AfterCombat:Queue("restyle", self, Slots.RestyleButtons)
		return
	end
	local ok, reason = pcall(Restyle, self)
	if not ok then
		if not UF.AfterCombat:IsQueued(self, "restyle") then UF.Logs:Error("ClickGrid slots restyle deferred", reason) end
		UF.AfterCombat:Queue("restyle", self, Slots.RestyleButtons)
	else
		UF.AfterCombat:Cancel(self, "restyle")
	end
end

function Slots:SetEnabled(enabled)
	self.enabled = enabled and true or false
	self.frame:SetShown(self.enabled)
	self.container:SetEnabled(self.enabled and not self.previewData)
	self.container:SetShown(self.enabled and not self.previewData)
end

function Slots:SetUnit(unit)
	if self.previewData then
		self.previewData = nil
		for _, button in ipairs(self.samples or {}) do button:Hide() end
		self:SetEnabled(self.enabled)
	end
	if self.container:GetUnit() ~= unit then self.container:SetUnit(unit) end
end

function Slots:ShowSample(values)
	self.previewData = values
	self:SetEnabled(self.enabled)
	self:RenderSamples()
end

function Slots:RenderSamples()
	self.samples = self.samples or {}
	for i = 1, 3 do
		local key, button = "slot" .. i, self.samples[i]
		local cfg = self.resolved[key]
		if not button then
			button = CreateFrame("Button", nil, self.frame)
			self:InitButton(button, key, true)
			self.samples[i] = button
		end
		self:StyleButton(button)
		button:ClearAllPoints()
		button:SetPoint(cfg.anchor, self.frame, cfg.anchor, cfg.offsetX, cfg.offsetY)
		local ids = Slots.ResolveIDs(cfg.spell)
		local found
		for _, aura in ipairs(self.previewData.buffs or {}) do
			if cfg.enabled and ids and ids[aura.spellId] and (not cfg.own or aura.sourceUnit == "player") then
				local remaining = aura.duration == 0 and math.huge or aura.remaining or aura.duration
				local previous = found and (found.duration == 0 and math.huge or found.remaining or found.duration)
				if not found or remaining < previous then found = aura end
			end
		end
		if found then AuraIcon.DrawSample(button, found) end
		button:SetShown(found ~= nil)
	end
end

function Slots:OnRelease()
	self.previewData = nil
	self:SetEnabled(false)
end

local function Update(frame)
	if frame.__unit then frame.UFCG_Slots:SetUnit(frame.__unit) end
end
UF.oUF:AddElement("UFCG_Slots", Update, function(frame) return frame.UFCG_Slots ~= nil end, function() end)
