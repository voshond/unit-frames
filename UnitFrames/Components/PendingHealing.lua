local _, ns = ...
local Util, Media, PendingDamage = ns.Util, ns.Media, ns.PendingDamage

local TEMPLATE = "DisableUntrustedLayoutScriptsTemplate"

--[[
The healing the player's own heals over time will still do (ns.HotTracker),
drawn on a health bar after the incoming heals: one lane per heal, chained in
the bar's fill direction and clipped to the bar.

The tracker counts ticks on the clock and cannot see a dispel: auras are
secret in combat. A native aura slot per heal ("HELPFUL|PLAYER", the heal's
spell IDs) shows its button only while that aura of the player's is on the
unit, and addon code may not touch the button in combat. So:
  * scale: an invisible bar of ours, filled with the lane's remaining healing
    on the bar's (secret) health scale. It steps down with each tick.
  * the slot button covers that fill and holds the coloured texture: the game
    hides it when the aura ends, whatever ended it.
Previews draw the same lanes on plain frames, without the aura.

Bar owns the instance (Bar spec.pendingHealing) and forwards SetRange, its
length and Apply. The UF_PendingHealing element calls SetUnit, the health
update SetRange, previews ShowSample or ShowLive.

PendingHealing:New(bar)
]]
local PendingHealing = ns.Object:Extend("PendingHealing")
ns.PendingHealing = PendingHealing

local function Off(cfg) return not cfg.enabled end

PendingHealing.schema = {
	{ key = "enabled", type = "toggle", label = "Show heals over time", default = false,
		tooltip = "Marks the healing your own Renew, Rejuvenation, Regrowth or Riptide will still do, after the incoming heals. It shrinks with every tick and goes when the heal ends. Estimated from the spell's rank, its tooltip and your healing power." },
	{ key = "color", type = "color", label = "Heal over time colour", hasAlpha = true, default = { 0.1, 0.75, 0.6, 0.55 },
		hidden = Off },
	{ key = "texture", type = "statusbar", label = "Heal over time texture", inherit = "barTexture", hidden = Off },
}

function PendingHealing:Init(bar)
	self.bar, self.enabled = bar, false
	self.lanes, self.values = {}, {}
end

-- Made when first enabled: most bars never show heals over time.
function PendingHealing:EnsureHolder()
	if self.holder then return end
	self.holder = CreateFrame("Frame", nil, self.bar.clip)
	self.holder:SetAllPoints(self.bar.bar)
end

-- Layout -----------------------------------------------------------------------

-- The coloured part on `frame` (a slot button or a preview frame), which
-- covers a lane's fill. Below the bar's segments and texts.
function PendingHealing:Dress(frame)
	local host = { frame = frame, clip = CreateFrame("Frame", nil, frame, TEMPLATE) }
	host.clip:SetClipsChildren(true)
	host.clip:SetAllPoints(self.bar.bar)
	host.clip:SetFrameLevel(self.bar.clip:GetFrameLevel())
	host.texture = host.clip:CreateTexture(nil, "ARTWORK")
	host.texture:SetAllPoints(frame)
	self:Style(host)
	return host
end

function PendingHealing:Style(host)
	host.texture:SetTexture(Media:Fetch("statusbar", self.cfg.texture))
	host.texture:SetVertexColor(Util.UnpackColor(self.cfg.color))
end

-- After the lane before it; the first one after the incoming heals, or the
-- health fill when those are off.
function PendingHealing:PlaceLane(index)
	local scale, previous = self.lanes[index].scale, self.lanes[index - 1]
	local target = previous and previous.scale or self.bar:GetSegmentBar("heal") or self.bar.bar
	scale:ClearAllPoints()
	for _, pair in ipairs(self.layout.append) do
		scale:SetPoint(pair[1], target:GetStatusBarTexture(), pair[2])
	end
	scale:SetOrientation(self.orientation)
	scale:SetReverseFill(self.reverseFill)
	if self.length then
		if self.orientation == "HORIZONTAL" then scale:SetWidth(self.length) else scale:SetHeight(self.length) end
	end
end

function PendingHealing:EnsureLanes(count)
	for index = #self.lanes + 1, count do
		local lane = { scale = PendingDamage.Switch(self.holder) }
		self.lanes[index] = lane
		self:PlaceLane(index)
		if self.max then lane.scale:SetMinMaxValues(0, self.max) end
	end
end

function PendingHealing:Apply(cfg, orientation, reverseFill, layout)
	self.cfg, self.enabled = cfg, cfg.enabled
	self.orientation, self.reverseFill, self.layout = orientation, reverseFill, layout
	if cfg.enabled then
		self:EnsureHolder()
		self.holder:Show()
		for index, lane in ipairs(self.lanes) do
			self:PlaceLane(index)
			if lane.sample then self:Style(lane.sample) end
		end
		self:RestyleLive()
		self:CreateSlots()
	else
		if self.holder then self.holder:Hide() end
		ns.AfterCombat:Cancel(self)
	end
	self:UpdateShown()
end

-- Lanes share the bar's scale, so they are as long as the whole bar.
function PendingHealing:SetLength(length)
	self.length = length
	for _, lane in ipairs(self.lanes) do
		if self.orientation == "HORIZONTAL" then lane.scale:SetWidth(length) else lane.scale:SetHeight(length) end
	end
end

-- Accepts secret values (the health scale).
function PendingHealing:SetRange(min, max)
	self.max = max
	for _, lane in ipairs(self.lanes) do lane.scale:SetMinMaxValues(min, max) end
end

-- Native slots -----------------------------------------------------------------

-- Prepared outside combat, once a live unit arrives (never for previews),
-- and only once: the class never changes.
function PendingHealing:CreateSlots()
	if self.container or self.sampling or not self.unit then return end
	local families = ns.HotTracker:Families()
	if #families == 0 then return end
	if InCombatLockdown() then
		ns.AfterCombat:Queue("create", self, function()
			self:CreateSlots()
			self:UpdateShown()
		end)
		return
	end
	self:EnsureLanes(#families)
	self.container = CreateFrame("AuraContainer", nil, self.bar.bar, "CustomAuraContainerTemplate")
	for index, family in ipairs(families) do
		self.container:AddAuraSlot("hot" .. family.root, "HELPFUL|PLAYER", {
			candidateFilters = { includeSpellIDs = family.ids },
			initializeFrame = function(button) self:InitButton(button, self.lanes[index]) end,
		})
	end
	self.container:SetUnit(self.unit)
end

-- The game shows the button from here on; addon code restyles it outside combat only.
function PendingHealing:InitButton(button, lane)
	button:ClearAllPoints()
	button:SetAllPoints(lane.scale:GetStatusBarTexture())
	button:SetMouseClickEnabled(false)
	button:SetMouseMotionEnabled(false)
	lane.live = self:Dress(button)
end

function PendingHealing:RestyleLive()
	if not self.container then return end
	if InCombatLockdown() then
		ns.AfterCombat:Queue("restyle", self, PendingHealing.RestyleLive)
		return
	end
	for _, lane in ipairs(self.lanes) do
		if lane.live then self:Style(lane.live) end
	end
end

function PendingHealing:UpdateShown()
	if self.container then
		local live = self.enabled and not self.sampling and self.unit ~= nil
		if self.containerLive ~= live then
			self.containerLive = live
			self.container:SetShown(live)
			self.container:SetEnabled(live)
		end
	end
	for index, lane in ipairs(self.lanes) do
		if lane.sample then
			lane.sample.frame:SetShown(self.enabled and self.sampling == true and (self.values[index] or 0) > 0)
		end
	end
end

-- Data --------------------------------------------------------------------------

function PendingHealing:Draw()
	for index, lane in ipairs(self.lanes) do
		PendingDamage.SetValue(lane.scale, self.values[index] or 0, self.bar.interpolation)
	end
end

-- The tracker's key for the member behind `unit`, or nil.
local function KeyFor(unit)
	local tracker = ns.HotTracker
	return unit and tracker:IsActive() and tracker:KeyFor(unit) or nil
end

-- What the tracker expects for the member `key`, one value per lane; nil clears them.
function PendingHealing:ReadHeals(key)
	local tracker = ns.HotTracker
	wipe(self.values)
	for index, family in ipairs(tracker:Families()) do
		self.values[index] = tracker:Remaining(key, family.root)
	end
end

-- The live unit, for its heals and the native slots; nil shows nothing. For
-- full updates only: the container rebuilds its auras each time.
function PendingHealing:SetUnit(unit)
	self.sampling, self.unit, self.key = false, unit, KeyFor(unit)
	self:ReadHeals(self.key)
	if self.enabled then self:CreateSlots() end
	if self.container and unit then ns.AuraContainers.Follow(self.container, unit) end
	self:UpdateShown()
	self:Draw()
end

-- The tracker's news about the member `key`, nil for all of them. Every tick
-- reaches every bar, so the member's name is only read again when it may have
-- changed or was unknown.
function PendingHealing:HealsChanged(key)
	if self.sampling or not self.unit then return end
	if key == nil or self.key == nil then self.key = KeyFor(self.unit) end
	if key ~= nil and key ~= self.key then return end
	self:ReadHeals(self.key)
	self:Draw()
end

function PendingHealing:ShowPlain()
	self.sampling = true
	self:EnsureLanes(#self.values)
	for index = 1, #self.values do
		local lane = self.lanes[index]
		if not lane.sample then
			local frame = CreateFrame("Frame", nil, self.bar.bar)
			frame:SetAllPoints(lane.scale:GetStatusBarTexture())
			lane.sample = self:Dress(frame)
		end
	end
	self:UpdateShown()
	self:Draw()
end

-- Samples: values.pendingHealing is a plain list, one amount per heal.
function PendingHealing:ShowSample(values)
	wipe(self.values)
	for index, amount in ipairs(values.pendingHealing or {}) do self.values[index] = amount end
	self:ShowPlain()
end

-- Polled previews: whatever the tracker knows about `unit` while it runs.
function PendingHealing:ShowLive(unit)
	self:ReadHeals(KeyFor(unit))
	self:ShowPlain()
end

function PendingHealing:Release()
	self.enabled = false
	ns.AfterCombat:Cancel(self)
	self:UpdateShown()
	if self.holder then self.holder:Hide() end
end
