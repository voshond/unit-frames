local Helpers = require("helpers")
local Mock = Helpers.Mock

local CHAINS = {
	{ unit = "targettarget", owner = "target", changed = "PLAYER_TARGET_CHANGED" },
	{ unit = "focustarget", owner = "focus", changed = "PLAYER_FOCUS_CHANGED" },
}

describe("Target of target and focus target", function()
	local ns
	before_each(function()
		ns = Helpers.LoadAddon(true, true)
	end)

	-- Full updates of the frame since the last call.
	local function Updates(frame)
		local events = {}
		for _, call in ipairs(frame.calls) do
			events[#events + 1] = call:match("^UpdateAllElements (.+)$")
		end
		wipe(frame.calls)
		return events
	end

	it("updates at once when the target or the focus gets a new target", function()
		for _, chain in ipairs(CHAINS) do
			local frame = ns.Units.frames[chain.unit]
			Updates(frame)
			Mock.FireEvent("UNIT_TARGET", chain.owner)
			assert.same({ "UNIT_TARGET" }, Updates(frame), chain.unit)
			Mock.FireEvent(chain.changed)
			assert.same({ chain.changed }, Updates(frame), chain.unit)
		end
	end)

	it("leaves the other chain and other units' targets alone", function()
		local targetTarget, focusTarget = ns.Units.frames.targettarget, ns.Units.frames.focustarget
		Updates(targetTarget)
		Updates(focusTarget)
		Mock.FireEvent("UNIT_TARGET", "target")
		assert.same({}, Updates(focusTarget))
		Updates(targetTarget)
		Mock.FireEvent("UNIT_TARGET", "player")
		assert.same({}, Updates(targetTarget))
		assert.same({}, Updates(focusTarget))
	end)

	it("reads health, power and texts at the live interval, without a full update", function()
		assert.equals(0.1, ns.TargetFollow.LIVE_SECONDS)
		for _, chain in ipairs(CHAINS) do
			local frame = ns.Units.frames[chain.unit]
			local live = {}
			for _, name in ipairs({ "Health", "Power" }) do
				frame[name].ForceUpdate = function() live[#live + 1] = name end
			end
			frame.UpdateTags = function() live[#live + 1] = "texts" end
			Updates(frame)
			local pulse = ns.TargetFollow.pulses[chain.unit]
			assert.equals(frame, pulse:GetParent(), "it stops with the frame")
			pulse:RunScript("OnUpdate", 0.06)
			assert.same({}, live)
			pulse:RunScript("OnUpdate", 0.06)
			assert.same({ "Health", "Power", "texts" }, live, chain.unit)
			assert.same({}, Updates(frame))
			Mock.State.RemoveUnit(chain.unit)
			pulse:RunScript("OnUpdate", 0.2)
			assert.equals(3, #live, "a unit that is gone has nothing to read")
		end
	end)

	it("hides at once without a target and shows at once with one", function()
		for _, chain in ipairs(CHAINS) do
			local frame = ns.Units.frames[chain.unit]
			Mock.State.RemoveUnit(chain.unit)
			Updates(frame)
			Mock.FireEvent("UNIT_TARGET", chain.owner)
			assert.is_false(frame:IsShown(), chain.unit)
			assert.same({}, Updates(frame), "an absent unit has nothing to update")
			Mock.State.SetUnit(chain.unit, { name = "Arthas" })
			Mock.FireEvent("UNIT_TARGET", chain.owner)
			assert.is_true(frame:IsShown(), chain.unit)
			assert.equals(1, frame:GetAlpha())
		end
	end)

	it("turns transparent in combat, where only the unit watch may hide it", function()
		local frame = ns.Units.frames.targettarget
		Mock.inCombat = true
		Mock.State.RemoveUnit("targettarget")
		Mock.FireEvent("UNIT_TARGET", "target")
		assert.same({}, Mock.blockedCalls)
		assert.is_true(frame:IsShown())
		assert.equals(0, frame:GetAlpha())
		-- A range result must not bring it back.
		frame.uf:SetRangeState(true, false)
		assert.equals(0, frame:GetAlpha())
		Mock.State.SetUnit("targettarget", { name = "Arthas" })
		Updates(frame)
		Mock.FireEvent("UNIT_TARGET", "target")
		assert.equals(1, frame:GetAlpha())
		assert.same({ "UNIT_TARGET" }, Updates(frame))
	end)

	it("becomes opaque again with oUF's next full update when no event came", function()
		local frame = ns.Units.frames.targettarget
		Mock.inCombat = true
		Mock.State.RemoveUnit("targettarget")
		Mock.FireEvent("UNIT_TARGET", "target")
		assert.equals(0, frame:GetAlpha())
		frame:PreUpdate("OnUpdate") -- oUF calls it for an existing unit only
		assert.equals(1, frame:GetAlpha())
	end)

	it("fades a 3D portrait too, which ignores the frame's opacity", function()
		ns.Config:SetUnitValue("targettarget", "portrait.enabled", true)
		ns.Config:SetUnitValue("targettarget", "portrait.mode", "3D")
		local uf = ns.Units.frames.targettarget.uf
		local alpha
		uf:GetPart("portrait").model.SetModelAlpha = function(_, value) alpha = value end
		uf:SetUnitAbsent(true)
		assert.equals(0, alpha)
		uf:SetUnitAbsent(false)
		assert.equals(1, alpha)
	end)

	it("never shows a frame the settings hide", function()
		ns.Config:SetUnitValue("targettarget", "shown", false)
		local frame = ns.Units.frames.targettarget
		assert.is_false(frame:IsShown())
		Mock.FireEvent("UNIT_TARGET", "target")
		assert.is_false(frame:IsShown())
	end)
end)
