local Helpers = require("helpers")
local Mock = Helpers.Mock

local VALUE_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
	"UNIT_HEAL_ABSORB_AMOUNT_CHANGED" }
local GLOBALS = { "UnitHealth", "UnitHealthMax", "UnitGetIncomingHeals", "UnitGetTotalAbsorbs", "UnitGetTotalHealAbsorbs",
	"UnitGetDetailedHealPrediction", "UnitIsConnected", "UnitIsPlayer", "UnitIsTapDenied", "UnitReaction", "UnitClass",
	"UnitClassBase" }

-- The embedded oUF health element with our hooks, not the binding-only stub.
describe("Health updates per rendered frame #overheal #shields", function()
	local ns, frame, handlers, unit, saved, predictions, colors

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		saved = {}
		for _, name in ipairs(GLOBALS) do saved[name] = _G[name] end
		unit = { health = 600, max = 1000, heal = 100, absorb = 200, healAbsorb = 50, connected = true, class = "MAGE" }
		_G.UnitHealth = function() return Mock.Secret(unit.health) end
		_G.UnitHealthMax = function() return Mock.Secret(unit.max) end
		_G.UnitGetIncomingHeals = function() return Mock.Secret(unit.heal) end
		_G.UnitGetTotalAbsorbs = function() return Mock.Secret(unit.absorb) end
		_G.UnitGetTotalHealAbsorbs = function() return Mock.Secret(unit.healAbsorb) end
		_G.UnitIsConnected = function() return unit.connected end
		_G.UnitIsPlayer = function() return unit.reaction == nil end
		_G.UnitIsTapDenied = function() return false end
		_G.UnitReaction = function() return unit.reaction end
		_G.UnitClass = function() return unit.class, unit.class end
		_G.UnitClassBase = function() return "PALADIN" end
		predictions = 0
		_G.UnitGetDetailedHealPrediction = function(...)
			predictions = predictions + 1
			return saved.UnitGetDetailedHealPrediction(...)
		end

		frame = ns.Units.frames.player
		frame:Show()
		-- Four of a default update's predictions are the overheal edge's own.
		ns.Config:SetUnitValue("player", "health.bar.overheal.enabled", false)
		handlers = {}
		function frame:RegisterEvent(event, handler) handlers[event] = handler end
		function frame:UnregisterEvent(event) handlers[event] = nil end
		ns.oUF.Private = { GameVersion = { Forever = true } }
		assert(loadfile("UnitFrames/Libs/oUF/elements/health.lua"))("UnitFrames", ns)
		assert.is_true(ns.oUF.elements.Health.enable(frame, "player"))
		ns.oUF.elements.Health.update(frame, "OnShow", "player")

		colors = 0
		local row = frame.uf:GetRow("health")
		for _, method in ipairs({ "SetColor", "ClearColor" }) do
			local original = row[method]
			row[method] = function(...)
				colors = colors + 1
				return original(...)
			end
		end
		predictions = 0
	end)

	after_each(function()
		for name, value in pairs(saved) do _G[name] = value end
	end)

	local function Fire(event) handlers[event](frame, event, "player") end
	local function Update(event) ns.oUF.elements.Health.update(frame, event, "player") end
	local function RunFrame() ns.FrameQueue.driver:RunScript("OnUpdate", 0.016) end
	local function Shown(bar) return bar:GetValue().secretValue end
	local function Color()
		return { unpack(frame.Health.__state.color, 1, 3) }
	end

	it("runs one update and one prediction for a burst of value events", function()
		local updates = 0
		frame.Health.PostUpdate = function() updates = updates + 1 end
		unit.health, unit.heal, unit.absorb, unit.healAbsorb = 400, 150, 300, 80
		for _ = 1, 3 do
			for _, event in ipairs(VALUE_EVENTS) do Fire(event) end
		end
		assert.equals(0, predictions)
		assert.equals(600, Shown(frame.Health), "nothing is written before the rendered frame")
		RunFrame()
		assert.equals(1, updates)
		assert.equals(1, predictions)
		assert.equals(400, Shown(frame.Health))
		assert.equals(150, Shown(frame.Health.HealingAll))
		assert.equals(300, Shown(frame.Health.DamageAbsorb))
		assert.equals(80, Shown(frame.Health.HealAbsorb))
		assert.equals(1000, select(2, frame.Health:GetMinMaxValues()).secretValue)
		RunFrame()
		assert.equals(1, updates, "an idle frame does nothing")
		Fire("UNIT_HEALTH")
		RunFrame()
		assert.equals(2, updates)
	end)

	it("updates at once for a new unit, a shown frame and the end of a loading screen", function()
		for index, event in ipairs({ "OnAttributeChanged", "RefreshUnit", "GROUP_ROSTER_UPDATE", "OnShow",
			"PLAYER_ENTERING_WORLD", "UnitFramesRefresh", "UNIT_CONNECTION", "ForceUpdate" }) do
			Fire("UNIT_HEALTH")
			unit.health = 500 + index
			colors = 0
			Update(event)
			assert.equals(500 + index, Shown(frame.Health), event)
			assert.equals(1, colors, event)
			RunFrame()
			assert.equals(index, predictions, event .. " also covers the waiting update")
		end
	end)

	it("ignores another unit's events and drops the update of a row switched off", function()
		handlers.UNIT_HEALTH(frame, "UNIT_HEALTH", "party1")
		RunFrame()
		assert.equals(0, predictions)
		Fire("UNIT_HEALTH")
		ns.Config:SetUnitValue("player", "health.enabled", false)
		assert.has_no_error(RunFrame)
		assert.equals(0, predictions)
	end)

	it("fills an offline unit's bar at once", function()
		unit.connected = false
		Fire("UNIT_CONNECTION")
		assert.equals(1000, Shown(frame.Health))
		assert.equals(1, colors)
	end)

	it("recolours for class, reaction and connection, not for health", function()
		for _, mode in ipairs({ "class", "theme" }) do
			ns.Config:SetUnitValue("player", "health.colorMode", mode)
			colors = 0
			for _, event in ipairs(VALUE_EVENTS) do Fire(event) end
			RunFrame()
			assert.equals(0, colors, mode)
		end
		ns.Config:SetUnitValue("player", "health.colorMode", "class")
		local theme = ns.Config:GetTheme().colors
		unit.reaction = 2
		Fire("UNIT_FACTION")
		assert.same({ unpack(theme.hostile, 1, 3) }, Color())
		unit.reaction, unit.connected = nil, false
		Fire("UNIT_CONNECTION")
		assert.same({ unpack(theme.disconnected, 1, 3) }, Color())
	end)

	it("recolours once per rendered frame in gradient mode", function()
		ns.Config:SetUnitValue("player", "health.colorMode", "gradient")
		colors = 0
		for _, event in ipairs(VALUE_EVENTS) do Fire(event) end
		assert.equals(0, colors)
		RunFrame()
		assert.equals(1, colors)
	end)

	it("recolours when the class arrives with the unit's name, in class mode only", function()
		local element = ns.oUF.elements.UF_HealthColor
		assert.is_true(frame:IsElementEnabled("UF_HealthColor"))
		assert.is_true(element.enable(frame, "player"))
		unit.class = nil
		Update("OnShow")
		assert.same({ 0.5, 0.5, 0.5 }, Color())
		unit.class = "MAGE"
		Fire("UNIT_NAME_UPDATE")
		assert.same({ ns.Colors.Class("MAGE") }, Color())
		colors = 0
		element.update(frame, "OnShow", "player")
		assert.equals(0, colors, "the Health element colours on a full update")
		element.disable(frame)
		assert.is_nil(handlers.UNIT_NAME_UPDATE)
		ns.Config:SetUnitValue("player", "health.colorMode", "gradient")
		assert.is_false(frame:IsElementEnabled("UF_HealthColor"))
	end)
end)
