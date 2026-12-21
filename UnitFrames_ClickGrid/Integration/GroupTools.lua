local _, CG = ...
local FUI = LibStub("FramesUI-1.0")

-- Group tools: the part of Blizzard's raid manager that still matters when
-- ClickGrid hides it (markers, ready and role checks, countdown, raid
-- conversion). Drawn with FramesUI in its bagsmith preset.
-- A tab on the left screen edge slides the drawer out. The world marker
-- and target markers are protected calls, so their buttons are secure and
-- the layout never changes. Out of combat the drawer slides in from the
-- screen's edge (Polymorph); in combat a secure snippet toggles it at once.
-- Dragging moves the tools up and down; the open drawer also takes a left
-- margin. The closed tab always sits flush on the screen's edge.
-- Rows dim instead of hiding or disabling, which stays safe in combat; the
-- game refuses an action the player may not take.
local UI = FUI:New("UnitFrames_ClickGrid", { preset = "bagsmith" })
local Poly = LibStub("Polymorph-1.0")
local DEFAULT_Y, MAX_MARGIN = -140, 100
local SLIDE_IN = { duration = 0.22, ease = "outCubic" }
local SLIDE_OUT = { duration = 0.18, ease = "inQuad" }
local PADDING, TITLE, ICON, GAP, LABEL, TAB_WIDTH, TAB_HEIGHT = 12, 26, 24, 2, 18, 22, 64
-- The tab's shapes: a side tab on the drawer's right wall, or alone against
-- the screen's left edge.
local OPEN = { corners = { tl = "through", bl = "joinChamfer" }, open = { left = true } }
local CLOSED = { corners = { tl = "through", bl = "through" }, open = { left = true } }
-- The baked gold ribbon chevron fills a tall strip of its square cell.
local ARROW_SIZE = 26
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
-- In combat only: out of combat PostClick slides the drawer instead.
local TOGGLE = [[
	if not PlayerInCombat() then return end
	local drawer = self:GetFrameRef("drawer")
	self:ClearAllPoints()
	if drawer:IsShown() then
		drawer:Hide()
		self:SetPoint("TOPLEFT", self:GetParent(), "TOPLEFT", 0, 0)
	else
		drawer:Show()
		self:SetPoint("TOPLEFT", drawer, "TOPRIGHT", 0, 0)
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

-- The gold ribbon chevron: right while the drawer is shut, left while it
-- is open. Its light edge and shadow are baked, so each way is its own
-- symbol rather than a turned one. It brightens under the mouse.
local function UpdateArrow()
	local tab = tools.tab
	FUI.Pieces.SetSymbol(tab.arrow, tools.drawer:IsShown() and "ribbon_chevron_left" or "ribbon_chevron_right")
	local state = tab.widget.state
	local shade = state.pressed and 0.8 or state.hover and 1 or 0.9
	tab.arrow:SetVertexColor(shade, shade, shade, 1)
end

-- Open, the tab's look reaches one border cell left, over the drawer's wall
-- column, and joins that wall. Only the look changes: it is the secure
-- tab's child, so this is safe in combat.
local function ShapeTab()
	local tab = tools.tab
	local open = tools.drawer:IsShown()
	local frame = tab.widget:GetFrame()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", tab, "TOPLEFT", open and -UI:BorderSize(tab) or 0, 0)
	frame:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT")
	tab.widget.box:SetShape(open and OPEN or CLOSED)
	-- Open, it lights up inside its walls as a chosen tab does.
	tab.widget.box:SetLight(open, UI.theme.tab.selected.light)
	-- The chevron centres between the lines on screen: the tab's right line
	-- (2.5 texels in) and the drawer's wall line just left of the tab, or
	-- the screen's edge.
	local _, texel = UI:BorderSize(tab)
	tab.arrow:ClearAllPoints()
	tab.arrow:SetPoint("CENTER", tab, "CENTER", -(open and 2.5 or 1.25) * texel, 0)
	UpdateArrow()
end

-- Open, the tab rides on the drawer's right wall; closed, on the screen's
-- edge.
local function Place(open)
	tools.drawer:SetShown(open)
	tools.tab:ClearAllPoints()
	if open then tools.tab:SetPoint("TOPLEFT", tools.drawer, "TOPRIGHT", 0, 0)
	else tools.tab:SetPoint("TOPLEFT", tools.root, "TOPLEFT", 0, 0) end
	ShapeTab()
end

local function Saved()
	local saved = CG.Config.db.char
	return saved.groupToolsY or DEFAULT_Y, saved.groupToolsMargin or 0
end

-- The root's height on screen and the drawer's margin from the saved values.
-- Out of combat only: both frames are protected.
local function Anchor()
	local y, margin = Saved()
	tools.root:ClearAllPoints()
	tools.root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, y)
	tools.drawer:ClearAllPoints()
	tools.drawer:SetPoint("TOPLEFT", tools.root, "TOPLEFT", margin, 0)
end

-- Slides the drawer in from the screen's left edge or back out to it, the
-- tab riding on its wall. Hidden, the drawer rests at its margin again.
local function Slide(open)
	local _, margin = Saved()
	local away = { alpha = 0, x = -(margin + WIDTH) }
	if not FUI.motion then return Place(open) end
	if open then
		Poly(tools.drawer):show(away, SLIDE_IN)
		Place(true)
	else
		Poly(tools.drawer):hide(away, { duration = SLIDE_OUT.duration, ease = SLIDE_OUT.ease,
			onComplete = function() Place(false) end })
	end
end

local function Clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

-- Follows the cursor from where the drag started: up and down, and with
-- `margin` the drawer's left margin too. Out of combat only.
local function StartDrag(margin)
	if InCombatLockdown() then return end
	local saved = CG.Config.db.char
	local fromY, fromMargin = Saved()
	local scale = UIParent:GetEffectiveScale()
	local startX, startY = GetCursorPosition()
	local height = math.max(TAB_HEIGHT, tools.drawer:GetHeight())
	tools.dragging = true
	tools.root:SetScript("OnUpdate", function()
		if InCombatLockdown() then return tools.root:SetScript("OnUpdate", nil) end
		local x, y = GetCursorPosition()
		saved.groupToolsY = Clamp(fromY + (y - startY) / scale, height - UIParent:GetHeight(), 0)
		if margin then saved.groupToolsMargin = Clamp(fromMargin + (x - startX) / scale, 0, MAX_MARGIN) end
		Anchor()
	end)
end

-- A drag ends with a mouse release, which may also click the tab; the flag
-- outlives that click by one frame.
local function StopDrag()
	tools.root:SetScript("OnUpdate", nil)
	C_Timer.After(0, function() tools.dragging = false end)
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
	root:SetFrameStrata("LOW")
	tools.root = root

	-- Levels, bottom up: the tab, the panel (its fill covers the tab's shadow
	-- where they join; both draw their lines on overlays above), the controls.
	local drawer = CreateFrame("Frame", nil, root, "SecureHandlerBaseTemplate")
	drawer:SetFrameLevel(root:GetFrameLevel() + 4)
	drawer:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	drawer:EnableMouse(true)
	tools.drawer = drawer
	-- The panel only draws; it sits at the drawer's level, under the buttons.
	-- It gives its top-right cell to the tab and starts its wall below it.
	tools.panel = UI:Panel(drawer, { corners = { tr = false }, edgeStart = { right = TAB_HEIGHT } })
	tools.panel:SetAllPoints(drawer)
	tools.panel:GetFrame():SetFrameLevel(drawer:GetFrameLevel())
	drawer:RegisterForDrag("LeftButton")
	drawer:SetScript("OnDragStart", function() StartDrag(true) end)
	drawer:SetScript("OnDragStop", StopDrag)
	tools.title = UI:Heading(tools.panel:GetFrame(), { text = "Party", level = 2 })
	tools.title:SetPoint("TOPLEFT", PADDING, -PADDING)
	tools.count = UI:Text(tools.panel:GetFrame(), { style = "h3", color = "textMuted" })
	tools.count:SetPoint("TOPRIGHT", -PADDING, -PADDING)

	local tab = CreateFrame("Button", nil, root, "SecureHandlerClickTemplate")
	tab:SetSize(TAB_WIDTH, TAB_HEIGHT)
	tab:SetFrameLevel(root:GetFrameLevel() + 1)
	Dress(tab, UI:Button(tab, { width = TAB_WIDTH, height = TAB_HEIGHT, variant = "tab",
		shadow = "outer", halo = "both", inset = false }))
	tab.arrow = tab.widget:GetFrame():CreateTexture(nil, "OVERLAY")
	tab.arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
	for _, script in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		tab:HookScript(script, UpdateArrow)
	end
	SecureHandlerSetFrameRef(tab, "drawer", drawer)
	tab:SetAttribute("_onclick", TOGGLE)
	tab:RegisterForDrag("LeftButton")
	tab:SetScript("OnDragStart", function() StartDrag(false) end)
	tab:SetScript("OnDragStop", StopDrag)
	-- In combat the snippet already toggled the drawer. Out of combat it left
	-- it, and the drawer slides; a click during a slide turns it around.
	tab:SetScript("PostClick", function()
		local saved = CG.Config.db.char
		if tools.dragging then return end
		if InCombatLockdown() then
			saved.groupToolsOpen = drawer:IsShown()
			ShapeTab()
		else
			saved.groupToolsOpen = not saved.groupToolsOpen
			Slide(saved.groupToolsOpen)
		end
	end)
	tools.tab = tab

	local y = -(PADDING + TITLE)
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

	-- Joining a group fades the tools in from the screen's edge. Alpha and
	-- x are allowed on a protected frame in combat (Polymorph draws x there
	-- through a native animation).
	root:SetScript("OnShow", function()
		Update()
		if not FUI.motion then return end
		Poly(root):set({ alpha = 0, x = -16 })
		Poly(root):to({ alpha = 1, x = 0 }, SLIDE_IN)
	end)
	root:SetScript("OnEvent", Update)
	Anchor()
	Place(CG.Config.db.char.groupToolsOpen == true)
end

-- The tools are FramesUI widgets: the first one loads FramesUI_Widgets. They
-- show only in a group, so a solo login waits for one and builds nothing.
-- Joining asks UpdateBlizzardFrames again, which defers in combat.
local groupWatch

local function WaitForGroup()
	if not groupWatch then
		groupWatch = CreateFrame("Frame")
		groupWatch:SetScript("OnEvent", function(frame)
			if not IsInGroup() then return end
			frame:UnregisterAllEvents()
			CG:UpdateBlizzardFrames()
		end)
	end
	groupWatch:RegisterEvent("GROUP_ROSTER_UPDATE")
end

-- Called out of combat by UpdateBlizzardFrames, which already defers.
function CG:UpdateGroupTools(hidden)
	local cfg = self.Config:Resolved()
	local active = hidden and cfg.panel.groupTools
	if active and not tools then
		if not IsInGroup() then return WaitForGroup() end
		-- Loading the widgets fires ADDON_LOADED, which comes back here and
		-- builds; loading them inside Build would update half-built tools.
		FUI:LoadWidgets()
		if not tools then Build() end
	end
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
