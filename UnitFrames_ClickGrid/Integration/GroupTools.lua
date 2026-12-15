local _, CG = ...
local FUI = LibStub("FramesUI-1.0")

-- Group tools: the part of Blizzard's raid manager that still matters when
-- ClickGrid hides it (markers, ready and role checks, countdown, raid
-- conversion). Drawn with FramesUI in its bagsmith preset.
-- A tab on the left screen edge slides the drawer out. The world marker
-- and target markers are protected calls, so their buttons are secure, the
-- tab toggles the drawer in a secure snippet and the layout never changes.
-- Rows dim instead of hiding or disabling, which stays safe in combat; the
-- game refuses an action the player may not take.
local UI = FUI:New("UnitFrames_ClickGrid", { preset = "bagsmith" })
local PADDING, HEADER, ICON, GAP, LABEL, TAB_WIDTH, TAB_HEIGHT = 12, 32, 24, 2, 18, 22, 64
-- The chevron of Blizzard's raid manager toggle (16x35), scaled into the tab.
local ARROW_WIDTH, ARROW_HEIGHT = 12, 26
local BUTTON_HEIGHT = UI.theme.controls.sm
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
		self:SetPoint("TOPLEFT", drawer, "TOPRIGHT", 2, 0)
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

local function Label(text, y)
	local label = UI:Text(tools.panel:GetFrame(), { text = text, style = "h3", color = "accent" })
	label:SetPoint("TOPLEFT", PADDING, y)
	return label
end

-- Mouse clicks fire on release. With the ActionButtonUseKeyDown CVar on (the
-- default), a secure action button only acts on the down half of a click,
-- so an up-only registration would never act.
local function SecureClicks(button)
	button:RegisterForClicks("AnyUp")
	button:SetAttribute("useOnKeyDown", false)
end

-- A FramesUI widget drawn on a secure button: the button keeps the click and
-- the widget follows its hover and press. The widget is the button's child,
-- so restyling it never touches a protected frame in combat.
local function Dress(secure, widget)
	local frame = widget:GetFrame()
	frame:SetAllPoints(secure)
	frame:EnableMouse(false)
	FUI.State.Track(widget, secure)
	secure.widget = widget
	return secure
end

local function SecureButton(template, width, height, x, y)
	local button = CreateFrame("Button", nil, tools.drawer, template)
	button:SetSize(width, height)
	button:SetPoint("TOPLEFT", x, y)
	SecureClicks(button)
	return button
end

-- icon: a raid target index, an atlas name, or nil for "clear".
-- SetRaidTargetIconTexture only picks the sheet cell, not the file.
local function IconButton(icon, slot, y)
	local button = SecureButton("SecureActionButtonTemplate", ICON, ICON, PADDING + slot * (ICON + GAP), y)
	local widget = UI:IconButton(button, { icon = [[Interface\TargetingFrame\UI-RaidTargetingIcons]],
		crop = false, variant = "ghost", height = ICON, inset = false, shine = false })
	if type(icon) == "string" then widget.icon:SetAtlas(icon)
	elseif icon then SetRaidTargetIconTexture(widget.icon, icon)
	else
		widget.icon:SetTexture([[Interface\Buttons\UI-GroupLoot-Pass-Up]])
		widget.icon:SetTexCoord(0, 1, 0, 1)
	end
	return Dress(button, widget)
end

-- action: an OnClick function, or the macro text of a secure button for
-- protected group commands.
local function ActionButton(text, tooltip, action, column, y)
	local x = PADDING + column * (HALF + GAP)
	if type(action) ~= "string" then
		local widget = UI:Button(tools.drawer, { text = text, width = HALF, size = "sm",
			tooltip = text, tooltipText = tooltip, onClick = action })
		widget:SetPoint("TOPLEFT", x, y)
		local frame = widget:GetFrame()
		frame.widget = widget
		return frame
	end
	local button = SecureButton("SecureActionButtonTemplate", HALF, BUTTON_HEIGHT, x, y)
	button:SetAttribute("type", "macro")
	button:SetAttribute("macrotext", action)
	FUI.Widget.AttachTooltip(button, text, tooltip)
	return Dress(button, UI:Button(button, { text = text, width = HALF, size = "sm" }))
end

-- Visuals only: secure buttons can't be disabled in combat.
local function SetLit(button, lit)
	button.widget:SetState("disabled", not lit)
end

-- Forward while the drawer is shut, back while it is open; hover and press
-- swap the atlas as Blizzard's RaidFrameToggleButtonMixin does.
local function UpdateArrow()
	local tab = tools.tab
	local state = tab.widget.state
	local look = state.pressed and "pressed" or state.hover and "hover" or "normal"
	tab.arrow:SetAtlas(tools.drawer:IsShown() and "GM-btnBack-" .. look or "GM-btnForward-" .. look)
end

local function Place(open)
	tools.drawer:SetShown(open)
	tools.tab:ClearAllPoints()
	if open then tools.tab:SetPoint("TOPLEFT", tools.drawer, "TOPRIGHT", 2, 0)
	else tools.tab:SetPoint("TOPLEFT", tools.root, "TOPLEFT", 0, 0) end
	UpdateArrow()
end

local function Update()
	if not tools.root:IsShown() then return end
	local raid, leader, canLead = IsInRaid(), IsLeader(), CanLead()
	tools.panel:SetTitle(raid and "Raid" or "Party")
	tools.count:SetText(GetNumGroupMembers() .. "/" .. (raid and 40 or 5))
	-- Raid members need lead or assist to mark; party members can always.
	local mark = not raid or canLead
	local index = GetRaidTargetIndex("target")
	local known = not issecretvalue(index)
	local markable = mark and CanBeRaidTarget("target") == true
	for _, button in ipairs(tools.markers) do
		SetLit(button, markable and not (known and button.marker == index))
	end
	SetLit(tools.clearMarker, markable and (not known or index ~= nil))
	SetLit(tools.readyCheck, canLead)
	SetLit(tools.rolePoll, canLead)
	SetLit(tools.countdown, canLead)
	tools.convert.widget:SetText(raid and "Convert to party" or "Convert to raid")
	SetLit(tools.convert, leader and (not raid or GetNumGroupMembers() <= 5))
	if tools.assist then
		tools.assist:SetChecked(IsEveryoneAssistant(), true)
		tools.assist:SetEnabled(raid and leader)
	end
end

local function Build()
	tools = { ui = UI }
	local root = CreateFrame("Frame", "UnitFramesClickGridGroupTools", UIParent, "SecureHandlerStateTemplate")
	root:SetSize(TAB_WIDTH, TAB_HEIGHT)
	root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -140)
	root:SetFrameStrata("LOW")
	tools.root = root

	local drawer = CreateFrame("Frame", nil, root, "SecureHandlerBaseTemplate")
	drawer:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	drawer:EnableMouse(true)
	tools.drawer = drawer
	-- The panel only draws; it sits at the drawer's level, under the buttons.
	tools.panel = UI:Panel(drawer, { title = "Party", header = HEADER })
	tools.panel:SetAllPoints(drawer)
	tools.panel:GetFrame():SetFrameLevel(drawer:GetFrameLevel())
	tools.count = UI:Text(tools.panel:GetHeader(), { style = "h3", color = "textMuted" })
	tools.count:SetPoint("RIGHT", tools.panel:GetHeader(), "RIGHT", -PADDING + UI:BorderSize(drawer), 0)

	local tab = CreateFrame("Button", nil, root, "SecureHandlerClickTemplate")
	tab:SetSize(TAB_WIDTH, TAB_HEIGHT)
	Dress(tab, UI:Button(tab, { width = TAB_WIDTH, height = TAB_HEIGHT }))
	tab.arrow = tab.widget:GetFrame():CreateTexture(nil, "OVERLAY")
	tab.arrow:SetSize(ARROW_WIDTH, ARROW_HEIGHT)
	tab.arrow:SetPoint("CENTER")
	for _, script in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		tab:HookScript(script, UpdateArrow)
	end
	SecureHandlerSetFrameRef(tab, "drawer", drawer)
	tab:SetAttribute("_onclick", TOGGLE)
	tab:SetScript("PostClick", function()
		CG.Config.db.char.groupToolsOpen = drawer:IsShown()
		UpdateArrow()
	end)
	tools.tab = tab

	local y = -(HEADER + PADDING)
	Label("Target markers", y)
	y = y - LABEL
	tools.markers = {}
	for slot = 1, 9 do
		local marker = slot < 9 and 9 - slot or nil
		local button = IconButton(marker, slot - 1, y)
		button.marker = marker
		button:SetAttribute("type", "raidtarget")
		button:SetAttribute("unit", "target")
		button:SetAttribute("marker", marker)
		button:SetAttribute("action", marker and "set" or "clear")
		tools.markers[slot] = button
	end
	tools.clearMarker = table.remove(tools.markers)
	y = y - ICON - PADDING

	-- World markers need protected calls, so they are secure action buttons
	-- that toggle their marker; the game refuses them without permission.
	if IsRaidMarkerSystemEnabled and IsRaidMarkerSystemEnabled() then
		Label("World markers", y)
		y = y - LABEL
		tools.worldMarkers = {}
		for slot, marker in ipairs(WORLD_MARKERS) do
			local button = IconButton(WORLD_ICONS[marker], slot - 1, y)
			button:SetAttribute("type", "worldmarker")
			button:SetAttribute("marker", marker)
			button:SetAttribute("action", "toggle")
			tools.worldMarkers[slot] = button
		end
		local clear = IconButton(nil, 8, y)
		clear:SetAttribute("type", "worldmarker")
		clear:SetAttribute("action", "clear")
		tools.worldMarkers[9] = clear
		y = y - ICON - PADDING
	end

	if C_Ping.IsPingSystemEnabled() then
		Label("Pings (target, or you)", y)
		y = y - LABEL
		tools.pings = {}
		for slot, ping in ipairs(PINGS) do
			local button = IconButton(ping[3], slot - 1, y)
			button:SetAttribute("type", "macro")
			button:SetAttribute("macrotext", "/ping [@target,exists][@player] " .. ping[1])
			FUI.Widget.AttachTooltip(button, ping[2], "Pings your target, or yourself without one.")
			tools.pings[slot] = button
		end
		y = y - ICON - PADDING
	end

	tools.readyCheck = ActionButton("Ready check", nil, "/readycheck", 0, y)
	tools.rolePoll = ActionButton("Role check", "Asks every member to confirm their role.",
		function() InitiateRolePoll() end, 1, y)
	y = y - BUTTON_HEIGHT - GAP

	tools.countdown = ActionButton("Countdown", "Starts a 10 second pull timer for the group.", "/countdown 10", 0, y)
	tools.convert = ActionButton("Convert to raid", nil, function()
		if IsInRaid() then C_PartyInfo.ConvertToParty() else C_PartyInfo.ConvertToRaid() end
	end, 1, y)
	y = y - BUTTON_HEIGHT

	if IsEveryoneAssistant then
		y = y - PADDING
		tools.assist = UI:Checkbox(drawer, { label = "Everyone is assistant",
			onChange = function(_, value) C_PartyInfo.SetEveryoneIsAssistant(value) end })
		tools.assist:SetPoint("TOPLEFT", PADDING, y)
		FUI.Widget.AttachTooltip(tools.assist:GetFrame(), "Everyone is assistant",
			"Raid leader only: makes every raid member an assistant.")
		y = y - UI.theme.controls.check
	end
	drawer:SetSize(WIDTH, PADDING - y)

	root:SetScript("OnShow", Update)
	root:SetScript("OnEvent", Update)
	Place(CG.Config.db.char.groupToolsOpen == true)
end

-- Called out of combat by UpdateBlizzardFrames, which already defers.
function CG:UpdateGroupTools(hidden)
	local cfg = self.Config:Resolved()
	local active = hidden and cfg.panel.groupTools
	if active and not tools then Build() end
	if not tools then return end
	for _, event in ipairs(EVENTS) do
		if active then tools.root:RegisterEvent(event) else tools.root:UnregisterEvent(event) end
	end
	RegisterAttributeDriver(tools.root, "state-visibility", active and "[group] show; hide" or "hide")
	if active then Update() end
end

function CG:GetGroupTools()
	return tools
end
