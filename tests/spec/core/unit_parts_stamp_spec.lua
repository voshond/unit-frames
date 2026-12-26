local Helpers = require("helpers")

local CHAR = "Tester - TestRealm"
local PARTS = { "health", "power", "auras", "raidTarget", "border", "happiness" }

-- Saved variables from before the pet frame got its parts back: "Main" never
-- touched the pet, "Bars" switched its health on, "Gone" is only named.
local function Saved()
	return {
		profileKeys = { [CHAR] = "Main", ["Alt - TestRealm"] = "Gone" },
		char = { [CHAR] = { ownProfile = true } },
		global = { borderStyleVersion = 1 },
		profiles = {
			Main = { units = { player = { width = 270 } } },
			Bars = { units = { pet = { width = 150, health = { enabled = true, height = 30 } } } },
		},
	}
end

local function Pet(ns)
	local resolved, parts = ns.Config:UnitStore("pet"):Resolved(), {}
	for _, key in ipairs(PARTS) do parts[key] = resolved[key].enabled end
	return parts
end

local function All(value)
	local parts = {}
	for _, key in ipairs(PARTS) do parts[key] = value end
	return parts
end

local function Encode(payload)
	local E = C_EncodingUtil
	return "!UF1!" .. E.EncodeBase64(E.CompressString(E.SerializeCBOR(payload)))
end

describe("Unit part stamp #profiles", function()
	it("gives a fresh install every part", function()
		local ns = Helpers.LoadAddon(true, true)
		assert.same(All(true), Pet(ns))
		assert.equals(ns.Config.UNIT_PARTS_VERSION, UnitFramesDB.global.unitPartsVersion)
		assert.is_true(ns.Config:UnitStore("player"):Resolved().lowHealth.enabled)
	end)

	it("keeps the bare pet frame of every older profile, and what it switched on", function()
		local ns = Helpers.LoadAddon(true, true, Saved())
		assert.same(All(false), Pet(ns))
		assert.equals(270, ns.Config:GetUnitConfig("player").width)
		ns.Profiles:Switch("Gone")
		assert.same(All(false), Pet(ns))
		ns.Profiles:Switch("Bars")
		local expected = All(false)
		expected.health = true
		assert.same(expected, Pet(ns))
		assert.equals(30, ns.Config:GetUnitConfig("pet").health.height)
		assert.equals(ns.Config.UNIT_PARTS_VERSION, UnitFramesDB.global.unitPartsVersion)
	end)

	it("keeps the low health warning of an older profile as it was", function()
		local saved = Saved()
		saved.profiles.Bars.units.player = { lowHealth = { enabled = true } }
		local ns = Helpers.LoadAddon(true, true, saved)
		assert.is_false(ns.Config:UnitStore("player"):Resolved().lowHealth.enabled)
		ns.Profiles:Switch("Bars")
		assert.is_true(ns.Config:UnitStore("player"):Resolved().lowHealth.enabled)
	end)

	it("stamps once and leaves new profiles alone", function()
		local ns = Helpers.LoadAddon(true, true, Saved())
		assert.is_true(ns.Profiles:Create("New"))
		assert.same(All(true), Pet(ns))
		ns = Helpers.LoadAddon(true, true, UnitFramesDB)
		assert.equals("New", ns.Profiles:GetCurrent())
		assert.same(All(true), Pet(ns))
	end)

	it("imports an older string with the bare pet frame and a new one as exported", function()
		local ns = Helpers.LoadAddon(true, true)
		assert.is_true(ns:ImportProfile(Encode({ addon = "UnitFrames", kind = "style", data = { borderStyle = 1, units = {} } })))
		assert.same(All(false), Pet(ns))
		ns.Config:UnitStore("pet"):Reset()
		local text = ns:ExportProfile()
		assert.equals(1, ns.Profiles:Decode(text).data.unitParts)
		local ok, dropped = ns:ImportProfile(text)
		assert.is_true(ok)
		assert.same({}, dropped)
		assert.same(All(true), Pet(ns))
	end)
end)
