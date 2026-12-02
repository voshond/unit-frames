local Helpers = require("helpers")
local Mock = Helpers.Mock

-- Scenarios and in-game log replays ported from DoesItDie's tools/test_tracking.py.
local SPELLS = {
	[1] = { "Corruption", "Corrupts the target, causing 40 Shadow damage over 12 sec." },
	[2] = { "Rake", "Rake the target for 19 damage and an additional 39 damage over 9 sec.  Awards 1 combo point." },
	[3] = { "Claw", "Claw the enemy, causing 27 additional damage.  Awards 1 combo point." },
	[4] = { "Rip", "Finishing move that causes damage over time. 1 point : 42 damage over 12 sec. 2 points: 71 damage over 12 sec. 5 points: 138 damage over 12 sec." },
	[5] = { "Rend", "Wounds the target causing them to bleed for 45 damage over 9 sec." },
	[6] = { "Bane of Agony", "Afflicts the target with agony, causing 72 Shadow damage over 24 sec.  This damage is dealt slowly at first, and builds up as the Bane reaches its full duration." },
	[7] = { "Serpent Sting", "Stings the target, causing 10 Nature damage over 15 sec.  Only one Sting per Hunter can be active on any one target." },
}

describe("DoT tracker #dots", function()
	local ns, tracker, log, casts, waitMode, changes

	before_each(function()
		ns = Helpers.LoadAddon(true)
		Mock.InstallUI()
		tracker = ns.DotTracker
		for id, spell in pairs(SPELLS) do Mock.spells[id] = { name = spell[1], description = spell[2] } end
		local definitions = {
			[1] = { 1, 32, 40, 12, 3 }, [2] = { 2, 1, 39, 9, 3 },
			[4] = { 4, 1, 42, 12, 2 }, [5] = { 5, 1, 45, 9, 3 },
			[6] = { 980, 32, 72, 24, 2 }, [7] = { 7, 8, 10, 15, 3 },
		}
		for id, entry in pairs(definitions) do
			ns.DotCatalog.spells[id] = { family = entry[1], school = entry[2],
				basePoints = entry[3] / (entry[4] / entry[5]), durationMs = entry[4] * 1000,
				maxDurationMs = entry[4] * 1000, durationPerResourceMs = 0, pointsPerResource = 0,
				periodMs = entry[5] * 1000, projectile = id == 7 }
		end
		ns.DotCatalog.builders[2], ns.DotCatalog.builders[3], ns.DotCatalog.finishers[4] = 1, 1, true
		Mock.guids.target = "mob"
		log, casts, waitMode, changes = {}, 0, "off", {}
		tracker:SetTrace(function(message) log[#log + 1] = string.format("%.2f %s", Mock.time, message) end)
		ns.Events.RegisterCallback(changes, "DotsChanged", function(_, key) changes[#changes + 1] = key end)
		tracker:Acquire("spec")
	end)

	after_each(function()
		ns.Events.UnregisterCallback(changes, "DotsChanged")
	end)

	local function Learn(tickKey, perTick) tracker.ticks[tickKey] = perTick end
	local function Send(id)
		casts = casts + 1
		local guid = "cast-" .. casts
		Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", guid, id)
		return guid
	end
	local function Succeed(id, guid) Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", guid, id) end
	local function Cast(id) Succeed(id, Send(id)) end
	local function Target(key)
		Mock.guids.target = key
		Mock.FireEvent("PLAYER_TARGET_CHANGED")
	end
	local function Hit(amount, school, flag, unit)
		Mock.FireEvent("UNIT_COMBAT", unit or "target", "WOUND", flag or "", amount, school or 1)
	end
	local function Avoid(action, school, unit) Mock.FireEvent("UNIT_COMBAT", unit or "target", action, "", 0, school or 1) end
	local function Advance(seconds)
		Mock.time = Mock.time + seconds
		tracker.driver:RunScript("OnUpdate", seconds)
	end
	local function Marker()
		local damage, count = tracker:Breakdown(tracker:KeyFor("target"), waitMode)
		return damage .. " dmg from " .. count .. " DoT(s)"
	end
	local function MarkerOn(key) return tracker:Breakdown(key, waitMode) .. " dmg" end
	local function Logged(text)
		for _, line in ipairs(log) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end
	local function Count(text)
		local count = 0
		for _, line in ipairs(log) do
			if line:find(text, 1, true) then count = count + 1 end
		end
		return count
	end

	describe("cast outcomes", function()
		it("shows a learned DoT at once and counts down per tick", function()
			Learn(1, 10); Cast(1)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			Advance(3); Hit(10, 32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
		end)

		it("drops a resisted DoT and does not bring it back on a same-school hit", function()
			Learn(1, 10); Cast(1); Advance(0.1); Avoid("RESIST", 32)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.is_true(Logged("right after Corruption; dropped"))
			Advance(2.9); Hit(10, 32)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("keeps a landed bleed through a later dodged auto-attack, with its combo point", function()
			Learn(2, 13); Cast(2); Advance(0.05); Hit(19, 1); Advance(0.25); Avoid("DODGE")
			assert.equals("39 dmg from 1 DoT(s)", Marker())
			assert.equals(1, tracker.countedPoints)
		end)

		it("drops a parried bleed and takes its combo point back", function()
			Learn(2, 13); Cast(2); Advance(0.05); Avoid("PARRY")
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.equals(0, tracker.countedPoints)
		end)

		it("drops a DoT whose miss arrives just before the cast event, but not after an old miss", function()
			Learn(1, 10); Avoid("MISS", 32); Advance(0.1); Cast(1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			tracker:Release("spec"); tracker:Acquire("spec")
			Learn(1, 10); Avoid("MISS"); Advance(1.0); Cast(1)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
		end)

		it("keeps the ticking DoT when its recast is resisted", function()
			Learn(1, 10); Cast(1); Advance(3); Hit(10, 32); Advance(1)
			Cast(1); Advance(0.1); Avoid("RESIST", 32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
		end)

		it("ignores the pet's melee avoids next to a spell DoT, but not the spell's own resist", function()
			Learn(6, 6); Cast(6); Advance(0.1); Avoid("DODGE")
			assert.equals("72 dmg from 1 DoT(s)", Marker())
			Advance(0.1); Avoid("RESIST", 32)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("drops a spell DoT resisted after the pet's melee hit", function()
			Learn(6, 6); Cast(6); Advance(0.05); Hit(30, 1); Advance(0.1); Avoid("RESIST", 32)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("makes a spell DoT wait for its first tick after a miss in another school", function()
			Learn(6, 6); Cast(6); Advance(0.1); Avoid("MISS", 1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			Advance(1.9); Hit(3, 32)
			assert.equals("69 dmg from 1 DoT(s)", Marker())
		end)

		it("drops a doubted spell DoT that never ticks", function()
			Learn(6, 6); Cast(6); Advance(0.1); Avoid("MISS", 1); Advance(5)
			assert.is_true(Logged("DROP Bane of Agony"))
		end)

		it("leaves the target's DoT alone when another mob resists", function()
			Learn(6, 6); Mock.guids.focus = "other"; Cast(6); Advance(0.1)
			Avoid("RESIST", 32, "focus")
			assert.equals("72 dmg from 1 DoT(s)", Marker())
		end)

		it("drops a parried physical DoT straight away", function()
			Learn(5, 15); Cast(5); Advance(0.05); Avoid("PARRY")
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)
	end)

	describe("tick matching", function()
		it("replay: a Shadow Bolt landing with the first tick is swapped out", function()
			Cast(1); Advance(3.0); Hit(26, 32); Hit(10, 32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			assert.is_true(Logged("SWAP Corruption tick: 26 was another hit, 10 is the tick"))
		end)

		it("does not swap when the tick comes first", function()
			Learn(1, 10); Cast(1); Advance(3.0); Hit(10, 32); Hit(26, 32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
		end)

		it("replay: relearns a wrong tick size from two ticks on the DoT's rhythm", function()
			Learn(1, 29); Cast(1)
			Advance(3.0); Hit(11, 32)
			assert.equals("116 dmg from 1 DoT(s)", Marker())
			Advance(3.0); Hit(10, 32)
			assert.equals("21 dmg from 1 DoT(s)", Marker())
			assert.equals(10.5, tracker.ticks[1])
			Advance(3.0); Hit(11, 32)
			assert.equals("11 dmg from 1 DoT(s)", Marker())
		end)

		it("does not relearn from two off-rhythm hits", function()
			Learn(1, 10); Cast(1)
			Advance(1.0); Hit(26, 32); Advance(1.0); Hit(27, 32)
			assert.equals(10, tracker.ticks[1])
		end)

		it("replay: follows Bane of Agony's back-loaded ramp", function()
			Cast(6)
			assert.equals("72 dmg from 1 DoT(s)", Marker())
			local remaining = {}
			for _, amount in ipairs({ 3, 3, 3, 3, 6, 6, 6, 6, 9, 9, 9, 9 }) do
				Advance(2.0); Hit(amount, 32)
				remaining[#remaining + 1] = Marker():match("^%d+")
			end
			assert.same({ "69", "66", "63", "60", "54", "48", "42", "36", "27", "18", "9", "0" }, remaining)
			assert.equals(12, Count("TICK Bane of Agony"))
			assert.is_false(Logged("RELEARN") or Logged("not matched"))
			assert.equals(6, tracker.ticks[6])
			Advance(3.0); Cast(6)
			assert.equals("72 dmg from 1 DoT(s)", Marker())
		end)

		it("replay: a missed Rip stays gone through white hits near its tick times", function()
			Learn("4x2", 15.2)
			Cast(3); Advance(0.05); Hit(20, 1); Advance(1); Cast(3); Advance(0.05); Hit(20, 1)
			Advance(1); Cast(4); Avoid("MISS")
			for _, step in ipairs({ { 0.8, 20 }, { 1.8, 20 }, { 1.0, 21 }, { 0.9, 22 }, { 1.8, 20 } }) do
				Advance(step[1]); Hit(step[2], 1)
			end
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("replay: a landed Rip matches exactly its four ticks among same-sized white hits", function()
			for _ = 1, 3 do
				Cast(3); Advance(0.05); Hit(20, 1); Advance(1)
			end
			local start = 0
			Cast(4)
			local castAt = Mock.time
			for _, event in ipairs({ { 0.9, 21 }, { 1.3, 20 }, { 1.9, 21 }, { 2.5, 21 }, { 3.5, 20 }, { 3.9, 21 },
				{ 4.3, 22 }, { 5.5, 22 }, { 6.0, 20 }, { 6.8, 46 }, { 8.0, 20 } }) do
				Advance(event[1] - start); start = event[1]
				Hit(event[2], 1)
			end
			local ticks = {}
			for _, line in ipairs(log) do
				local at = line:match("^(%S+) TICK Rip")
				if at then ticks[#ticks + 1] = math.floor((tonumber(at) - castAt) * 10 + 0.5) / 10 end
			end
			assert.same({ 1.9, 3.9, 6.0, 8.0 }, ticks)
			assert.is_true(Logged("3 combo points (counted)"))
		end)

		it("tells Rend's ticks and crits from white hits", function()
			Learn(5, 15); Cast(5)
			Advance(2.95); Hit(20, 1)
			assert.equals("45 dmg from 1 DoT(s)", Marker())
			Advance(0.05); Hit(15, 1)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			Advance(0.15); Hit(15, 1)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			Advance(0.85); Hit(15, 1)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			Advance(1.95); Hit(41, 1, "CRITICAL")
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			Advance(0.05); Hit(30, 1, "CRITICAL")
			assert.equals("15 dmg from 1 DoT(s)", Marker())
			assert.is_not_nil(log[#log]:find("expecting 15.0 for this tick", 1, true))
		end)

		it("counts combo points from builders, minus dodged ones", function()
			Cast(3); Advance(0.05); Hit(27, 1); Advance(1); Cast(3); Advance(0.05); Avoid("DODGE")
			Advance(1); Cast(3); Advance(0.05); Hit(27, 1)
			assert.equals(2, tracker.countedPoints)
			Advance(1); Cast(4)
			assert.is_true(Logged("2 combo points (counted)"))
		end)

		it("replay: matches a projectile DoT's late first tick and keeps its landing rhythm", function()
			Cast(7)
			Advance(2.2); Hit(28, 64); Hit(15, 1)
			Advance(1.5); Hit(4, 8)
			assert.is_true(Logged("TICK Serpent Sting 4"))
			Advance(0.5); Hit(13, 1); Advance(2.1); Hit(14, 1)
			assert.is_false(Logged("DROP"))
			local remaining
			for index, amount in ipairs({ 3, 3, 3, 4 }) do
				Advance(index == 1 and 0.4 or 3.0)
				Hit(amount, 8)
				remaining = Marker():match("^%d+")
			end
			assert.equals(5, Count("TICK Serpent Sting"))
			assert.equals("0", remaining)
			Advance(1.0)
			assert.is_true(Logged("EXPIRE Serpent Sting"))
		end)

		it("loses no tick while a projectile is in flight, yet drops one that never ticks", function()
			Learn(7, 3); Cast(7); Advance(3.7)
			assert.equals("15 dmg from 1 DoT(s)", Marker())
			Advance(3.5); Advance(3.0)
			assert.is_true(Logged("DROP Serpent Sting"))
		end)

		it("does not accept a late tick from a DoT without travel time", function()
			Learn(1, 10); Cast(1); Advance(3.8); Hit(10, 32)
			assert.is_false(Logged("TICK Corruption"))
		end)
	end)

	describe("mobs and units", function()
		it("tracks translated priest spells without reading descriptions or keying by names", function()
			C_Spell.GetSpellDescription = function() error("descriptions must not be read") end
			Mock.spells[589], Mock.spells[172] = { name = "Schmerz" }, { name = "Schmerz" }
			Mock.spells[2944] = { name = "Verschlingende Seuche" }
			Cast(589); Cast(172); Cast(2944)
			local total, count = tracker:Breakdown("mob", "off")
			assert.equals(198, total)
			assert.equals(3, count)
			Advance(3); Hit(5, 32)
			assert.equals(3, select(2, tracker:Breakdown("mob", "off")))
		end)

		it("replaces ranks by generated family and restores the previous rank on a resisted refresh", function()
			Mock.spells[172], Mock.spells[6222] = { name = "腐蚀术" }, { name = "Corrompre" }
			Cast(172)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			Advance(1); Cast(6222)
			assert.equals("65 dmg from 1 DoT(s)", Marker())
			Avoid("RESIST", 32)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			Mock.spells[172].name = "Verderbnis"
			Advance(1); Cast(172)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
		end)

		it("counts numeric combo builders and resets them for non-DoT finishers", function()
			Mock.spells[1082], Mock.spells[2098] = { name = "Griffe" }, { name = "Ausweiden" }
			Cast(1082); Advance(1); Cast(1082)
			assert.equals(2, tracker.countedPoints)
			Cast(2098)
			assert.equals(0, tracker.countedPoints)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("puts a tab-dotted DoT on the mob targeted when the cast was sent", function()
			Target("A"); local guid = Send(6); Target("B"); Succeed(6, guid)
			assert.equals("72 dmg", MarkerOn("A"))
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.is_true(Logged("on A, the target when sent"))
		end)

		it("keeps DoTs on a mob whose ticks cannot be seen until they expire", function()
			Learn(1, 10); Target("A"); Cast(1); Advance(0.5); Target("B"); Advance(9)
			assert.equals("10 dmg", MarkerOn("A"))
			assert.is_false(Logged("DROP"))
			Target("A")
			assert.equals("10 dmg from 1 DoT(s)", Marker())
			Advance(3)
			assert.equals("0 dmg", MarkerOn("A"))
		end)

		it("does not count off-target ticks as missed when returning before housekeeping", function()
			Learn(1, 10); Target("A"); Cast(1); Target("B")
			Mock.time = Mock.time + 7
			Target("A"); Advance(0.01)
			assert.equals("20 dmg from 1 DoT(s)", Marker())
			assert.is_false(Logged("DROP"))
			Advance(1.99); Hit(10, 32)
			assert.equals("10 dmg from 1 DoT(s)", Marker())
		end)

		it("does not count a tick missed before retargeting within its late window", function()
			Learn(1, 10); Target("A"); Cast(1); Target("B")
			Advance(3.1); Target("A"); Advance(0.4)
			Advance(3)
			assert.equals("20 dmg from 1 DoT(s)", Marker())
			Advance(3)
			assert.is_true(Logged("DROP Corruption"))
		end)

		it("does not count off-focus ticks as missed when acquiring focus", function()
			Learn(1, 10); Target("A"); Cast(1); Target("B")
			Mock.time = Mock.time + 7
			Mock.guids.focus = "A"
			Mock.FireEvent("PLAYER_FOCUS_CHANGED")
			Advance(0.01)
			assert.equals("20 dmg", MarkerOn("A"))
			assert.is_false(Logged("DROP"))
			Advance(1.99); Hit(10, 32, "", "focus")
			assert.equals("10 dmg", MarkerOn("A"))
		end)

		it("drops a DoT that never ticks on a focused mob, and counts ticks seen on the focus", function()
			Learn(1, 10); Target("A"); Cast(1); Target("B"); Mock.guids.focus = "A"
			Mock.FireEvent("PLAYER_FOCUS_CHANGED"); Advance(7)
			assert.is_true(Logged("DROP Corruption"))
			tracker:Release("spec"); tracker:Acquire("spec")
			Learn(1, 10); Target("A"); Cast(1); Target("B")
			Advance(3); Hit(10, 32, "", "focus")
			assert.equals("30 dmg", MarkerOn("A"))
		end)

		it("keeps observing through focus while the target switches away and back", function()
			Learn(1, 10); Target("A"); Mock.guids.focus = "A"
			Mock.FireEvent("PLAYER_FOCUS_CHANGED"); Cast(1)
			Advance(3.5); Target("B")
			Mock.time = Mock.time + 3
			Target("A"); Advance(0.01)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.is_true(Logged("DROP Corruption"))
		end)

		it("counts a hit reported for both target and focus once", function()
			Learn(1, 10); Mock.guids.focus = "mob"; Cast(1)
			Advance(3); Hit(10, 32); Hit(10, 32, "", "focus")
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			assert.equals(1, Count("TICK Corruption"))
		end)

		it("tracks the current target only while its GUID is secret", function()
			Learn(1, 10)
			Mock.guids.target = Mock.Secret("Creature-0-1")
			assert.equals("target", tracker:KeyFor("target"))
			Mock.guids.focus = Mock.Secret("Creature-0-2")
			assert.is_nil(tracker:KeyFor("focus"))
			Cast(1)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			changes = {}
			Target(Mock.Secret("Creature-0-3"))
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			assert.same({ "target" }, changes)
		end)

		it("ignores secret spellcast payloads and secret actions or schools", function()
			Learn(1, 10)
			Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-x", Mock.Secret(1))
			Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", Mock.Secret("cast-y"), 1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			Cast(1); Advance(3)
			Hit(10, Mock.Secret(32))
			Mock.FireEvent("UNIT_COMBAT", "target", Mock.Secret("WOUND"), "", 10, 32)
			assert.equals("40 dmg from 1 DoT(s)", Marker())
		end)
	end)

	describe("nameplates", function()
		local function ShowPlate(token, guid)
			Mock.guids[token], Mock.plates[token] = guid, token
			Mock.FireEvent("NAME_PLATE_UNIT_ADDED", token)
		end
		local function HidePlate(token)
			Mock.FireEvent("NAME_PLATE_UNIT_REMOVED", token)
			Mock.guids[token], Mock.plates[token] = nil, nil
		end
		-- A secret-GUID mob shown by `token`, made the target.
		local function TargetPlate(token)
			Mock.plates.target = token
			Target(Mock.Secret("Creature-" .. token))
		end

		it("matches ticks on a dotted mob that is only on a nameplate, and shows them on retargeting", function()
			Learn(1, 10); ShowPlate("nameplate1", "A"); Target("A"); Cast(1); Target("B")
			Advance(3); Hit(10, 32, "", "nameplate1"); Advance(3); Hit(10, 32, "", "nameplate1")
			assert.equals(2, Count("TICK Corruption"))
			assert.equals("20 dmg", MarkerOn("A"))
			Target("A")
			assert.equals("20 dmg from 1 DoT(s)", Marker())
			Advance(3); Hit(10, 32)
			assert.equals("10 dmg from 1 DoT(s)", Marker())
		end)

		it("drops a never-ticking DoT on a plated mob, but keeps one whose plate went away", function()
			Learn(1, 10); ShowPlate("nameplate1", "A"); Target("A"); Cast(1); Target("B"); Advance(7)
			assert.is_true(Logged("DROP Corruption"))
			log = {}
			Target("A"); Cast(1); Target("B"); HidePlate("nameplate1"); Advance(9.5)
			assert.equals("10 dmg", MarkerOn("A"))
			assert.is_false(Logged("DROP"))
		end)

		it("keeps mobs with secret GUIDs apart by nameplate token", function()
			Learn(1, 10)
			ShowPlate("nameplate1", Mock.Secret("Creature-1")); ShowPlate("nameplate2", Mock.Secret("Creature-2"))
			TargetPlate("nameplate1")
			assert.equals("plate:nameplate1", tracker:KeyFor("target"))
			Cast(1); Advance(1); TargetPlate("nameplate2"); Cast(1)
			Advance(2); Hit(10, 32, "", "nameplate1")
			Advance(1); Hit(10, 32, "", "nameplate2"); Hit(10, 32)
			assert.equals(2, Count("TICK Corruption"))
			assert.equals("30 dmg", MarkerOn("plate:nameplate1"))
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			TargetPlate("nameplate1")
			assert.equals("30 dmg from 1 DoT(s)", Marker())
		end)

		it("never leaks a removed or reused plate's DoTs to the next mob on its token", function()
			Learn(1, 10); ShowPlate("nameplate1", Mock.Secret("Creature-1")); TargetPlate("nameplate1"); Cast(1)
			Mock.plates.target = nil; Target("B"); changes = {}
			HidePlate("nameplate1")
			assert.same({ "plate:nameplate1" }, changes)
			ShowPlate("nameplate1", Mock.Secret("Creature-2"))
			assert.equals("0 dmg", MarkerOn("plate:nameplate1"))
			Advance(3); Hit(10, 32, "", "nameplate1")
			assert.equals(0, Count("TICK Corruption"))
			TargetPlate("nameplate1"); Cast(1)
			ShowPlate("nameplate1", Mock.Secret("Creature-3"))
			assert.equals("0 dmg", MarkerOn("plate:nameplate1"))
			assert.is_true(Logged("PLATE nameplate1 reused"))
		end)

		it("drops a cast sent at a plate whose token moved on before the cast landed", function()
			ShowPlate("nameplate1", Mock.Secret("Creature-1")); TargetPlate("nameplate1")
			local guid = Send(1)
			HidePlate("nameplate1"); ShowPlate("nameplate1", Mock.Secret("Creature-2"))
			Mock.plates.target = nil
			Succeed(1, guid)
			assert.equals("0 dmg", MarkerOn("plate:nameplate1"))
		end)

		it("moves a secret target's DoTs to its plate and back when the plate comes and goes", function()
			Learn(1, 10); Mock.guids.target = Mock.Secret("Creature-1"); Cast(1)
			assert.equals("40 dmg", MarkerOn("target"))
			Mock.plates.target = "nameplate4"
			ShowPlate("nameplate4", Mock.Secret("Creature-1"))
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			assert.equals("plate:nameplate4", tracker:KeyFor("target"))
			HidePlate("nameplate4"); Mock.plates.target = nil
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			assert.equals("target", tracker:KeyFor("target"))
		end)

		it("ignores hits on unit tokens other than target, focus and shown plates", function()
			Learn(1, 10); Mock.guids.boss1 = "mob"; Cast(1)
			Advance(3); Hit(10, 32, "", "boss1")
			assert.equals(0, Count("TICK Corruption"))
		end)

		it("keeps an avoid on the target through hits on other mobs in view", function()
			Learn(1, 10); ShowPlate("nameplate1", "other")
			Avoid("MISS", 32); Advance(0.05); Hit(5, 1, "", "nameplate1"); Advance(0.05); Cast(1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("picks up plates already shown when acquired and stops listening to plates when released", function()
			tracker:Release("spec")
			assert.is_false(tracker.events:IsEventRegistered("NAME_PLATE_UNIT_ADDED"))
			Mock.guids.nameplate2, Mock.plates.nameplate2 = "A", "nameplate2"
			tracker:Acquire("spec")
			assert.is_true(tracker.events:IsEventRegistered("NAME_PLATE_UNIT_ADDED"))
			assert.is_true(tracker.events:IsEventRegistered("NAME_PLATE_UNIT_REMOVED"))
			assert.equals("A", tracker.plates.nameplate2)
			assert.is_not_nil(tracker.observableSince.A)
			tracker:Release("spec")
			assert.is_false(tracker.events:IsEventRegistered("NAME_PLATE_UNIT_ADDED"))
			assert.is_false(tracker.events:IsEventRegistered("NAME_PLATE_UNIT_REMOVED"))
			assert.same({}, tracker.plates)
		end)
	end)

	describe("hidden amounts and the damage meter", function()
		local function HiddenHit(school, unit) Hit(Mock.Secret(10), school, "", unit) end
		local function EndCombat()
			Mock.inCombat = false
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			for _ = 1, 8 do
				Mock.time = Mock.time + 0.5
				tracker.meterDriver:RunScript("OnUpdate", 0.5)
			end
		end

		before_each(function()
			ns.DotCatalog.spells[8] = { family = 8, school = 4, basePoints = 3, directPoints = 8, durationMs = 15000,
				maxDurationMs = 15000, durationPerResourceMs = 0, pointsPerResource = 0, periodMs = 3000 }
			ns.DotCatalog.spells[9] = { family = 9, school = 4, basePoints = 1, directPoints = 18, durationMs = 6000,
				maxDurationMs = 6000, durationPerResourceMs = 0, pointsPerResource = 0, periodMs = 2000 }
			ns.DotCatalog.spells[10] = { family = 10, school = 32, basePoints = 10, durationMs = 12000,
				maxDurationMs = 12000, durationPerResourceMs = 0, pointsPerResource = 0, periodMs = 3000 }
			Mock.spells[8], Mock.spells[9], Mock.spells[10] = { name = "Immolate" }, { name = "Fireball" }, { name = "Siphon Life" }
			Mock.inCombat = true
		end)

		it("keeps a DoT whose tick amounts are secret and counts it down on rhythm", function()
			Cast(1)
			for _ = 1, 3 do Advance(3); HiddenHit(32) end
			assert.equals("10 dmg from 1 DoT(s)", Marker())
			assert.is_false(Logged("DROP Corruption"))
			assert.equals(3, Count("TICK Corruption (amount hidden)"))
			assert.is_nil(tracker.ticks[1])
		end)

		it("shows an unsure DoT on its first hidden tick without learning a size", function()
			waitMode = "unsure"
			Learn(1, 12); tracker.ticks[1] = nil
			Cast(1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			Advance(3); HiddenHit(32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
		end)

		it("matches hidden hits by school and rhythm only", function()
			Cast(1); Advance(1.5); HiddenHit(32); Advance(1.5); HiddenHit(4)
			assert.is_true(Logged("HIT (amount hidden) school 32 on target not matched"))
			assert.is_true(Logged("HIT (amount hidden) school 4 on target not matched"))
			Advance(5); assert.is_true(Logged("DROP Corruption"))
		end)

		it("counts a hidden hit reported for both target and focus once", function()
			Mock.guids.focus = "mob"; Cast(1)
			Advance(3); HiddenHit(32); HiddenHit(32, "focus")
			assert.equals(1, Count("TICK Corruption"))
		end)

		it("feeds two same-school DoTs ticking in the same instant from one token", function()
			Learn(1, 10); Learn(10, 10); Mock.guids.focus = "mob"; Cast(1); Cast(10)
			Advance(3); HiddenHit(32); HiddenHit(32); HiddenHit(32, "focus")
			assert.equals(1, Count("TICK Corruption"))
			assert.equals(1, Count("TICK Siphon Life"))
			assert.equals(0, Count("HIT (amount hidden)"))
			Advance(3); Hit(10, 32); Hit(10, 32); Hit(10, 32, "", "focus")
			assert.equals(2, Count("TICK Corruption"))
			assert.equals(2, Count("TICK Siphon Life"))
			assert.equals("40 dmg from 2 DoT(s)", Marker())
		end)

		it("keeps the rhythm through a fully absorbed tick without learning zero", function()
			Learn(1, 10); Cast(1)
			Advance(3); Mock.FireEvent("UNIT_COMBAT", "target", "ABSORB", "", 0, 32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
			assert.equals(10, tracker.ticks[1])
			Advance(3); Hit(10, 32)
			assert.equals("20 dmg from 1 DoT(s)", Marker())
		end)

		it("learns the real tick from the damage meter after combat", function()
			Cast(1)
			for _ = 1, 4 do Advance(3); HiddenHit(32) end
			Mock.damageMeter[1] = 60
			EndCombat()
			assert.equals(15, tracker.ticks[1])
			assert.equals(4, tracker.tickWeights[1])
			Mock.inCombat = true
			Cast(1)
			assert.equals("60 dmg from 1 DoT(s)", Marker())
		end)

		it("blends later fights into the learned tick by tick count", function()
			Cast(1)
			for _ = 1, 4 do Advance(3); HiddenHit(32) end
			Mock.damageMeter[1] = 40
			EndCombat()
			Mock.inCombat = true; Advance(1); Cast(1)
			for _ = 1, 4 do Advance(3); HiddenHit(32) end
			Mock.damageMeter[1] = 80
			EndCombat()
			assert.equals(15, tracker.ticks[1])
			assert.equals(8, tracker.tickWeights[1])
		end)

		it("retries while the meter is still secret", function()
			Cast(1)
			for _ = 1, 4 do Advance(3); HiddenHit(32) end
			Mock.damageMeter[1], Mock.damageMeterSecret = 60, true
			Mock.inCombat = false
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			for _ = 1, 3 do
				Mock.time = Mock.time + 0.5
				tracker.meterDriver:RunScript("OnUpdate", 0.5)
			end
			assert.is_nil(tracker.ticks[1])
			Mock.damageMeterSecret = false
			Mock.time = Mock.time + 0.5
			tracker.meterDriver:RunScript("OnUpdate", 0.5)
			assert.equals(15, tracker.ticks[1])
		end)

		it("splits a spell's upfront hit off the meter total", function()
			Cast(8)
			for _ = 1, 5 do Advance(3); HiddenHit(4) end
			Mock.damageMeter[8] = (8 + 15) * 1.5
			EndCombat()
			assert.equals(4.5, tracker.ticks[8])
		end)

		it("does not learn when the upfront hit outweighs the ticks", function()
			Cast(9)
			for _ = 1, 3 do Advance(2); HiddenHit(4) end
			Mock.damageMeter[9] = 40
			EndCombat()
			assert.is_nil(tracker.ticks[9])
			assert.is_true(Logged("LEARN Fireball skipped: its upfront hit outweighs its ticks"))
		end)

		it("does not learn from a fight where some ticks were out of sight", function()
			Target("A"); Cast(1)
			Advance(3); HiddenHit(32); Advance(3); HiddenHit(32)
			Target("B"); Advance(6.5)
			Mock.damageMeter[1] = 60
			EndCombat()
			assert.is_nil(tracker.ticks[1])
			assert.is_true(Logged("LEARN Corruption skipped: some ticks were out of sight"))
		end)

		it("does not learn from an avoided cast's missing upfront hit or too few ticks", function()
			Cast(8); Advance(0.1); Avoid("RESIST", 4)
			Mock.damageMeter[8] = 0
			EndCombat()
			assert.is_nil(tracker.ticks[8])
			assert.equals(0, Count("LEARN Immolate"))
			assert.is_nil(next(tracker.tally))
		end)

		it("rejects a meter total far off the catalogue", function()
			Cast(1)
			for _ = 1, 4 do Advance(3); HiddenHit(32) end
			Mock.damageMeter[1] = 400
			EndCombat()
			assert.is_nil(tracker.ticks[1])
			assert.is_true(Logged("is 10.00x the catalogue"))
		end)

		it("waits for the end of a new fight that starts before the meter is read", function()
			Cast(1)
			for _ = 1, 4 do Advance(3); HiddenHit(32) end
			Mock.damageMeter[1] = 60
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			Mock.time = Mock.time + 0.5
			tracker.meterDriver:RunScript("OnUpdate", 0.5)
			assert.is_nil(tracker.ticks[1])
			EndCombat()
			assert.equals(15, tracker.ticks[1])
		end)
	end)

	describe("waiting for the first tick", function()
		it("hides an unlearned DoT until its first tick when unsure", function()
			waitMode = "unsure"
			Cast(1)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			Advance(3); Hit(10, 32)
			assert.equals("30 dmg from 1 DoT(s)", Marker())
		end)

		it("hides even a learned DoT until it ticks when always waiting, per reader", function()
			Learn(1, 10); Cast(1)
			waitMode = "always"
			assert.equals("0 dmg from 0 DoT(s)", Marker())
			waitMode = "off"
			assert.equals("40 dmg from 1 DoT(s)", Marker())
		end)
	end)

	describe("lifecycle and cost", function()
		it("refuses a different client patch even when its TOC interface matches", function()
			tracker:Release("spec")
			GetBuildInfo = function() return "1.60.1", "99999", "", 16001 end
			tracker:Acquire("spec")
			assert.is_false(tracker:IsActive())
			assert.is_false(tracker.events:IsEventRegistered("UNIT_COMBAT"))
		end)

		it("ignores unused catalogue records the player does not know", function()
			Mock.unknownSpells[589] = true
			Mock.spells[589] = { name = "Schmerz" }
			Cast(589)
			assert.equals("0 dmg from 0 DoT(s)", Marker())
		end)

		it("listens to nothing until acquired and forgets everything once released by all owners", function()
			tracker:Release("spec")
			assert.is_false(tracker.events:IsEventRegistered("UNIT_COMBAT"))
			tracker:Acquire("a"); tracker:Acquire("b")
			assert.is_true(tracker.events:IsEventRegistered("UNIT_COMBAT"))
			assert.is_true(tracker.events:IsEventRegistered("UNIT_SPELLCAST_SUCCEEDED"))
			Learn(1, 10); Cast(1)
			tracker:Release("a")
			assert.equals("40 dmg from 1 DoT(s)", Marker())
			tracker:Release("b")
			assert.is_false(tracker.events:IsEventRegistered("UNIT_COMBAT"))
			assert.is_nil(tracker.driver:GetScript("OnUpdate"))
			assert.same({}, tracker.dots)
			assert.same({}, tracker.observableSince)
			assert.equals(10, tracker.ticks[1])
		end)

		it("only runs its update while DoTs exist and only works at the next deadline", function()
			assert.is_nil(tracker.driver:GetScript("OnUpdate"))
			Learn(1, 10); Cast(1)
			assert.equals("function", type(tracker.driver:GetScript("OnUpdate")))
			Advance(0.01)
			changes = {}
			Advance(1)
			assert.same({}, changes)
			assert.equals(103.45, math.floor(tracker.deadline * 100 + 0.5) / 100)
			Advance(12)
			assert.same({ "mob" }, changes)
			assert.is_true(Logged("EXPIRE Corruption"))
			assert.is_nil(tracker.driver:GetScript("OnUpdate"))
		end)

		it("announces casts, ticks and drops of a mob but not unmatched hits", function()
			Learn(1, 10); Cast(1)
			assert.same({ "mob" }, changes)
			Advance(1.5); Hit(99, 32)
			assert.same({ "mob" }, changes)
			Advance(1.5); Hit(10, 32)
			assert.same({ "mob", "mob" }, changes)
		end)

		it("fills a reused breakdown oldest first, with each DoT's share", function()
			Learn(1, 10); Learn(6, 6); Cast(6); Advance(0.5); Cast(1)
			local out = { { name = "stale" }, { name = "stale" }, { name = "stale" } }
			local first = out[1]
			local total, count, list = tracker:Breakdown("mob", "off", out)
			assert.equals(out, list)
			assert.is_true(out[1] == first or out[2] == first)
			assert.equals(112, total)
			assert.equals(2, count)
			assert.equals(2, #out)
			assert.equals("Bane of Agony", out[1].name)
			assert.equals(72, out[1].damage)
			assert.equals("Corruption", out[2].name)
			assert.equals(1, out[2].spellID)
			assert.equals(32, out[2].school)
			assert.equals(0, select(2, tracker:Breakdown(nil, "off", out)))
		end)

		it("keeps learned tick sizes account-wide in the saved variables and resets old versions", function()
			Cast(1); Advance(3); Hit(11, 32)
			assert.equals(11, UnitFramesDB.global.dotTicks[1])
			assert.equals(1, UnitFramesDB.global.dotTicksVersion)
			tracker:ResetLearned()
			assert.same({}, UnitFramesDB.global.dotTicks)
			tracker:Release("spec")
			UnitFramesDB.global.dotTicks, UnitFramesDB.global.dotTicksVersion = { [1] = 50 }, 0
			tracker:Acquire("spec")
			assert.same({}, tracker.ticks)
		end)

		it("toggles tracking with its trace in chat through /uf dots", function()
			tracker:Release("spec")
			tracker:SetTrace(nil)
			local messages = {}
			ns.Print = function(_, ...) messages[#messages + 1] = table.concat({ ... }, " ") end
			SlashCmdList.UNITFRAMES("dots")
			assert.is_true(tracker:IsActive())
			Learn(1, 10); Cast(1)
			assert.is_not_nil(messages[#messages]:find("CAST Corruption", 1, true))
			SlashCmdList.UNITFRAMES("dots reset")
			assert.same({}, tracker.ticks)
			SlashCmdList.UNITFRAMES("dots")
			assert.is_false(tracker:IsActive())
			assert.is_nil(tracker.trace)
		end)
	end)
end)
