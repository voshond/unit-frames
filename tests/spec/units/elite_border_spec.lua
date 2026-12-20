local Helpers = require("helpers")

-- These specs read the legacy Backdrop art: FramesUI is the default since FUM-44.
before_each(function() Helpers.UseLegacyBorder(true) end)
after_each(function() Helpers.UseLegacyBorder(false) end)
local Mock = Helpers.Mock

local function Border(uf) return { uf.border:GetBackdropBorderColor() } end

describe("Elite & rare border", function()
	local ns, frame, uf, element, handlers
	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		frame = ns.Units.frames.target
		uf = frame.uf
		element = ns.oUF.elements.UF_EliteBorder
		handlers = {}
		frame.RegisterEvent = function(_, event, handler, shared)
			handlers[event] = handler
			assert.is_nil(shared, "classification changes carry a unit")
		end
		frame.UnregisterEvent = function(_, event) handlers[event] = nil end
	end)

	it("is on by default for every frame but the player's", function()
		for _, unit in ipairs(ns.Units.order) do
			local live = ns.Units.frames[unit]
			if unit == "player" then
				assert.is_nil(ns.Schema.Find(live.uf:GetSchema(), "eliteBorder.enabled"))
				assert.is_false(live:IsElementEnabled("UF_EliteBorder"))
			else
				assert.is_true(live.uf.resolved.eliteBorder.enabled, unit)
				assert.is_true(live:IsElementEnabled("UF_EliteBorder"), unit)
			end
		end
		ns.Config:SetUnitValue("target", "eliteBorder.enabled", false)
		assert.is_false(frame:IsElementEnabled("UF_EliteBorder"))
	end)

	it("colours the border gold for elites and bosses, silver for rares and plain otherwise", function()
		local cfg = uf.resolved.eliteBorder
		local expected = { elite = cfg.elite, worldboss = cfg.elite, rare = cfg.rare, rareelite = cfg.rare,
			normal = uf.resolved.border.color, trivial = uf.resolved.border.color }
		assert.is_true(element.enable(frame, "target"))
		for classification, color in pairs(expected) do
			UnitClassification = function(unit)
				assert.equals("target", unit)
				return classification
			end
			handlers.UNIT_CLASSIFICATION_CHANGED(frame, "UNIT_CLASSIFICATION_CHANGED", "target")
			assert.same(color, Border(uf), classification)
		end
	end)

	it("leaves secret classifications plain and restores the border when turned off", function()
		UnitClassification = function() return "elite" end
		element.update(frame, "PLAYER_TARGET_CHANGED")
		assert.same(uf.resolved.eliteBorder.elite, Border(uf))
		ns.Config:SetUnitValue("target", "eliteBorder.enabled", false)
		assert.same(uf.resolved.border.color, Border(uf))
		ns.Config:SetUnitValue("target", "eliteBorder.enabled", true)
		UnitClassification = function() return Secret("elite") end
		element.update(frame, "PLAYER_TARGET_CHANGED")
		assert.same(uf.resolved.border.color, Border(uf))
	end)

	it("lets the dead tint blend over the elite colour", function()
		uf:SetClassification("elite")
		uf:SetUnitState("dead")
		local gold, dead, t = uf.resolved.eliteBorder.elite, uf.resolved.dead.color, uf.resolved.dead.strength
		local border = Border(uf)
		for i = 1, 3 do
			assert.is_true(math.abs(border[i] - (gold[i] + (dead[i] - gold[i]) * t)) < 1e-6)
		end
	end)

	it("keeps each frame's own setting when copying the player style", function()
		ns.Config:SetUnitValue("target", "eliteBorder.enabled", false)
		assert.is_true(ns.Units:CopyPlayerSettings("target"))
		assert.is_false(ns.Units.frames.target.uf.resolved.eliteBorder.enabled)
	end)
end)

describe("Elite & rare border Workbench preview", function()
	it("follows the sample classification and stays plain for players", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Toggle()
		wb:Select("unit.target")
		local uf = wb.handle.parts.uf
		assert.same(uf.resolved.eliteBorder.elite, Border(uf))
		wb.dataTarget.set("classification", "rare")
		assert.same(uf.resolved.eliteBorder.rare, Border(uf))
		wb.dataTarget.set("npc", false)
		assert.same(uf.resolved.border.color, Border(uf))
	end)
end)
