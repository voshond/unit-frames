local _, ob = ...
local UF = UnitFrames
local Pending, Presets = ob.Pending, ob.Presets
local FUI = LibStub("FramesUI-1.0")

--[[
Step 3: extras by topic (casting, auras, healing, party and raid, damage and
attack timing, levelling) as switches in two columns, beside a preview of the
frames with them. Pointing at a group panel switch shows a sample party there. The first visit switches on what suits the player's class
and level (Pending:Recommend); those stay ordinary switches. Extras a look or
class can't use, such as ClickGrid's without ClickGrid, are hidden; an
extra's placements show while it is on. Below, whether the look goes into a
new profile. Apply and finish saves it.
]]
local Extras = {
	label = "Extras",
	caption = "Castbars, auras and timers",
	title = "Add the extras",
	subtitle = "Switch on what you want to see. Point at one to see what it adds.",
	nextLabel = "Apply and finish",
	applies = true,
}
ob.Steps.Extras = Extras

local COLUMN_WIDTH, STAGE_GAP, COLUMN_GAP = 440, 24, 16
local HEADER_GAP, ROW_GAP, GROUP_GAP, SUGGESTION_GAP, STAGE_SCALE = 4, 6, 10, 12, 0.8
-- The sample party while the panel is switched off.
local PANEL_OFF_ALPHA = 0.35
local TOGGLE_WIDTH = (COLUMN_WIDTH - COLUMN_GAP) / 2

local STAGE_LAYOUT = {
	{ unit = "player", point = { "CENTER", 0, 150 } },
	{ unit = "target", point = { "CENTER", 0, -10 } },
	{ unit = "focus", point = { "CENTER", 0, -170 } },
}

function Extras:Build(page, owner)
	self.owner = owner
	local stageWidth = ob.Shell.PAGE_WIDTH - COLUMN_WIDTH - STAGE_GAP
	self.stage = ob.Stage(page, stageWidth, ob.Shell.PAGE_HEIGHT)
	self.stage:SetPoint("TOPRIGHT")
	local holder = CreateFrame("Frame", nil, self.stage)
	holder:SetScale(STAGE_SCALE)
	holder:SetSize(stageWidth / STAGE_SCALE, (ob.Shell.PAGE_HEIGHT - 90) / STAGE_SCALE)
	holder:SetPoint("BOTTOM", 0, 40)
	self.holder = holder
	self.preview = ob.Preview:New(holder, STAGE_LAYOUT, { animated = true, sample = ob.sample })
	self.switch = ob.SampleSwitch(self.stage, self.preview, "BOTTOMRIGHT")

	local column = CreateFrame("Frame", nil, page)
	column:SetPoint("TOPLEFT")
	column:SetSize(COLUMN_WIDTH, ob.Shell.PAGE_HEIGHT)
	self.column = column
	self.suggestion = ob.UI:Paragraph(column, { style = "small", width = COLUMN_WIDTH })
	self.suggestion:SetPoint("TOPLEFT")
	-- The groups start under the suggestion, whatever its height.
	self.list = CreateFrame("Frame", nil, column)
	self.list:SetSize(COLUMN_WIDTH, 1)
	self.headers, self.toggles, self.choices = {}, {}, {}
	for _, group in ipairs(Presets.EXTRA_GROUPS) do
		self.headers[group.key] = ob.UI:Text(column, { text = group.label, style = "formLabel" })
	end
	for _, extra in ipairs(Presets.extras) do
		local toggle = ob.UI:Toggle(column, { label = extra.label, width = TOGGLE_WIDTH,
			onChange = function(_, value) Pending:SetExtra(extra.key, value) end })
		toggle:GetFrame():HookScript("OnEnter", function() self:Describe(extra) end)
		toggle:GetFrame():HookScript("OnLeave", function() self:Describe(nil) end)
		self.toggles[extra.key] = toggle
		if extra.choices then self.choices[extra.key] = self:ChoiceRow(column, extra) end
	end

	self.newProfile = ob.UI:Toggle(page, { label = "Save as a new profile",
		onChange = function(_, value) Pending:SetNewProfile(value); self:Refresh() end })
	self.newProfile:SetPoint("BOTTOMLEFT", 0, 2)
end

-- An extra's placements, under its switch while it is on.
function Extras:ChoiceRow(column, extra)
	local row = CreateFrame("Frame", nil, column)
	local options = {}
	for index, choice in ipairs(extra.choices) do options[index] = { value = choice[1], label = choice[2] } end
	row.label = ob.UI:Text(row, { text = "Placement", style = "formLabel" })
	row.label:SetPoint("LEFT", 0, 0)
	row.control = ob.UI:SegmentButton(row, { options = options, size = "sm",
		onChange = function(_, value) Pending:SetExtraChoice(extra.key, value) end })
	row.control:SetPoint("LEFT", row.label:GetFrame(), "RIGHT", 10, 0)
	row:SetSize(COLUMN_WIDTH, row.control:GetHeight())
	return row
end

-- The sample party in place of the unit frames, in the look's theme. Its cells
-- are ClickGrid's own preview; it is built on the first visit to a switch.
function Extras:ShowPanel(shown)
	if shown and not self.panel then
		local clickGrid = UF.ClickGrid
		UF.Config:WithTheme(Pending:Resolved().theme, function() self.panel = clickGrid.Preview:New(self.stage) end)
		self.panel.frame:SetPoint("CENTER")
	end
	self.holder:SetShown(not shown)
	if not self.panel then return end
	self.panel.frame:SetShown(shown)
	self.panel.frame:SetAlpha(Pending:GetExtra("groupPanel") and 1 or PANEL_OFF_ALPHA)
end

-- What applying the chosen extras would drop, as sentences.
local function Warnings()
	local text = ""
	for _, extra in ipairs(Presets.extras) do
		local warning = extra.warning and Presets.Available(extra, Pending) and extra.warning(Pending)
		if warning then text = text .. " " .. warning end
	end
	return text
end

-- The stage note: what a hovered extra adds, or how many are on. A warning
-- shows in both cases: the pointer is on the placement when it comes up.
function Extras:Describe(extra)
	self.described = extra
	self:ShowPanel(extra ~= nil and extra.panel == true)
	if not extra then
		self.stage.note:SetText(("%d of %d extras on. Point at a switch to see what it adds."):format(self.on or 0, self.count or 0)
			.. Warnings())
		return
	end
	local where = extra.standalone and " It sits in the middle of your screen; place it in Edit Mode." or ""
	self.stage.note:SetText(extra.hint .. where .. Warnings())
end

-- Places the shown groups under the suggestion, two switches to a row; the
-- switches' sizes are known, so the offsets add up without measuring text.
function Extras:Layout(available)
	local list = self.list
	list:ClearAllPoints()
	if self.suggestion:GetText() ~= "" then
		list:SetPoint("TOPLEFT", self.suggestion:GetFrame(), "BOTTOMLEFT", 0, -SUGGESTION_GAP)
	else
		list:SetPoint("TOPLEFT")
	end
	local y = 0
	for _, group in ipairs(Presets.EXTRA_GROUPS) do
		local shown, choices = {}, nil
		for _, extra in ipairs(Presets.extras) do
			if extra.group == group.key and available[extra.key] then
				shown[#shown + 1] = self.toggles[extra.key]
				if self.choices[extra.key] and Pending:GetExtra(extra.key) then choices = self.choices[extra.key] end
			end
		end
		local header = self.headers[group.key]
		header:SetShown(#shown > 0)
		if #shown > 0 then
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
			y = y + FUI.Widget.TextHeight(header:GetFrame()) + HEADER_GAP
			for index = 1, #shown, 2 do
				local height = 0
				for offset = 0, 1 do
					local toggle = shown[index + offset]
					if toggle then
						toggle:ClearAllPoints()
						toggle:SetPoint("TOPLEFT", list, "TOPLEFT", offset * (TOGGLE_WIDTH + COLUMN_GAP), -y)
						height = math.max(height, toggle:GetHeight())
					end
				end
				y = y + height + ROW_GAP
			end
			if choices then
				choices:ClearAllPoints()
				choices:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
				y = y + choices:GetHeight() + ROW_GAP
			end
			y = y + GROUP_GAP - ROW_GAP
		end
	end
end

function Extras:Refresh()
	local available, on, count = {}, 0, 0
	for _, extra in ipairs(Presets.extras) do
		local key = extra.key
		available[key] = Presets.Available(extra, Pending)
		local enabled = available[key] and Pending:GetExtra(key)
		local toggle = self.toggles[key]
		toggle:SetShown(available[key])
		toggle:SetValue(enabled)
		local choices = self.choices[key]
		if choices then
			choices:SetShown(enabled)
			choices.control:SetValue(Pending:GetExtraChoice(key))
		end
		if available[key] then count = count + 1 end
		if enabled then on = on + 1 end
	end
	self.on, self.count = on, count
	self:Layout(available)
	self:Describe(self.described)
	self.preview:Show(Pending:Style(), Pending:Resolved().theme)
	self.newProfile:SetValue(Pending.newProfile)
	self.owner.shell:SetNote(ob.ProfileNote())
end

-- The suggestion line: what the first visit switched on, and for whom.
local function Suggestion(keys)
	if #keys == 0 then return "" end
	local labels = {}
	for index, key in ipairs(keys) do labels[index] = Presets.extrasByKey[key].label end
	local level, className = UnitLevel("player"), UnitClass("player")
	return ("Switched on for your level %s %s: %s."):format(tostring(level or "?"),
		tostring(className or "character"), table.concat(labels, ", "))
end

function Extras:Enter()
	if not Pending.recommended then self.suggestion:SetText(Suggestion(Pending:Recommend())) end
	self.switch:SetValue(ob.sample)
	self.preview:SetSample(ob.sample)
	self.described = nil
	self:Refresh()
end

function Extras:Leave()
	self.preview:Release()
	if self.panel then self.panel:Release() end
	self.panel = nil
end

function Extras:Tick(elapsed)
	self.preview:Tick(elapsed)
end
