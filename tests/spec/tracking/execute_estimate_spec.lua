local Helpers = require("helpers")
local Mock = Helpers.Mock

-- Forever's own IDs (DotCatalog.executes); tooltips in the client's wording.
local EXECUTE, EXECUTE_DAMAGE, EXECUTE_RANK_5 = 5308, 20647, 20662
local BITE_RANK_1, BITE_FOREVER_RANK = 22568, 1328618
local EVISCERATE = 2098
local TOOLTIPS = {
	[EXECUTE] = "Attempt to finish off a wounded foe, causing 125 damage and converting each extra point of rage into 3 additional damage.  Only usable on enemies that have less than 20% health.",
	[EXECUTE_RANK_5] = "Attempt to finish off a wounded foe, causing 600 damage and converting each extra point of rage into 15 additional damage.  Only usable on enemies that have less than 20% health.",
	[BITE_RANK_1] = "Finishing move that causes damage and converts each extra point of energy into 2.5 additional damage.  Damage is increased by your attack power.\n   1 point  : 50-66 damage\n   2 points: 86-102 damage\n   5 points: 194-210 damage",
	[BITE_FOREVER_RANK] = "Finishing move that causes damage and converts each extra point of energy into 1.5 additional damage.  Damage is increased by your attack power.\n   1 point  : 30-40 damage\n   5 points: 120-130 damage",
	[EVISCERATE] = "Finishing move that causes damage per combo point:\n   1 point  : 6-10 damage\n   2 points: 12-16 damage\n   3 points: 18-22 damage\n   4 points: 24-28 damage\n   5 points: 30-34 damage",
}

describe("Execute estimate #execute", function()
	local ns, estimate, log, class, power, changes

	-- Combo points the client hands out plain (the mock's are secret).
	local function Combo(points) _G.GetComboPoints = function() return points end end

	before_each(function()
		ns = Helpers.LoadAddon(true)
		Mock.InstallUI()
		estimate = ns.ExecuteEstimate
		class, power = "WARRIOR", 0
		_G.UnitClass = function() return class, class, 1 end
		_G.UnitPower = function() return power end
		for id, text in pairs(TOOLTIPS) do Mock.spells[id] = { name = tostring(id), description = text } end
		-- Only the cast ranks are learned; the damage spell and the rest are not.
		for id in pairs(ns.DotCatalog.executes) do
			if not TOOLTIPS[id] or id == EXECUTE_RANK_5 then Mock.unknownSpells[id] = true end
		end
		Mock.powerCosts[EXECUTE] = { { type = Enum.PowerType.Rage, cost = 15 } }
		Mock.powerCosts[BITE_RANK_1] = { { type = Enum.PowerType.Energy, cost = 35 } }
		Mock.attackable.target = true
		Combo(0)
		log, changes = {}, 0
		estimate:SetTrace(function(message) log[#log + 1] = message end)
		ns.Events.RegisterCallback(log, "ExecuteChanged", function() changes = changes + 1 end)
		estimate:Acquire("spec")
	end)

	after_each(function()
		ns.Events.UnregisterCallback(log, "ExecuteChanged")
		estimate:Release("spec")
	end)

	local function Logged(text)
		for _, line in ipairs(log) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end
	local function Play(newClass)
		class = newClass
		Mock.FireEvent("SPELLS_CHANGED")
	end
	local function Cast(id, guid)
		Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", guid, id)
		Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", guid, id)
	end
	local function EndCombat()
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		Mock.time = Mock.time + 1
		estimate.meterDriver:RunScript("OnUpdate", 1)
	end

	describe("tooltips", function()
		it("reads the low end, the per-point row and the damage per extra power", function()
			assert.same({ 125, 125, 3 }, { estimate.ParseHit(TOOLTIPS[EXECUTE]) })
			assert.same({ 86, 102, 2.5 }, { estimate.ParseHit(TOOLTIPS[BITE_RANK_1], 2) })
			assert.same({ 194, 210, 2.5 }, { estimate.ParseHit(TOOLTIPS[BITE_RANK_1], 9) })
			assert.same({ 50, 66, 2.5 }, { estimate.ParseHit(TOOLTIPS[BITE_RANK_1]) })
			assert.same({ 474, 522, 0 }, { estimate.ParseHit("Hurls a hammer for 474 to 522 Holy damage.") })
			assert.same({ 1020, 1100, 0 }, { estimate.ParseHit("Causes 1,020 to 1.100 Shadow damage.") })
			assert.same({ 300, 340, 0 }, { estimate.ParseHit("Verursacht 300 bis 340 Schattenschaden, 20% Leben.") })
		end)

		it("reads nothing from a secret or missing tooltip", function()
			assert.is_nil(estimate.ParseHit(Mock.Secret("causes 100 damage")))
			assert.is_nil(estimate.ParseHit(nil))
			assert.is_nil(estimate.ParseHit("No numbers here."))
		end)
	end)

	describe("the ability", function()
		it("watches the class's known rank from the catalogue and its icon", function()
			Mock.spellTextures[EXECUTE] = 135358
			Play("WARRIOR")
			local ability = estimate:GetAbility()
			assert.equals(EXECUTE, ability.spellID)
			assert.equals(5308, ability.family)
			assert.equals(135358, ability.icon)
			assert.is_true(ability.melee)
			assert.equals(Enum.PowerType.Rage, ability.power)
			Play("MAGE")
			assert.is_nil(estimate:GetAbility())
			assert.is_nil(estimate:Estimate())
		end)

		it("picks the rank that hits hardest, not the highest ID", function()
			Play("DRUID")
			assert.equals(BITE_RANK_1, estimate:GetAbility().spellID)
			assert.is_true(estimate:GetAbility().finisher)
		end)
	end)

	describe("the hit", function()
		it("adds readable rage beyond the cost to Execute, and only the base when it can't be read", function()
			Play("WARRIOR")
			power = 45
			assert.equals(125 + 30 * 3, (estimate:Estimate()))
			power = 10
			assert.equals(125, (estimate:Estimate()))
			power = Mock.Secret(80)
			assert.equals(125, (estimate:Estimate()))
			Mock.powerCosts[EXECUTE] = nil
			power = 45
			assert.equals(125, (estimate:Estimate()), "an unreadable cost adds nothing")
		end)

		it("takes the finisher's row for the read combo points and hides with none", function()
			Play("ROGUE")
			Combo(3)
			assert.equals(18, (estimate:Estimate()))
			Combo(0)
			local hit, why = estimate:Estimate()
			assert.is_nil(hit)
			assert.is_true(why:find("no combo points", 1, true) ~= nil)
		end)

		it("falls back to one point when the combo points are secret and nothing was counted", function()
			Play("ROGUE")
			local readCombo = _G.GetComboPoints
			_G.GetComboPoints = function() return Mock.Secret(4) end
			assert.equals(6, (estimate:Estimate()))
			_G.GetComboPoints = readCombo
		end)

		it("adds energy beyond the cost to Ferocious Bite", function()
			Play("DRUID")
			Combo(2)
			power = 55
			assert.equals(86 + 20 * 2.5, (estimate:Estimate()))
		end)

		it("is only offered for a living, attackable target while the ability is usable", function()
			Play("WARRIOR")
			assert.equals(125, estimate:HitOn("target"))
			assert.is_nil(estimate:HitOn("focus"))
			Mock.spellUsable[EXECUTE] = false
			assert.is_nil(estimate:HitOn("target"))
			Mock.spellUsable[EXECUTE] = nil
			Mock.attackable.target = false
			assert.is_nil(estimate:HitOn("target"))
			Mock.attackable.target = true
			Mock.dead.target = true
			assert.is_nil(estimate:HitOn("target"))
			Mock.dead.target = Mock.Secret(false)
			assert.equals(125, estimate:HitOn("target"), "an unreadable death state does not hide it")
		end)

		it("announces a change only when the target's hit changes", function()
			Play("WARRIOR")
			local before = changes
			Mock.FireEvent("UNIT_POWER_FREQUENT", "player", "RAGE")
			assert.equals(before, changes)
			power = 50
			Mock.FireEvent("UNIT_POWER_FREQUENT", "player", "RAGE")
			assert.equals(before + 1, changes)
			Mock.spellUsable[EXECUTE] = false
			Mock.FireEvent("SPELL_UPDATE_USABLE")
			assert.equals(before + 2, changes)
		end)
	end)

	describe("learning from the damage meter", function()
		it("learns the family's meter total over the tooltip average, crits taken out, account-wide", function()
			Play("WARRIOR")
			Mock.critChance = 10
			Cast(EXECUTE, "a"); Cast(EXECUTE, "b")
			-- The meter books Execute's damage under its damage spell.
			Mock.damageMeter[EXECUTE_DAMAGE] = 2 * 125 * 1.2 * 1.1
			EndCombat()
			assert.equals(1.2, ns.Config.db.global.executeRatios[5308].ratio)
			assert.equals(2, ns.Config.db.global.executeRatios[5308].weight)
			assert.equals(150, (estimate:Estimate()))
			assert.is_true(Logged("EXEC LEARN"))
		end)

		it("counts the rage spent at send, not what is left when the cast lands", function()
			Play("WARRIOR")
			power = 35
			Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "a", EXECUTE)
			power = 0
			Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "a", EXECUTE)
			Mock.damageMeter[EXECUTE] = 125 + 20 * 3
			EndCombat()
			assert.equals(1, ns.Config.db.global.executeRatios[5308].ratio)
		end)

		it("waits for the meter to turn plain after combat", function()
			Play("WARRIOR")
			Cast(EXECUTE, "a")
			Mock.damageMeter[EXECUTE] = 250
			Mock.damageMeterSecret = true
			EndCombat()
			assert.is_nil(ns.Config.db.global.executeRatios[5308])
			Mock.damageMeterSecret = false
			Mock.time = Mock.time + 1
			estimate.meterDriver:RunScript("OnUpdate", 1)
			assert.equals(2, ns.Config.db.global.executeRatios[5308].ratio)
		end)

		it("skips fights with counted combo points, unreadable power or an implausible total", function()
			Play("ROGUE")
			local readCombo = _G.GetComboPoints
			_G.GetComboPoints = function() return Mock.Secret(3) end
			Cast(EVISCERATE, "a")
			_G.GetComboPoints = readCombo
			Mock.damageMeter[EVISCERATE] = 20
			EndCombat()
			assert.is_nil(ns.Config.db.global.executeRatios[EVISCERATE])
			assert.is_true(Logged("combo points weren't read"))

			Play("WARRIOR")
			power = Mock.Secret(50)
			Cast(EXECUTE, "b")
			Mock.damageMeter[EXECUTE] = 200
			EndCombat()
			assert.is_true(Logged("extra power wasn't readable"))

			power = 0
			Cast(EXECUTE, "c")
			Mock.damageMeter[EXECUTE] = 5000
			EndCombat()
			assert.is_true(Logged("is 40.00x the tooltip"))
			assert.is_nil(ns.Config.db.global.executeRatios[5308])
		end)

		it("forgets what it learned", function()
			Play("WARRIOR")
			Cast(EXECUTE, "a")
			Mock.damageMeter[EXECUTE] = 250
			EndCombat()
			estimate:ResetLearned()
			assert.is_nil(ns.Config.db.global.executeRatios[5308])
			assert.equals(125, (estimate:Estimate()))
		end)
	end)
end)
