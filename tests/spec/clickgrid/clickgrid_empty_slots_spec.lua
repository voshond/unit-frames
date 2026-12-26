local Helpers = require("helpers")
local Mock = Helpers.Mock

local RENEW = 139

-- The container and each slot are made with the first marker that needs them,
-- so a marker without a spell has no native slot, or a switched-off one.
describe("ClickGrid buff markers without a spell #buffs #perf", function()
	local UF, CG, slots

	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		Helpers.LoadAuraButtons()
	end)

	after_each(function()
		if slots then slots:Release() end
		slots = nil
	end)

	local function New(config)
		slots = CG.Slots:New(UIParent, config or {})
		slots:SetUnit("party1")
		return slots
	end

	local function Native(container, key)
		local native = container and container.__state.slots
		return native and native[key]
	end

	local function EnabledSlots(container)
		local enabled = {}
		for i = 1, 3 do
			local slot = Native(container, "slot" .. i)
			enabled[i] = slot ~= nil and slot.enabled
		end
		return enabled
	end

	-- The unit events the client registers for a container's slots
	-- (CustomAuraContainerPrivateMixin:GetDynamicUnitEvents): the mock keeps
	-- the slots' state but registers no events. Blizzard's own function adds
	-- the ones an ID filter needs.
	local function UnitEvents(container)
		local events, unit = {}, container and container:GetUnit()
		for i = 1, 3 do
			local slot = Native(container, "slot" .. i)
			if slot and slot.enabled then
				AuraContainerUtil.AddUnitEventRegistration(events, "UNIT_AURA", unit)
				AuraContainerUtil.AppendCandidateFilterUnitEvents(events,
					slot.candidateFilters or slot.options.candidateFilters, unit)
			end
		end
		return events
	end

	it("makes no container for a member without markers", function()
		local member = CG:GetGridButton(CG.headers.party:GetAttribute("child1").Member).slots
		assert.is_nil(member.container)
	end)

	it("enables only slots that are on and have a valid spell", function()
		New({ slot1 = { enabled = true, spell = "139" }, slot2 = { enabled = false, spell = "139" },
			slot3 = { enabled = true, spell = "" } })
		assert.same({ true, false, false }, EnabledSlots(slots.container))
		slots:Apply({ slot1 = { enabled = true, spell = "invalid" }, slot2 = { enabled = true, spell = "139" } })
		assert.same({ false, true, false }, EnabledSlots(slots.container))
		assert.equals(1, #slots.errors)
	end)

	it("listens to no unit event with all three slots empty", function()
		New()
		assert.same({}, UnitEvents(slots.container))
		slots:Apply({ slot2 = { enabled = true, spell = "139" } })
		assert.same({ UNIT_AURA = { party1 = true }, UNIT_FLAGS = { player = true, party1 = true },
			UNIT_FACTION = { player = true, party1 = true } }, UnitEvents(slots.container))
		slots:Apply({ slot2 = { enabled = true, spell = "" } })
		assert.same({}, UnitEvents(slots.container))
	end)

	it("shows a spell set outside combat at once", function()
		Mock.State.AddAura("party1", { name = "Renew", spellId = RENEW, sourceUnit = "player" })
		New()
		assert.is_nil(slots.container)
		slots:Apply({ slot1 = { enabled = true, spell = "139" } })
		assert.is_true(slots.buttons[1]:HasAuraInstance())
		assert.is_true(slots.candidates.slot1[RENEW])
	end)

	it("switches a live member's slot on and off with its setting", function()
		local member = CG:GetGridButton(CG.headers.party:GetAttribute("child1").Member).slots
		CG.Config:Set("slots.slot1.spell", "139")
		assert.same({ false, false, false }, EnabledSlots(member.container))
		CG.Config:Set("slots.slot1.enabled", true)
		assert.same({ true, false, false }, EnabledSlots(member.container))
		CG.Config:Set("slots.slot1.enabled", false)
		assert.same({ false, false, false }, EnabledSlots(member.container))
	end)

	it("leaves no icon behind on a slot that is switched off or emptied", function()
		Mock.State.AddAura("party1", { name = "Renew", spellId = RENEW, sourceUnit = "player" })
		for _, off in ipairs({ { enabled = false, spell = "139" }, { enabled = true, spell = "" } }) do
			New({ slot1 = { enabled = true, spell = "139" } })
			assert.is_true(slots.buttons[1]:HasAuraInstance())
			slots:Apply({ slot1 = off })
			assert.is_false(slots.buttons[1]:HasAuraInstance())
			slots:Release()
		end
		slots = nil
	end)

	it("writes the native state only when it changes", function()
		New({ slot1 = { enabled = true, spell = "139" } })
		local calls, set = 0, slots.container.SetAuraSlotEnabled
		slots.container.SetAuraSlotEnabled = function(...)
			calls = calls + 1
			return set(...)
		end
		slots:Apply(UF.Util.Copy(slots.config))
		slots:Apply({ slot1 = { enabled = true, spell = "774", size = 20 } })
		assert.equals(0, calls)
		slots:Apply({ slot1 = { enabled = false, spell = "774" } })
		assert.equals(1, calls)
	end)
end)
