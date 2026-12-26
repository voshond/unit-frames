local _, ns = ...
local Media, PendingDamage = ns.Media, ns.PendingDamage

local SKULL = [[Interface\TargetingFrame\UI-TargetingFrame-Skull]]
local STRIPES = "Interface\\AddOns\\" .. ns.name .. "\\Media\\Stripes"
local TEMPLATE = "DisableUntrustedLayoutScriptsTemplate"
local SLOT = "procs"
-- The health bar's start edge: a strip reaching past it kills.
local START = { HORIZONTAL = { [false] = "LEFT", [true] = "RIGHT" }, VERTICAL = { [false] = "BOTTOM", [true] = "TOP" } }

--[[
Procs and poisons (ported from DoesItDie's Procs.lua, MIT; experimental, off
by default): the player's DoT that no cast announces (ns.ProcSpells), drawn
after the DoT marker from its real aura.

Forever hides enemy auras from addon code in combat, but a native aura slot
("HARMFUL|PLAYER", the proc's aura IDs) shows a button only while that debuff
of the player's is on the unit, and drives the bars bound to it itself: a
duration bar draining with the time left and an application bar filling with
the stacks. Lua never reads them back. So:
  * offset: an invisible bar pinned like the first DoT segment, filled with
    the marker's total. Its fill ends where the marker does.
  * scale: an invisible bar chained after it, filled with the proc's whole
    damage (x its stack cap). The slot button covers that fill.
  * inside the button the timer bar shows damage x time left (x stacks / cap),
    in the marker's look, clipped to the health bar.
  * a skull rides the timer's end in a gate past the bar's start edge: it
    shows only once the strip ends past it, when marker and proc kill.
Previews draw the same strip on a plain frame from sample values.

ProcStrip:New(pending)
]]
local ProcStrip = ns.Object:Extend("ProcStrip")
ns.ProcStrip = ProcStrip

local function NewBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent, TEMPLATE)
	bar:SetStatusBarTexture([[Interface\Buttons\WHITE8X8]])
	bar:SetStatusBarColor(0, 0, 0, 0)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)
	return bar
end

-- The strip's frames on `frame` (the slot button or the preview frame).
local function Dress(frame, stacked)
	local host = { frame = frame }
	host.clip = CreateFrame("Frame", nil, frame, TEMPLATE)
	host.clip:SetClipsChildren(true)
	if stacked then
		host.stacks = NewBar(host.clip)
		host.stacks:SetAllPoints(frame)
	end
	host.timer = NewBar(host.clip)
	host.timer:SetAllPoints(host.stacks and host.stacks:GetStatusBarTexture() or frame)
	host.pattern = host.timer:CreateTexture(nil, "OVERLAY")
	host.pattern:SetTexture(STRIPES, "REPEAT", "REPEAT")
	host.pattern:SetHorizTile(true)
	host.pattern:SetVertTile(true)
	host.gate = CreateFrame("Frame", nil, frame, TEMPLATE)
	host.gate:SetClipsChildren(true)
	host.icon = host.gate:CreateTexture(nil, "OVERLAY")
	host.icon:SetTexture(SKULL)
	return host
end

-- The gate reaches `size` past the bar's start edge and `size` to either side.
local function PlaceGate(gate, bar, edge, size)
	gate:ClearAllPoints()
	if edge == "LEFT" then
		gate:SetPoint("TOPRIGHT", bar, "TOPLEFT", 0, size)
		gate:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", -size, -size)
	elseif edge == "RIGHT" then
		gate:SetPoint("TOPLEFT", bar, "TOPRIGHT", 0, size)
		gate:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", size, -size)
	elseif edge == "BOTTOM" then
		gate:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", -size, 0)
		gate:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", size, -size)
	else
		gate:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", -size, 0)
		gate:SetPoint("TOPRIGHT", bar, "TOPRIGHT", size, size)
	end
end

local function Pin(statusBar, previous, points, orientation, reverseFill)
	statusBar:ClearAllPoints()
	for _, pair in ipairs(points) do statusBar:SetPoint(pair[1], previous, pair[2]) end
	statusBar:SetOrientation(orientation)
	statusBar:SetReverseFill(not reverseFill)
end

function ProcStrip:Init(pending)
	self.pending, self.bar = pending, pending.bar
	self.offset = PendingDamage.Switch(pending.holder)
	self.scale = PendingDamage.Switch(pending.holder)
end

-- layout and chain: the marker's (Bar.LAYOUT inset pairs, append chain).
function ProcStrip:Apply(cfg, orientation, reverseFill, layout, chain)
	self.cfg = cfg
	self.key, self.proc = ns.ProcSpells:ForPlayer()
	self.orientation, self.reverseFill = orientation, reverseFill
	Pin(self.offset, self.bar.bar:GetStatusBarTexture(), layout.inset, orientation, reverseFill)
	Pin(self.scale, self.offset:GetStatusBarTexture(), chain, orientation, reverseFill)
	self:SetActive(cfg.enabled and cfg.procs)
	if self.sampleHost and self.sample then self:Style(self.sampleHost, self.sample) end
	if self.live then self:RestyleLive() end
	self:Draw()
end

function ProcStrip:SetActive(on)
	self.on = on and true or false
	local live = self.on and self.proc ~= nil
	if live then
		ns.ProcSpells:Acquire(self)
		ns.Events.RegisterCallback(self, "ProcsChanged", function() self:Draw() end)
		self:CreateSlot()
	else
		ns.ProcSpells:Release(self)
		ns.Events.UnregisterCallback(self, "ProcsChanged")
		ns.AfterCombat:Cancel(self, "apply")
	end
	self.liveOn = live
	self:UpdateShown()
end

-- Native slots are prepared outside combat, once a live unit arrives (never
-- for previews), and only once: the class never changes.
function ProcStrip:CreateSlot()
	if self.container or self.sampling or not self.unit then return end
	if InCombatLockdown() then
		ns.AfterCombat:Queue("apply", self, function() self:SetActive(self.on) end)
		return
	end
	local ids = {}
	for _, rank in ipairs(self.proc.ranks) do ids[rank.aura] = true end
	self.container = CreateFrame("AuraContainer", nil, self.bar.bar, "CustomAuraContainerTemplate")
	self.container:SetFrameLevel(self.pending.holder:GetFrameLevel() + 1)
	self.container:AddAuraSlot(SLOT, "HARMFUL|PLAYER", {
		candidateFilters = { includeSpellIDs = ids },
		initializeFrame = function(button) self:InitButton(button) end,
	})
	if self.unit then self.container:SetUnit(self.unit) end
end

-- The game shows the button and drives its bars; addon code never touches it again.
function ProcStrip:InitButton(button)
	button:ClearAllPoints()
	button:SetAllPoints(self.scale:GetStatusBarTexture())
	button:SetMouseClickEnabled(false)
	button:SetMouseMotionEnabled(false)
	local host = Dress(button, self.proc.stacks > 1)
	if host.stacks then
		button:SetApplicationBar(host.stacks, { minApplications = 0, maxApplications = self.proc.stacks })
	end
	button:SetDurationBar(host.timer, { direction = Enum.StatusBarTimerDirection.RemainingTime })
	self.live = host
	self:Style(host)
end

-- Its bound bars are restyled outside combat, like the other native aura buttons.
function ProcStrip:RestyleLive()
	if InCombatLockdown() then
		ns.AfterCombat:Queue("restyle", self, ProcStrip.RestyleLive)
		return
	end
	self:Style(self.live)
end

-- sample: plain { name, school, ... } for previews; the player's proc otherwise.
function ProcStrip:Style(host, sample)
	local cfg = self.cfg
	if not cfg.enabled then return end
	local entry = sample or { name = self.key, school = self.proc.school }
	local edge = START[self.orientation][self.reverseFill]
	host.clip:SetAllPoints(self.bar.bar)
	for _, bar in ipairs({ host.timer, host.stacks }) do
		bar:SetOrientation(self.orientation)
		bar:SetReverseFill(not self.reverseFill)
	end
	host.timer:SetStatusBarTexture(Media:Fetch("statusbar", cfg.texture))
	host.timer:SetStatusBarColor(PendingDamage.EntryColor(cfg, entry))
	local fill = host.timer:GetStatusBarTexture()
	host.pattern:ClearAllPoints()
	host.pattern:SetPoint("TOPLEFT", fill, "TOPLEFT")
	host.pattern:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
	host.pattern:SetVertexColor(cfg.patternColor[1], cfg.patternColor[2], cfg.patternColor[3], cfg.patternOpacity)
	host.pattern:SetShown(cfg.pattern ~= "none")
	local size = cfg.lethalIconSize
	PlaceGate(host.gate, self.bar.bar, edge, size)
	host.icon:SetSize(size, size)
	host.icon:ClearAllPoints()
	host.icon:SetPoint("CENTER", fill, edge)
	host.gate:SetShown(cfg.lethalIcon)
end

function ProcStrip:UpdateShown()
	local live = self.liveOn and not self.sampling and self.unit ~= nil
	if self.container then
		self.container:SetShown(live)
		self.container:SetEnabled(live)
	end
	if self.sampleHost then self.sampleHost.frame:SetShown(self.on and self.sampling and self.sample ~= nil) end
end

-- The marker's plain inner size and (possibly secret) scale.
function ProcStrip:SetLength(width, height)
	for _, bar in ipairs({ self.offset, self.scale }) do
		if self.orientation == "HORIZONTAL" then bar:SetWidth(width) else bar:SetHeight(height) end
	end
end

function ProcStrip:SetRange(min, max)
	self.offset:SetMinMaxValues(min, max)
	self.scale:SetMinMaxValues(min, max)
end

function ProcStrip:Draw()
	if not self.on then return end
	local pending, interpolation = self.pending, self.bar.interpolation
	PendingDamage.SetValue(self.offset, pending.total, interpolation)
	local size = 0
	if self.sampling then
		local sample = self.sample
		if sample then
			size = sample.damage * sample.stacks
			self.sampleHost.stacks:SetMinMaxValues(0, sample.stacks)
			self.sampleHost.stacks:SetValue(sample.applications)
			self.sampleHost.timer:SetValue(sample.remaining)
		end
	elseif self.liveOn then
		size = ns.ProcSpells:Size(self.key, pending.entries, pending.count) * self.proc.stacks
	end
	PendingDamage.SetValue(self.scale, size, interpolation)
end

-- For full updates only: the container rebuilds its auras each time.
function ProcStrip:SetUnit(unit)
	self.sampling, self.unit = false, unit
	if self.container then ns.AuraContainers.Follow(self.container, unit) end
	if self.liveOn then self:CreateSlot() end
	self:UpdateShown()
end

-- sample: plain { name, school, damage, stacks, applications, remaining } or nil.
function ProcStrip:ShowSample(sample)
	self.sampling, self.sample = true, sample
	if sample and not self.sampleHost then
		local frame = CreateFrame("Frame", nil, self.bar.bar)
		frame:SetFrameLevel(self.pending.holder:GetFrameLevel() + 1)
		frame:SetAllPoints(self.scale:GetStatusBarTexture())
		self.sampleHost = Dress(frame, true)
	end
	if sample then self:Style(self.sampleHost, sample) end
	self:UpdateShown()
	self:Draw()
end

function ProcStrip:Release()
	self:SetActive(false)
	ns.AfterCombat:Cancel(self, "restyle")
	if self.sampleHost then self.sampleHost.frame:Hide() end
end
