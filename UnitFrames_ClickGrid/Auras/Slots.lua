local _, CG = ...
local UF = CG.UF
local AuraIcon, Markers, Looks = UF.AuraIcon, CG.Markers, CG.Looks

--[[
The buff markers on one member (Auras/Markers.lua has the list, Looks.lua the
art). One native container per cell, with one aura slot per marker: the game
shows a slot's button only while a matching buff is on the unit, so markers
follow auras in combat without Lua reading them.

The container and each slot are made with the first marker that needs them,
outside combat, and are never freed: a slot no marker uses is switched off.

  spec.unitFrame   the member's UnitFrame, for the look over its health bar
  spec.live        false for previews: no native widgets until SetUnit
]]
local Slots = UF.Component:Extend("FriendlyAuraSlots")
CG.Slots = Slots
Slots.schema = UF.Schema.Concat({ { key = "enabled", type = "toggle", label = "Enabled", default = true } },
	UF.Util.Copy(AuraIcon.schema), CG.SlotSchema)

-- Frame levels per marker: an icon's button and its art frames fit in one band.
local LEVEL_BAND = 6

function Slots:OnCreate(parent, spec)
	self.root = parent
	-- One look follows the health fill, whose geometry can be secret: its button
	-- needs the forbidden layout aspect, which it takes from this parent.
	self.frame = CreateFrame("Frame", nil, parent, "DisableUntrustedLayoutScriptsTemplate")
	self.frame:SetAllPoints(parent)
	self.native = spec.live ~= false
	self.buttons, self.samples = {}, {}
	-- What the native slots were last given, by marker key.
	self.candidates, self.slotEnabled = {}, {}
	-- Buttons styled while they were made, which need no restyle.
	self.fresh = {}
end

local function Filter(marker)
	return marker.own and "HELPFUL|PLAYER" or "HELPFUL"
end

-- The spells each marker matches now (none while off) and the ranks of those
-- that can show, the first on top.
function Slots:ResolveMarkers(cfg)
	self.errors, self.ids, self.ranks, self.count = {}, {}, {}, 0
	for index = 1, Markers.MAX do
		local key = Markers.Key(index)
		local ids, reason = Markers.ResolveIDs(cfg[key])
		if not ids then self.errors[#self.errors + 1] = key .. ": " .. reason end
		self.ids[key] = cfg[key].enabled and ids or {}
		if next(self.ids[key]) then
			self.count = self.count + 1
			self.ranks[key] = self.count
		end
	end
end

function Slots:OnApply(cfg)
	self:ResolveMarkers(cfg)
	wipe(self.fresh)
	self.sampleAuras, self.sampleStyled = {}, {}
	self:SyncNative()
	self:RestyleButtons()
	if self.previewData then self:RenderSamples() end
end

function Slots:CreateSlot(index, key)
	if not self.container then
		UF.Perf:Count("markerContainerCreate")
		self.container = CreateFrame("AuraContainer", nil, self.frame, "CustomAuraContainerTemplate")
	end
	UF.Perf:Count("markerSlotCreate")
	-- The button is styled inside initializeFrame, before the engine restricts it.
	self.buttons[index] = self.container:AddAuraSlot(key, Filter(self.resolved[key]), {
		candidateFilters = { includeSpellIDs = self.ids[key] },
		sortMethod = AuraContainerSortMethod.ExpirationOnly,
		sortDirection = AuraContainerSortDirection.Normal,
		initializeFrame = function(button) self:InitButton(button, key) end,
	})
	self.candidates[key], self.slotEnabled[key], self.fresh[key] = self.ids[key], true, true
end

-- Gives the native slots the current markers, making the missing ones.
function Slots:SyncNative()
	if not self.native then return end
	local hadContainer, waiting = self.container ~= nil, false
	for index = 1, Markers.MAX do
		local key = Markers.Key(index)
		if self.buttons[index] then
			self:SyncSlot(key)
		elseif self.ranks[key] then
			if InCombatLockdown() then waiting = true else self:CreateSlot(index, key) end
		end
	end
	if waiting then
		UF.AfterCombat:Queue("create", self, Slots.SyncNative)
	else
		UF.AfterCombat:Cancel(self, "create")
	end
	if self.container and not hadContainer then
		self:SetEnabled(self.enabled)
		if self.unit then self.container:SetUnit(self.unit) end
	end
end

function Slots:SyncSlot(key)
	self.container:SetAuraSlotFilterString(key, Filter(self.resolved[key]))
	-- Unlike filter strings, the native candidate setter always rebuilds
	-- auras and event registrations. Compare the effective plain ID set,
	-- including disabled/invalid markers, rather than the entered text.
	local candidates = self.ids[key]
	if not UF.Util.Equals(self.candidates[key], candidates) then
		self.container:SetAuraSlotCandidateFilters(key, { includeSpellIDs = candidates })
		self.candidates[key] = candidates
		UF.Perf:Count("auraSlotCandidates")
	end
	-- Even an empty ID filter registers unit events and reads every aura:
	-- a slot that can match nothing is switched off, after its new filter.
	local enabled = self.ranks[key] ~= nil
	if self.slotEnabled[key] ~= enabled then
		self.container:SetAuraSlotEnabled(key, enabled)
		self.slotEnabled[key] = enabled
		UF.Perf:Count("auraSlotEnabled")
	end
end

function Slots:InitButton(button, key, preview)
	button.ufKind, button.ufPreview = key, preview == true
	self:StyleButton(button)
end

-- The member's health StatusBar, or nil without a health row.
function Slots:HealthBar()
	local uf = self.spec.unitFrame
	local config = uf and uf:GetRowConfig("health")
	return config and config.enabled and uf:GetRow("health"):GetBar():GetStatusBar() or nil
end

function Slots:StyleButton(button)
	local key = button.ufKind
	local marker, rank = self.resolved[key], self.ranks[key]
	Looks.Use(button, marker.look)
	button:ClearAllPoints()
	if marker.look == "health" then
		-- The fill's geometry can be secret: anchor to it, never measure it.
		local health = self:HealthBar()
		button:SetFrameLevel((health or self.frame):GetFrameLevel() + 1)
		button:SetAllPoints(health and health:GetStatusBarTexture() or self.frame)
	else
		button:SetFrameLevel(self.root:GetFrameLevel() + UF.Components.Backdrop.LEVELS.hover + 1
			+ (self.count - rank) * LEVEL_BAND)
		button:SetPoint(marker.anchor, self.frame, marker.anchor, marker.offsetX, marker.offsetY)
	end
	Looks.Apply(button, marker, self.resolved, Markers.MAX - rank)
end

-- Native slot buttons deny addon access while aura data is secret: restyle
-- them at the next combat end then, like Auras:RestyleButtons.
local function Restyle(slots)
	for index, button in pairs(slots.buttons) do
		local key = Markers.Key(index)
		if slots.ranks[key] and not slots.fresh[key] then slots:StyleButton(button) end
	end
end

function Slots:RestyleButtons()
	if InCombatLockdown() then
		UF.AfterCombat:Queue("restyle", self, Slots.RestyleButtons)
		return
	end
	local ok, reason = pcall(Restyle, self)
	wipe(self.fresh)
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
	if self.container then
		self.container:SetEnabled(self.enabled and not self.previewData)
		self.container:SetShown(self.enabled and not self.previewData)
	end
end

function Slots:SetUnit(unit)
	if self.previewData then
		self.previewData = nil
		for _, button in pairs(self.samples) do button:Hide() end
		self:SetEnabled(self.enabled)
	end
	self.unit = unit
	if not self.container then
		self.native = true
		self:SyncNative()
	else
		UF.AuraContainers.Follow(self.container, unit)
	end
end

-- values.buffs: plain sample auras. values.markerSamples also makes one up for
-- each marker whose spell is not among them; values.markerTime animates those.
function Slots:ShowSample(values)
	self.previewData = values
	self:SetEnabled(self.enabled)
	self:RenderSamples()
end

-- The matching sample aura that ends first, like the native sort.
local function FindSample(buffs, marker, ids)
	local found, shortest
	for _, aura in ipairs(buffs or {}) do
		if ids[aura.spellId] and (not marker.own or aura.sourceUnit == "player") then
			local remaining = aura.duration == 0 and math.huge or aura.remaining or aura.duration
			if not found or remaining < shortest then found, shortest = aura, remaining end
		end
	end
	return found
end

function Slots:MadeUpSample(key, index)
	local made = self.sampleAuras[key]
	if not made then
		local aura = CG.BuffPresets.MarkerSample(self.resolved[key], index)
		if not aura then return nil end
		made = { aura = aura, start = aura.remaining }
		self.sampleAuras[key] = made
	end
	local time = self.previewData.markerTime
	made.aura.remaining = time and (made.start - time) % made.aura.duration or made.start
	return made.aura
end

function Slots:RenderSamples()
	for index = 1, Markers.MAX do
		local key, button = Markers.Key(index), self.samples[index]
		local marker, aura = self.resolved[key], nil
		if self.ranks[key] then
			aura = FindSample(self.previewData.buffs, marker, self.ids[key])
				or self.previewData.markerSamples and self:MadeUpSample(key, index)
		end
		if aura then
			if not button then
				button = CreateFrame("Button", nil, self.frame)
				self:InitButton(button, key, true)
				self.samples[index] = button
			elseif not self.sampleStyled[key] then
				self:StyleButton(button)
			end
			self.sampleStyled[key] = true
			Looks.Sample(button, marker.look, aura)
		end
		if button then button:SetShown(aura and true or false) end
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
