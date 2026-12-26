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
		assert.is_nil(Mark(member):GetFrame().box)
		CG.Config:Set("indicators.target", true)
		assert.is_true(member:IsElementEnabled("UFCG_TargetMark"))
		assert.is_not_nil(Mark(member):GetFrame().box)
		assert.is_false(Mark(member):GetFrame():IsShown(), "hidden until the first check")
		CG.Config:Set("indicators.target", false)
		assert.is_false(member:IsElementEnabled("UFCG_TargetMark"))
		assert.is_false(Mark(member):GetFrame():IsShown())
	end)

	it("follows a plain result with one check and no new art", function()
		CG.Config:Set("indicators.target", true)
		local member = Cell().Member
		local frame = Mark(member):GetFrame()
		local box = frame.box
		member.__unit = "party1"
		assert.same({ { "party1", "target" } }, TargetChanged(member, true))
		assert.is_true(frame:IsShown())
		assert.equals(1, frame:GetAlpha())
		assert.equals(1, #TargetChanged(member, false))
		assert.equals(0, frame:GetAlpha())
		TargetChanged(member, nil)
		assert.equals(0, frame:GetAlpha(), "no answer is no target")
		assert.equals(box, frame.box)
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

	it("draws a line with an inner glow in the chosen colour", function()
		CG.Config:Set("indicators.targetColor", { 1, 0.8, 0, 1 })
		local box = Mark(Cell().Member):GetFrame().box
		assert.equals("glowInner", box.glowTier)
		assert.same({ 1, 0.8, 0, 1 }, box.corners.tl.__state.vertexColor)
		assert.same({ 1, 0.8, 0, 1 }, box.glows["corner.tl"].__state.vertexColor)
	end)

	it("has a ring of its own around the threat and the dispel halo", function()
		CG.Config:Set("indicators.threat", true)
		CG.Config:Set("indicators.dispel", true)
		local member = Cell().Member
		local status = CG:GetGridButton(member).status
		local rings = { Mark(member):GetFrame(), status.ThreatIndicator.Highlight, status.dispelGlow }
		for index = 2, #rings do
			local outer, inner = rings[index - 1], rings[index]
			assert.is_true(select(4, outer:GetPoint(1)) < select(4, inner:GetPoint(1)), "ring " .. index)
			assert.is_true(outer:GetFrameLevel() > inner:GetFrameLevel())
		end
	end)

	it("sits above the cell border, below the icons", function()
		CG.Config:Set("indicators.target", true)
		local member = Cell().Member
		local levels = UF.Components.Backdrop.LEVELS
		local level = Mark(member):GetFrame():GetFrameLevel() - member:GetFrameLevel()
		assert.is_true(level > levels.border)
		assert.is_true(level < levels.decorations)
	end)

	it("marks pets, over the edges of a bar too narrow for the art", function()
		CG.Config:Set("indicators.target", true)
		local pet = Cell().Pet
		local mark = Mark(pet)
		assert.is_true(pet:IsElementEnabled("UFCG_TargetMark"))
		local _, texel = UF.Glow.Metrics(pet)
		local frame = mark:GetFrame()
		local grown = -2 * select(4, frame:GetPoint(1))
		assert.is_true(pet.uf.layout.width + grown >= 17 * texel - 1e-6)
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
