local Helpers = require("helpers")
local Mock = Helpers.Mock

local CHAR = "Tester - TestRealm"

-- Saved variables from before the default change: the active profile "Main"
-- never set a border, "Raid" set one, "Alt" is not active.
local function Saved()
	return {
		profileKeys = { [CHAR] = "Main" },
		char = { [CHAR] = { ownProfile = true } },
		profiles = {
			Main = { units = { player = { width = 270 } } },
			Raid = { theme = { borderTexture = "Blizzard Raid" } },
			Alt = {},
		},
	}
end

-- The theme's border defaults before FramesUI became the default, and a
-- later default with another size (the stamp keeps the old size too).
local OLD_DEFAULT = { borderTexture = "Blizzard Tooltip", borderSize = 12 }
local NEW_DEFAULT = { borderTexture = "FramesUI", borderSize = 16 }

-- The core loaded with `saved`. defaults: the theme's border defaults to
-- set first (true: NEW_DEFAULT); nil keeps the shipped ones.
local function Load(saved, defaults)
	local ns = Helpers.LoadAddon(false, false, saved)
	if defaults == true then defaults = NEW_DEFAULT end
	for key, value in pairs(defaults or {}) do ns.Schema.Find(ns.Theme.schema, key).default = value end
	Mock.FireEvent("ADDON_LOADED", "UnitFrames")
	return ns
end

local function Border(ns)
	local theme = ns.Config:GetTheme()
	local cfg = ns.Schema.Resolve(ns.Components.Backdrop.schema, {}, theme)
	return { cfg.border, cfg.size }
end

local function Encode(payload)
	local E = C_EncodingUtil
	return "!UF1!" .. E.EncodeBase64(E.CompressString(E.SerializeCBOR(payload)))
end

describe("Border style stamp #profiles", function()
	it("stamps every profile without a border, active or not, and keeps overrides", function()
		local before = Border(Load(Saved(), OLD_DEFAULT))
		local ns = Load(Saved(), true)
		local profiles = UnitFramesDB.profiles
		assert.same({ "Blizzard Tooltip", 12 }, { profiles.Main.theme.borderTexture, profiles.Main.theme.borderSize })
		assert.same({ "Blizzard Tooltip", 12 }, { profiles.Alt.theme.borderTexture, profiles.Alt.theme.borderSize })
		assert.equals("Blizzard Raid", profiles.Raid.theme.borderTexture)
		assert.equals(12, profiles.Raid.theme.borderSize)
		assert.equals(1, UnitFramesDB.global.borderStyleVersion)
		assert.same(before, Border(ns))
		assert.equals(270, ns.Config:GetUnitConfig("player").width)
		ns.Profiles:Switch("Raid")
		assert.same({ "Blizzard Raid", 12 }, Border(ns))
	end)

	it("keeps the resolved style identical while the default is still the old border", function()
		local saved = Saved()
		local ns = Load(saved, OLD_DEFAULT)
		assert.same({ "Blizzard Tooltip", 12 }, Border(ns))
		assert.equals("Blizzard Tooltip", UnitFramesDB.profiles.Alt.theme.borderTexture)
		-- AceDB strips the stamp at logout, so it waits for the new default.
		assert.is_nil(UnitFramesDB.global and UnitFramesDB.global.borderStyleVersion)
		assert.same({}, ns.Config:GetThemeOverrides())
	end)

	-- FUM-44: the shipped defaults.
	it("draws FramesUI on a fresh install", function()
		local ns = Load(nil)
		assert.equals("FramesUI", ns.Schema.Find(ns.Theme.schema, "borderTexture").default)
		assert.same({ "FramesUI", 12 }, Border(ns))
	end)

	it("keeps an upgraded install's border unchanged", function()
		local ns = Load(Saved())
		assert.same({ "Blizzard Tooltip", 12 }, Border(ns))
		assert.equals(1, UnitFramesDB.global.borderStyleVersion)
		ns.Profiles:Switch("Raid")
		assert.same({ "Blizzard Raid", 12 }, Border(ns))
	end)

	it("stamps once: a gated profile follows the new default", function()
		local saved = Saved()
		saved.global = { borderStyleVersion = 1 }
		local ns = Load(saved, true)
		assert.same({ "FramesUI", 16 }, Border(ns))
	end)

	it("marks a fresh install without stamping", function()
		local ns = Load(nil, true)
		assert.is_true(ns.Config.freshInstall)
		assert.equals(1, UnitFramesDB.global.borderStyleVersion)
		assert.same({ "FramesUI", 16 }, Border(ns))
	end)

	it("imports an older string with the old border and a marked one as exported", function()
		local ns = Load(Saved(), true)
		ns.Profiles:Switch("Alt")
		local old = Encode({ addon = "UnitFrames", kind = "style", data = { theme = { fontSize = 14 }, units = {} } })
		assert.is_true(ns:ImportProfile(old))
		assert.same({ "Blizzard Tooltip", 12 }, Border(ns))
		assert.equals(14, ns.Config:GetTheme().fontSize)

		ns.Config:SetThemeValue("borderTexture", "FramesUI")
		ns.Config:SetThemeValue("borderSize", 16)
		local text = ns:ExportProfile()
		local payload = ns.Profiles:Decode(text)
		assert.equals(1, payload.data.borderStyle)
		assert.same({ "FramesUI", 16 }, { payload.data.theme.borderTexture, payload.data.theme.borderSize })
		ns.Profiles:Switch("Main")
		local ok, dropped = ns:ImportProfile(text)
		assert.is_true(ok)
		assert.same({}, dropped)
		assert.same({ "FramesUI", 16 }, Border(ns))
	end)

	it("upgrades the style inside an older all-settings string", function()
		local ns = Load(Saved(), true)
		ns.Profiles:Switch("Alt")
		local old = Encode({ addon = "UnitFrames", kind = "all", data = { style = { units = {} } } })
		assert.is_true(ns:ImportProfile(old))
		assert.same({ "Blizzard Tooltip", 12 }, Border(ns))
	end)

	it("lets built-in presets follow the current default", function()
		local ns = Load(Saved(), true)
		ns.Profiles:Switch("Alt")
		local apply = ns.Profiles:Prepare("style", { theme = {}, units = {} })
		apply()
		assert.same({ "FramesUI", 16 }, Border(ns))
	end)
end)
