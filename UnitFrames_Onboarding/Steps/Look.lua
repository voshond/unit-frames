local _, ob = ...
local UF = UnitFrames
local C, COLORS = UF.Skin.colors, ob.COLORS
local Pending, Presets = ob.Pending, ob.Presets

--[[
Step 1: a stage with the chosen look's player and target, in idle, combat or
healing sample states, over a gallery of the looks in three columns. Every
card shows a sample player frame of its look at the same scale. Use this
preset saves the look as it is (Pending:Apply); Customise goes to step 2.
]]
ob.Steps = ob.Steps or {}
local Look = {
	label = "Pick a look",
	title = "Pick a look",
	subtitle = "Pick one and start playing, or customise sizes, text and colours first. Everything stays adjustable later.",
	nextLabel = "Use this preset",
	altLabel = "Customise",
	applies = true,
}
ob.Steps.Look = Look

local STAGE_HEIGHT, GALLERY_GAP, CARD_CONTENT, CARD_SCALE = 196, 12, 52, 0.55

-- The state the stages show, shared by the steps.
ob.sample = "combat"

local STAGE_LAYOUT = {
	{ unit = "player", point = { "CENTER", -190, -8 } },
	{ unit = "target", point = { "CENTER", 190, -8 } },
}

-- A dark preview well with faint guide lines, as on the mockups.
function ob.Stage(parent, width, height)
	local stage = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	stage:SetSize(width, height)
	ob.Panel(stage, COLORS.well, C.border)
	for x = 20, width - 1, 40 do
		local line = stage:CreateTexture(nil, "BACKGROUND", nil, 1)
		line:SetColorTexture(1, 1, 1, 0.025)
		line:SetPoint("TOPLEFT", x, -1)
		line:SetPoint("BOTTOMLEFT", x, 1)
		line:SetWidth(1)
	end
	stage.caption = ob.Text(stage, 12, C.accent, true)
	stage.caption:SetPoint("TOPLEFT", 16, -14)
	stage.note = ob.Text(stage, 11, C.textDim)
	stage.note:SetPoint("TOPLEFT", stage.caption, "BOTTOMLEFT", 0, -4)
	stage.note:SetWidth(width - 32)
	return stage
end

-- Idle, Combat and Healing buttons at a stage's top right (or `corner`); `preview` follows.
function ob.SampleSwitch(stage, preview, corner)
	local switch = ob.UI:ChoiceGroup(stage, {
		options = { { value = "idle", label = "Idle" }, { value = "combat", label = "Combat" }, { value = "healing", label = "Healing" } },
		value = ob.sample, wrap = false, spacing = "xs", button = { size = "sm" },
		onChange = function(_, value)
			ob.sample = value
			preview:SetSample(value)
		end,
	})
	if corner == "BOTTOMRIGHT" then switch:SetPoint(corner, -12, 10) else switch:SetPoint("TOPRIGHT", -12, -10) end
	return switch
end

-- What the primary action will do with the look.
function ob.ProfileNote()
	local current = UF.Profiles:GetCurrent()
	if Pending.newProfile then
		return ("Saves a new profile \"%s\" and switches to it. \"%s\" and your frame positions stay as they are.")
			:format(Pending:ProfileName(), current)
	end
	return ("Replaces the style of your profile \"%s\". Frame positions stay."):format(current)
end

local function Description(preset)
	return table.concat(preset.tags, " · ")
end

function Look:Build(page, owner)
	self.owner = owner
	self.stage = ob.Stage(page, ob.Shell.PAGE_WIDTH, STAGE_HEIGHT)
	self.stage:SetPoint("TOPLEFT")
	self.preview = ob.Preview:New(self.stage, STAGE_LAYOUT, { animated = true, sample = ob.sample })
	self.switch = ob.SampleSwitch(self.stage, self.preview)

	local options = {}
	for _, preset in ipairs(Presets.list) do
		options[#options + 1] = { value = preset.id, title = preset.name, description = Description(preset), preset = preset }
	end
	self.gallery = ob.UI:ChoiceGroup(page, {
		control = "card", columns = 3, width = ob.Shell.PAGE_WIDTH, spacing = "md",
		card = { contentHeight = CARD_CONTENT },
		options = options, value = Pending.preset.id,
		onBind = function(_, card, option) self:BindCard(card, option.preset) end,
		onUnbind = function(_, card) card.preview:Release() end,
		onChange = function(_, value) Pending:SelectPreset(value) end,
	})
	self.gallery:SetPoint("TOPLEFT", 0, -(STAGE_HEIGHT + GALLERY_GAP))
end

-- A card's preview: its look's player frame, scaled like every other card's.
function Look:BindCard(card, preset)
	if not card.previewHolder then
		local holder = CreateFrame("Frame", nil, card:GetContent())
		holder:SetScale(CARD_SCALE)
		holder:SetPoint("CENTER")
		holder:SetSize(1, 1)
		card.previewHolder = holder
	end
	card.preview = ob.Preview:New(card.previewHolder, { { unit = "player", point = { "CENTER" },
		values = { buffs = {}, debuffs = {} } } }, { sample = "idle" })
	card.preset = preset
	if self.entered then self:ShowCard(card) end
end

function Look:ShowCard(card)
	local style = Pending.PresetStyle(card.preset)
	card.preview:Show(style, Pending.Resolve(style).theme)
end

function Look:Refresh()
	local preset = Pending.preset
	self.stage.caption:SetText(preset.name:upper())
	self.stage.note:SetText(preset.pitch)
	self.preview:Show(Pending:Style(), Pending:Resolved().theme)
	self.gallery:SetValue(preset.id)
	self.owner.shell:SetNote(ob.ProfileNote())
end

function Look:Enter()
	self.entered = true
	self.switch:SetValue(ob.sample)
	self.preview:SetSample(ob.sample)
	for _, card in ipairs(self.gallery:GetControls()) do self:ShowCard(card) end
	self:Refresh()
end

function Look:Leave()
	self.entered = false
	self.preview:Release()
	for _, card in ipairs(self.gallery:GetControls()) do card.preview:Release() end
end

function Look:Tick(elapsed)
	self.preview:Tick(elapsed)
end

function Look:Alt(owner)
	owner:Go(2)
end
