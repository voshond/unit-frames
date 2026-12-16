local _, ob = ...
local UF = UnitFrames
local C, COLORS = UF.Skin.colors, ob.COLORS
local Pending, Presets = ob.Pending, ob.Presets

--[[
Step 3: extras by topic (casting, auras, healing, damage over time, attack
timing, levelling) as tiles to switch on or off, beside a preview of the
frames with them. The first visit switches on what suits the player's class
and level (Pending:Recommend); those stay ordinary tiles. Extras a look or
class can't use, such as ClickGrid's without ClickGrid, are hidden. Below,
whether the look goes into a new profile. Apply and finish saves it.
]]
local Extras = {
	label = "Extras",
	title = "Add the extras",
	subtitle = "Click a tile to switch it on or off. Hover one to see what it adds.",
	nextLabel = "Apply and finish",
	applies = true,
}
ob.Steps.Extras = Extras

local COLUMN_WIDTH, STAGE_GAP, HEADER_HEIGHT, GROUP_GAP = 440, 20, 16, 8
local TILE_WIDTH, TILE_HEIGHT, TILE_GAP, CHOICE_WIDTH, CHOICE_HEIGHT = 142, 24, 5, 92, 20
local TILES_PER_ROW, SUGGESTION_HEIGHT, PROFILE_HEIGHT, STAGE_SCALE = 3, 34, 30, 0.8

local STAGE_LAYOUT = {
	{ unit = "player", point = { "CENTER", 0, 150 } },
	{ unit = "target", point = { "CENTER", 0, -10 } },
	{ unit = "focus", point = { "CENTER", 0, -170 } },
}

function Extras:Build(page, owner)
	self.owner = owner
	local stageWidth = ob.Shell.PAGE_WIDTH - COLUMN_WIDTH - STAGE_GAP
	self.stage = ob.Stage(page, stageWidth, ob.Shell.PAGE_HEIGHT - PROFILE_HEIGHT)
	self.stage:SetPoint("TOPRIGHT")
	local holder = CreateFrame("Frame", nil, self.stage)
	holder:SetScale(STAGE_SCALE)
	holder:SetSize(stageWidth / STAGE_SCALE, (ob.Shell.PAGE_HEIGHT - PROFILE_HEIGHT - 90) / STAGE_SCALE)
	holder:SetPoint("BOTTOM", 0, 30)
	self.preview = ob.Preview:New(holder, STAGE_LAYOUT, { animated = true, sample = ob.sample })
	self.switch = ob.SampleSwitch(self.stage, self.preview, "BOTTOMRIGHT")

	local column = CreateFrame("Frame", nil, page)
	column:SetPoint("TOPLEFT")
	column:SetSize(COLUMN_WIDTH, ob.Shell.PAGE_HEIGHT - PROFILE_HEIGHT)
	self.column = column
	self.suggestion = ob.Text(column, 12, C.textDim)
	self.suggestion:SetPoint("TOPLEFT")
	self.suggestion:SetWidth(COLUMN_WIDTH)
	self.suggestion:SetWordWrap(true)
	self.headers, self.tiles, self.choices = {}, {}, {}
	for _, group in ipairs(Presets.EXTRA_GROUPS) do
		local header = ob.Text(column, 10, C.textDim, true)
		header:SetText(group.label:upper())
		self.headers[group.key] = header
	end
	for _, extra in ipairs(Presets.extras) do
		local accent = extra.accent and COLORS[extra.accent] or nil
		self.tiles[extra.key] = ob.Widgets.Chip:New(column, { text = extra.label, width = TILE_WIDTH, height = TILE_HEIGHT,
			dot = true, accent = accent, tooltip = extra.hint, size = 11,
			onClick = function() Pending:SetExtra(extra.key, not Pending:GetExtra(extra.key)) end })
		local tile = self.tiles[extra.key]:GetFrame()
		tile:HookScript("OnEnter", function() self:Describe(extra) end)
		tile:HookScript("OnLeave", function() self:Describe(nil) end)
		if extra.choices then self.choices[extra.key] = self:ChoiceRow(column, extra, accent) end
	end

	self.newProfile = UF.Widgets.Checkbox:New(page, { label = "Save as a new profile",
		onChange = function(value) Pending:SetNewProfile(value); self:Refresh() end })
	self.newProfile:SetPoint("BOTTOMLEFT", 0, 4)
	self.newProfile:SetWidth(240)
end

-- Small chips in a row of their own, one per choice.
function Extras:ChoiceRow(column, extra, accent)
	local chips = {}
	for index, choice in ipairs(extra.choices) do
		local chip = ob.Widgets.Chip:New(column, { text = choice[2], width = CHOICE_WIDTH, height = CHOICE_HEIGHT, size = 10,
			accent = accent, onClick = function() Pending:SetExtraChoice(extra.key, choice[1]) end })
		chip.value = choice[1]
		chips[index] = chip
	end
	return chips
end

-- The stage note: what a hovered extra adds, or how many are on.
function Extras:Describe(extra)
	if not extra then
		self.stage.note:SetText("Hover a tile to see what it adds.")
		return
	end
	local where = extra.standalone and " It sits in the middle of your screen; place it in Edit Mode." or ""
	self.stage.note:SetText(extra.hint .. where)
end

-- Places the shown groups and tiles from the top: sizes are fixed, so the
-- offsets are known without measuring.
function Extras:Layout(available)
	local y = self.suggestion:GetText() ~= "" and SUGGESTION_HEIGHT or 0
	for _, group in ipairs(Presets.EXTRA_GROUPS) do
		local index, choices = 0, nil
		for _, extra in ipairs(Presets.extras) do
			if extra.group == group.key and available[extra.key] then
				local tile = self.tiles[extra.key]
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", index % TILES_PER_ROW * (TILE_WIDTH + TILE_GAP),
					-(y + HEADER_HEIGHT + math.floor(index / TILES_PER_ROW) * (TILE_HEIGHT + TILE_GAP)))
				index = index + 1
				choices = self.choices[extra.key] or choices
			end
		end
		local header = self.headers[group.key]
		header:SetShown(index > 0)
		if index > 0 then
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", 0, -y)
			y = y + HEADER_HEIGHT + math.ceil(index / TILES_PER_ROW) * (TILE_HEIGHT + TILE_GAP)
			for chipIndex, chip in ipairs(choices or {}) do
				chip:ClearAllPoints()
				chip:SetPoint("TOPLEFT", (chipIndex - 1) * (CHOICE_WIDTH + TILE_GAP), -y)
			end
			if choices then y = y + CHOICE_HEIGHT + TILE_GAP end
			y = y + GROUP_GAP
		end
	end
end

function Extras:Refresh()
	local available, on, count = {}, 0, 0
	for _, extra in ipairs(Presets.extras) do
		local key = extra.key
		available[key] = Presets.Available(extra, Pending)
		local enabled = available[key] and Pending:GetExtra(key)
		local tile = self.tiles[key]
		tile:SetShown(available[key])
		tile:SetSelected(enabled)
		local choice = Pending:GetExtraChoice(key)
		for _, chip in ipairs(self.choices[key] or {}) do
			chip:SetShown(available[key])
			chip:SetSelected(enabled and chip.value == choice)
		end
		if available[key] then count = count + 1 end
		if enabled then on = on + 1 end
	end
	self:Layout(available)
	self.stage.caption:SetText(("%d OF %d EXTRAS ON"):format(on, count))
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
	return ("Switched on for your level %s %s: %s. Click a tile to change it."):format(tostring(level or "?"),
		tostring(className or "character"), table.concat(labels, ", "))
end

function Extras:Enter()
	if not Pending.recommended then self.suggestion:SetText(Suggestion(Pending:Recommend())) end
	self.switch:SetValue(ob.sample)
	self.preview:SetSample(ob.sample)
	self:Describe(nil)
	self:Refresh()
end

function Extras:Leave()
	self.preview:Release()
end

function Extras:Tick(elapsed)
	self.preview:Tick(elapsed)
end
