local Helpers = require("helpers")

-- The guide at a step: `prepare(ob)` chooses before the step opens.
local function Guide(step, prepare, class)
	return function()
		local ns, onboarding, ob = Helpers.LoadOnboarding()
		if class then UnitClass = function() return class[1], class[2], class[3] end end
		onboarding:Open()
		if prepare then prepare(ob, ns) end
		if step > 1 then onboarding:Go(step) end
		-- Finishes the page's fade-in and FramesUI's colour tweens.
		Helpers.Mock.Advance(1)
		Helpers.LayoutPass(onboarding.shell.window)
		return onboarding.shell.window
	end
end

local function Look(id, sample)
	return function(ob)
		ob.Pending:SelectPreset(id)
		if sample then
			ob.sample = sample
			ob.Steps.Look:Enter()
		end
	end
end

-- Player and target of a look on a plain stage: long names, large text and
-- a dead target, to check that names never cover the health value.
local function Compact(id, textSize)
	return function()
		local _, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		pending:Reset()
		pending:SelectPreset(id)
		pending:SetTweak("textSize", textSize)
		local stage = CreateFrame("Frame", nil, UIParent)
		stage:SetSize(560, 150)
		stage:SetPoint("CENTER")
		local preview = ob.Preview:New(stage, {
			{ unit = "player", point = { "LEFT", 20, 20 }, values = { name = "Thunderstrike", lastname = "of the Highlands" } },
			{ unit = "target", point = { "RIGHT", -20, 20 }, values = { name = "Highlord Mograine the Ashbringer" } },
			{ unit = "focus", point = { "BOTTOM", 0, 6 }, values = { name = "Archmage Antonidas", status = "dead" } },
		}, { sample = "combat" })
		preview:Show(pending:Style(), pending:Resolved().theme)
		return stage
	end
end

-- Square at every frame size: each unit with its castbar below and its
-- measured outer size under it, which must read the same both ways.
local function SquareSizes()
	local _, _, ob = Helpers.LoadOnboarding()
	LibStub("FramesUI-1.0").motion = false
	local pending = ob.Pending
	local sheet = CreateFrame("Frame", nil, UIParent)
	sheet:SetSize(900, 556)
	sheet:SetPoint("CENTER")
	local fill = sheet:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(0.075, 0.07, 0.06, 1)
	for row, size in ipairs({ "compact", "normal", "large" }) do
		pending:Reset()
		pending:SelectPreset("square")
		pending:SetTweak("size", size)
		pending:SetExtra("targetCast", true)
		local heading = ob.UI:Text(sheet, { text = size, style = "formLabel" })
		heading:SetPoint("TOPLEFT", 16, -16 - (row - 1) * 182)
		for column, unit in ipairs(UnitFrames.Units.order) do
			local slot = CreateFrame("Frame", nil, sheet)
			slot:SetSize(1, 1)
			slot:SetPoint("TOPLEFT", 16 + (column - 1) * 146, -36 - (row - 1) * 182)
			local preview = ob.Preview:New(slot, { { unit = unit, point = { "TOPLEFT" },
				values = { buffs = {}, debuffs = {} } } }, { sample = "combat" })
			preview:Show(pending:Style(), pending:Resolved().theme)
			local frame = preview.frames[1]:GetFrame()
			local label = ob.UI:Text(sheet, { style = "description",
				text = ("%s %dx%d"):format(unit, frame:GetWidth(), frame:GetHeight()) })
			label:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, -140)
		end
	end
	return sheet
end

-- Extras with ClickGrid for a druid on the Healer look: the heals tile and its placements.
local function GroupHeals()
	local ns = Helpers.LoadClickGrid()
	local ob = Helpers.LoadToc("UnitFrames_Onboarding/UnitFrames_Onboarding.toc", "UnitFrames_Onboarding")
	UnitClass = function() return "Druid", "DRUID", 11 end
	ns.Onboarding:Open()
	ob.Pending:SelectPreset("healer")
	ns.Onboarding:Go(3)
	Helpers.Mock.Advance(1)
	return ns.Onboarding.shell.window
end

-- Extras while pointing at Group panel: the sample party on the stage. A
-- healing class on the Healer look has the longest list of switches.
local function GroupPanel()
	local window = GroupHeals()
	UnitFrames.Onboarding.steps[3].toggles.groupPanel:GetFrame():RunScript("OnEnter")
	return window
end

return {
	{ name = "onboarding-gallery", build = Guide(1) },
	{ name = "onboarding-gallery-square", build = Guide(1, Look("square")) },
	{ name = "onboarding-gallery-square-large-casts", build = Guide(1, function(ob)
		ob.Pending:SelectPreset("square")
		ob.Pending:SetTweak("size", "large")
		ob.Pending:SetExtra("playerCast", true)
		ob.Pending:SetExtra("targetCast", true)
	end) },
	{ name = "onboarding-gallery-square-healing", build = Guide(1, Look("square", "healing")) },
	{ name = "onboarding-gallery-true-size", build = Guide(1, function(ob)
		ob.cardSize = "true"
		ob.Steps.Look:Enter()
	end) },
	{ name = "onboarding-footer-message", build = Guide(1, function(ob, ns)
		ob.Pending:SetNewProfile(false)
		ob.Pending:SelectPreset("micro")
		ns.Onboarding.shell:SetMessage("You can't change your frames in combat.")
	end) },
	{ name = "onboarding-gallery-minimal", build = Guide(1, Look("minimal", "idle")) },
	{ name = "onboarding-gallery-micro", build = Guide(1, Look("micro")) },
	{ name = "onboarding-gallery-healer-healing", build = Guide(1, Look("healer", "healing")) },
	{ name = "onboarding-customise", build = Guide(2, function(ob)
		ob.Pending:SetTweak("portrait", "2D")
		ob.Pending:SelectPreset("square")
		ob.Pending:SetTweak("textSize", "large")
	end) },
	{ name = "onboarding-customise-more", build = Guide(2, function(ob)
		ob.Pending:SelectPreset("minimal")
		ob.Steps.Tweaks.moreShown = true
	end) },
	{ name = "onboarding-extras", build = Guide(3, Look("default"), { "Priest", "PRIEST", 5 }) },
	{ name = "onboarding-group-heals", build = GroupHeals },
	{ name = "onboarding-group-panel", build = GroupPanel },
	{ name = "onboarding-ready", build = Guide(1, function(_, ns)
		_G.EditModeManagerFrame = { CanEnterEditMode = function() return true end }
		ns.Onboarding:Next()
	end) },
	{ name = "onboarding-compact-square", build = Compact("square", "large") },
	{ name = "onboarding-compact-minimal", build = Compact("minimal", "large") },
	{ name = "onboarding-compact-micro", build = Compact("micro", "large") },
	{ name = "onboarding-square-sizes", build = SquareSizes },
}
