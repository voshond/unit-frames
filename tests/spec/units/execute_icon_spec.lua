local Helpers = require("helpers")
local Mock = Helpers.Mock

local EXECUTE = 5308

describe("Execute icon on the target frame #execute", function()
	local ns, element

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		element = ns.oUF.elements.UF_ExecuteIcon
		_G.UnitClass = function() return "Warrior", "WARRIOR", 1 end
		_G.UnitPower = function() return 0 end
		Mock.spells[EXECUTE] = { name = "Execute", description = "Attempt to finish off a wounded foe, causing 125 damage." }
		Mock.spellTextures[EXECUTE] = 135358
		for id in pairs(ns.DotCatalog.executes) do
			if id ~= EXECUTE then Mock.unknownSpells[id] = true end
		end
		Mock.attackable.target = true
	end)

	local function Icon(unit) return ns.Units.frames[unit].uf:GetPart("executeIcon") end
	local function Set(key, value) ns.Config:SetUnitValue("target", "executeIcon." .. key, value) end
	local function Sample(values)
		ns.Units:ShowSample(ns.Units.frames.target.uf, ns.Util.Merge(ns.Units:GetSample("target"), values))
	end

	it("is a target frame part, off by default, bound only once enabled", function()
		local frame = ns.Units.frames.target
		assert.is_nil(ns.Units.frames.focus.uf:GetPart("executeIcon"))
		assert.is_false(frame:IsElementEnabled("UF_ExecuteIcon"))
		assert.is_false(Icon("target").gate:IsShown())
		assert.is_false(ns.ExecuteEstimate:IsActive())

		Set("enabled", true)
		assert.equals(Icon("target"), frame.UF_ExecuteIcon)
		assert.is_true(frame:IsElementEnabled("UF_ExecuteIcon"))
		assert.is_nil(element.enable(ns.Units.frames.player, "player"))
		assert.is_true(element.enable(frame, "target"))
		assert.is_true(ns.ExecuteEstimate:IsActive())
		element.disable(frame)
		assert.is_false(ns.ExecuteEstimate:IsActive())
		assert.is_false(Icon("target").gate:IsShown())
		Set("enabled", false)
		assert.is_false(frame:IsElementEnabled("UF_ExecuteIcon"))
	end)

	it("puts the hit on a long probe ranged by the secret health, its icon clipped by a gate", function()
		Set("enabled", true)
		local frame, icon = ns.Units.frames.target, Icon("target")
		element.enable(frame, "target")
		element.update(frame, "UNIT_HEALTH", "target")
		assert.is_true(Mock.IsSecret(icon.probe.__state.max), "health reaches the probe untouched")
		assert.equals(125, icon.probe.__state.value)
		assert.equals(50000, icon.probe.__state.width)
		assert.equals(icon.probe:GetStatusBarTexture(), icon.texture:GetAnchor("TOPRIGHT")[2])
		assert.is_true(icon.gate:IsShown())
		assert.equals(135358, icon.texture.__state.texture)
		assert.equals(20, icon.texture.__state.width)
	end)

	it("hides while the ability can't be cast or the target is dead, and updates on changes", function()
		Set("enabled", true)
		local frame, icon = ns.Units.frames.target, Icon("target")
		element.enable(frame, "target")
		element.update(frame, "UNIT_HEALTH", "target")
		assert.is_true(icon.gate:IsShown())
		Mock.spellUsable[EXECUTE] = false
		Mock.FireEvent("SPELL_UPDATE_USABLE")
		assert.is_false(icon.gate:IsShown())
		Mock.spellUsable[EXECUTE] = nil
		Mock.FireEvent("SPELL_UPDATE_USABLE")
		assert.is_true(icon.gate:IsShown())
		Mock.dead.target = true
		element.update(frame, "UNIT_HEALTH", "target")
		assert.is_false(icon.gate:IsShown())
	end)

	it("shows the sample hit against the sample health and nothing while off", function()
		Sample({ health = 900, executeHit = 1000 })
		assert.is_false(Icon("target").gate:IsShown())
		Set("enabled", true)
		Sample({ health = 900, executeHit = 1000 })
		local icon = Icon("target")
		assert.equals(900, icon.probe.__state.max)
		assert.equals(1000, icon.probe.__state.value)
		assert.is_true(icon.gate:IsShown())
		Sample({ health = 900 })
		assert.is_false(icon.gate:IsShown())
	end)
end)
