local _, ns = ...
local Schema, Util = ns.Schema, ns.Util

--[[
Profiles: AceDB profile management and shareable strings.

Profile operations change style only. The active profile keeps its Edit Mode
positions through new/copy/reset; switching shows that profile's own ones.

Strings are "!UF<format>!" followed by native CBOR, deflated and base64
encoded (C_EncodingUtil, ns.Caps.encoding). They carry one kind of data:

  Profiles:RegisterKind(key, {
    label,                    -- as used mid-sentence ("style")
    export  = function() return data end,
    prepare = function(data) return apply, dropped end,  -- or nil, reason
    perProfile = false,       -- optional: not stored in the profile, so no
                              -- "import as a new profile"
    upgrade = function(data) end,  -- optional: brings a string's data from an
                              -- older version up to date before prepare
  })

prepare validates everything before anything is written and returns an
apply function plus the paths it skipped; apply then cannot fail. The core
"style" kind holds the theme and every unit's overrides; companions add
their own style data to it with RegisterStyleSection(key, { export, prepare,
upgrade }); the optional upgrade(data, theme) does for a section what a
kind's upgrade does, with the string's theme overrides.
The "all" kind bundles every other kind in one string.

Any string can also carry frame positions (Export with { positions = true }):
the active Edit Mode layout's position of every frame, outside the kind data.
Importing writes them into the active layout of the importing profile.
]]
local Profiles = { kinds = {}, kindOrder = {}, sections = {}, sectionOrder = {} }
ns.Profiles = Profiles

local FORMAT = 1
local MAX_NAME = 50

function Profiles:RegisterKind(key, kind)
	assert(not self.kinds[key], "Profiles: duplicate kind " .. key)
	self.kinds[key] = kind
	self.kindOrder[#self.kindOrder + 1] = key
end

function Profiles:RegisterStyleSection(key, section)
	assert(key ~= "theme" and key ~= "units" and not self.sections[key], "Profiles: bad style section " .. key)
	self.sections[key] = section
	self.sectionOrder[#self.sectionOrder + 1] = key
end

-- Profile management ------------------------------------------------------------

local function DB()
	return ns.Config.db
end

function Profiles:GetCurrent()
	return DB():GetCurrentProfile()
end

function Profiles:List()
	local list = DB():GetProfiles()
	table.sort(list)
	return list
end

function Profiles:Exists(name)
	return rawget(DB().profiles, name) ~= nil
end

local function CheckName(name)
	if type(name) ~= "string" then return nil, "Enter a profile name." end
	name = strtrim(name)
	if name == "" then return nil, "Enter a profile name." end
	if strlenutf8(name) > MAX_NAME then return nil, "Profile names are at most " .. MAX_NAME .. " characters." end
	return name
end

-- `base`, or "base 2", "base 3"... when that name is taken.
function Profiles:UniqueName(base)
	local name, index = base, 1
	while self:Exists(name) do
		index = index + 1
		name = base .. " " .. index
	end
	return name
end

function Profiles:Switch(name)
	if not self:Exists(name) then return false, "There is no profile named " .. tostring(name) .. "." end
	DB():SetProfile(name)
	return true
end

-- A new profile with default style and the current positions, made active.
function Profiles:Create(name)
	local reason
	name, reason = CheckName(name)
	if not name then return false, reason end
	if self:Exists(name) then return false, "A profile named " .. name .. " already exists." end
	-- AceDB fills in the defaults when the profile is first used.
	DB().profiles[name] = { positions = ns.Config:GetPositions() }
	DB():SetProfile(name)
	return true, name
end

-- Runs fn (an AceDB operation on the active profile) and then restores that
-- profile's positions.
local function KeepingPositions(fn)
	local positions = ns.Config:GetPositions()
	fn()
	ns.Config:SetPositions(positions)
	ns.EditMode:ApplyPositions()
end

-- Copies another profile's style (and companion settings) into the active one.
function Profiles:Copy(from)
	if from == self:GetCurrent() then return false, "Choose another profile to copy from." end
	if not self:Exists(from) then return false, "There is no profile named " .. tostring(from) .. "." end
	KeepingPositions(function() DB():CopyProfile(from) end)
	return true
end

function Profiles:Delete(name)
	if name == self:GetCurrent() then return false, "The active profile can't be deleted." end
	if not self:Exists(name) then return false, "There is no profile named " .. tostring(name) .. "." end
	DB():DeleteProfile(name)
	return true
end

-- Back to the default style, keeping positions.
function Profiles:Reset()
	KeepingPositions(function() DB():ResetProfile(false, true) end)
	ns.Config:ProfileChanged()
	return true
end

-- Strings -------------------------------------------------------------------------

function Profiles:IsSupported()
	return ns.Caps.encoding
end

-- options.positions: include the active layout's frame positions.
function Profiles:Export(kindKey, options)
	local kind = self.kinds[kindKey or "style"]
	assert(kind, "Profiles: unknown kind " .. tostring(kindKey))
	if not ns.Caps.encoding then return nil, "This client can't encode profile strings." end
	local payload = { addon = "UnitFrames", kind = kindKey or "style", version = ns.version, data = kind.export() }
	if options and options.positions then payload.positions = ns.EditMode:GetLayoutPositions() end
	local E = C_EncodingUtil
	local compressed = E.CompressString(E.SerializeCBOR(payload), Enum.CompressionMethod.Deflate,
		Enum.CompressionLevel.OptimizeForSize)
	return "!UF" .. FORMAT .. "!" .. E.EncodeBase64(compressed)
end

local DAMAGED = "The string is incomplete or damaged. Copy the whole string again."

-- The payload table of a string, or nil and a reason.
function Profiles:Decode(text)
	if not ns.Caps.encoding then return nil, "This client can't decode profile strings." end
	if type(text) ~= "string" then return nil, "Paste a UnitFrames string first." end
	text = text:gsub("%s+", "")
	if text == "" then return nil, "Paste a UnitFrames string first." end
	local format, body = text:match("^!UF(%d+)!(.+)$")
	if not format then return nil, "This is not a UnitFrames string." end
	if tonumber(format) > FORMAT then return nil, "This string needs a newer version of UnitFrames." end
	local E = C_EncodingUtil
	local compressed = E.DecodeBase64(body)
	local serialized = compressed and E.DecompressString(compressed, Enum.CompressionMethod.Deflate)
	if not serialized then return nil, DAMAGED end
	-- External data boundary: malformed CBOR raises; report it as damaged.
	local ok, payload = pcall(E.DeserializeCBOR, serialized)
	if not ok or type(payload) ~= "table" or payload.addon ~= "UnitFrames" or type(payload.kind) ~= "string" then
		return nil, DAMAGED
	end
	return payload
end

-- The payload of a string and the kind it holds, or nil and a reason.
function Profiles:Inspect(text)
	local payload, reason = self:Decode(text)
	if not payload then return nil, reason end
	local kind = self.kinds[payload.kind]
	if not kind then return nil, "This string holds data this setup can't import (" .. payload.kind .. ")." end
	return payload, kind
end

-- Validates decoded data of one kind (as a string would carry it) without
-- writing anything: an apply function and the skipped paths, or nil and a
-- reason. Built-in presets use it to apply style tables.
function Profiles:Prepare(kindKey, data)
	local kind = self.kinds[kindKey]
	assert(kind, "Profiles: unknown kind " .. tostring(kindKey))
	return kind.prepare(data)
end

local POINTS = { CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true,
	TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

local function Offset(value)
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- The positions of frames registered here with a valid anchor, plus the
-- skipped paths added to `dropped`.
local function PreparePositions(data, dropped)
	local positions = {}
	if type(data) ~= "table" then
		dropped[#dropped + 1] = "positions"
		return positions
	end
	for key, pos in pairs(data) do
		if ns.EditMode.frames[key] and type(pos) == "table" and POINTS[pos.point] and Offset(pos.x) and Offset(pos.y) then
			positions[key] = { point = pos.point, x = pos.x, y = pos.y }
		else
			dropped[#dropped + 1] = "positions." .. tostring(key)
		end
	end
	return positions
end

--[[
Imports a string. With `profileName` (different from the active profile) the
data goes into a new profile, created and made active; otherwise it replaces
the active profile's data. Positions the string carries go into the active
Edit Mode layout; without them the profile keeps its own.
Returns true, the skipped paths and the kind's label, or false and a reason;
nothing is written when it fails.
]]
function Profiles:Import(text, profileName)
	local payload, kind = self:Inspect(text)
	if not payload then return false, kind end
	-- Strings from older versions: kind data brought up to the current format.
	if kind.upgrade then kind.upgrade(payload.data) end
	local apply, dropped = kind.prepare(payload.data)
	if not apply then return false, dropped end
	dropped = dropped or {}
	local positions = payload.positions ~= nil and PreparePositions(payload.positions, dropped)
	if profileName and strtrim(profileName) ~= "" and strtrim(profileName) ~= self:GetCurrent() then
		if kind.perProfile == false then return false, kind.label .. " aren't stored per profile." end
		local ok, created = self:Create(profileName)
		if not ok then return false, created end
	end
	apply()
	if positions then ns.EditMode:SetLayoutPositions(positions) end
	return true, dropped, kind.label
end

-- The style kind ------------------------------------------------------------------

--[[
Style data carries borderStyle (Config.BORDER_STYLE_VERSION) and the theme's
border keys even where they equal the default, so a string keeps its border
when the default changes. A string without the marker was exported while
the old border was the default: importing it fills that border in where the
string sets none. unitParts (Config.UNIT_PARTS_VERSION) does the same for the
parts that were off (Config.LEGACY_UNIT_PARTS). Built-in presets (Profiles:Prepare) are not strings and
follow the current default.
]]
local BORDER_KEYS = { "borderTexture", "borderSize" }

local function UpgradeStyle(data)
	if type(data) ~= "table" then return end
	if data.borderStyle == nil then
		if data.theme == nil then data.theme = {} end
		if type(data.theme) == "table" then ns.Config.StampLegacyBorder(data.theme) end
	end
	if data.unitParts == nil then
		if data.units == nil then data.units = {} end
		if type(data.units) == "table" then ns.Config.StampLegacyUnits(data.units) end
	end
	for _, key in ipairs(Profiles.sectionOrder) do
		local section = Profiles.sections[key]
		if section.upgrade and type(data[key]) == "table" then
			section.upgrade(data[key], type(data.theme) == "table" and data.theme or nil)
		end
	end
end

local function ExportStyle()
	local data = { theme = ns.Config:GetThemeOverrides(), units = {}, borderStyle = ns.Config.BORDER_STYLE_VERSION,
		unitParts = ns.Config.UNIT_PARTS_VERSION }
	local theme = ns.Config:GetTheme()
	for _, key in ipairs(BORDER_KEYS) do data.theme[key] = theme[key] end
	for _, unit in ipairs(ns.Units.order) do
		local overrides = ns.Config:GetUnitConfig(unit)
		if next(overrides) then data.units[unit] = Util.Copy(overrides) end
	end
	for _, key in ipairs(Profiles.sectionOrder) do
		data[key] = Profiles.sections[key].export()
	end
	return data
end

local function Prefixed(dropped, prefix, list)
	for _, path in ipairs(list or {}) do dropped[#dropped + 1] = prefix .. path end
end

-- Style data keys of the core; the others belong to style sections.
local CORE_KEYS = { theme = true, units = true, borderStyle = true, unitParts = true }

local function PrepareStyle(data)
	if type(data) ~= "table" then return nil, DAMAGED end
	local dropped = {}
	local theme = Schema.Sanitize(ns.Theme.schema, data.theme, "theme.", dropped)
	local units = {}
	local imported = type(data.units) == "table" and data.units or {}
	for _, unit in ipairs(ns.Units.order) do
		local config = ns.Units:MigrateConfig(Util.Copy(imported[unit]))
		units[unit] = Schema.Sanitize(ns.Units:GetSchema(unit), config, "units." .. unit .. ".", dropped)
	end
	for unit in pairs(imported) do
		if not ns.Units.definitions[unit] then dropped[#dropped + 1] = "units." .. tostring(unit) end
	end
	local applies = {}
	for _, key in ipairs(Profiles.sectionOrder) do
		if data[key] ~= nil then
			local apply, sectionDropped = Profiles.sections[key].prepare(data[key])
			if not apply then return nil, sectionDropped end
			applies[#applies + 1] = apply
			Prefixed(dropped, key .. ".", sectionDropped)
		end
	end
	-- Data of companions that aren't loaded here (or unknown keys).
	for key in pairs(data) do
		if not CORE_KEYS[key] and not Profiles.sections[key] then
			dropped[#dropped + 1] = tostring(key)
		end
	end
	return function()
		for _, unit in ipairs(ns.Units.order) do
			ns.Config:UnitStore(unit):Replace(units[unit])
		end
		for _, apply in ipairs(applies) do apply() end
		-- Last: one ThemeChanged restyles everything with the new units.
		ns.Config:ReplaceTheme(theme)
	end, dropped
end

Profiles:RegisterKind("style", { label = "style", export = ExportStyle, prepare = PrepareStyle, upgrade = UpgradeStyle })

-- Every kind ------------------------------------------------------------------------

local ALL = "all"

local function ExportAll()
	local data = {}
	for _, key in ipairs(Profiles.kindOrder) do
		if key ~= ALL then data[key] = Profiles.kinds[key].export() end
	end
	return data
end

-- The style must import; other kinds that this setup lacks or that refuse
-- (bindings of another class) are skipped and listed with the reason.
local function PrepareAll(data)
	if type(data) ~= "table" or data.style == nil then return nil, DAMAGED end
	local applies, dropped = {}, {}
	for _, key in ipairs(Profiles.kindOrder) do
		if key ~= ALL and data[key] ~= nil then
			local apply, result = Profiles.kinds[key].prepare(data[key])
			if apply then
				applies[#applies + 1] = apply
				Prefixed(dropped, key == "style" and "" or key .. ".", result)
			elseif key == "style" then
				return nil, result
			else
				dropped[#dropped + 1] = Profiles.kinds[key].label .. " (" .. result .. ")"
			end
		end
	end
	for key in pairs(data) do
		if key == ALL or not Profiles.kinds[key] then dropped[#dropped + 1] = tostring(key) end
	end
	return function()
		for _, apply in ipairs(applies) do apply() end
	end, dropped
end

Profiles:RegisterKind(ALL, { label = "all settings", export = ExportAll, prepare = PrepareAll,
	upgrade = function(data) if type(data) == "table" then UpgradeStyle(data.style) end end })

-- Public API on the UnitFrames handle (setup tools such as Wago) --------------------

function ns:ExportProfile()
	return Profiles:Export("style")
end

-- Returns true and the skipped paths, or false and a reason.
function ns:ImportProfile(text, profileName)
	return Profiles:Import(text, profileName)
end

function ns:SetProfile(name)
	return Profiles:Switch(name)
end

function ns:GetProfileKeys()
	return Profiles:List()
end

function ns:GetCurrentProfile()
	return Profiles:GetCurrent()
end
