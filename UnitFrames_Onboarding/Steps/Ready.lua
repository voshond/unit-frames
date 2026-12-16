local _, ob = ...
local UF = UnitFrames
local Pending = ob.Pending

--[[
Step 4: the look is saved. Move my frames opens Edit Mode, Finish closes the
guide, and cards open the Workbench where each topic lives.
]]
local Ready = {
	label = "Ready",
	caption = "Place your frames, dig deeper",
	title = "",
	subtitle = "",
	nextLabel = "Finish",
}
ob.Steps.Ready = Ready

local ICONS = [[Interface\Icons\]]
local COLUMNS, CARD_HEIGHT, CARD_GAP, CARD_PAD, ICON_SIZE, CHEVRON = 3, 80, 12, 14, 38, 18
local CREST, DESTINATIONS_TOP = 56, -244

local DESTINATIONS = {
	{ title = "Quick settings", body = "Width, text size and colours", icon = ICONS .. "INV_Misc_Gear_01",
		entry = "quick" },
	{ title = "Buffs & debuffs", body = "Icon sizes, filters, dispel colours", icon = ICONS .. "Spell_Holy_WordFortitude",
		entry = "unit.player", path = "auras" },
	{ title = "Texts", body = "Names, values and percentages", icon = ICONS .. "Spell_Nature_Regeneration",
		entry = "unit.player", path = "health.left" },
	{ title = "Castbar & timers", body = "Cooldown, swing and ranged timers", icon = ICONS .. "Spell_Frost_FrostBolt02",
		entry = "timers" },
	{ title = "Party & raid", body = "ClickGrid panels and click casting", icon = ICONS .. "Spell_Holy_FlashHeal",
		entry = "clickgrid.panel", addon = "UnitFrames_ClickGrid" },
	{ title = "Import a string", body = "Paste a style someone shared", icon = ICONS .. "Spell_Nature_StarFall",
		entry = "profiles" },
}

-- A card that opens the Workbench at `destination`: a button's box with an
-- icon, a title, a line about it and a gold chevron.
local function DigCard(parent, destination, owner, width)
	local card = ob.UI:Button(parent, { text = "", width = width, height = CARD_HEIGHT,
		onClick = function()
			owner:Close()
			UF:OpenWorkbench(destination.entry, destination.path)
		end })
	local frame = card:GetFrame()
	local icon = ob.UI:Icon(frame, { texture = destination.icon, size = ICON_SIZE })
	icon:SetPoint("LEFT", CARD_PAD, 0)
	local chevron = frame:CreateTexture(nil, "OVERLAY")
	ob.Pieces.SetSymbol(chevron, "chevron_right", "gold")
	chevron:SetSize(CHEVRON, CHEVRON)
	chevron:SetPoint("RIGHT", -CARD_PAD + 4, 0)
	local textWidth = width - 2 * CARD_PAD - ICON_SIZE - 12 - CHEVRON
	local title = ob.UI:Text(frame, { text = destination.title, style = "h3" })
	title:SetPoint("BOTTOMLEFT", icon:GetFrame(), "RIGHT", 12, 2)
	local body = ob.UI:Paragraph(frame, { text = destination.body, style = "description", width = textWidth, lines = 2 })
	body:SetPoint("TOPLEFT", title:GetFrame(), "BOTTOMLEFT", 0, -3)
	card.title = title
	return card
end

local function CanEnterEditMode()
	return EditModeManagerFrame ~= nil and EditModeManagerFrame:CanEnterEditMode()
end

function Ready:Build(page, owner)
	local center = ob.Shell.PAGE_WIDTH / 2
	local crest = CreateFrame("Frame", nil, page)
	crest:SetSize(CREST, CREST)
	crest:SetPoint("TOP", page, "TOPLEFT", center, -10)
	local box = ob.UI:Box(crest, { fill = "selected", border = "accent", shadow = "outer", shine = true })
	box:SetGlow(true, "accent")
	box:SetLight(true, "accent")
	local check = crest:CreateTexture(nil, "OVERLAY")
	ob.Pieces.SetSymbol(check, "check", "gold")
	check:SetSize(CREST - 12, CREST - 12)
	check:SetPoint("CENTER")
	local heading = ob.UI:Heading(page, { text = "You're set.", style = "title" })
	heading:SetPoint("TOP", crest, "BOTTOM", 0, -18)
	self.summary = ob.UI:Paragraph(page, { style = "muted", justify = "CENTER", width = ob.Shell.PAGE_WIDTH - 80 })
	self.summary:SetPoint("TOP", heading:GetFrame(), "BOTTOM", 0, -8)

	self.editMode = ob.UI:Button(page, { text = "Move my frames", size = "lg", width = 240,
		onClick = function()
			owner:Close()
			if CanEnterEditMode() then ShowUIPanel(EditModeManagerFrame) end
		end })
	self.editMode:SetPoint("TOP", self.summary:GetFrame(), "BOTTOM", 0, -18)
	self.editMode:SetSelected(true)

	local label = ob.UI:Text(page, { text = "Dig deeper when you feel like it", style = "formLabel" })
	label:SetPoint("TOPLEFT", 0, DESTINATIONS_TOP)
	local width = (ob.Shell.PAGE_WIDTH - (COLUMNS - 1) * CARD_GAP) / COLUMNS
	local index = 0
	self.cards = {}
	for _, destination in ipairs(DESTINATIONS) do
		if not destination.addon or C_AddOns.IsAddOnLoaded(destination.addon) then
			local card = DigCard(page, destination, owner, width)
			card:SetPoint("TOPLEFT", (index % COLUMNS) * (width + CARD_GAP),
				DESTINATIONS_TOP - 22 - math.floor(index / COLUMNS) * (CARD_HEIGHT + CARD_GAP))
			index = index + 1
			self.cards[index] = card
		end
	end
end

function Ready:Enter()
	local profile = Pending.result or UF.Profiles:GetCurrent()
	if Pending.newProfile then
		self.summary:SetText(("Saved as the profile \"%s\". Your previous look is still one switch away in Profiles."):format(profile))
	else
		self.summary:SetText(("Applied to your profile \"%s\". Frame positions stayed where they were."):format(profile))
	end
	self.editMode:SetShown(CanEnterEditMode())
end
