local Helpers = require("helpers")

after_each(function() Helpers.UseLegacyGroups(false) end)

local CHAR = "Tester - TestRealm"
local CROWD_CONTROL = "HARMFUL|CROWD_CONTROL"

-- Saved variables of v1.9.0: "Main" (active) never changed a group setting, so
-- it has no ClickGrid data at all. "Raider" uses the debuff row with the shared
-- aura settings, "Custom" chose some of what is on by default now. The profile
-- "Bare" is only known from another character's key.
local function Saved(version)
	return {
		profileKeys = { [CHAR] = "Main", ["Other - TestRealm"] = "Bare" },
		char = { [CHAR] = { ownProfile = true } },
		global = { borderStyleVersion = 1, groupDefaultsVersion = version, onboarding = { done = true } },
		profiles = {
			Main = {},
			Raider = { theme = { auras = { debuffs = { filter = CROWD_CONTROL, offsetY = -4 } } } },
			Custom = {},
		},
		namespaces = { ClickGrid = { profiles = {
			Raider = { member = { width = 140, auras = { debuffs = { enabled = true } } } },
			Custom = {
				settings = { panel = { hideBlizzardFrames = true, columns = 2 }, indicators = { threat = true } },
				member = { range = { enabled = true, outsideAlpha = 0.3 }, auras = { debuffs = { size = 20, position = "top" } } },
			},
		} } },
	}
end

local PROFILES = { "Main", "Raider", "Custom" }

-- Everything the group panel draws from the active profile.
local function Look(CG)
	return { settings = CG.Config:Resolved(), member = CG.Config.styles.member:Resolved(),
		target = CG.Config.styles.target:Resolved(), pet = CG.Config.styles.pet:Resolved() }
end

-- What v1.9.0 showed: its defaults, and nothing stamped.
local function LoadOld(saved)
	Helpers.UseLegacyGroups(true)
	local UF, CG = Helpers.LoadClickGrid(false, saved)
	Helpers.UseLegacyGroups(false)
	return UF, CG
end

local function Encode(payload)
	local E = C_EncodingUtil
	return "!UF1!" .. E.EncodeBase64(E.CompressString(E.SerializeCBOR(payload)))
end

local function AssertNewDefaults(CG)
	local settings, member = CG.Config:Resolved(), CG.Config.styles.member:Resolved()
	assert.is_true(settings.panel.enabled)
	assert.is_true(settings.panel.hideBlizzardFrames)
	assert.is_true(settings.panel.groupTools)
	assert.is_true(settings.indicators.threat)
	assert.is_true(settings.indicators.dispel)
	assert.is_true(member.range.enabled)
	assert.is_true(member.auras.debuffs.enabled)
	assert.equals("HARMFUL|RAID", member.auras.debuffs.filter)
end

describe("ClickGrid defaults of a new profile #profiles", function()
	it("starts a fresh install ready for a group", function()
		local _, CG = Helpers.LoadClickGrid()
		AssertNewDefaults(CG)
		assert.equals(1, UnitFramesDB.global.groupDefaultsVersion)
		assert.same({}, CG.Config:Get(), "nothing is written into a new profile")
		local member = CG.headers.party:GetAttribute("child1").Member
		assert.is_true(member:IsElementEnabled("UF_Range"))
		assert.is_not_nil(member.ThreatIndicator)
		assert.is_not_nil(member.UFCG_DispelGlow)
		assert.is_true(CG:GetGridButton(member).status.dispelContainer:IsEnabled())
	end)

	it("keeps the debuff icons inside the cell", function()
		local _, CG = Helpers.LoadClickGrid()
		local debuffs = CG.Config.styles.member:Resolved().auras.debuffs
		assert.equals("bottom", debuffs.position)
		assert.equals(debuffs.size + debuffs.gap, debuffs.offsetY)
	end)

	it("leaves range fade off for group pets and targets", function()
		local _, CG = Helpers.LoadClickGrid()
		assert.is_false(CG.Config.styles.pet:Resolved().range.enabled)
		assert.is_false(CG.Config.styles.target:Resolved().range.enabled)
	end)

	it("gives a new profile on an old install the new defaults", function()
		local UF, CG = Helpers.LoadClickGrid(false, Saved())
		assert.is_true(UF.Profiles:Create("Fresh"))
		AssertNewDefaults(CG)
	end)
end)

describe("ClickGrid profiles saved with v1.9.0 #profiles", function()
	it("look the same after the update", function()
		local UF, CG = LoadOld(Saved(1))
		local expected = {}
		for _, name in ipairs(PROFILES) do
			UF.Config.db:SetProfile(name)
			expected[name] = UF.Util.Copy(Look(CG))
		end
		assert.is_false(expected.Main.settings.panel.hideBlizzardFrames)
		assert.equals(CROWD_CONTROL, expected.Raider.member.auras.debuffs.filter)

		UF, CG = Helpers.LoadClickGrid(false, Saved())
		assert.equals("Main", UF.Profiles:GetCurrent())
		for _, name in ipairs(PROFILES) do
			UF.Config.db:SetProfile(name)
			assert.same(expected[name], Look(CG), name)
		end
	end)

	it("are stamped by name even without ClickGrid data of their own", function()
		Helpers.LoadAddon(true, false, Saved())
		local groups = UnitFramesDB.namespaces.ClickGrid.profiles
		for _, name in ipairs({ "Main", "Bare" }) do
			assert.is_false(groups[name].settings.panel.hideBlizzardFrames, name)
			assert.is_false(groups[name].member.range.enabled, name)
			assert.equals("HARMFUL", groups[name].member.auras.debuffs.filter, name)
		end
		assert.is_true(groups.Custom.settings.panel.hideBlizzardFrames, "a choice stays")
		assert.is_true(groups.Custom.settings.indicators.threat)
		assert.is_false(groups.Custom.settings.indicators.dispel)
	end)

	it("are stamped once: afterwards a profile follows the new defaults", function()
		local _, CG = Helpers.LoadClickGrid(false, Saved(1))
		AssertNewDefaults(CG)
	end)
end)

describe("ClickGrid strings exported with v1.9.0 #profiles", function()
	local function Style()
		return { borderStyle = 1, units = {},
			theme = { borderTexture = "FramesUI", borderSize = 12, auras = { debuffs = { filter = CROWD_CONTROL } } },
			clickgrid = { settings = { panel = { columns = 3 } }, target = {}, pet = {},
				member = { width = 140, auras = { debuffs = { enabled = true } } } } }
	end

	local STRINGS = {
		style = function() return { addon = "UnitFrames", kind = "style", version = "1.9.0", data = Style() } end,
		all = function() return { addon = "UnitFrames", kind = "all", version = "1.9.0", data = { style = Style() } } end,
	}

	for kind, payload in pairs(STRINGS) do
		it("look the same in the active and in a new profile (" .. kind .. ")", function()
			local UF, CG = LoadOld()
			assert.is_true(UF:ImportProfile(Encode(payload())))
			local expected = UF.Util.Copy(Look(CG))
			assert.is_false(expected.settings.panel.hideBlizzardFrames)
			assert.equals(CROWD_CONTROL, expected.member.auras.debuffs.filter)

			UF, CG = Helpers.LoadClickGrid()
			for _, name in ipairs({ UF.Profiles:GetCurrent(), "Imported" }) do
				local ok, dropped = UF:ImportProfile(Encode(payload()), name)
				assert.is_true(ok)
				assert.same({}, dropped)
				assert.equals(name, UF.Profiles:GetCurrent())
				assert.same(expected, Look(CG), name)
			end
		end)
	end

	it("leave ClickGrid alone without its data", function()
		local UF, CG = Helpers.LoadClickGrid()
		local data = Style()
		data.clickgrid = nil
		assert.is_true(UF:ImportProfile(Encode({ addon = "UnitFrames", kind = "style", data = data })))
		assert.same({}, CG.Config:Get())
	end)

	it("are told apart from strings of this version, which keep the new defaults", function()
		local UF, CG = Helpers.LoadClickGrid()
		local text = UF:ExportProfile()
		assert.equals(1, UF.Profiles:Decode(text).data.clickgrid.groupDefaults)
		CG.Config:Set("panel.hideBlizzardFrames", false)
		local ok, dropped = UF:ImportProfile(text)
		assert.is_true(ok)
		assert.same({}, dropped)
		AssertNewDefaults(CG)
	end)
end)
