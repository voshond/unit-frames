local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid target mark", function()
	local UF, CG, isUnit
	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		isUnit = UnitIsUnit
	end)
	after_each(function()
		UnitIsUnit = isUnit
		Mock.inCombat = false
	end)

	local function Cell() return CG.headers.party:GetAttribute("child1") end
	local function Mark(frame) return CG:GetGridButton(frame).targetMark end
	local function Element() return UF.oUF.elements.UFCG_TargetMark end

	-- What oUF does on a target change: the element's update on one frame.
	local function TargetChanged(frame, result)
		local calls = {}
		UnitIsUnit = function(...)
			calls[#calls + 1] = { ... }
			return result
		end
		Element().update(frame, "PLAYER_TARGET_CHANGED")
		return calls
	end

	it("is on for a new profile", function()
		assert.is_true(CG.Config:Resolved().indicators.target)
		assert.is_true(Cell().Member:IsElementEnabled("UFCG_TargetMark"))
	end)

	it("builds no art while it is off", function()
		UF, CG = Helpers.LoadClickGrid(false, { settings = { indicators = { target = false } } })
		local member = Cell().Member
		assert.is_false(member:IsElementEnabled("UFCG_TargetMark"))
		assert.is_nil(Mark(member):GetFrame().beam)
		CG.Config:Set("indicators.target", true)
		assert.is_true(member:IsElementEnabled("UFCG_TargetMark"))
		assert.is_not_nil(Mark(member):GetFrame().beam)
		assert.is_false(Mark(member):GetFrame():IsShown(), "hidden until the first check")
		CG.Config:Set("indicators.target", false)
		assert.is_false(member:IsElementEnabled("UFCG_TargetMark"))
		assert.is_false(Mark(member):GetFrame():IsShown())
	end)

	it("follows a plain result with one check and no new art", function()
		CG.Config:Set("indicators.target", true)
		local member = Cell().Member
		local frame = Mark(member):GetFrame()
		local beam = frame.beam
		member.__unit = "party1"
		assert.same({ { "party1", "target" } }, TargetChanged(member, true))
		assert.is_true(frame:IsShown())
		assert.equals(1, frame:GetAlpha())
		assert.equals(1, #TargetChanged(member, false))
		assert.equals(0, frame:GetAlpha())
		TargetChanged(member, nil)
		assert.equals(0, frame:GetAlpha(), "no answer is no target")
		assert.equals(beam, frame.beam)
		member.__unit = nil
		assert.equals(0, #TargetChanged(member, true), "a cell without a unit asks nothing")
	end)

	it("hands a secret result to the client, in combat too", function()
		CG.Config:Set("indicators.target", true)
		local member = Cell().Member
		local frame = Mark(member):GetFrame()
		member.__unit = "raid1"
		Mock.inCombat = true
		for _, targeted in ipairs({ true, false }) do
			assert.has_no_error(function() TargetChanged(member, Mock.Secret(targeted)) end)
			assert.is_true(Mock.IsSecret(frame:GetAlpha()))
			assert.equals(targeted and 1 or 0, frame:GetAlpha().secretValue)
			assert.is_true(frame:IsShown())
		end
	end)

	it("checks on target and roster changes and hides when oUF disables it", function()
		CG.Config:Set("indicators.target", true)
		local mark, events = Mark(Cell().Member), {}
		local frame = { UFCG_TargetMark = mark }
		function frame:RegisterEvent(event, handler, unitless) events[event] = unitless and handler end
		function frame:UnregisterEvent(event, handler)
			assert.equals(handler, events[event])
			events[event] = nil
		end
		assert.is_true(Element().enable(frame))
		assert.same({ PLAYER_TARGET_CHANGED = Element().update, GROUP_ROSTER_UPDATE = Element().update }, events)
		mark:SetTargeted(true)
		Element().disable(frame)
		assert.same({}, events)
		assert.is_false(mark:GetFrame():IsShown())
	end)

	it("lights the cell from its top edge, without padding, in the chosen colour", function()
		local member = Cell().Member
		local frame = Mark(member):GetFrame()
		local accent = { UF.UI.context:ColorRGBA("accent") }
		assert.equals(member, select(2, frame:GetPoint(1)))
		assert.equals(0, select(4, frame:GetPoint(1)) or 0)
		assert.same({ frame.beam, frame.source }, frame.textures)
		for _, texture in ipairs(frame.textures) do
			assert.equals("TOPLEFT", (texture:GetPoint(1)))
			assert.same(accent, texture.__state.vertexColor, "our windows' selection colour by default")
		end
		assert.is_true(frame.beam:GetHeight() < member.uf.layout.height / 2, "thinner than a debuff's light")
		CG.Config:Set("indicators.targetColor", { 1, 0.8, 0, 1 })
		for _, texture in ipairs(frame.textures) do assert.same({ 1, 0.8, 0, 1 }, texture.__state.vertexColor) end
	end)

	it("leaves the threat glow and the dispel light visible", function()
		CG.Config:Set("indicators.threat", true)
		CG.Config:Set("indicators.dispel", true)
		local member = Cell().Member
		local status = CG:GetGridButton(member).status
		assert.is_true(status.ThreatIndicator.Highlight.box.glowShown)
		assert.is_not_nil(status.dispelGlow.beam)
		assert.is_true(Mark(member):GetFrame():GetFrameLevel() > status.ThreatIndicator.Highlight:GetFrameLevel())
	end)

	it("sits above the cell border, below the icons", function()
		CG.Config:Set("indicators.target", true)
		local member = Cell().Member
		local levels = UF.Components.Backdrop.LEVELS
		local level = Mark(member):GetFrame():GetFrameLevel() - member:GetFrameLevel()
		assert.is_true(level > levels.border)
		assert.is_true(level < levels.decorations)
	end)

	it("marks pets", function()
		CG.Config:Set("indicators.target", true)
		local pet = Cell().Pet
		local mark = Mark(pet)
		assert.is_true(pet:IsElementEnabled("UFCG_TargetMark"))
		assert.is_not_nil(mark:GetFrame().beam)
		pet.__unit = "partypet1"
		assert.same({ { "partypet1", "target" } }, TargetChanged(pet, Mock.Secret(true)))
		assert.equals(1, mark:GetFrame():GetAlpha().secretValue)
		CG.Config:Set("indicators.target", false)
		assert.is_false(pet:IsElementEnabled("UFCG_TargetMark"))
	end)

	it("marks raid members and their separate pet group", function()
		Helpers.JoinRaid({ 1, 1 })
		CG.Config:SetStyle("pet", "display", "group")
		CG.Config:Set("indicators.target", true)
		local member = CG.headers.group1:GetAttribute("child2").Member
		local pet = CG.headers.pets:GetAttribute("child1").Pet
		for _, frame in ipairs({ member, pet }) do
			assert.is_true(frame:IsElementEnabled("UFCG_TargetMark"))
			frame.__unit = "raid2"
			TargetChanged(frame, true)
			assert.equals(1, Mark(frame):GetFrame():GetAlpha())
		end
	end)

	it("leaves member target bars without a mark", function()
		CG.Config:Set("indicators.target", true)
		assert.is_nil(Mark(Cell().Target))
	end)
end)

describe("ClickGrid target mark preview", function()
	it("shows on one sample member and never on live previews", function()
		local _, CG, wb = Helpers.LoadClickGrid(true)
		wb:Open("clickgrid.panel")
		local cells = wb.handle.cells
		local function Marked()
			local marked = {}
			for index, cell in ipairs(cells) do
				if cell.targetMark:GetFrame():IsShown() then marked[#marked + 1] = index end
			end
			return marked
		end
		assert.same({ 4 }, Marked())
		CG.Config:Set("indicators.target", false)
		assert.same({}, Marked())
		CG.Config:Set("indicators.target", true)
		wb.dataTarget.set("source", "live")
		assert.same({}, Marked())
		wb.dataTarget.set("source", "static")
		assert.same({ 4 }, Marked())
		CG.Config:Set("indicators.target", false)
		assert.same({}, Marked())
	end)
end)
