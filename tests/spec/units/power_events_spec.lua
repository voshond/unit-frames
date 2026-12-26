local Helpers = require("helpers")
local Mock = Helpers.Mock

-- oUF's own Power element on a stub unit button: its events and updates.
local function EmbeddedPower(frame)
	local element
	local native = { Private = { unitIsUnit = function(a, b) return a == b end, unitSelectionType = function() end } }
	function native:AddElement(_, update, enable) element = { update = update, enable = enable } end
	assert(loadfile("UnitFrames/Libs/oUF/elements/power.lua"))("oUF", { oUF = native })
	-- Real widgets return nil for unset optional fields.
	rawset(frame.Power, "__strict", true)
	if frame.Power.CostPrediction then rawset(frame.Power.CostPrediction, "__strict", true) end
	local fire, events = Helpers.RecordUnitEvents(frame)
	assert.is_true(element.enable(frame, frame.__unit))
	return fire, events, element.update
end

describe("Power events", function()
	it("keep the fast event on the player and target frames", function()
		local ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		for _, unit in ipairs({ "player", "target" }) do
			local _, events = EmbeddedPower(ns.Units.frames[unit])
			assert.is_not_nil(events.UNIT_POWER_FREQUENT, unit)
			assert.is_nil(events.UNIT_POWER_UPDATE, unit)
		end
	end)

	it("follow the slow event on group cells", function()
		local _, CG = Helpers.LoadClickGrid()
		Helpers.JoinRaid({ 1 })
		CG.headers.group1:Assign(1, "raid1")
		local member = CG.headers.group1:GetAttribute("child1").Member
		local _, events = EmbeddedPower(member)
		assert.is_not_nil(events.UNIT_POWER_UPDATE)
		assert.is_nil(events.UNIT_POWER_FREQUENT)
		for _, row in ipairs(CG.definitions.pet.rows) do
			if row.key == "power" then assert.is_false(row.spec.frequentUpdates) end
		end
	end)

	it("write the colour only for a new power type, a connection change or a refresh", function()
		local ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		local frame = ns.Units.frames.player
		local fire, _, update = EmbeddedPower(frame)
		local row, colors, values = frame.uf:GetRow("power"), 0, 0
		local setColor, setValue = row.SetColor, frame.Power.SetValue
		row.SetColor = function(...) colors = colors + 1; return setColor(...) end
		frame.Power.SetValue = function(...) values = values + 1; return setValue(...) end
		for _ = 1, 50 do
			fire("UNIT_POWER_FREQUENT", "player", "MANA")
			fire("UNIT_MAXPOWER", "player", "MANA")
		end
		assert.equals(100, values)
		assert.equals(0, colors)
		fire("UNIT_DISPLAYPOWER", "player")
		assert.equals(1, colors)
		fire("UNIT_CONNECTION", "player", true)
		assert.equals(2, colors)
		update(frame, "UnitFramesRefresh", "player")
		assert.equals(3, colors)
	end)
end)
