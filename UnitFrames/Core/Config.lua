local _, ns = ...
local Schema, Util = ns.Schema, ns.Util

-- Profile storage (AceDB). The profile only stores values that differ from
-- the schema defaults; AceDB strips everything else on logout.
local Config = {}
ns.Config = Config

-- Bumped before every ThemeChanged. Theme-derived caches compare it instead of
-- listening themselves: listeners run in no fixed order, so a refresh could
-- otherwise read a cache that has not been invalidated yet.
Config.themeRevision = 0

local function ThemeChanged(path)
	Config.themeRevision = Config.themeRevision + 1
	ns.Events:Fire("ThemeChanged", path)
end

local function BuildDefaults()
	return {
		profile = {
			theme = Schema.Defaults(ns.Theme.schema),
			-- Per unit frame: only the user's changes; defaults come from the schema.
			units = { ["*"] = {} },
			-- Frame positions per Edit Mode layout name: positions[layout][frameKey] = { point, x, y }
			positions = { ["*"] = {} },
		},
		global = {
			minimap = { hide = false },
			-- Getting started (UnitFrames_Onboarding): finished or skipped once.
			onboarding = { done = false },
		},
	}
end

-- Every character gets a profile of its own, once: one still using the
-- shared "Default" profile (new characters and those from before) moves to a
-- copy of it, with its style, positions and companion data. Afterwards a
-- deliberate choice of any profile, Default included, stays.
local function OwnProfile(db)
	local own = db.keys.char
	-- An opaque character name can't name a profile; stay on Default.
	if issecretvalue(own) or db.char.ownProfile then return end
	db.char.ownProfile = true
	if db:GetCurrentProfile() ~= "Default" or own == "Default" then return end
	local exists = rawget(db.profiles, own) ~= nil
	db:SetProfile(own)
	if not exists then db:CopyProfile("Default") end
end

--[[
The border every profile drew before "FramesUI" became the default, and
the stamp that keeps it. AceDB stores only values that differ from the
defaults, so a profile that never set a border follows the default. Before
AceDB loads, the stamp writes the old border into every raw profile without
one. While the default is still the old border AceDB strips the stamp at
logout, so it runs on every load; the first load with a new default stamps
for good and sets global.borderStyleVersion. A fresh install only sets it.
]]
Config.LEGACY_BORDER = { borderTexture = "Blizzard Tooltip", borderSize = 12 }
Config.BORDER_STYLE_VERSION = 1

-- Whether the theme's border default differs from the old one.
local function BorderDefaultChanged()
	for key, value in pairs(Config.LEGACY_BORDER) do
		if Schema.Find(ns.Theme.schema, key).default ~= value then return true end
	end
	return false
end

-- Fills the old border into a theme table where it has none.
function Config.StampLegacyBorder(theme)
	for key, value in pairs(Config.LEGACY_BORDER) do
		if theme[key] == nil then theme[key] = value end
	end
end

--[[
The group panel (ClickGrid) defaults up to v1.9.0, and the stamp that keeps
them, for the same reason as the border's. It runs here, on the raw saved
variables, so it also covers profiles that never changed a group setting and
players who have ClickGrid switched off. It runs once per install and sets
global.groupDefaultsVersion; later profiles start with the new defaults. A
group default that changes again belongs in this table with a new version.
]]
Config.GROUP_DEFAULTS_VERSION = 1
Config.LEGACY_GROUPS = {
	settings = {
		panel = { hideBlizzardFrames = false },
		indicators = { threat = false, dispel = false, target = false },
	},
	member = {
		lowHealth = { enabled = false },
		range = { enabled = false },
		auras = { debuffs = { enabled = false, size = 16 } },
	},
}
-- Member debuff options that followed Global Settings > Aura Icons and now
-- have a default of their own: the stamp takes the theme's value first.
Config.LEGACY_GROUP_DEBUFFS = { filter = "HARMFUL", alignment = "start", offsetY = 0 }

-- Fills `values` into `target` where it has none, group by group.
local function Fill(target, values)
	for key, value in pairs(values) do
		if type(value) == "table" then
			if target[key] == nil then target[key] = {} end
			if type(target[key]) == "table" then Fill(target[key], value) end
		elseif target[key] == nil then
			target[key] = value
		end
	end
end

-- Fills the old group defaults into ClickGrid data ({ settings, member, ... })
-- where it has none. `theme`: the theme overrides saved with it, or nil.
function Config.StampLegacyGroups(data, theme)
	local shared = Util.GetPath(theme or {}, "auras.debuffs")
	if type(shared) ~= "table" then shared = {} end
	local debuffs = {}
	for key, value in pairs(Config.LEGACY_GROUP_DEBUFFS) do
		if shared[key] ~= nil then value = shared[key] end
		debuffs[key] = value
	end
	Fill(data, Config.LEGACY_GROUPS)
	Fill(data, { member = { auras = { debuffs = debuffs } } })
end

local function Table(parent, key)
	if type(parent[key]) ~= "table" then parent[key] = {} end
	return parent[key]
end

-- AceDB drops empty namespace profiles at logout, so the profile names come
-- from the core's profiles, the characters' keys and the namespace together.
local function StampGroupProfiles(saved)
	if type(saved.global) == "table" and saved.global.groupDefaultsVersion ~= nil then return end
	local groups = Table(Table(Table(saved, "namespaces"), "ClickGrid"), "profiles")
	local profiles = type(saved.profiles) == "table" and saved.profiles or {}
	local names = {}
	for name in pairs(profiles) do names[name] = true end
	for name in pairs(groups) do names[name] = true end
	for _, name in pairs(type(saved.profileKeys) == "table" and saved.profileKeys or {}) do names[name] = true end
	for name in pairs(names) do
		local profile = profiles[name]
		local theme = type(profile) == "table" and type(profile.theme) == "table" and profile.theme or nil
		Config.StampLegacyGroups(Table(groups, name), theme)
	end
end

local function StampProfiles(saved)
	local changed = BorderDefaultChanged()
	if saved == nil then
		return changed
	end
	if type(saved.global) == "table" and saved.global.borderStyleVersion == Config.BORDER_STYLE_VERSION then
		return false
	end
	for _, profile in pairs(type(saved.profiles) == "table" and saved.profiles or {}) do
		if type(profile) == "table" then
			if type(profile.theme) ~= "table" then profile.theme = {} end
			Config.StampLegacyBorder(profile.theme)
		end
	end
	return changed
end

--[[
Unit frame parts that are on by default since the version after v1.9.0, and
the stamp that keeps them off in older profiles: the pet frame was bare, and
the player frame had no low health warning. Before AceDB loads, the first
load with the new defaults writes the old switches into every profile that
never set them, and sets global.unitPartsVersion. A fresh install only sets it.
Totems are not here: they bring back icons that Blizzard's hidden frame had.
]]
Config.LEGACY_UNIT_PARTS = {
	pet = { "health", "power", "auras", "raidTarget", "border", "happiness" },
	player = { "lowHealth" },
}
Config.UNIT_PARTS_VERSION = 1

-- Switches off the parts a units table doesn't mention.
function Config.StampLegacyUnits(units)
	for unit, keys in pairs(Config.LEGACY_UNIT_PARTS) do
		if type(units[unit]) ~= "table" then units[unit] = {} end
		for _, key in ipairs(keys) do
			local part = units[unit][key]
			if type(part) ~= "table" then part = {}; units[unit][key] = part end
			if part.enabled == nil then part.enabled = false end
		end
	end
end

local function StampUnits(saved)
	if saved == nil or type(saved.global) == "table" and saved.global.unitPartsVersion == Config.UNIT_PARTS_VERSION then return end
	if type(saved.profiles) ~= "table" then saved.profiles = {} end
	-- AceDB drops a profile without any change at logout; its characters still name it.
	for _, name in pairs(type(saved.profileKeys) == "table" and saved.profileKeys or {}) do
		if saved.profiles[name] == nil then saved.profiles[name] = {} end
	end
	for _, profile in pairs(saved.profiles) do
		if type(profile) == "table" then
			if type(profile.units) ~= "table" then profile.units = {} end
			Config.StampLegacyUnits(profile.units)
		end
	end
end

function Config:Initialize()
	-- No saved variables yet: a first install, offered the Getting started guide.
	self.freshInstall = UnitFramesDB == nil
	local stamped = StampProfiles(UnitFramesDB)
	StampUnits(UnitFramesDB)
	if UnitFramesDB then StampGroupProfiles(UnitFramesDB) end
	self.db = LibStub("AceDB-3.0"):New("UnitFramesDB", BuildDefaults(), true)
	if stamped then self.db.global.borderStyleVersion = Config.BORDER_STYLE_VERSION end
	self.db.global.unitPartsVersion = Config.UNIT_PARTS_VERSION
	self.db.global.groupDefaultsVersion = Config.GROUP_DEFAULTS_VERSION
	OwnProfile(self.db)
	local function OnProfile()
		self:ProfileChanged()
	end
	self.db.RegisterCallback(self, "OnProfileChanged", OnProfile)
	self.db.RegisterCallback(self, "OnProfileCopied", OnProfile)
	self.db.RegisterCallback(self, "OnProfileReset", OnProfile)
end

-- Everything that reads the profile refreshes: positions on ProfileChanged,
-- styles (unit frames, ClickGrid, previews) on ThemeChanged.
function Config:ProfileChanged()
	ns.Events:Fire("ProfileChanged")
	ThemeChanged()
end

-- Before ADDON_LOADED (and in offline tests) the static defaults are used.
-- Inside WithTheme a preview's own theme is returned instead.
function Config:GetTheme()
	if self.previewTheme then return self.previewTheme end
	if self.db then
		return self.db.profile.theme
	end
	self.defaultTheme = self.defaultTheme or Schema.Defaults(ns.Theme.schema)
	return self.defaultTheme
end

-- Runs fn with `theme` as the effective theme, for previews of a style that
-- isn't saved (Getting started presets). Theme-derived caches see a revision
-- of their own, so neither the preview nor the live frames reuse the other's.
-- The previous theme is restored even when fn raises; the error still raises.
local previewRevision = 0
function Config:WithTheme(theme, fn, ...)
	local previous, revision = self.previewTheme, self.themeRevision
	previewRevision = previewRevision - 1
	self.previewTheme, self.themeRevision = theme, previewRevision
	local ok, err = pcall(fn, ...)
	self.previewTheme, self.themeRevision = previous, revision
	if not ok then error(err, 0) end
end

function Config:GetThemeDefaults()
	self.themeDefaults = self.themeDefaults or Schema.Defaults(ns.Theme.schema)
	return self.themeDefaults
end

-- The value at `path` if it differs from the default, else nil. AceDB copies
-- defaults into the profile, so "is it set" has to be answered by comparing.
function Config:GetThemeOverride(path)
	local value = Util.GetPath(self:GetTheme(), path)
	if Util.Equals(value, Util.GetPath(self:GetThemeDefaults(), path)) then
		return nil
	end
	return value
end

-- Only the options that differ from the defaults, as a fresh table.
local function Overrides(schema, values, defaults)
	local out = {}
	for _, opt in ipairs(schema) do
		local value, default = values[opt.key], defaults[opt.key]
		if opt.type == "group" and type(value) == "table" then
			local group = Overrides(opt.schema, value, default or {})
			if next(group) then out[opt.key] = group end
		elseif value ~= nil and not Util.Equals(value, default) then
			out[opt.key] = Util.Copy(value)
		end
	end
	return out
end

function Config:GetThemeOverrides()
	return Overrides(ns.Theme.schema, self:GetTheme(), self:GetThemeDefaults())
end

-- Replaces the whole theme with the defaults plus `overrides` (validated by
-- the caller), firing one ThemeChanged.
function Config:ReplaceTheme(overrides)
	local theme = self:GetTheme()
	wipe(theme)
	Util.Merge(theme, self:GetThemeDefaults())
	local function Apply(schema, values, prefix)
		for _, opt in ipairs(schema) do
			local value = values[opt.key]
			if opt.type == "group" and type(value) == "table" then
				Apply(opt.schema, value, prefix .. opt.key .. ".")
			elseif value ~= nil then
				-- Whole values: a three-channel colour must not keep a default alpha.
				Util.SetPath(theme, prefix .. opt.key, Util.Copy(value))
			end
		end
	end
	Apply(ns.Theme.schema, overrides or {}, "")
	ThemeChanged()
end

-- value nil resets the option to its default.
function Config:SetThemeValue(path, value)
	if value == nil then
		value = Util.Copy(Util.GetPath(self:GetThemeDefaults(), path))
	end
	Util.SetPath(self:GetTheme(), path, value)
	ThemeChanged(path)
end

-- Unit frames -------------------------------------------------------------------

function Config:GetUnitConfig(unit)
	if self.db then
		return ns.Units:MigrateConfig(self.db.profile.units[unit])
	end
	self.unitConfigs = self.unitConfigs or {}
	self.unitConfigs[unit] = self.unitConfigs[unit] or {}
	return self.unitConfigs[unit]
end

-- The write path for one unit's style. The saved table keeps its identity;
-- every change fires UnitConfigChanged(unit, path), path nil for all of it.
function Config:UnitStore(unit)
	self.unitStores = self.unitStores or {}
	local store = self.unitStores[unit]
	if not store then
		store = ns.Store:New({
			schema = function() return ns.Units:GetSchema(unit) end,
			read = function() return self:GetUnitConfig(unit) end,
			theme = true,
			changed = function(path) ns.Events:Fire("UnitConfigChanged", unit, path) end,
		})
		self.unitStores[unit] = store
	end
	return store
end

-- value nil removes the change (back to the default).
function Config:SetUnitValue(unit, path, value)
	self:UnitStore(unit):Set(path, value)
end

-- Positions -------------------------------------------------------------------------

function Config:GetPosition(layout, key)
	if not self.db then
		return nil
	end
	return self.db.profile.positions[layout or "default"][key]
end

function Config:SetPosition(layout, key, point, x, y)
	self.db.profile.positions[layout or "default"][key] = { point = point, x = x, y = y }
end

-- Every layout's positions, copied (profile operations that keep them).
function Config:GetPositions()
	return Util.Copy(self.db.profile.positions)
end

function Config:SetPositions(positions)
	local stored = self.db.profile.positions
	wipe(stored)
	Util.Merge(stored, positions)
end
