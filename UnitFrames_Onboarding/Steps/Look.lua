local _, ob = ...
local UF = UnitFrames
local Pending, Presets = ob.Pending, ob.Presets

--[[
Step 1: a stage with the chosen look's player and target, in idle, combat or
healing sample states, over a gallery of the looks in three columns. Each
card shows its look's player frame fitted to the card, or at the size it
will have in game (Card previews, beside the title). Use this preset saves
the look as it is (Pending:Apply); Customise goes to step 2.
]]
ob.Steps = ob.Steps or {}
local Look = {
	label = "Pick a look",
	caption = "A starting style for every frame",
	title = "Pick a look",
	subtitle = "Pick one and start playing, or customise sizes, text and colours first. Everything stays adjustable later.",
	nextLabel = "Use this preset",
	altLabel = "Customise",
	applies = true,
}
ob.Steps.Look = Look

local STAGE_HEIGHT, GALLERY_GAP, CARD_CONTENT, SWITCH_ROOM = 166, 12, 110, 250
-- Fitted previews grow small looks up to this much.
Look.MAX_SCALE = 1.75

-- How the cards draw their previews: fitted to the card, or at true size.
ob.cardSize = "fit"
local CARD_SIZES = { { value = "fit", label = "Fitted" }, { value = "true", label = "True size" } }

local STAGE_LAYOUT = { { unit = "player", x = -190 }, { unit = "target", x = 190 } }
-- The stage's band under its note and sample switch.
local STAGE_FIT = { height = STAGE_HEIGHT, top = 40, bottom = 10 }

-- What the primary action will do with the look.
function ob.ProfileNote()
	local current = UF.Profiles:GetCurrent()
	if Pending.newProfile then
		return ("Saves the new profile \"%s\". \"%s\" and frame positions stay."):format(Pending:ProfileName(), current)
	end
	return ("Replaces the style of \"%s\". Frame positions stay."):format(current)
end

local function Description(preset)
	return table.concat(preset.tags, " · ")
end

function Look:Build(page, owner)
	self.owner = owner
	self.stage = ob.Stage(page, ob.Shell.PAGE_WIDTH, STAGE_HEIGHT, ob.Shell.PAGE_WIDTH - SWITCH_ROOM)
	self.stage:SetPoint("TOPLEFT")
	self.preview = ob.Preview:New(self.stage, STAGE_LAYOUT, { animated = true, sample = ob.sample, fit = STAGE_FIT })
	self.switch = ob.SampleSwitch(self.stage, self.preview)

	self.cardSize = ob.UI:SegmentButton(page, { options = CARD_SIZES, value = ob.cardSize, size = "sm",
		onChange = function(_, value)
			ob.cardSize = value
			for _, card in ipairs(self.gallery:GetControls()) do self:FitCard(card) end
		end })
	self.cardSize:SetPoint("RIGHT", owner.shell.titleRow, "RIGHT", 0, 0)
	local label = ob.UI:Text(page, { text = "Card previews", style = "formLabel" })
	label:SetPoint("RIGHT", self.cardSize:GetFrame(), "LEFT", -8, 0)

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

-- A card's preview: its look's player frame in a clipped holder, so true
-- size never spills into the next card.
function Look:BindCard(card, preset)
	if not card.previewHolder then
		local clip = CreateFrame("Frame", nil, card:GetContent())
		clip:SetAllPoints()
		clip:SetClipsChildren(true)
		local holder = CreateFrame("Frame", nil, clip)
		holder:SetPoint("CENTER")
		holder:SetSize(1, 1)
		card.previewHolder = holder
	end
	card.preview = ob.Preview:New(card.previewHolder, { { unit = "player", point = { "CENTER" },
		values = { buffs = {}, debuffs = {} } } }, { sample = "idle" })
	card.preset = preset
	if self.entered then self:ShowCard(card) end
end

--[[
The scale of a card's preview: true size, or the frame grown or shrunk to
fill the card (at most MAX_SCALE, or the look's own `maxCardScale`). The
frame's size is its plain layout, never measured from the client.
]]
function Look.CardScale(card)
	local frame = card.preview.frames[1]
	if ob.cardSize == "true" or not (frame and frame.layout) then return 1 end
	local content = card:GetContent()
	local width, height = content:GetWidth(), content:GetHeight()
	if width <= 0 or height <= 0 then return 1 end
	return math.min(width / frame.layout.width, height / frame.layout.height, card.preset.maxCardScale or Look.MAX_SCALE)
end

function Look:FitCard(card)
	card.previewHolder:SetScale(Look.CardScale(card))
end

function Look:ShowCard(card)
	local style = Pending.PresetStyle(card.preset)
	card.preview:Show(style, Pending.Resolve(style).theme)
	self:FitCard(card)
end

function Look:Refresh()
	local preset = Pending.preset
	self.stage.note:SetText(preset.pitch)
	self.preview:Show(Pending:Style(), Pending:Resolved().theme)
	self.gallery:SetValue(preset.id)
	self.owner.shell:SetNote(ob.ProfileNote())
end

function Look:Enter()
	self.entered = true
	self.switch:SetValue(ob.sample)
	self.preview:SetSample(ob.sample)
	self.cardSize:SetValue(ob.cardSize)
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
