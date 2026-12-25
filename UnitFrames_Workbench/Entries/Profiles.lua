local _, wb = ...
local UF = UnitFrames
local Workbench = wb.Workbench
local Profiles = UF.Profiles

--[[
Profiles: the settings column manages AceDB profiles (switch, new, copy,
delete, reset); the stage shares them as strings (Core/Profiles.lua).
Profile operations change style only: the active profile keeps its Edit
Mode positions. Strings carry the active layout's positions only when
"Include frame positions" is ticked.
]]

-- Unsaved form state of the settings column; deleting and resetting stay
-- hidden until "Allow delete and reset" is ticked for one operation.
local editor = {}

local function ResetEditor()
	editor.newName, editor.copyFrom, editor.deleteName, editor.unlocked = "", nil, nil, false
end
ResetEditor()

-- Whether exports include frame positions; kept for the session.
local includePositions = false

local function Others()
	local values, current = {}, Profiles:GetCurrent()
	for _, name in ipairs(Profiles:List()) do
		if name ~= current then values[#values + 1] = { name, name } end
	end
	return values
end

-- A remembered choice among the other profiles, or the first of them.
local function Choice(name)
	local others = Others()
	for _, entry in ipairs(others) do
		if entry[1] == name then return name end
	end
	return others[1] and others[1][1]
end

local function NoOthers() return #Others() == 0 end
local function Locked(values) return NoOthers() or not values.unlocked end

-- Every form field under a headed group; paths are "group.field".
local SCHEMA = {
	{ key = "switch", type = "group", inline = true, label = "Switch", schema = {
		{ key = "current", type = "select", label = "Active profile",
			values = function()
				local values = {}
				for _, name in ipairs(Profiles:List()) do values[#values + 1] = { name, name } end
				return values
			end,
			tooltip = "Switch this character to another profile. Frames move to that profile's own Edit Mode positions." },
	} },
	{ key = "create", type = "group", inline = true, label = "New & copy", schema = {
		{ key = "newName", type = "text", label = "New profile name" },
		{ key = "create", type = "action", label = "Create and switch",
			tooltip = "A new profile with the default style, made active. It starts with the current frame positions." },
		{ key = "copyFrom", type = "select", label = "Copy style from", values = Others, hidden = NoOthers,
			tooltip = "Another profile whose style (theme, unit frames, ClickGrid panel and bars) to copy." },
		{ key = "copy", type = "action", label = "Copy into active profile", hidden = NoOthers,
			tooltip = "Replace the active profile's style with a copy of the chosen profile. Frame positions stay where they are." },
	} },
	{ key = "manage", type = "group", inline = true, label = "Delete & reset", schema = {
		{ key = "unlocked", type = "toggle", label = "Allow delete and reset",
			tooltip = "Shows the buttons that delete a profile or reset the active one. Neither can be undone." },
		{ key = "deleteName", type = "select", label = "Profile to delete", values = Others, hidden = Locked },
		{ key = "delete", type = "action", label = "Delete profile", hidden = Locked,
			tooltip = "Delete the chosen profile. Characters using it switch to their default profile." },
		{ key = "reset", type = "action", label = "Reset active profile", hidden = function(values) return not values.unlocked end,
			tooltip = "Return the active profile to the default style. Frame positions stay where they are." },
	} },
}

local function Resolved()
	return {
		switch = { current = Profiles:GetCurrent() },
		create = { newName = editor.newName, copyFrom = Choice(editor.copyFrom) },
		manage = { unlocked = editor.unlocked, deleteName = Choice(editor.deleteName) },
	}
end

-- The field of a "group.field" path.
local function Field(path) return path:match("[^%.]+$") end

local function Switch(handle, name)
	local ok, reason = Profiles:Switch(name)
	handle:SetMessage(ok and "Switched to " .. name .. "." or reason, not ok)
	return ok, reason
end

local ACTIONS = {
	create = function()
		local ok, result = Profiles:Create(editor.newName)
		if ok then editor.newName = "" end
		return ok, result, ok and "Created and switched to " .. result .. "."
	end,
	copy = function()
		local from = Choice(editor.copyFrom)
		local ok, reason = Profiles:Copy(from)
		return ok, reason, ok and "Copied the style of " .. from .. "."
	end,
	delete = function()
		local name = Choice(editor.deleteName)
		local ok, reason = Profiles:Delete(name)
		editor.unlocked, editor.deleteName = false, nil
		return ok, reason, ok and "Deleted " .. name .. "."
	end,
	reset = function()
		Profiles:Reset()
		editor.unlocked = false
		return true, nil, "Reset " .. Profiles:GetCurrent() .. " to the default style."
	end,
}

local function StyleTarget(handle)
	return {
		schema = SCHEMA,
		-- Form fields are never "overridden": no reset buttons.
		get = function() return nil end,
		resets = false,
		set = function(path, value)
			local field = Field(path)
			if field == "current" then return Switch(handle, value) end
			editor[field] = value
			return true
		end,
		resolved = Resolved,
		invoke = function(path)
			local ok, reason, message = ACTIONS[Field(path)]()
			handle:SetMessage(ok and message or reason, not ok)
			handle:Apply()
			-- Creating and deleting change the profiles the nav lists.
			Workbench:FillList()
		end,
	}
end

-- Stage: export and import strings -------------------------------------------------

local NOTE = "Share profiles as text. A style string holds the global theme, every unit frame's style and, with"
	.. " ClickGrid loaded, its panel and bar styles. Click bindings import into your current specialization."
	.. " All settings combines both. Frame positions are only included when ticked."
local MAX_LISTED = 6
local GAP = 10
-- Under the buttons: a two-line message. The string field is never shorter
-- than MIN_BOX.
local MESSAGE_ROOM, MIN_BOX = 44, 48
local Widget = LibStub("FramesUI-1.0").Widget

local function Summary(dropped)
	if #dropped == 0 then return "" end
	local listed = {}
	for i = 1, math.min(#dropped, MAX_LISTED) do listed[i] = dropped[i] end
	return " Skipped " .. #dropped .. " unknown, invalid or unavailable item" .. (#dropped == 1 and "" or "s") .. ": "
		.. table.concat(listed, ", ") .. (#dropped > MAX_LISTED and ", …" or "") .. "."
end

local function CreateStage(stage)
	local UI = wb.UI
	local handle = { schema = {}, buttons = {} }
	local frame = CreateFrame("Frame", nil, stage)
	handle.frame = frame

	local note = UI:Paragraph(frame, {})
	note:SetPoint("TOPLEFT")
	handle.note = note

	local row = CreateFrame("Frame", nil, frame)
	row:SetPoint("TOPLEFT", note:GetFrame(), "BOTTOMLEFT", 0, -GAP)
	row:SetPoint("RIGHT", frame, "RIGHT")
	row:SetHeight(28)
	local previous
	local function AddButton(parent, text, tooltip, onClick)
		local button = UI:Button(parent, { text = text, size = "sm", tooltip = tooltip and text, tooltipText = tooltip,
			onClick = onClick })
		if previous and previous:GetParent() == parent then
			button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
		else
			button:SetPoint("LEFT", parent, "LEFT")
		end
		previous = button:GetFrame()
		handle.buttons[#handle.buttons + 1] = button
		return button
	end
	-- Each kind, then all of them together when there is more than one.
	local keys = {}
	for _, key in ipairs(Profiles.kindOrder) do
		if key ~= "all" then keys[#keys + 1] = key end
	end
	if #keys > 1 then keys[#keys + 1] = "all" end
	for _, key in ipairs(keys) do
		local label = Profiles.kinds[key].label
		local button = AddButton(row, "Export " .. label, "Put a string with the " .. label
			.. " of the active profile in the box below, ready to copy.", function() handle:Export(key) end)
		button:SetEnabled(Profiles:IsSupported())
	end
	local positionsCheck = UI:Toggle(row, { label = "Include frame positions", value = includePositions,
		tooltip = "Include frame positions",
		tooltipText = "Exported strings also hold the position of every frame in the current Edit Mode layout."
			.. " Importing such a string moves the frames in your current layout.",
		onChange = function(_, value) includePositions = value end })
	positionsCheck:SetPoint("LEFT", previous, "RIGHT", 16, 0)
	handle.positionsCheck = positionsCheck

	-- From the bottom up: room for a two-line message, the buttons, the name
	-- field; the string box takes the height left between them and the row.
	local actions = CreateFrame("Frame", nil, frame)
	actions:SetPoint("BOTTOMLEFT", 0, MESSAGE_ROOM)
	actions:SetPoint("BOTTOMRIGHT", 0, MESSAGE_ROOM)
	actions:SetHeight(28)

	local nameBox = UI:Input(frame, { label = "Import as a new profile",
		description = "Leave it empty to replace the active profile. A new profile starts with the current frame"
			.. " positions, or the string's positions when it has them." })
	nameBox:SetPoint("BOTTOMLEFT", actions, "TOPLEFT", 0, GAP)
	nameBox:SetPoint("BOTTOMRIGHT", actions, "TOPRIGHT", 0, GAP)
	handle.nameBox = nameBox
	handle.buttons[#handle.buttons + 1] = nameBox

	-- A pasted string is checked at once; Import still checks it again.
	local box = UI:TextBox(frame, { label = "Profile string", placeholder = "Paste a UnitFrames string to import it",
		onChange = function(_, text, userInput)
			if userInput then handle:Check(text) end
		end })
	box:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -GAP)
	box:SetPoint("RIGHT", frame, "RIGHT")
	handle.box = box

	-- The field's height: what is left of the frame, less the label and the
	-- error over and under it. Sums heights: positions read 0 while laying out.
	function handle:FitBox()
		local above = Widget.TextHeight(note:GetFrame()) + GAP + row:GetHeight() + GAP
		local below = GAP + nameBox:GetHeight() + GAP + actions:GetHeight() + MESSAGE_ROOM
		local chrome = box:GetHeight() - box.control:GetHeight()
		local height = math.max(MIN_BOX, math.floor(frame:GetHeight() - above - below - chrome))
		if box.opts.height == height then return end
		box.opts.height = height
		box:Apply()
	end
	-- The name field rewraps its description after the frame's size change,
	-- so its height can settle after FitBox read it.
	nameBox:GetFrame():HookScript("OnSizeChanged", function() handle:FitBox() end)
	AddButton(actions, "Import", "Import the string in the box. Nothing changes when it is damaged or not a"
		.. " UnitFrames string; unknown settings are skipped.", function() handle:Import() end)
		:SetEnabled(Profiles:IsSupported())
	AddButton(actions, "Select all", "Select the whole string to copy it (Ctrl+C).", function()
		box:SetFocus()
		box.edit:HighlightText()
	end)
	AddButton(actions, "Clear", nil, function()
		box:SetText("")
		handle:SetMessage("")
	end)

	local message = UI:Paragraph(frame, {})
	message:SetPoint("TOPLEFT", actions, "BOTTOMLEFT", 0, -8)
	handle.message = message

	-- Font strings wrap at a width they are given, not at their anchors'.
	frame:SetScript("OnSizeChanged", function(_, width)
		note:SetWidth(width)
		message:SetWidth(width)
		handle:FitBox()
	end)

	-- Failures show in red under the string box and in the message line.
	function handle:SetMessage(text, failed)
		message:SetColor(failed and "danger" or "text")
		message:SetText(text or "")
		box:SetError(failed and text or nil)
		self:FitBox()
	end

	-- Says whether the pasted text is a string Import can use.
	function handle:Check(text)
		if strtrim(text) == "" then return self:SetMessage("") end
		local payload, kind = Profiles:Inspect(text)
		if not payload then return self:SetMessage(kind, true) end
		self:SetMessage("A valid " .. kind.label .. " string" .. (payload.positions and " with frame positions" or "")
			.. ". Import applies it.")
	end

	function handle:Export(kind)
		local text, reason = Profiles:Export(kind, { positions = includePositions })
		if not text then return self:SetMessage(reason, true) end
		box:SetText(text)
		box:SetFocus()
		box.edit:HighlightText()
		self:SetMessage("Press Ctrl+C to copy the " .. Profiles.kinds[kind].label .. " string.")
	end

	function handle:Import()
		local ok, result, label = Profiles:Import(box:GetText(), self.nameBox:GetText())
		if not ok then return self:SetMessage(result, true) end
		self.nameBox:SetText("")
		self:SetMessage("Imported " .. label .. " into " .. Profiles:GetCurrent() .. "." .. Summary(result))
		self:Apply()
	end

	function handle:Apply()
		if not Profiles:IsSupported() then
			note:SetText(NOTE .. "\n\nThis client has no C_EncodingUtil: strings are unavailable.")
		else
			note:SetText(NOTE)
		end
		self:FitBox()
	end

	function handle:Resolved() return Resolved() end

	-- A string or a message from the last visit does not come back.
	function handle:Suspend()
		box:ClearFocus()
		nameBox:ClearFocus()
		box:SetText("")
		nameBox:SetText("")
		self:SetMessage("")
		frame:Hide()
	end

	function handle:Resume() frame:Show() end

	handle:Apply()
	return handle
end

Workbench:Register({
	id = "profiles",
	category = "Profiles",
	name = "Profiles & sharing",
	scope = "Active profile; click bindings use the current specialization",
	settingsTargets = function() return { { id = "style", schema = SCHEMA } } end,
	destinations = {
		{ label = "Import profile", aliases = "paste share string", reveal = function(handle) handle.box:SetFocus() end },
		{ label = "Export profile", aliases = "copy share string", reveal = function(handle) handle.box:SetFocus() end },
	},
	-- The nav lists the profiles; a click makes one active.
	navTitle = "Profiles",
	navItems = function()
		local items = {}
		for _, name in ipairs(Profiles:List()) do items[#items + 1] = { value = name, text = name } end
		return items
	end,
	navValue = function() return Profiles:GetCurrent() end,
	onNavSelect = Switch,
	fillStage = true,
	size = { 600, 400 },
	-- Switching, copying and resetting restyle everything; the form follows.
	refreshOn = { "ProfileChanged" },
	create = CreateStage,
	keepStage = true,
	styleTarget = StyleTarget,
	reset = ResetEditor,
})
