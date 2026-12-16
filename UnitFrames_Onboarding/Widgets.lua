local _, ob = ...

--[[
The guide draws with FramesUI in the Workbench's preset: warm charcoal with
one amber accent, Roboto Condensed text, the tooltip border's chamfered
boxes and rails, and Blizzard-gold symbols. Its pages share the stage (a
dark well the sample frames stand in) and the sample switch.
]]
local FUI = LibStub("FramesUI-1.0")
ob.UI = FUI:New("UnitFrames_Onboarding", { preset = "bagsmith" })
ob.Pieces = FUI.Pieces

-- The state the stages show, shared by the steps.
ob.sample = "combat"

local SAMPLES = { { value = "idle", label = "Idle" }, { value = "combat", label = "Combat" }, { value = "healing", label = "Healing" } }
local STAGE_LIGHT = 0.07

--[[
A sunken well with an inner shadow and amber light rising faintly from its
floor. stage.note is a muted line at its top left, `noteWidth` wide.
]]
function ob.Stage(parent, width, height, noteWidth)
	local stage = CreateFrame("Frame", nil, parent)
	stage:SetSize(width, height)
	stage.box = ob.UI:Box(stage, { fill = "background", shadow = "inner" })
	local inset = stage.box:GetInset()
	local light = stage:CreateTexture(nil, "BORDER")
	ob.Pieces.SetBloom(light, "bottom")
	light:SetVertexColor(ob.UI:ColorRGBA("accent"))
	light:SetAlpha(STAGE_LIGHT)
	light:SetPoint("BOTTOMLEFT", inset, inset)
	light:SetPoint("BOTTOMRIGHT", -inset, inset)
	light:SetHeight(height * 0.6)
	stage.note = ob.UI:Paragraph(stage, { style = "description", width = noteWidth or width - 32 })
	stage.note:SetPoint("TOPLEFT", 16, -14)
	return stage
end

-- Idle, Combat and Healing at a stage's top right (or `corner`); `preview` follows.
function ob.SampleSwitch(stage, preview, corner)
	local switch = ob.UI:SegmentButton(stage, { options = SAMPLES, value = ob.sample, size = "sm",
		onChange = function(_, value)
			ob.sample = value
			preview:SetSample(value)
		end })
	if corner == "BOTTOMRIGHT" then switch:SetPoint(corner, -12, 12) else switch:SetPoint("TOPRIGHT", -12, -12) end
	return switch
end
