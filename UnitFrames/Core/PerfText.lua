local _, ns = ...

-- Every /uf perf report as plain text: kept by its title in
-- UnitFramesDB.global.perfText (client build, time, one line per printed
-- line) and shown in a read-only box with a Copy button, so results are
-- pasted or read from SavedVariables instead of retyped from chat. Its
-- Reload button writes them to SavedVariables.
local Perf = ns.Perf

local function Plain(...)
	local values = {}
	for index = 1, select("#", ...) do values[index] = tostring(select(index, ...)) end
	return (table.concat(values, " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- A report runs from its divider to the next divider or the end of the
-- frame; the box then shows every report of that frame.
function Perf:StartText(title)
	local version, build = GetBuildInfo()
	self.text = { title = title, build = version .. " " .. build, addon = ns.version, time = GetServerTime(), lines = {} }
	local global = ns.Config.db and ns.Config.db.global
	if global then
		global.perfText = global.perfText or {}
		global.perfText[title] = self.text
	end
	if not self.textBatch then
		self.textBatch = {}
		C_Timer.After(0, function() self:ShowText() end)
	end
	table.insert(self.textBatch, self.text)
end

function Perf:AddLine(...)
	local lines = self.text.lines
	lines[#lines + 1] = Plain(...)
end

function Perf:FormatText(text)
	return string.format("%s\nclient %s, addon %s, %s\n%s", text.title, text.build, text.addon,
		date("!%Y-%m-%d %H:%M:%S UTC", text.time), table.concat(text.lines, "\n"))
end

local function Window()
	local frame = CreateFrame("Frame", "UnitFramesPerfText", UIParent, "BackdropTemplate")
	frame:SetSize(560, 360)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	frame:SetBackdropColor(0, 0, 0, 0.9)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	table.insert(UISpecialFrames, frame:GetName())
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -12)
	title:SetText("UnitFrames performance report")
	local box = CreateFrame("Frame", nil, frame, "ScrollingEditBoxTemplate")
	box:SetPoint("TOPLEFT", 12, -32)
	box:SetPoint("BOTTOMRIGHT", -12, 40)
	local edit = box:GetEditBox()
	-- Read-only: typing puts the report back.
	edit:HookScript("OnTextChanged", function(_, userInput)
		if userInput then edit:SetText(frame.report) end
	end)
	frame.Edit = edit
	local copy = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	copy:SetSize(100, 22)
	copy:SetPoint("BOTTOMLEFT", 12, 12)
	copy:SetText("Copy")
	copy:SetScript("OnClick", function()
		edit:SetFocus()
		edit:HighlightText()
		ns:Print("report selected; press Ctrl+C to copy it")
	end)
	frame.Copy = copy
	-- The client reloads only on a click, not from a timer.
	local reload = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	reload:SetSize(100, 22)
	reload:SetPoint("LEFT", copy, "RIGHT", 8, 0)
	reload:SetText("Reload")
	reload:SetScript("OnClick", function() ReloadUI() end)
	frame.Reload = reload
	local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	close:SetSize(100, 22)
	close:SetPoint("BOTTOMRIGHT", -12, 12)
	close:SetText("Close")
	close:SetScript("OnClick", function() frame:Hide() end)
	return frame
end

function Perf:ShowText()
	local batch = self.textBatch
	self.textBatch, self.text = nil, nil
	local reports = {}
	for index, text in ipairs(batch) do reports[index] = self:FormatText(text) end
	self.textFrame = self.textFrame or Window()
	self.textFrame.report = table.concat(reports, "\n\n")
	self.textFrame.Edit:SetText(self.textFrame.report)
	self.textFrame:Show()
end
