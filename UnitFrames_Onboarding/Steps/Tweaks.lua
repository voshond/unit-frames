local _, ob = ...
local Pending, Presets = ob.Pending, ob.Presets

--[[
Step 2, Customise: the chosen look's player and target on a stage, and one
segmented choice per setting beside it. Frame size, text size, health
colour, portraits and information come first; font, bar texture and border
wait under More appearance settings. A choice the look can't honour shows
why in place of its control, and comes back on a look that can. Reset to
preset forgets every choice.
]]
local Tweaks = {
	label = "Customise",
	caption = "Sizes, text and colours",
	title = "Customise",
	subtitle = "Sizes, text and colours on top of the look. Your choices stay when you pick another look.",
	nextLabel = "Next: extras",
}
ob.Steps.Tweaks = Tweaks

local STAGE_WIDTH, COLUMN_GAP, ROW_GAP, LABEL_GAP = 330, 28, 14, 6

local STAGE_LAYOUT = {
	{ unit = "player", point = { "CENTER", 0, 70 } },
	{ unit = "target", point = { "CENTER", 0, -90 } },
}

local function Options(tweak)
	local options = {}
	for _, choice in ipairs(Presets.Choices(tweak)) do options[#options + 1] = { value = choice[1], label = choice[2] } end
	return options
end

-- A setting: its label, its choices across the column, and why the look ignores it.
function Tweaks:Row(column, tweak, width)
	local row = { tweak = tweak }
	row.label = ob.UI:Text(column, { text = tweak.label, style = "formLabel" })
	row.group = ob.UI:SegmentButton(column, { options = Options(tweak), width = width,
		onChange = function(_, value) Pending:SetTweak(tweak.key, value) end })
	row.group:SetPoint("TOPLEFT", row.label:GetFrame(), "BOTTOMLEFT", 0, -LABEL_GAP)
	row.note = ob.UI:Paragraph(column, { style = "small", color = "danger", width = width })
	row.note:SetPoint("TOPLEFT", row.label:GetFrame(), "BOTTOMLEFT", 0, -LABEL_GAP)
	return row
end

-- The part of a row the next one goes under.
local function Bottom(row)
	return (row.note:IsShown() and row.note or row.group):GetFrame()
end

function Tweaks:Build(page)
	self.stage = ob.Stage(page, STAGE_WIDTH, ob.Shell.PAGE_HEIGHT, STAGE_WIDTH - 32)
	self.stage:SetPoint("TOPLEFT")
	self.preview = ob.Preview:New(self.stage, STAGE_LAYOUT, { animated = true, sample = ob.sample })
	self.switch = ob.SampleSwitch(self.stage, self.preview, "BOTTOMRIGHT")
	local width = ob.Shell.PAGE_WIDTH - STAGE_WIDTH - COLUMN_GAP
	local column = CreateFrame("Frame", nil, page)
	column:SetPoint("TOPLEFT", STAGE_WIDTH + COLUMN_GAP, 0)
	column:SetSize(width, ob.Shell.PAGE_HEIGHT)
	self.column = column
	self.rows, self.moreRows = {}, {}
	for _, tweak in ipairs(Presets.tweaks) do
		local list = tweak.more and self.moreRows or self.rows
		list[#list + 1] = self:Row(column, tweak, width)
	end
	self.moreButton = ob.UI:Button(column, { text = "More appearance settings",
		onClick = function() self.moreShown = not self.moreShown; self:Layout() end })
	self.reset = ob.UI:Button(column, { text = "Reset to preset", variant = "ghost",
		tooltip = "Reset to preset", tooltipText = "Forget your choices and show the look as it ships.",
		onClick = function() Pending:ResetToPreset() end })
	self.reset:SetPoint("LEFT", self.moreButton:GetFrame(), "RIGHT", 8, 0)
end

-- Stacks the rows, each under the previous one's control or note.
function Tweaks:Layout()
	local anchor
	local function Place(row)
		local label = row.label:GetFrame()
		label:ClearAllPoints()
		if anchor then label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -ROW_GAP) else label:SetPoint("TOPLEFT") end
		anchor = Bottom(row)
	end
	for _, row in ipairs(self.rows) do Place(row) end
	self.moreButton:ClearAllPoints()
	self.moreButton:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(ROW_GAP + 4))
	self.moreButton:SetText(self.moreShown and "Fewer appearance settings" or "More appearance settings")
	anchor = self.moreButton:GetFrame()
	for _, row in ipairs(self.moreRows) do
		row.label:SetShown(self.moreShown)
		row.group:SetShown(self.moreShown and row.reason == nil)
		row.note:SetShown(self.moreShown and row.reason ~= nil)
		if self.moreShown then Place(row) end
	end
end

function Tweaks:RefreshRow(row)
	local key = row.tweak.key
	local reason = Pending:IncompatibleReason(key)
	row.reason = reason
	row.note:SetText(reason and ("%s Your %s choice comes back on looks that have room."):format(reason,
		Presets.ChoiceLabel(key, Pending.choices[key])) or "")
	row.note:SetShown(reason ~= nil)
	row.group:SetShown(reason == nil)
	row.group:SetValue(Pending:GetTweak(key))
end

function Tweaks:Refresh()
	self.stage.note:SetText(Pending:IsCustomised() and ("%s with your choices"):format(Pending.preset.name)
		or ("%s as it ships"):format(Pending.preset.name))
	self.preview:Show(Pending:Style(), Pending:Resolved().theme)
	for _, row in ipairs(self.rows) do self:RefreshRow(row) end
	for _, row in ipairs(self.moreRows) do self:RefreshRow(row) end
	self.reset:SetEnabled(Pending:IsCustomised())
	self:Layout()
end

function Tweaks:Enter()
	self.switch:SetValue(ob.sample)
	self.preview:SetSample(ob.sample)
	self:Refresh()
end

function Tweaks:Leave()
	self.preview:Release()
end

function Tweaks:Tick(elapsed)
	self.preview:Tick(elapsed)
end
