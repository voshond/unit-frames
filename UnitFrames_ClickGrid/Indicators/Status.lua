local _, CG = ...
local UF = CG.UF

--[[
Group status indicators on a member bar: role, leader/assistant, ready check,
dead/ghost, resurrection, summon, phase, threat and private aura anchors.
Widgets are fields named after their oUF elements (status.GroupRoleIndicator,
...); ready checks use the shared UnitFrame state instead of a second oUF
element. Each placed icon has an ordinary host in the UnitFrame's
DecorationStack. Live frames bind them to oUF, previews call
ShowSample. Only configured geometry positions them.

spec: { unitFrame = the member UnitFrame, live = bind oUF elements on the parent button }
]]
local Status = UF.Component:Extend("ClickGridStatus")
CG.Status = Status
Status.schema = CG.IndicatorSchema

-- Fixed-position icons: { element, option key, point, x, y }.
local FIXED = {
	{ "PhaseIndicator", "phase", "BOTTOMRIGHT", -1, 1 },
}

-- Stacked icons: { option prefix, elements sharing one host }.
local PLACED = {
	{ "role", { "GroupRoleIndicator" } },
	{ "leader", { "LeaderIndicator", "AssistantIndicator" } },
	{ "ready", { "ReadyCheckIndicator" } },
	{ "death", { "UFCG_DeathIndicator" } },
	{ "resurrection", { "ResurrectIndicator" } },
	{ "summon", { "SummonIndicator" } },
}

local PLACEMENT_KEYS = {}
for _, item in ipairs(PLACED) do PLACEMENT_KEYS[item[1]] = UF.IconPlacement.PrefixedKeys(item[1]) end

-- Private aura row offsets from the cell edge it sits on.
local PRIVATE_INSETS = { RIGHT = { -2, 0 }, LEFT = { 2, 0 }, TOP = { 0, -2 }, BOTTOM = { 0, 2 }, CENTER = { 0, 0 } }

-- The halos at a cell's edge, over its bars and border: one ring each, so a
-- targeted tank with a debuff shows all three. The level above the cell, and
-- how far the line moves outwards (texels).
local HALOS = { target = { 23, 2 }, threat = { 22, 0 }, dispel = { 21, -2 } }
function CG.CreateHalo(key, parent, button)
	return UF.Glow.Create(parent, button, HALOS[key][1], HALOS[key][2])
end

-- Spirit healer artwork used by the original resurrection indicator.
local DEATH_ATLAS = "RaidFrame-Icon-Rez"
local RESURRECTION_COLOR = CreateColor(0, 1, 0, 1)

--[[
UFCG_DeathIndicator: a texture shown while the unit is dead or a ghost.
Releasing changes health, so UNIT_HEALTH also covers other members becoming
ghosts; it comes in bursts and redraws once per rendered frame. An opaque
state counts as alive, like oUF's opaque leader flag.
]]
local DEATH_UNITLESS_EVENTS = { "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }

local function ShowDeath(frame)
	local element, unit = frame.UFCG_DeathIndicator, frame.__unit
	local dead, ghost = false, false
	if unit then dead, ghost = UnitIsDead(unit), UnitIsGhost(unit) end
	if issecretvalue(dead) then dead = false end
	if issecretvalue(ghost) then ghost = false end
	local present = dead or ghost
	if element.deathPresent == present then return end
	element.deathPresent = present
	if dead or ghost then
		element:SetAtlas(DEATH_ATLAS)
		element:Show()
	else
		element:Hide()
	end
	if element.PostUpdate then element:PostUpdate(dead, ghost) end
end

local deathQueue = UF.FrameQueue:New(function(frame)
	if frame.UFCG_DeathIndicator then ShowDeath(frame) end
end)

local function UpdateDeath(frame)
	deathQueue:Remove(frame)
	ShowDeath(frame)
end

local function QueueDeath(frame)
	deathQueue:Add(frame)
end

local function EnableDeath(frame)
	if not frame.UFCG_DeathIndicator then return end
	frame.UFCG_DeathIndicator.deathPresent = nil
	frame:RegisterEvent("UNIT_HEALTH", QueueDeath)
	frame:RegisterEvent("UNIT_CONNECTION", UpdateDeath)
	for _, event in ipairs(DEATH_UNITLESS_EVENTS) do
		frame:RegisterEvent(event, UpdateDeath, true)
	end
	return true
end

local function DisableDeath(frame)
	deathQueue:Remove(frame)
	frame:UnregisterEvent("UNIT_HEALTH", QueueDeath)
	frame:UnregisterEvent("UNIT_CONNECTION", UpdateDeath)
	for _, event in ipairs(DEATH_UNITLESS_EVENTS) do
		frame:UnregisterEvent(event, UpdateDeath)
	end
	local element = frame.UFCG_DeathIndicator
	element.deathPresent = nil
	element:Hide()
	if element.PostUpdate then element:PostUpdate(false, false) end
end

UF.oUF:AddElement("UFCG_DeathIndicator", UpdateDeath, EnableDeath, DisableDeath)

--[[
Cell glows draw with FramesUI glow art in every border style (UF.Glow). The
member style's border picks the FramesUI border's metrics or the theme's,
also while the cell border is off. Glow art is made in Apply (from
CG:Refresh, out of combat) and only once a glow is switched on, so cells
with their border and glows off make no FramesUI texture.
]]
local RegisterDispel

-- A bar's known size and the glow art's border size and texel on it.
function CG.CellMetrics(button, uf)
	local size, texel = UF.Glow.Metrics(button, uf.resolved.border)
	return uf.layout.width, uf.layout.height, size, texel
end

-- The threat holder carries both presentations; the curve colours the shown
-- one only. The holder keeps the colour (secret values pass): Apply writes it
-- to the other presentation when the style switches.
local function ColorThreat(threat, r, g, b, a)
	local color = threat.color or {}
	threat.color = color
	color[1], color[2], color[3], color[4] = r, g, b, a
	UF.Perf:Count("threatGlowWrite")
	UF.Glow.SetColor(threat.glow and threat.Glow or threat.Highlight, r, g, b, a)
end

--[[
UFCG_DispelGlow: a halo inside the cell's edge while the member has a dispellable
debuff. Auras are secret, so a hidden native aura slot is the gate: the
engine shows its button only while a matching debuff exists, and tints the
pieces registered on it by dispel type (native colours). The halo is owned
by that button but covers the whole cell, above its bars: cells stand one
unit apart, so a glow around or under them has no room. No aura data is read.
]]
local function UpdateDispel(frame)
	if frame.__unit then frame.UFCG_DispelGlow:SetDispelUnit(frame.__unit) end
end
UF.oUF:AddElement("UFCG_DispelGlow", UpdateDispel, function(frame) return frame.UFCG_DispelGlow ~= nil end, function() end)

-- Threat events fire for every member: a plain status equal to the last one
-- keeps the colour. A secret status always writes.
local function UpdateThreat(frame)
	if not frame.__unit then return end
	local threat = frame.ThreatIndicator
	local status = UnitThreatSituation(frame.__unit)
	if type(status) == "nil" then status = 0 end
	local plain = not issecretvalue(status)
	if plain and threat.status == status then
		UF.Perf:Count("threatGlowSkip")
	else
		threat.status = plain and status or nil
		ColorThreat(threat, UF.Colors.ThreatCurve():Evaluate(status):GetRGBA())
	end
	if not threat:IsShown() then threat:Show() end
end

local function Threat(frame)
	local started = UF.Perf:Start()
	UpdateThreat(frame)
	UF.Perf:Stop("threatGrid", started)
end

function Status:SetResurrection(incoming)
	self.incomingResurrection = incoming
	local icon = self.ResurrectIndicator
	icon:SetAlphaFromBoolean(incoming, 1, 0)
	if issecretvalue(incoming) then icon:Show() else icon:SetShown(incoming) end
	self:UpdateResurrectionText()
	if icon.PostUpdate then icon:PostUpdate() end
end

function Status:UpdateResurrectionText()
	local row = self.unitFrame:GetRow("health")
	if not row then return end
	local cfg = self.resolved
	local color = not self.released and cfg.resurrection and cfg.resurrectionText and RESURRECTION_COLOR or nil
	for _, text in pairs(row.texts) do
		text:SetColorCondition(self.incomingResurrection, color)
	end
end

-- Hosts may sit before the member's name, which follows native geometry
-- on native-layout bars: those hosts carry the forbidden layout aspect.
local function Host(parent, native)
	local host = CreateFrame("Frame", nil, parent, native and "DisableUntrustedLayoutScriptsTemplate" or nil)
	host:EnableMouse(false)
	return host
end

function Status:OnCreate(button, spec)
	self.button, self.unitFrame, self.live = button, spec.unitFrame, spec.live
	-- Textures directly on the unit button render below its child bars,
	-- regardless of OVERLAY draw layer. Use a raised, click-through host.
	local overlay = Host(button)
	overlay:SetAllPoints(button)
	overlay:SetFrameLevel(button:GetFrameLevel() + 20)
	self.frame = overlay

	-- oUF calls these after native updates, also in combat: only plain
	-- addon hosts move, never the protected button. Every roster event updates
	-- the icons of every member, mostly without a change.
	local function UpdateStack()
		if not self.released then self.unitFrame:GetDecorations():Update() end
	end
	self.hosts = {}
	self.placementWidgets = {}
	local native = self.unitFrame:IsNativeLayout()
	for _, item in ipairs(PLACED) do
		local ready = item[1] == "ready"
			and self:Own(UF.Components.ReadyCheckIcon:New(overlay, {}, { nativeLayout = native })) or nil
		if ready then
			ready.stackKey = "ready"
			self.readyCheckIcon = ready
		end
		local host = ready and ready:GetFrame() or Host(overlay, native)
		self.hosts[item[1]] = host
		local widgets = {}
		self.placementWidgets[item[1]] = widgets
		for _, element in ipairs(item[2]) do
			local icon = ready and ready:GetWidget() or host:CreateTexture(nil, "OVERLAY")
			icon:SetAllPoints(host)
			icon.PostUpdate = UpdateStack
			icon:Hide()
			self[element] = icon
			widgets[#widgets + 1] = icon
		end
	end
	self.rolePresent = function() return self:RolePresent() end
	self.resurrectionPresent = function()
		if issecretvalue(self.incomingResurrection) then return nil end
		return self.incomingResurrection
	end
	for _, def in ipairs(FIXED) do
		if def[1] == "PhaseIndicator" then
			local host = Host(overlay)
			host.Icon = host:CreateTexture(nil, "OVERLAY")
			host.Icon:SetAllPoints()
			self[def[1]] = host
		else
			self[def[1]] = overlay:CreateTexture(nil, "OVERLAY")
		end
		self[def[1]]:Hide()
	end

	local threat = Host(overlay)
	threat:SetAllPoints(button)
	threat.Highlight = CG.CreateHalo("threat", threat, button)
	-- Under the cell like the unit frames' glows; the host still toggles it.
	threat.Glow = UF.Glow.Create(threat, button)
	threat.Override = Threat
	threat:Hide()
	self.ThreatIndicator = threat
	if self.live then
		-- Native slots are prepared outside combat, like the fixed buff slots.
		self.dispelContainer = CreateFrame("AuraContainer", nil, overlay, "CustomAuraContainerTemplate")
		self.dispelContainer:SetPoint("CENTER", overlay, "CENTER")
		self.dispelContainer:SetEnabled(false)
		self.dispelContainer:AddAuraSlot("dispel", "HARMFUL|RAID", {
			initializeFrame = function(slot) self:InitDispelSlot(slot) end,
		})
	end
	self.incomingResurrection = false
	self.ResurrectIndicator.Override = function(frame)
		if self.released then return end
		local incoming = false
		if frame.__unit then incoming = UnitHasIncomingResurrection(frame.__unit) end
		self:SetResurrection(incoming)
	end

	local private = CreateFrame("Frame", nil, overlay)
	-- Pre-create all addon anchors. Blizzard owns the actual aura art.
	private.num, private.maxCols = 3, 3
	for i = 1, 3 do
		local anchor = CreateFrame("Frame", nil, private)
		anchor.Icon = CreateFrame("Frame", nil, anchor)
		anchor.Icon:SetAllPoints()
		private[i] = anchor
	end
	self.PrivateAuras = private
end

-- Native type colours on the slot's pieces; untyped debuffs leave them unlit.
local DISPEL_TEXTURE = {
	style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
	showWhenHarmful = true, showWhenHelpful = false, showWithoutDispelType = false,
}

function RegisterDispel(slot, textures)
	for _, texture in ipairs(textures) do slot:AddDispelTypeTexture(texture, DISPEL_TEXTURE) end
	UF.Perf:Count("gridDispelRegister", #textures)
end

-- Everything the locked slot button needs is set up once, here.
function Status:InitDispelSlot(slot)
	slot:EnableMouse(false)
	slot:SetMouseClickEnabled(false)
	slot:SetMouseMotionEnabled(false)
	slot:SetSize(1, 1)
	slot:SetPoint("CENTER", self.frame, "CENTER")
	-- Its art comes with the first restyle that has the glow on.
	local glow = CG.CreateHalo("dispel", slot, self.button)
	glow:Show()
	self.dispelSlot, self.dispelGlow = slot, glow
end

function Status:SetDispelUnit(unit)
	UF.AuraContainers.Follow(self.dispelContainer, unit)
end

-- The opacity is the holder's: the engine's tint replaces a piece's alpha.
-- Returns the pieces a new cell size replaced.
local function DrawDispel(status, glow)
	UF.Glow.SyncLevel(glow)
	glow:SetAlpha(status.resolved.dispelGlow.opacity)
	local width, height, size, texel = CG.CellMetrics(status.button, status.unitFrame)
	return UF.Glow.Inside(glow, 1, width, height, size, texel, true)
end

-- The live glow descends from a native aura button, which denies addon access
-- while aura data is secret: restyle it at the next combat end then.
-- The pieces take the engine's tint; a new cell size swaps
-- the registered pieces, removing the old ones from the engine first.
local function RestyleDispel(status)
	local glow, slot = status.dispelGlow, status.dispelSlot
	if not (status.resolved.dispel or glow.box) then return end
	local previous = DrawDispel(status, glow)
	for _, piece in ipairs(previous or {}) do
		slot:RemoveDispelTypeTexture(piece)
		piece:Hide()
	end
	if glow.box and (previous or not glow.registered) then
		RegisterDispel(slot, glow.textures)
		glow.registered = true
	end
end

function Status:RestyleDispel()
	if InCombatLockdown() then
		UF.AfterCombat:Queue("dispelRestyle", self, Status.RestyleDispel)
		return
	end
	local ok, reason = pcall(RestyleDispel, self)
	if not ok then
		if not UF.AfterCombat:IsQueued(self, "dispelRestyle") then UF.Logs:Error("ClickGrid dispel glow restyle deferred", reason) end
		UF.AfterCombat:Queue("dispelRestyle", self, Status.RestyleDispel)
	else
		UF.AfterCombat:Cancel(self, "dispelRestyle")
	end
end

-- Ordinary unassigned roles (including solo) take no space; opaque roles
-- cannot drive addon layout and keep their slot (nil). Previews and clients
-- without the enum follow the icon's own visibility.
function Status:RolePresent()
	local unit = self.button.__unit
	if not unit then return nil end
	local assigned = UnitGroupRolesAssignedEnum(unit)
	if issecretvalue(assigned) then return nil end
	return assigned == Enum.LFGRole.Tank or assigned == Enum.LFGRole.Healer or assigned == Enum.LFGRole.Damage
end

-- Declares the placed icons in the member's stack. Configured geometry
-- only: no reads of native icon dimensions.
function Status:LayoutIcons()
	local cfg, stack = self.resolved, self.unitFrame:GetDecorations()
	self.readyCheckIcon:Apply(UF.Schema.Memo(UF.IconPlacement.Read, cfg, PLACEMENT_KEYS.ready))
	self.readyCheckIcon:Layout(self.unitFrame:GetLayoutContext())
	self.frame:SetFrameLevel(self.button:GetFrameLevel() + 20)
	-- Glows keep their distance from the cell whatever its level (the dispel
	-- slot's glow with its restyle, which waits for combat to end).
	UF.Glow.SyncLevel(self.ThreatIndicator.Glow)
	UF.Glow.SyncLevel(self.ThreatIndicator.Highlight)
	if self.dispelSample then UF.Glow.SyncLevel(self.dispelSample) end
	for _, item in ipairs(PLACED) do
		local key = item[1]
		if key ~= "ready" then
			local placement = UF.Schema.Memo(UF.IconPlacement.Read, cfg, PLACEMENT_KEYS[key])
			local present = key == "role" and self.live and CG.Caps.roleEnum and self.rolePresent
				or key == "resurrection" and self.resurrectionPresent or nil
			stack:Set(key, UF.IconPlacement.Member(placement, self.hosts[key], self.placementWidgets[key], present))
		end
	end
	stack:Reflow()
end

local function Apply(self, cfg)
	local button, live = self.button, self.live
	local function Bind(element, widget)
		if live then UF.Units.SetElement(button, element, widget) end
	end
	for _, item in ipairs(PLACED) do
		for _, element in ipairs(item[2]) do
			-- The member's UF_ReadyCheck drives the shared icon and bar tints.
			if item[1] ~= "ready" then Bind(element, cfg[item[1]] and self[element] or nil) end
			if not cfg[item[1]] then self[element]:Hide() end
		end
	end
	for _, def in ipairs(FIXED) do
		local widget = self[def[1]]
		widget:SetSize(cfg.size, cfg.size)
		widget:ClearAllPoints()
		widget:SetPoint(def[3], button, def[3], def[4], def[5])
		Bind(def[1], cfg[def[2]] and widget or nil)
		if not cfg[def[2]] then widget:Hide() end
	end
	local threat, glow = self.ThreatIndicator, cfg.threatStyle == "glow"
	threat.Highlight:SetShown(not glow)
	threat.Glow:SetShown(glow)
	local shown = glow and threat.Glow or threat.Highlight
	if cfg.threat or shown.box then
		UF.Glow.SyncLevel(shown)
		local width, height, size, texel = CG.CellMetrics(button, self.unitFrame)
		if glow then UF.Glow.Apply(shown, cfg.threatGlow, width, height, size, texel)
		else UF.Glow.Inside(shown, 1, width, height, size, texel) end
	end
	-- Only the shown presentation takes threat colours: a new style takes
	-- the last one now.
	if threat.glow ~= glow then
		threat.glow = glow
		local color = threat.color
		if color then ColorThreat(threat, color[1], color[2], color[3], color[4]) end
	end
	Bind("ThreatIndicator", cfg.threat and UF.Caps.curves and threat or nil)
	if not cfg.threat then threat:Hide() end
	if self.dispelContainer then
		self.dispelContainer:SetAuraSlotFilterString("dispel", cfg.dispelFilter)
		self.dispelContainer:SetEnabled(cfg.dispel)
		self.dispelContainer:SetShown(cfg.dispel)
		self:RestyleDispel()
	end
	Bind("UFCG_DispelGlow", cfg.dispel and self.dispelContainer and self or nil)
	if self.dispelSample then
		self:ApplyDispelSample()
		if not cfg.dispel then self.dispelSample:Hide() end
	end
	local private = self.PrivateAuras
	private.size, private.spacing = cfg.privateSize, 2
	private:SetSize(3 * (cfg.privateSize + 2), cfg.privateSize)
	local inset = PRIVATE_INSETS[cfg.privatePosition]
	private:ClearAllPoints()
	private:SetPoint(cfg.privatePosition, button, cfg.privatePosition, inset[1], inset[2])
	for i = 1, 3 do
		private[i]:SetSize(cfg.privateSize, cfg.privateSize)
		private[i]:ClearAllPoints()
		private[i]:SetPoint("LEFT", private, "LEFT", (i - 1) * (cfg.privateSize + 2), 0)
	end
	Bind("PrivateAuras", cfg.private and CG.Caps.privateAuras and private or nil)
	private:SetShown(cfg.private and CG.Caps.privateAuras)
	if not cfg.resurrection then self:SetResurrection(false) end
	self:UpdateResurrectionText()
	-- After binding: disabled elements have hidden their art.
	self:LayoutIcons()
	self.unitFrame:GetReadyCheck():Attach(self.readyCheckIcon)
end

function Status:OnApply(cfg)
	self.unitFrame:GetDecorations():Batch(Apply, self, cfg)
end

function Status:OnRelease()
	self:SetResurrection(false)
	-- AuraContainer:SetUnit(nil) asserts: disable instead.
	if self.dispelContainer then
		self.dispelContainer:SetEnabled(false)
		UF.AfterCombat:Cancel(self, "dispelRestyle")
	end
	UF.Glow.Release(self.ThreatIndicator.Glow)
	UF.Glow.Release(self.ThreatIndicator.Highlight)
	local readyCheck = self.unitFrame:GetReadyCheck()
	if readyCheck then readyCheck:Detach(self.readyCheckIcon) end
	local stack = self.unitFrame:GetDecorations()
	for _, item in ipairs(PLACED) do stack:Remove(item[1]) end
	stack:Reflow()
end

-- Live previews show no sample status art.
function Status:HideIndicators()
	self:SetResurrection(false)
	for _, item in ipairs(PLACED) do
		for _, element in ipairs(item[2]) do self[element]:Hide() end
	end
	for _, def in ipairs(FIXED) do self[def[1]]:Hide() end
	self.ThreatIndicator:Hide()
	if self.dispelSample then self.dispelSample:Hide() end
	self.PrivateAuras:Hide()
	self.unitFrame:GetDecorations():Reflow()
end

-- The first sample debuff the dispel filter would show, if any.
local function SampleDispel(cfg, debuffs)
	for _, aura in ipairs(debuffs or {}) do
		local typed = aura.dispelName ~= nil and aura.dispelName ~= "None"
		if typed and (cfg.dispelFilter ~= "HARMFUL|RAID" or aura.isRaid) then return aura end
	end
end

-- Plain sample art for preview member `index`. `ready` is the member's
-- simulated check flag; false/nil uses the static placement sample.
-- `values` are the member's sample values (debuffs light the dispel glow).
function Status:ShowSample(index, ready, values)
	local cfg = self.resolved
	self.GroupRoleIndicator:SetAtlas(index == 1 and "UI-LFG-RoleIcon-Tank-Micro-Raid"
		or index == 2 and "UI-LFG-RoleIcon-Healer-Micro-Raid" or "UI-LFG-RoleIcon-DPS-Micro-Raid")
	self.GroupRoleIndicator:SetShown(cfg.role and CG.Ordering.SampleRole(index) ~= "NONE")
	self.LeaderIndicator:SetAtlas("UI-HUD-UnitFrame-Player-Group-LeaderIcon")
	self.LeaderIndicator:SetShown(cfg.leader and index == 1)
	self.AssistantIndicator:SetTexture([[Interface\GroupFrame\UI-Group-AssistantIcon]])
	self.AssistantIndicator:SetShown(cfg.leader and index == 2)
	if not ready then
		-- Placement sample only. A simulated check has already written its icon.
		self.readyCheckIcon:SetStatus(cfg.ready and index == 2 and "ready" or nil, 1)
	end
	-- Member 3 is dead with a resurrection on the way; member 5 is a ghost.
	self.UFCG_DeathIndicator:SetAtlas(DEATH_ATLAS)
	self.UFCG_DeathIndicator:SetShown(cfg.death and (index == 3 or index == 5))
	self.ResurrectIndicator:SetAtlas("RaidFrame-Icon-Rez")
	self:SetResurrection(cfg.resurrection and index == 3)
	self.SummonIndicator:SetAtlas("RaidFrame-Icon-SummonPending")
	self.SummonIndicator:SetShown(cfg.summon and index == 4)
	self.PhaseIndicator:Hide()
	ColorThreat(self.ThreatIndicator, 1, 0, 0, 1)
	self.ThreatIndicator:SetShown(cfg.threat and index == 1)
	local dispel = cfg.dispel and SampleDispel(cfg, values and values.debuffs)
	if dispel then
		if not self.dispelSample then
			self.dispelSample = CG.CreateHalo("dispel", self.frame, self.button)
			self:ApplyDispelSample()
		end
		UF.Glow.SetColor(self.dispelSample, AuraUtil.GetAuraBorderColor(dispel.dispelName):GetRGBA())
	end
	if self.dispelSample then self.dispelSample:SetShown(dispel and true or false) end
	self.unitFrame:GetDecorations():Reflow()
end

-- The preview's dispel halo: plain samples, coloured by us.
function Status:ApplyDispelSample()
	local sample = self.dispelSample
	for _, piece in ipairs(DrawDispel(self, sample) or {}) do piece:Hide() end
end
