local Helpers = require("helpers")
local Mock = Helpers.Mock

local FIREBALL, CLEARCAST, KICK, SHAPESHIFT, MIXED = 133, 5143, 1766, 768, 9000

local function Cost(powerType, cost, requiredAuraID, hasRequiredAura)
	return { type = powerType, cost = cost, requiredAuraID = requiredAuraID or 0, hasRequiredAura = hasRequiredAura == true }
end

describe("Five-second rule", function()
	local ns, frame, handlers, element, powerType

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		local Power = Enum.PowerType
		powerType = Power.Mana
		UnitPowerType = function(unit)
			assert.equals("player", unit)
			return powerType, powerType == Power.Mana and "MANA" or "ENERGY"
		end
		Mock.powerCosts[FIREBALL] = { Cost(Power.Mana, 30) }
		Mock.powerCosts[CLEARCAST] = { Cost(Power.Mana, 0) }
		Mock.powerCosts[KICK] = { Cost(Power.Energy, 25) }
		Mock.powerCosts[MIXED] = { Cost(Power.Energy, 25), Cost(Power.Mana, 10) }
		frame = ns.Units.frames.player
		element = ns.oUF.elements.UF_FiveSecondRule
		handlers = {}
		frame.RegisterEvent = function(_, event, handler) handlers[event] = handler end
		frame.UnregisterEvent = function(_, event) handlers[event] = nil end
	end)

	local function Bar() return frame.uf:GetRow("power"):GetBar() end
	local function Set(path, value) ns.Config:SetUnitValue("player", "power.bar." .. path, value) end

	-- The stand-in oUF only records elements: enable ours as oUF does.
	local function Enable()
		Set("fiveSecondRule.enabled", true)
		assert.is_true(element.enable(frame, "player"))
		return Bar():GetFiveSecondRule()
	end

	local function Cast(spellID) handlers.UNIT_SPELLCAST_SUCCEEDED(frame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spellID) end

	local function ShowPower(newType)
		powerType = newType
		handlers.UNIT_DISPLAYPOWER(frame, "UNIT_DISPLAYPOWER", "player")
	end

	local function Seconds(rule)
		local _, _, elapsed = Mock.TimerValues(rule.clock)
		return elapsed
	end

	it("is offered on the player's power bar only and off by default", function()
		assert.is_false(ns.Schema.Find(ns.FiveSecondRule.schema, "enabled").default)
		assert.is_nil(Bar():GetFiveSecondRule())
		assert.is_nil(frame.UF_FiveSecondRule)
		assert.is_nil(Bar().fiveSecondRule.clock, "no artwork before it is switched on")
		assert.is_nil(ns.Schema.Find(frame.uf:GetRow("health"):GetBar():GetSchema(), "fiveSecondRule"))
		for _, unit in ipairs(ns.Units.order) do
			local schema = ns.Units.frames[unit].uf:GetRow("power"):GetBar():GetSchema()
			assert.equals(unit == "player", ns.Schema.Find(schema, "fiveSecondRule") ~= nil, unit)
		end
	end)

	it("crosses the bar in five seconds after a mana spell, then hides", function()
		local rule = Enable()
		assert.is_false(rule.holder:IsShown())
		Cast(FIREBALL)
		assert.is_true(rule.holder:IsShown())
		assert.near(0, Seconds(rule), 1e-6)
		assert.equals(5, select(2, rule.clock:GetMinMaxValues()))
		Mock.Advance(3)
		assert.near(3, Seconds(rule), 1e-6)
		assert.is_true(rule.holder:IsShown())
		Mock.Advance(2.1)
		assert.is_false(rule.holder:IsShown())
	end)

	it("starts again with a new spell", function()
		local rule = Enable()
		Cast(FIREBALL)
		Mock.Advance(4)
		Cast(MIXED)
		assert.near(0, Seconds(rule), 1e-6)
		Mock.Advance(2)
		assert.is_true(rule.holder:IsShown(), "the first spell's end does not hide the second's spark")
		assert.near(2, Seconds(rule), 1e-6)
		Mock.Advance(3.1)
		assert.is_false(rule.holder:IsShown())
	end)

	it("ignores free spells, other costs, unknown spells and secret spell IDs", function()
		local rule = Enable()
		for _, spellID in ipairs({ CLEARCAST, KICK, 424242 }) do
			Cast(spellID)
			assert.is_false(rule.holder:IsShown(), tostring(spellID))
		end
		Cast(Mock.Secret(FIREBALL))
		assert.is_false(rule.holder:IsShown())
		C_Spell.GetSpellPowerCost = function() return nil end
		Cast(FIREBALL)
		assert.is_false(rule.holder:IsShown(), "the client may return nothing")
	end)

	it("does not restart for a free spell while a spark runs", function()
		local rule = Enable()
		Cast(FIREBALL)
		Mock.Advance(2)
		Cast(CLEARCAST)
		Cast(KICK)
		assert.near(2, Seconds(rule), 1e-6)
	end)

	it("counts a cost that needs an aura only with that aura", function()
		local rule = Enable()
		Mock.powerCosts[SHAPESHIFT] = { Cost(Enum.PowerType.Mana, 50, 100, false) }
		Cast(SHAPESHIFT)
		assert.is_false(rule.holder:IsShown())
		Mock.powerCosts[SHAPESHIFT] = { Cost(Enum.PowerType.Mana, 50, 100, true) }
		Cast(SHAPESHIFT)
		assert.is_true(rule.holder:IsShown())
	end)

	it("hides while the bar shows another resource and keeps its clock", function()
		local rule = Enable()
		Cast(FIREBALL)
		Mock.Advance(1)
		ShowPower(Enum.PowerType.Energy)
		assert.is_false(rule.holder:IsShown())
		Mock.Advance(1)
		ShowPower(Enum.PowerType.Mana)
		assert.is_true(rule.holder:IsShown())
		assert.near(2, Seconds(rule), 1e-6)
		ShowPower(Enum.PowerType.Energy)
		Mock.Advance(4)
		ShowPower(Enum.PowerType.Mana)
		assert.is_false(rule.holder:IsShown(), "it ended while hidden")
		ShowPower(Mock.Secret(Enum.PowerType.Mana))
		Cast(FIREBALL)
		assert.is_false(rule.holder:IsShown(), "an opaque power type counts as another resource")
	end)

	it("runs on client timers without an update script", function()
		local rule = Enable()
		Cast(FIREBALL)
		assert.equals(Enum.StatusBarTimerDirection.ElapsedTime, rule.clock.__state.timer.direction)
		assert.is_nil(rule.clock:GetScript("OnUpdate"))
		assert.is_nil(rule.holder:GetScript("OnUpdate"))
	end)

	it("binds and unbinds with the setting and the power row", function()
		local rule = Enable()
		assert.equals(rule, frame.UF_FiveSecondRule)
		assert.is_true(frame:IsElementEnabled("UF_FiveSecondRule"))
		Cast(FIREBALL)
		Set("fiveSecondRule.enabled", false)
		assert.is_nil(frame.UF_FiveSecondRule)
		assert.is_false(frame:IsElementEnabled("UF_FiveSecondRule"))
		assert.is_false(rule.holder:IsShown())
		assert.is_nil(rule.timer)
		element.disable(frame)
		assert.is_nil(handlers.UNIT_SPELLCAST_SUCCEEDED)
		assert.is_nil(handlers.UNIT_DISPLAYPOWER)
		Set("fiveSecondRule.enabled", true)
		assert.equals(rule, frame.UF_FiveSecondRule)
		ns.Config:SetUnitValue("player", "power.enabled", false)
		assert.is_nil(frame.UF_FiveSecondRule)
	end)

	it("takes its colour and follows the bar's direction without a restart", function()
		local rule = Enable()
		Cast(FIREBALL)
		Mock.Advance(2)
		Set("fiveSecondRule.color", { 0.2, 0.6, 1, 0.8 })
		assert.same({ 0.2, 0.6, 1, 0.8 }, rule.spark.__state.vertexColor)
		assert.equals(ns.Components.Bar.SPARK_TEXTURE, rule.spark.__state.texture)
		Set("reverseFill", true)
		assert.is_true(rule.clock:GetReverseFill())
		assert.equals(rule.clock:GetStatusBarTexture(), select(2, rule.spark:GetPoint(1)))
		assert.equals("TOPLEFT", (select(3, rule.spark:GetPoint(1))))
		Set("orientation", "VERTICAL")
		assert.equals("VERTICAL", rule.clock:GetOrientation())
		assert.near(2, Seconds(rule), 1e-6)
		assert.is_true(rule.holder:IsShown())
	end)

	it("shows plain samples on a mana bar only", function()
		local rule = Enable()
		local values = ns.Units:GetSample("player")
		values.fiveSecondRule = 0.25
		ns.Units:ShowSample(frame.uf, values)
		assert.is_true(rule.holder:IsShown())
		assert.equals(0.25, rule.clock:GetValue())
		values.powerType = "ENERGY"
		ns.Units:ShowSample(frame.uf, values)
		assert.is_false(rule.holder:IsShown())
		values.powerType, values.fiveSecondRule = "MANA", nil
		ns.Units:ShowSample(frame.uf, values)
		assert.is_false(rule.holder:IsShown())
	end)

	it("stops its timer on release", function()
		local rule = Enable()
		Cast(FIREBALL)
		local timer = rule.timer
		Bar():Release()
		assert.is_true(timer:IsCancelled())
		assert.is_false(rule.holder:IsShown())
	end)
end)
