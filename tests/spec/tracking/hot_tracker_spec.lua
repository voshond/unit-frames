local Helpers = require("helpers")
local Mock = Helpers.Mock

local RENEW, RENEW_RANK_2, REJUVENATION, REGROWTH, RIPTIDE = 139, 6074, 774, 8936, 408521

describe("Heal over time tracker #hots", function()
	local ns, tracker, class, names, changes, casts

	before_each(function()
		ns = Helpers.LoadAddon(true)
		Mock.InstallUI()
		tracker, class, casts = ns.HotTracker, "PRIEST", 0
		names = { player = { "Mendwell", "Dawn" }, party1 = { "Tankard", "Stone" }, party2 = { "Pyra" } }
		Mock.groupSize, Mock.inParty = 3, true
		_G.UnitClass = function() return class, class, 5 end
		_G.UnitExists = function(unit) return names[unit] ~= nil end
		_G.UnitIsPlayer = function(unit) return names[unit] ~= nil and not names[unit].npc end
		_G.UnitName = function(unit)
			local name = names[unit]
			if not name then return nil end
			if name.secret then return Mock.Secret(name[1]), Mock.Secret(name[2] or "") end
			return name[1], name[2]
		end
		changes = {}
		ns.Events.RegisterCallback(changes, "HotsChanged", function(_, key) changes[#changes + 1] = key or "all" end)
		tracker:Acquire("spec")
	end)

	after_each(function() ns.Events.UnregisterCallback(changes, "HotsChanged") end)

	local function Send(spellID, target)
		casts = casts + 1
		Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", target, "cast-" .. casts, spellID)
		return "cast-" .. casts
	end
	local function Cast(spellID, target)
		Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", Send(spellID, target), spellID)
	end
	local function Advance(seconds)
		Mock.time = Mock.time + seconds
		tracker.driver:RunScript("OnUpdate", seconds)
	end
	local function Left(unit, root) return tracker:Remaining(tracker:KeyFor(unit), root) end
	local function Near(expected, actual) assert.is_true(math.abs(expected - actual) < 0.01, expected .. " ~= " .. actual) end

	it("lists the class's heals, the longest first, and stays off for other classes", function()
		class = "DRUID"
		local families = tracker:Families()
		assert.same({ REGROWTH, REJUVENATION }, { families[1].root, families[2].root })
		assert.is_true(families[2].ids[1058])
		class = "SHAMAN"
		assert.equals(RIPTIDE, tracker:Families()[1].root)
		tracker:Release("spec")
		class = "WARRIOR"
		tracker:Acquire("spec")
		assert.is_false(tracker:IsActive())
	end)

	it("counts a heal down with each tick and drops it after the last", function()
		Cast(RENEW, "Tankard")
		assert.equals(45, Left("party1", RENEW))
		assert.equals(0, Left("player", RENEW))
		for tick = 1, 5 do
			Advance(2.9)
			assert.equals(45 - (tick - 1) * 9, Left("party1", RENEW))
			Advance(0.1)
			assert.equals(45 - tick * 9, Left("party1", RENEW))
		end
		assert.is_nil(next(tracker.hots))
		assert.is_nil(tracker.driver:GetScript("OnUpdate"))
		assert.equals(6, #changes, "the cast and every tick")
	end)

	it("replaces the old heal on a recast of any rank and keeps other members' heals", function()
		Cast(RENEW, "Tankard"); Cast(RENEW, "Pyra")
		Advance(6)
		Cast(RENEW_RANK_2, "Tankard")
		assert.equals(75, Left("party1", RENEW))
		assert.equals(27, Left("party2", RENEW))
	end)

	it("keeps two heals of a druid apart", function()
		class = "DRUID"
		Cast(REGROWTH, "Pyra"); Cast(REJUVENATION, "Pyra")
		assert.equals(91, Left("party2", REGROWTH))
		assert.equals(32, Left("party2", REJUVENATION))
	end)

	it("matches a target named with or without its surname", function()
		for _, target in ipairs({ "Tankard", "Tankard Stone", "Tankard-Stone" }) do
			Cast(RENEW, target)
			assert.equals(45, Left("party1", RENEW), target)
			Advance(15)
		end
	end)

	it("shows nothing for a secret, unknown or shared name", function()
		Cast(RENEW, Mock.Secret("Tankard")); Cast(RENEW, "Stranger"); Cast(RENEW, "")
		assert.is_nil(next(tracker.hots))
		names.party2 = { "Tankard", "Iron" }
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		Cast(RENEW, "Tankard")
		assert.is_nil(next(tracker.hots))
		Cast(RENEW, "Tankard Iron")
		assert.equals(45, Left("party2", RENEW))
		assert.equals(0, Left("party1", RENEW))
	end)

	it("keeps the names learned outside combat while the client hides them", function()
		names.party1.secret = true
		Cast(RENEW, "Tankard")
		assert.equals(45, Left("party1", RENEW))
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		assert.is_nil(tracker:KeyFor("party1"), "the token may be another member now")
	end)

	it("knows a friendly stranger from the target, but no NPC", function()
		names.target = { "Stranger" }
		Cast(RENEW, "Stranger")
		assert.equals(45, Left("target", RENEW))
		names.target = { "Guard", npc = true }
		assert.is_nil(tracker:KeyFor("target"))
	end)

	it("starts nothing for a cast that failed", function()
		Send(RENEW, "Tankard")
		assert.equals(0, Left("party1", RENEW))
		Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "another cast", RENEW)
		assert.equals(0, Left("party1", RENEW))
	end)

	describe("tick size", function()
		local function Tooltip(text) Mock.spells[RENEW] = { name = "Renew", description = text } end

		local function ReadAndDescribe()
			tracker:ReadHealingPower()
			return tracker:Describe(RENEW)
		end

		it("adds healing power by the rank's coefficient and keeps the last plain reading", function()
			Mock.healingPower = 100
			Near(29, (ReadAndDescribe()))
			Mock.healingPower = Mock.Secret(500)
			Near(29, (ReadAndDescribe()))
		end)

		it("takes the tooltip when it is higher, never both", function()
			Tooltip("Heals the target for 60 over 15 sec.")
			assert.equals(12, (tracker:Describe(RENEW)))
			Mock.healingPower = 100
			Near(29, (ReadAndDescribe()))
		end)

		it("follows a longer duration in the tooltip", function()
			Tooltip("Heals the target for 54 over 18 sec.")
			local tick, ticks = tracker:Describe(RENEW)
			assert.same({ 9, 6 }, { tick, ticks })
		end)

		it("reads the periodic part of a heal with a direct part, and no other language", function()
			assert.same({ 98, 21 }, { ns.HotTracker.ParseTooltip("Heals a friendly target for 84 to 98 and another 98 over 21 sec.") })
			assert.same({ 1064, 21 }, { ns.HotTracker.ParseTooltip("Heals a friendly target for 1,003 to 1,119 and another 1,064 over 21 sec.") })
			assert.is_nil((ns.HotTracker.ParseTooltip("Heilt das Ziel 15 Sek. lang um insgesamt 45.")))
			assert.is_nil((ns.HotTracker.ParseTooltip(nil)))
		end)
	end)

	it("stops listening with its last owner", function()
		Cast(RENEW, "Tankard")
		tracker:Release("spec")
		assert.is_nil(next(tracker.hots))
		Cast(RENEW, "Tankard")
		assert.is_nil(next(tracker.hots))
	end)
end)
