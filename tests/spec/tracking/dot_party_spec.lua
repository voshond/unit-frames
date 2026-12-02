local Helpers = require("helpers")
local Mock = Helpers.Mock

-- Cases ported from DoesItDie's tools/test_party.py.
local MOB, OTHER_MOB = "Creature-0-4460-0-1-2100-0000A1B2C3", "Creature-0-4460-0-1-2100-0000D4E5F6"
local PAIN = 589
local SUCCESS, THROTTLED, LOCKDOWN = 0, 3, 11

describe("Party DoT sharing #dots", function()
	local ns, party, tracker, sent, result, own, changes, names, inInstance, inEncounter, saved

	local function Stub(owner, key, fn)
		saved[#saved + 1] = { owner, key, owner[key] }
		owner[key] = fn
	end
	-- The mock has no addon message or encounter API: what is made here goes again after the test.
	local function Namespace(name)
		if not _G[name] then Stub(_G, name, {}) end
		return _G[name]
	end

	before_each(function()
		ns = Helpers.LoadAddon(true)
		Mock.InstallUI()
		party, tracker = ns.DotParty, ns.DotTracker
		sent, result, own, changes, saved = {}, SUCCESS, {}, {}, {}
		names, inInstance, inEncounter = { player = "Tester", party1 = "Ally" }, false, false
		Mock.inParty = true
		Stub(_G, "MAX_PARTY_MEMBERS", 4)
		Stub(_G, "MAX_RAID_MEMBERS", 40)
		Stub(Enum, "SendAddonMessageResult", { Success = SUCCESS, AddonMessageThrottle = THROTTLED, AddOnMessageLockdown = LOCKDOWN })
		Stub(_G, "UnitName", function(unit) return names[unit] end)
		Stub(_G, "IsInInstance", function() return inInstance end)
		Stub(Namespace("C_InstanceEncounter"), "IsEncounterInProgress", function() return inEncounter end)
		Stub(Namespace("C_ChatInfo"), "RegisterAddonMessagePrefix", function() return 0 end)
		Stub(C_ChatInfo, "SendAddonMessage", function(prefix, message, channel)
			sent[#sent + 1] = prefix .. " " .. channel .. " " .. message
			return result
		end)
		Stub(tracker, "OwnDots", function() return own end)
		ns.Events.RegisterCallback(changes, "DotsChanged", function(_, key) changes[#changes + 1] = key end)
		tracker:Acquire("spec")
		party:Acquire("spec")
	end)

	after_each(function()
		party:Release("spec")
		tracker:Release("spec")
		ns.Events.UnregisterCallback(changes, "DotsChanged")
		for index = #saved, 1, -1 do
			local owner, key, value = unpack(saved[index], 1, 3)
			owner[key] = value
		end
		Mock.inParty = nil
	end)

	local function Advance(seconds)
		Mock.time = Mock.time + seconds
		party.driver:RunScript("OnUpdate", seconds)
	end
	local function Receive(message, sender, channel)
		Mock.FireEvent("CHAT_MSG_ADDON", "DoesItDie", message, channel or "PARTY", sender or "Ally-Realm")
	end
	local function Dot(damage, nextTickIn, ticksLeft)
		return { spellID = PAIN, school = 32, damage = damage, nextTickAt = Mock.time + nextTickIn,
			expiresAt = Mock.time + nextTickIn + (ticksLeft - 1) * 3, interval = 3 }
	end
	local function PartyDamage(key)
		local total, count, entries = tracker:Breakdown(key, "off", {}, false, true)
		return total, count, entries
	end

	describe("wire format", function()
		it("writes DoesItDie's version 1 message and reads it back", function()
			local message = party.Encode(MOB, {
				{ spellID = PAIN, school = 32, damage = 120.4, nextTickIn = 1.26, ticksLeft = 4, interval = 3 },
				{ spellID = 172, school = 32, damage = 90, nextTickIn = 0, ticksLeft = 3, interval = 1.5 },
			})
			assert.equals("M;1;" .. MOB .. ";589:32:120:1.3:4:3,172:32:90:0:3:1.5", message)
			local kind, payload = party.Decode(message)
			assert.equals("M", kind)
			assert.equals(MOB, payload.guid)
			assert.equals(2, #payload.dots)
			assert.equals(120, payload.dots[1].damage)
			assert.equals(1.3, payload.dots[1].nextTickIn)
			assert.equals(1.5, payload.dots[2].interval)
		end)

		it("reads hellos and an empty DoT list", function()
			local kind, payload = party.Decode("H;1;q")
			assert.equals("H", kind)
			assert.is_true(payload.query)
			kind, payload = party.Decode("H;1;a")
			assert.is_false(payload.query)
			kind, payload = party.Decode("M;1;" .. MOB .. ";")
			assert.equals("M", kind)
			assert.equals(0, #payload.dots)
		end)

		it("leaves out the DoTs that do not fit in 255 bytes", function()
			local dots = {}
			for index = 1, 30 do
				dots[index] = { spellID = 400000 + index, school = 32, damage = 1000, nextTickIn = 1.5, ticksLeft = 5, interval = 3 }
			end
			local message = party.Encode(MOB, dots)
			assert.is_true(#message <= 255)
			local _, payload = party.Decode(message)
			assert.is_true(#payload.dots > 0 and #payload.dots < 30)
		end)

		it("rejects anything malformed or out of range", function()
			for _, message in ipairs({
				"", "X;1;q", "H;2;q", "H;1;x", "M;2;" .. MOB .. ";589:32:120:1:4:3",
				"M;1;plate:nameplate3;589:32:120:1:4:3", "M;1;target;589:32:120:1:4:3",
				"M;1;" .. MOB .. ";589:32:120:1:0:3", "M;1;" .. MOB .. ";589:32:120:1:4:0",
				"M;1;" .. MOB .. ";589:999:120:1:4:3", "M;1;" .. MOB .. ";589:32:-5:1:4:3",
				"M;1;" .. MOB .. ";589:32:120:1:4", "M;1;" .. MOB .. ";nan:32:120:1:4:3",
				"M;1;" .. MOB .. ";" .. string.rep("589:32:120:1:4:3,", 20),
			}) do
				assert.is_nil(party.Decode(message), message)
			end
			assert.is_nil(party.Decode(nil))
		end)
	end)

	describe("sending", function()
		it("asks first and sends nothing else until a party member answers", function()
			own[MOB] = { Dot(100, 1, 4) }
			Advance(0.2)
			assert.same({ "DoesItDie PARTY H;1;q" }, sent)
			Advance(5)
			assert.equals(1, #sent)
			Advance(20)
			assert.same({ "DoesItDie PARTY H;1;q", "DoesItDie PARTY H;1;q" }, sent)
		end)

		it("sends own DoTs on GUID mobs once a party member answered, and again only on a change", function()
			Advance(0.2)
			Receive("H;1;a")
			own[MOB] = { Dot(100, 1, 4) }
			own["plate:nameplate2"], own.target = { Dot(50, 1, 2) }, { Dot(50, 1, 2) }
			Advance(0.2)
			assert.equals("DoesItDie PARTY M;1;" .. MOB .. ";589:32:100:0.8:4:3", sent[2])
			assert.equals(2, #sent)
			Advance(0.2)
			assert.equals(2, #sent)
			own[MOB] = { Dot(200, 1, 4) }
			Advance(0.2)
			assert.equals(3, #sent)
			assert.is_not_nil(sent[3]:find(";589:32:200:", 1, true))
		end)

		it("resends unchanged DoTs after six seconds and says once when they are gone", function()
			Advance(0.2)
			Receive("H;1;a")
			local dot = Dot(100, 1, 8)
			own[MOB] = { dot }
			Advance(0.2)
			Advance(6)
			assert.equals(3, #sent)
			own[MOB] = nil
			Advance(0.2)
			assert.equals("DoesItDie PARTY M;1;" .. MOB .. ";", sent[4])
			Advance(0.2)
			assert.equals(4, #sent)
		end)

		it("uses the raid channel in a raid", function()
			Mock.inRaid = true
			names.raid1 = "Ally"
			Advance(0.2)
			assert.same({ "DoesItDie RAID H;1;q" }, sent)
			Mock.inRaid = nil
		end)

		it("sends nothing alone, in an instance or during an encounter", function()
			own[MOB] = { Dot(100, 1, 4) }
			Mock.inParty = false
			Advance(0.2)
			Mock.inParty, inInstance = true, true
			Advance(0.2)
			inInstance, inEncounter = false, true
			Advance(0.2)
			assert.same({}, sent)
			Receive("H;1;q")
			assert.same({}, sent)
		end)

		it("backs off a second when throttled and five when refused", function()
			Advance(0.2)
			Receive("H;1;a")
			own[MOB] = { Dot(100, 1, 8) }
			result = THROTTLED
			Advance(0.2)
			assert.equals(2, #sent)
			result = SUCCESS
			Advance(0.6)
			assert.equals(2, #sent)
			Advance(0.6)
			assert.equals(3, #sent)

			Advance(2)
			own[OTHER_MOB] = { Dot(100, 1, 8) }
			result = LOCKDOWN
			Advance(0.2)
			assert.equals(4, #sent)
			result = SUCCESS
			Advance(4)
			assert.equals(4, #sent)
			Advance(1.2)
			assert.is_true(#sent > 4)
		end)

		it("stays under the client's burst limit", function()
			Advance(0.2)
			Receive("H;1;a")
			for index = 1, 12 do own[string.format("Creature-0-1-0-1-%d-00000000%02d", index, index)] = { Dot(100, 1, 8) } end
			Advance(0.2)
			assert.is_true(#sent <= 7)
		end)

		it("answers a hello query at most once per five seconds", function()
			Receive("H;1;q")
			Receive("H;1;q")
			assert.same({ "DoesItDie PARTY H;1;a" }, sent)
			Mock.time = Mock.time + 5
			Receive("H;1;q")
			assert.equals(2, #sent)
		end)
	end)

	describe("receiving", function()
		it("counts a party member's DoTs and steps them down tick by tick", function()
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3")
			local total, count, entries = PartyDamage(MOB)
			assert.equals(120, total)
			assert.equals(1, count)
			assert.is_true(entries[1].remote)
			assert.equals("Ally", entries[1].sender)
			assert.equals(MOB, changes[#changes])
			Advance(1.1)
			assert.equals(90, (PartyDamage(MOB)))
			Advance(3)
			assert.equals(60, (PartyDamage(MOB)))
			Advance(6)
			assert.equals(0, (PartyDamage(MOB)))
		end)

		it("leaves party DoTs out unless the frame shares them", function()
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3")
			assert.equals(0, (tracker:Breakdown(MOB, "off", {}, false, false)))
		end)

		it("replaces a sender's DoTs on a mob and clears them on an empty list", function()
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3")
			Receive("M;1;" .. MOB .. ";589:32:300:1:6:3")
			assert.equals(300, (PartyDamage(MOB)))
			Receive("M;1;" .. MOB .. ";")
			assert.equals(0, (PartyDamage(MOB)))
		end)

		it("ignores other channels, strangers, itself and malformed messages", function()
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3", "Ally-Realm", "WHISPER")
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3", "Ally-Realm", "GUILD")
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3", "Stranger-Realm")
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3", "Tester-Realm")
			Receive("M;1;" .. MOB .. ";589:32:120:1:0:3")
			Mock.FireEvent("CHAT_MSG_ADDON", "OtherAddon", "M;1;" .. MOB .. ";589:32:120:1:4:3", "PARTY", "Ally-Realm")
			assert.equals(0, (PartyDamage(MOB)))
			assert.same({}, changes)
		end)

		it("drops a member's DoTs when they leave the group", function()
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3")
			names.party1 = "Newcomer"
			Mock.FireEvent("GROUP_ROSTER_UPDATE")
			assert.equals(0, (PartyDamage(MOB)))
			assert.is_nil(party.peers.Ally)
		end)

		it("forgets everything and stops listening when sharing is turned off", function()
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3")
			party:Release("spec")
			assert.equals(0, (PartyDamage(MOB)))
			Receive("M;1;" .. MOB .. ";589:32:120:1:4:3")
			Advance(0.2)
			assert.equals(0, (PartyDamage(MOB)))
			assert.same({}, sent)
			party:Acquire("spec")
		end)
	end)
end)
