local Helpers = require("helpers")
local Mock = Helpers.Mock

-- UNIT-105: raid5 becomes another player when a member with a lower raid
-- number leaves. The cell keeps its token, so the containers must be told.
describe("ClickGrid auras after a roster change #auras", function()
	local UF, CG, member, button

	-- `count` members beside the player: raid2 on, all new players.
	local function SetRaid(count)
		local members = {}
		for index = 1, count do
			members[index] = { name = "Member" .. index, class = "PRIEST", isPlayer = true }
		end
		Mock.State.SetGroup({ raid = true, members = members })
	end

	-- What oUF's updateRaid does for these elements once the GUID differs.
	local function FullUpdate()
		for _, name in ipairs({ "UFCG_Slots", "UFCG_DispelGlow" }) do
			UF.oUF.elements[name].update(member, "GROUP_ROSTER_UPDATE", member.__unit)
		end
	end

	local function Updates()
		return button.slots.container.__state.updates, button.status.dispelContainer.__state.updates
	end

	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		Helpers.LoadAuraButtons()
		SetRaid(5)
		Helpers.BuildRaid()
		CG.Config:Set("slots.slot1.spell", "139")
		CG.Config:Set("slots.slot1.enabled", true)
		CG.Config:Set("indicators.dispel", true)
		local header = CG.headers.group1
		header:Assign(1, "raid5")
		member = header:GetAttribute("child1").Member
		button = CG:GetGridButton(member)
		Mock.State.AddAura("raid5", { name = "Renew", spellId = 139, sourceUnit = "player" })
		Mock.State.AddAura("raid5", { name = "Hex", spellId = 1, isHarmful = true, isRaid = true, dispelName = "Curse" })
		FullUpdate()
	end)

	it("clears the old player's fixed slot and dispel glow when raid5 is another player", function()
		local slot, dispel = button.slots.buttons[1], button.status.dispelSlot
		assert.is_true(slot:HasAuraInstance())
		assert.is_true(dispel:HasAuraInstance())

		Mock.inCombat = true
		SetRaid(4)
		local slots, glow = Updates()
		FullUpdate()
		Mock.inCombat = false

		assert.equals("raid5", button.slots.container:GetUnit())
		assert.equals("raid5", button.status.dispelContainer:GetUnit())
		local slotsAfter, glowAfter = Updates()
		assert.equals(slots + 1, slotsAfter)
		assert.equals(glow + 1, glowAfter)
		assert.is_false(slot:HasAuraInstance())
		assert.is_false(dispel:HasAuraInstance())
	end)

	it("does no full refresh on health, power and aura events", function()
		local registered = {}
		local register = member.RegisterEvent
		member.RegisterEvent = function(self, event, ...)
			registered[#registered + 1] = event
			return register(self, event, ...)
		end
		for _, name in ipairs({ "UFCG_Slots", "UFCG_DispelGlow" }) do
			assert.is_true(UF.oUF.elements[name].enable(member, "raid5"))
		end
		assert.same({}, registered, "only oUF's full updates run these elements")

		local slots, glow = Updates()
		Mock.State.SetHealth("raid5", 50, 100)
		Mock.State.SetPower("raid5", 20, 100)
		Mock.State.AddAura("raid5", { name = "Renew", spellId = 139, sourceUnit = "player" })
		local slotsAfter, glowAfter = Updates()
		assert.equals(slots, slotsAfter)
		assert.equals(glow, glowAfter)
	end)
end)
