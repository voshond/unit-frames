local _, CG = ...
local UF = CG.UF
local Skin = UF.Skin
local Backdrop = UF.Components.Backdrop

-- Group tools: the part of Blizzard's raid manager that still matters when
-- ClickGrid hides it (markers, ready and role checks, countdown, raid
-- conversion). It wears the panel's own border settings.
-- A tab on the left screen edge slides the drawer out. The world marker
-- and target markers are protected calls, so their buttons are secure, the
-- tab toggles the drawer in a secure snippet and the layout never changes.
-- Rows dim instead of hiding or disabling, which stays safe in combat; the
-- game refuses an action the player may not take.
local PADDING, ICON, GAP, TAB_WIDTH, TAB_HEIGHT, BUTTON_HEIGHT = 10, 18, 3, 20, 64, 24
local WIDTH = PADDING * 2 + 9 * ICON + 8 * GAP
local HALF = (WIDTH - PADDING * 2 - GAP) / 2
-- Blizzard's world marker order: skull first, star last. Each world marker
-- shows the target marker icon of the same colour.
local WORLD_MARKERS = { 8, 4, 1, 7, 2, 3, 6, 5 }
local WORLD_ICONS = { 6, 4, 3, 7, 1, 2, 5, 8 }
-- The radial ping wheel's four pings, sent like its /ping macro: at the
-- target, or at you without one.
local PINGS = {
	{ "attack", "Attack", "Ping_Wheel_Icon_Attack" },
	{ "warning", "Warning", "Ping_Wheel_Icon_Warning" },
	{ "onmyway", "On my way", "Ping_Wheel_Icon_OnMyWay" },
	{ "assist", "Assist", "Ping_Wheel_Icon_Assist" },
}
local TOGGLE = [[
	local drawer = self:GetFrameRef("drawer")
	self:ClearAllPoints()
	if drawer:IsShown() then
		drawer:Hide()
		self:SetPoint("TOPLEFT", self:GetParent(), "TOPLEFT", 0, 0)
	else
		drawer:Show()
		self:SetPoint("TOPLEFT", drawer, "TOPRIGHT", -5, 0)
	end
]]
local EVENTS = { "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE" }
local tools

local function IsLeader()
	return UnitIsGroupLeader("player") == true
end

local function CanLead()
	return IsInGroup() and (IsLeader() or UnitIsGroupAssistant("player") == true)
end

local function Label(parent, text, y)
	local label = Skin.FontString(parent, "header")
	label:SetPoint("TOPLEFT", PADDING, y)
	label:SetText(text)
	return label
end

-- Mouse clicks fire on release. With the ActionButtonUseKeyDown CVar on (the
-- default), a secure action button only acts on the down half of a click,
-- so an up-only registration would never act.
local function SecureClicks(button)
	button:RegisterForClicks("AnyUp")
	button:SetAttribute("useOnKeyDown", false)
end

local function IconButton(parent, template, icon, x, y)
	local button = CreateFrame("Button", nil, parent, template)
	button:SetSize(ICON, ICON)
	button:SetPoint("TOPLEFT", PADDING + x * (ICON + GAP), y)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetAllPoints()
	-- icon: a raid target index, an atlas name, or nil for "clear".
	-- SetRaidTargetIconTexture only picks the sheet cell, not the file.
	if type(icon) == "string" then button.icon:SetAtlas(icon)
	elseif icon then
		button.icon:SetTexture([[Interface\TargetingFrame\UI-RaidTargetingIcons]])
		SetRaidTargetIconTexture(button.icon, icon)
	else button.icon:SetTexture([[Interface\Buttons\UI-GroupLoot-Pass-Up]]) end
	button:SetHighlightTexture([[Interface\Buttons\ButtonHilight-Square]], "ADD")
	return button
end

-- Textures only: secure buttons can't be disabled in combat.
local function SetIconEnabled(button, enabled)
	button.icon:SetDesaturated(not enabled)
	button.icon:SetAlpha(enabled and 1 or 0.5)
end

-- Push buttons in the panel border; Style fills them a shade lighter than
-- the drawer so they read as buttons. action: an OnClick function, or the
-- macro text of a secure button for protected group commands.
local function ActionButton(parent, text, tooltip, action)
	local secure = type(action) == "string"
	local button = CreateFrame("Button", nil, parent, secure and "SecureActionButtonTemplate, BackdropTemplate" or "BackdropTemplate")
	button:SetSize(HALF, BUTTON_HEIGHT)
	button.label = Skin.FontString(button)
	button.label:SetPoint("CENTER")
	button.label:SetText(text or "")
	if secure then
		SecureClicks(button)
		button:SetAttribute("type", "macro")
		button:SetAttribute("macrotext", action)
	else button:SetScript("OnClick", action) end
	button:SetScript("OnEnter", function(self) Backdrop.SetBorderColor(self, unpack(Skin.colors.accent)) end)
	button:SetScript("OnLeave", function(self) Backdrop.SetBorderColor(self, UF.Util.UnpackColor(tools.border.color)) end)
	UF.Widget.AttachTooltip(button, text, tooltip)
	tools.buttons[#tools.buttons + 1] = button
	return button
end

local function SetButtonEnabled(button, enabled)
	button.label:SetTextColor(unpack(enabled and Skin.colors.text or Skin.colors.textDim))
end

local function Place(open)
	tools.drawer:SetShown(open)
	tools.tab:ClearAllPoints()
	if open then tools.tab:SetPoint("TOPLEFT", tools.drawer, "TOPRIGHT", -5, 0)
	else tools.tab:SetPoint("TOPLEFT", tools.root, "TOPLEFT", 0, 0) end
	tools.arrow:SetText(open and "<" or ">")
end

local function Update()
	if not tools.root:IsShown() then return end
	local raid, leader, canLead = IsInRaid(), IsLeader(), CanLead()
	tools.title:SetText(raid and "Raid" or "Party")
	tools.count:SetText(GetNumGroupMembers() .. "/" .. (raid and 40 or 5))
	-- Raid members need lead or assist to mark; party members can always.
	local mark = not raid or canLead
	local index = GetRaidTargetIndex("target")
	local known = not issecretvalue(index)
	local markable = mark and CanBeRaidTarget("target") == true
	for _, button in ipairs(tools.markers) do
		SetIconEnabled(button, markable and not (known and button.marker == index))
	end
	SetIconEnabled(tools.clearMarker, markable and (not known or index ~= nil))
	SetButtonEnabled(tools.readyCheck, canLead)
	SetButtonEnabled(tools.rolePoll, canLead)
	SetButtonEnabled(tools.countdown, canLead)
	tools.convert.label:SetText(raid and "Convert to party" or "Convert to raid")
	SetButtonEnabled(tools.convert, leader and (not raid or GetNumGroupMembers() <= 5))
	if tools.assist then
		tools.assist:SetValue(IsEveryoneAssistant())
		tools.assist.frame:SetEnabled(raid and leader)
		tools.assist:SetLabelColor(unpack(raid and leader and Skin.colors.text or Skin.colors.textDim))
	end
end

local function Build()
	tools = { buttons = {} }
	local root = CreateFrame("Frame", "UnitFramesClickGridGroupTools", UIParent, "SecureHandlerStateTemplate")
	root:SetSize(TAB_WIDTH, TAB_HEIGHT)
	root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -140)
	root:SetFrameStrata("LOW")
	tools.root = root

	local drawer = CreateFrame("Frame", nil, root, "SecureHandlerBaseTemplate, BackdropTemplate")
	drawer:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	drawer:EnableMouse(true)
	tools.drawer = drawer

	local tab = CreateFrame("Button", nil, root, "SecureHandlerClickTemplate, BackdropTemplate")
	tab:SetSize(TAB_WIDTH, TAB_HEIGHT)
	tools.arrow = Skin.FontString(tab, "title")
	tools.arrow:SetPoint("CENTER")
	tools.arrow:SetTextColor(unpack(Skin.colors.accent))
	SecureHandlerSetFrameRef(tab, "drawer", drawer)
	tab:SetAttribute("_onclick", TOGGLE)
	tab:SetScript("PostClick", function()
		CG.Config.db.char.groupToolsOpen = drawer:IsShown()
		tools.arrow:SetText(drawer:IsShown() and "<" or ">")
	end)
	tab:SetScript("OnEnter", function() Backdrop.SetBorderColor(tab, unpack(Skin.colors.accent)) end)
	tab:SetScript("OnLeave", function() Backdrop.SetBorderColor(tab, UF.Util.UnpackColor(tools.border.color)) end)
	tools.tab = tab

	local y = -PADDING
	tools.title = Skin.FontString(drawer, "title")
	tools.title:SetPoint("TOPLEFT", PADDING, y)
	tools.count = Skin.FontString(drawer, "title")
	tools.count:SetPoint("TOPRIGHT", -PADDING, y)
	y = y - 22

	Label(drawer, "Target markers", y)
	y = y - 16
	tools.markers = {}
	for slot = 1, 9 do
		local marker = slot < 9 and 9 - slot or nil
		local button = IconButton(drawer, "SecureActionButtonTemplate", marker, slot - 1, y)
		button.marker = marker
		SecureClicks(button)
		button:SetAttribute("type", "raidtarget")
		button:SetAttribute("unit", "target")
		button:SetAttribute("marker", marker)
		button:SetAttribute("action", marker and "set" or "clear")
		tools.markers[slot] = button
	end
	tools.clearMarker = table.remove(tools.markers)
	y = y - ICON - 10

	-- World markers need protected calls, so they are secure action buttons
	-- that toggle their marker; the game refuses them without permission.
	if IsRaidMarkerSystemEnabled and IsRaidMarkerSystemEnabled() then
		Label(drawer, "World markers", y)
		y = y - 16
		tools.worldMarkers = {}
		for slot, marker in ipairs(WORLD_MARKERS) do
			local button = IconButton(drawer, "SecureActionButtonTemplate", WORLD_ICONS[marker], slot - 1, y)
			SecureClicks(button)
			button:SetAttribute("type", "worldmarker")
			button:SetAttribute("marker", marker)
			button:SetAttribute("action", "toggle")
			tools.worldMarkers[slot] = button
		end
		local clear = IconButton(drawer, "SecureActionButtonTemplate", nil, 8, y)
		SecureClicks(clear)
		clear:SetAttribute("type", "worldmarker")
		clear:SetAttribute("action", "clear")
		tools.worldMarkers[9] = clear
		y = y - ICON - 10
	end

	if C_Ping.IsPingSystemEnabled() then
		Label(drawer, "Pings (target, or you)", y)
		y = y - 16
		tools.pings = {}
		for slot, ping in ipairs(PINGS) do
			local button = IconButton(drawer, "SecureActionButtonTemplate", ping[3], slot - 1, y)
			SecureClicks(button)
			button:SetAttribute("type", "macro")
			button:SetAttribute("macrotext", "/ping [@target,exists][@player] " .. ping[1])
			UF.Widget.AttachTooltip(button, ping[2], "Pings your target, or yourself without one.")
			tools.pings[slot] = button
		end
		y = y - ICON - 10
	end

	tools.readyCheck = ActionButton(drawer, "Ready check", nil, "/readycheck")
	tools.readyCheck:SetPoint("TOPLEFT", PADDING, y)
	tools.rolePoll = ActionButton(drawer, "Role check", "Asks every member to confirm their role.",
		function() InitiateRolePoll() end)
	tools.rolePoll:SetPoint("TOPLEFT", PADDING + HALF + GAP, y)
	y = y - BUTTON_HEIGHT - GAP

	tools.countdown = ActionButton(drawer, "Countdown", "Starts a 10 second pull timer for the group.", "/countdown 10")
	tools.countdown:SetPoint("TOPLEFT", PADDING, y)
	tools.convert = ActionButton(drawer, nil, nil, function()
		if IsInRaid() then C_PartyInfo.ConvertToParty() else C_PartyInfo.ConvertToRaid() end
	end)
	tools.convert:SetPoint("TOPLEFT", PADDING + HALF + GAP, y)
	y = y - BUTTON_HEIGHT

	if IsEveryoneAssistant then
		y = y - GAP
		tools.assist = UF.Widgets.Checkbox:New(drawer, { label = "Everyone is assistant",
			tooltip = "Raid leader only: makes every raid member an assistant.",
			onChange = function(value) C_PartyInfo.SetEveryoneIsAssistant(value) end })
		tools.assist:SetPoint("TOPLEFT", PADDING, y)
		tools.assist:SetWidth(WIDTH - PADDING * 2)
		y = y - 20
	end
	drawer:SetSize(WIDTH, PADDING - y)

	root:SetScript("OnShow", Update)
	root:SetScript("OnEvent", Update)
	Place(CG.Config.db.char.groupToolsOpen == true)
end

-- The panel's border, so the drawer and its tab match the healing panel.
local function Style(border)
	tools.border = border
	for _, frame in ipairs({ tools.drawer, tools.tab }) do Backdrop.ApplyTo(frame, border) end
	for _, button in ipairs(tools.buttons) do
		Backdrop.ApplyTo(button, border)
		button:SetBackdropColor(unpack(Skin.colors.button))
	end
end

-- Called out of combat by UpdateBlizzardFrames, which already defers.
function CG:UpdateGroupTools(hidden)
	local cfg = self.Config:Resolved()
	local active = hidden and cfg.panel.groupTools
	if active and not tools then Build() end
	if not tools then return end
	Style(cfg.border)
	for _, event in ipairs(EVENTS) do
		if active then tools.root:RegisterEvent(event) else tools.root:UnregisterEvent(event) end
	end
	RegisterAttributeDriver(tools.root, "state-visibility", active and "[group] show; hide" or "hide")
	if active then Update() end
end

function CG:GetGroupTools()
	return tools
end
