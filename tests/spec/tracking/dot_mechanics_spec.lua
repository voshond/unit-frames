local Helpers = require("helpers")
local Mock = Helpers.Mock

-- DoesItDie's special mechanics, on the Forever spell IDs they use.
local LACERATE, HUNTER_LACERATE, SCORPID_POISON = 414644, 24118, 24583
local GARROTE, HEMORRHAGE = 703, 16511
local PLACE_TRAP, IMMOLATION_TRAP, NATURES_GRASP, ROOTS = 13795, 13797, 16689, 339
local MIND_FLAY = 15407

describe("DoT tracker mechanics #dots", function()
	local ns, tracker, log, casts

	-- family, school, total damage, duration and tick interval in seconds
	local function Define(id, family, school, total, duration, period)
		ns.DotCatalog.spells[id] = { family = family, school = school, basePoints = total / (duration / period),
			durationMs = duration * 1000, maxDurationMs = duration * 1000, durationPerResourceMs = 0,
			pointsPerResource = 0, periodMs = period * 1000 }
		Mock.spells[id] = { name = "Spell " .. id, description = "" }
	end

	before_each(function()
		ns = Helpers.LoadAddon(true)
		Mock.InstallUI()
		tracker = ns.DotTracker
		Define(LACERATE, LACERATE, 1, 50, 15, 3)
		Define(HUNTER_LACERATE, HUNTER_LACERATE, 1, 70, 21, 3)
		Define(SCORPID_POISON, SCORPID_POISON, 8, 10, 10, 2)
		Define(GARROTE, GARROTE, 1, 60, 18, 3)
		Mock.spells[HEMORRHAGE] = { name = "Hemorrhage", description = "" }
		Define(IMMOLATION_TRAP, IMMOLATION_TRAP, 4, 105, 15, 3)
		Define(ROOTS, ROOTS, 8, 20, 12, 3)
		Mock.spells[PLACE_TRAP] = { name = "Immolation Trap", description = "" }
		Mock.spells[NATURES_GRASP] = { name = "Nature's Grasp", description = "" }
		Define(MIND_FLAY, MIND_FLAY, 32, 63, 3, 1)
		ns.DotCatalog.spells[MIND_FLAY].channel = true
		Mock.guids.target = "mob"
		log, casts = {}, 0
		tracker:SetTrace(function(message) log[#log + 1] = string.format("%.2f %s", Mock.time, message) end)
		tracker:Acquire("spec")
	end)

	local function Learn(tickKey, perTick) tracker.ticks[tickKey] = perTick end
	local function Cast(id, unit)
		casts = casts + 1
		local guid = "cast-" .. casts
		unit = unit or "player"
		if unit == "player" then Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", guid, id) end
		Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", unit, guid, id)
	end
	local function Hit(amount, school, flag, unit)
		Mock.FireEvent("UNIT_COMBAT", unit or "target", "WOUND", flag or "", amount, school or 1)
	end
	local function Avoid(action, school, unit) Mock.FireEvent("UNIT_COMBAT", unit or "target", action, "", 0, school or 1) end
	local function Advance(seconds)
		Mock.time = Mock.time + seconds
		tracker.driver:RunScript("OnUpdate", seconds)
	end
	local function Marker(key)
		local damage, count = tracker:Breakdown(key or tracker:KeyFor("target"), "off")
		return damage .. " dmg from " .. count .. " DoT(s)"
	end

	describe("stacking Lacerate", function()
		it("adds a stack on the running tick rhythm and scales its ticks", function()
			Learn(LACERATE, 10); Cast(LACERATE)
			assert.equals("50 dmg from 1 DoT(s)", Marker())
			Advance(3); Hit(10)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			Advance(1); Cast(LACERATE)
			assert.equals("100 dmg from 1 DoT(s)", Marker())
			Advance(2); Hit(20)
			assert.equals("80 dmg from 1 DoT(s)", Marker())
			assert.equals(10, tracker.ticks[LACERATE])
		end)

		it("caps at five stacks", function()
			Learn(LACERATE, 10)
			for _ = 1, 7 do Cast(LACERATE); Advance(0.5) end
			assert.equals(5, tracker.dots.mob[LACERATE].stacks)
		end)

		it("puts the earlier stack back when a new one is dodged", function()
			Learn(LACERATE, 10); Cast(LACERATE); Advance(3); Hit(10); Advance(1)
			Cast(LACERATE); Advance(0.05); Avoid("DODGE")
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			assert.is_nil(tracker.dots.mob[LACERATE].stacks)
		end)

		it("refreshes the hunter's Lacerate instead of stacking it", function()
			Learn(HUNTER_LACERATE, 10); Cast(HUNTER_LACERATE); Advance(1); Cast(HUNTER_LACERATE)
			assert.is_nil(tracker.dots.mob[HUNTER_LACERATE].stacks)
			assert.equals("70 dmg from 1 DoT(s)", Marker())
		end)
	end)

	describe("the pet's Scorpid Poison", function()
		it("lands on the pet's target and stacks, without being in the player's spellbook", function()
			Mock.unknownSpells[SCORPID_POISON] = true
			Mock.guids.pettarget = "mob"
			Learn(SCORPID_POISON, 2); Cast(SCORPID_POISON, "pet")
			assert.equals("10 dmg from 1 DoT(s)", Marker())
			Advance(2); Hit(2, 8)
			Advance(0.5); Cast(SCORPID_POISON, "pet")
			assert.equals(2, tracker.dots.mob[SCORPID_POISON].stacks)
			Advance(1.5); Hit(4, 8)
			assert.equals("16 dmg from 1 DoT(s)", Marker())
		end)

		it("goes on the pet's own target, not the player's", function()
			Mock.guids.pettarget = "other"
			Learn(SCORPID_POISON, 2); Cast(SCORPID_POISON, "pet")
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.equals("10 dmg from 1 DoT(s)", Marker("other"))
		end)

		it("skips the pet's target while its GUID is secret", function()
			Mock.guids.pettarget = Mock.Secret("Creature-0-1")
			Learn(SCORPID_POISON, 2); Cast(SCORPID_POISON, "pet")
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("still ignores spells the player does not know", function()
			Mock.unknownSpells[LACERATE] = true
			Cast(LACERATE)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)
	end)

	describe("Hemorrhage", function()
		it("raises Garrote's ticks inside its window and learns the plain tick", function()
			Learn(GARROTE, 10); Cast(GARROTE)
			assert.equals("60 dmg from 1 DoT(s)", Marker())
			Advance(1); Cast(HEMORRHAGE)
			-- ticks at 3 to 15 s land inside its 15 s, the one at 18 s does not
			assert.equals("68 dmg from 1 DoT(s)", Marker())
			Advance(2); Hit(12)
			assert.equals(10.4, tracker.ticks[GARROTE])
			Advance(15); Hit(10)
			assert.equals("0 dmg from 1 DoT(s)", Marker())
			assert.is_nil(tracker.amps.mob)
			Advance(1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("drops a dodged Hemorrhage", function()
			Learn(GARROTE, 10); Cast(GARROTE); Advance(1)
			Cast(HEMORRHAGE); Advance(0.05); Avoid("DODGE")
			assert.equals("60 dmg from 1 DoT(s)", Marker())
		end)

		it("keeps a landed Hemorrhage through a later dodge", function()
			Learn(GARROTE, 10); Cast(GARROTE); Advance(1)
			Cast(HEMORRHAGE); Advance(0.05); Hit(145); Advance(0.1); Avoid("DODGE")
			assert.equals("68 dmg from 1 DoT(s)", Marker())
		end)
	end)

	describe("count crits", function()
		local function WithCrits() return tracker:Breakdown(tracker:KeyFor("target"), "off", nil, true) .. " dmg" end

		before_each(function()
			_G.GetCritChance = function() return 10 end
			_G.GetSpellCritChance = function() return 20 end
		end)

		after_each(function()
			_G.GetCritChance, _G.GetSpellCritChance = nil, nil
		end)

		it("leaves crits out unless asked, then starts from the sheet's crit chance", function()
			Learn(GARROTE, 10); Learn(SCORPID_POISON, 2); Mock.guids.pettarget = "mob"
			Cast(GARROTE)
			assert.equals("60 dmg from 1 DoT(s)", Marker())
			assert.equals("66 dmg", WithCrits())
			Cast(SCORPID_POISON, "pet")
			-- Physical crits double (60 x 1.1), spells add half (10 x 1.1)
			assert.equals("77 dmg", WithCrits())
		end)

		it("moves toward the crits its ticks show, saved account-wide", function()
			Learn(GARROTE, 10); Cast(GARROTE); Advance(3); Hit(20, 1, "CRITICAL")
			assert.same({ ticks = 1, crits = 1 }, UnitFramesDB.global.dotCrits[GARROTE])
			-- (1 crit + 10 x 0.1) over 11 ticks: 50 x 1.18
			assert.equals("59 dmg", WithCrits())
			Advance(3); Hit(10)
			assert.same({ ticks = 2, crits = 1 }, tracker.crits[GARROTE])
		end)

		it("counts the crit flag of a hidden tick and keeps the last plain sheet reading", function()
			Learn(GARROTE, 10); Cast(GARROTE)
			assert.equals("66 dmg", WithCrits())
			_G.GetCritChance = function() return Mock.Secret(90) end
			assert.equals("66 dmg", WithCrits())
			Advance(3); Hit(Mock.Secret(20), 1, "CRITICAL")
			assert.same({ ticks = 1, crits = 1 }, tracker.crits[GARROTE])
		end)

		it("forgets crit rates with the learned tick sizes", function()
			Learn(GARROTE, 10); Cast(GARROTE); Advance(3); Hit(10)
			tracker:ResetLearned()
			assert.same({}, tracker.crits)
		end)
	end)

	describe("armed DoTs", function()
		local function MeleeOnPlayer() Mock.FireEvent("UNIT_COMBAT", "player", "WOUND", "", 30, 1) end

		it("puts Immolation Trap on the mob whose Fire tick sets it off", function()
			Cast(PLACE_TRAP)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			Advance(10); Hit(21, 4)
			assert.equals("84 dmg from 1 DoT(s)", Marker())
			assert.is_nil(tracker.armed)
			Advance(3); Hit(21, 4)
			assert.equals("63 dmg from 1 DoT(s)", Marker())
		end)

		it("springs only on a Fire hit of the learned size", function()
			Learn(IMMOLATION_TRAP, 21); Cast(PLACE_TRAP); Advance(5)
			Hit(60, 4); Hit(21, 8)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			Hit(22, 4)
			assert.equals("88 dmg from 1 DoT(s)", Marker())
		end)

		it("forgets a trap nobody walked into", function()
			Cast(PLACE_TRAP); Advance(61); Hit(21, 4)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.is_nil(tracker.armed)
		end)

		it("confirms Nature's Grasp on a Nature tick one interval after a melee hit on the player", function()
			Cast(NATURES_GRASP); Advance(2)
			Hit(5, 8)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			MeleeOnPlayer(); Advance(3); Hit(5, 8)
			assert.equals("15 dmg from 1 DoT(s)", Marker())
			assert.is_true(Mock.registeredEvents.UNIT_COMBAT)
		end)

		it("drops Nature's Grasp when its roots never tick", function()
			Cast(NATURES_GRASP); MeleeOnPlayer(); Advance(4.5); Hit(5, 8)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.is_nil(tracker.armed)
		end)
	end)

	describe("channels", function()
		local function Channel(event, guid) Mock.FireEvent(event, "player", guid or "", MIND_FLAY) end
		local function Casts()
			local count = 0
			for _, line in ipairs(log) do
				if line:find("CAST Spell " .. MIND_FLAY, 1, true) then count = count + 1 end
			end
			return count
		end
		local function Start()
			Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "flay", MIND_FLAY)
			Channel("UNIT_SPELLCAST_CHANNEL_START", "flay")
			Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "flay", MIND_FLAY)
		end

		it("counts a channel once, whichever of its start and success comes first", function()
			Learn(MIND_FLAY, 21); Start()
			assert.equals(1, Casts())
			assert.equals("63 dmg from 1 DoT(s)", Marker())
			Cast(MIND_FLAY); Channel("UNIT_SPELLCAST_CHANNEL_START", "cast-" .. casts)
			assert.equals(2, Casts())
		end)

		it("keeps the last tick when the channel ends on time", function()
			Learn(MIND_FLAY, 21); Start()
			for _ = 1, 2 do Advance(1); Hit(21, 32) end
			Advance(0.95); Channel("UNIT_SPELLCAST_CHANNEL_STOP", "flay")
			assert.equals("21 dmg from 1 DoT(s)", Marker())
			Advance(0.1); Hit(21, 32)
			assert.equals("0 dmg from 1 DoT(s)", Marker())
		end)

		it("stops counting ticks after a cancel or interrupt", function()
			Learn(MIND_FLAY, 21); Start(); Advance(1); Hit(21, 32)
			Advance(0.5); Channel("UNIT_SPELLCAST_CHANNEL_STOP", "flay")
			assert.equals("0 dmg from 1 DoT(s)", Marker())
			Advance(1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("drops a channel stopped before its first tick", function()
			Learn(MIND_FLAY, 21); Start(); Advance(0.5); Channel("UNIT_SPELLCAST_CHANNEL_STOP", "flay")
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("moves the end on pushback when the channel info is readable", function()
			Learn(MIND_FLAY, 21); Start(); Advance(1); Hit(21, 32)
			Channel("UNIT_SPELLCAST_CHANNEL_UPDATE", "flay")
			assert.equals("42 dmg from 1 DoT(s)", Marker())
			local endMS = (Mock.time + 1.1) * 1000
			_G.UnitChannelInfo = function() return "Mind Flay", "", 0, 0, endMS end
			Channel("UNIT_SPELLCAST_CHANNEL_UPDATE", "flay")
			assert.equals("21 dmg from 1 DoT(s)", Marker())
		end)
	end)
end)
