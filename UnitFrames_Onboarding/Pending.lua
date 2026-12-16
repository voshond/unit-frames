local _, ob = ...
local UF = UnitFrames
local Util, Schema = UF.Util, UF.Schema
local Presets = ob.Presets

--[[
The choices made so far: a look, the Customise choices the user made
(`choices`, kept when switching looks) and extras. Nothing is saved until
Apply; Style() composes a fresh style table from the look each time, so
size and text size scale it once, and Resolved() gives its effective values.

A choice the look can't honour (its `incompatible`) stays in `choices` but
writes nothing; it comes back on a look that can.
]]
local Pending = {}
ob.Pending = Pending

-- Effective values of a style: { theme, units = { [unit] = resolved }, timers }.
function Pending.Resolve(style)
	local theme = Schema.Defaults(UF.Theme.schema, style.theme)
	local resolved = { theme = theme, units = {}, timers = Schema.Resolve(UF.Timers:GetSchema(), style.timers, theme) }
	for _, unit in ipairs(UF.Units.order) do
		resolved.units[unit] = Schema.Resolve(UF.Units:GetSchema(unit), style.units[unit], theme)
	end
	return resolved
end

-- `value` rounded and kept inside the range of the option at `path`.
local function Fit(schema, path, value)
	local opt = Schema.Find(schema, path)
	value = math.floor(value + 0.5)
	return math.max(opt.min or value, math.min(opt.max or value, value))
end

local SCALED_BARS = { "width", "health.height", "power.height", "castbar.height" }

-- Scales every frame's width and bar heights from their effective values.
local function Scale(style, factor)
	if factor == 1 then return end
	local resolved = Pending.Resolve(style)
	for _, unit in ipairs(UF.Units.order) do
		local schema = UF.Units:GetSchema(unit)
		for _, path in ipairs(SCALED_BARS) do
			Util.SetPath(style.units[unit], path, Fit(schema, path, Util.GetPath(resolved.units[unit], path) * factor))
		end
	end
end

local TEXT_SLOTS = { "left", "center", "right", "belowLeft", "belowRight" }

-- Every text size path of a unit: the rows' slots and the castbar's texts.
local function TextPaths(unit)
	local paths = { "castbar.name.size", "castbar.time.size" }
	for _, row in ipairs({ "health", "power" }) do
		for _, slot in ipairs(TEXT_SLOTS) do paths[#paths + 1] = row .. "." .. slot .. ".size" end
	end
	if unit == "player" then paths[#paths + 1] = "experience.center.size" end
	return paths
end

-- Scales the theme font and every text size set on the frames.
local function ScaleText(style, factor)
	if factor == 1 then return end
	local resolved = Pending.Resolve(style)
	style.theme.fontSize = Fit(UF.Theme.schema, "fontSize", resolved.theme.fontSize * factor)
	for _, unit in ipairs(UF.Units.order) do
		local schema = UF.Units:GetSchema(unit)
		for _, path in ipairs(TextPaths(unit)) do
			local size = Util.GetPath(resolved.units[unit], path)
			if type(size) == "number" then Util.SetPath(style.units[unit], path, Fit(schema, path, size * factor)) end
		end
	end
end

--[[
Square looks: every frame as tall as it is wide, its border and power
included, measured with the layout the frames use. The health row takes the
difference within its limits; past them the width follows the height.
Castbars and auras below the frame stay outside.
]]
local function Square(style)
	local resolved = Pending.Resolve(style)
	for _, unit in ipairs(UF.Units.order) do
		local cfg, schema = resolved.units[unit], UF.Units:GetSchema(unit)
		local spec = UF.Units:GetSpec(UF.Units:GetDefinition(unit))
		local layout = UF.UnitFrameLayout.Compute(spec, cfg)
		cfg.health.height = Fit(schema, "health.height", cfg.health.height + layout.width - layout.height)
		Util.SetPath(style.units[unit], "health.height", cfg.health.height)
		local height = UF.UnitFrameLayout.Compute(spec, cfg).height
		if height ~= layout.width then Util.SetPath(style.units[unit], "width", Fit(schema, "width", height)) end
	end
end

-- A look as shipped, for the gallery cards.
function Pending.PresetStyle(preset)
	local style = Presets.Compose(preset)
	if preset.square then Square(style) end
	return style
end

function Pending:Reset()
	self.preset = Presets.byId.default
	self.choices, self.extras, self.extraChoices = {}, {}, {}
	self.recommended = false
	self.newProfile = true
	self.result = nil
	self:Changed()
end

function Pending:Changed()
	self.style, self.resolved = nil, nil
	if self.onChange then self.onChange() end
end

-- Another look: Customise choices and extras stay.
function Pending:SelectPreset(id)
	self.preset = Presets.byId[id]
	self:Changed()
end

-- Back to the look as shipped.
function Pending:ResetToPreset()
	self.choices = {}
	self:Changed()
end

-- Why the current look ignores the choice of `key`, or nil.
function Pending:IncompatibleReason(key)
	return self.choices[key] ~= nil and (self.preset.incompatible or {})[key] or nil
end

-- The choices the current look ignores: { key, value, reason } in tweak order.
function Pending:Incompatible()
	local list = {}
	for _, tweak in ipairs(Presets.tweaks) do
		local reason = self:IncompatibleReason(tweak.key)
		if reason then list[#list + 1] = { key = tweak.key, value = self.choices[tweak.key], reason = reason } end
	end
	return list
end

-- The user's choice of `key` when this look honours it.
function Pending:Honoured(key)
	if self:IncompatibleReason(key) then return nil end
	return self.choices[key]
end

-- The effective value of a choice the style has no field for.
function Pending:Choice(key)
	local value = self:Honoured(key)
	if value ~= nil then return value end
	if key == "density" then return self.preset.density end
	return Presets.TWEAK_DEFAULTS[key]
end

-- The look and the choices, without extras or scaling.
local function Compose(self)
	local style = Presets.Compose(self.preset, self:Choice("density"))
	for _, tweak in ipairs(Presets.tweaks) do
		local value = self:Honoured(tweak.key)
		if value ~= nil and tweak.write then tweak.write(style, value) end
	end
	return style
end

function Pending:Style()
	if not self.style then
		local style = Compose(self)
		-- An extra this look no longer offers keeps its choice but writes nothing.
		for _, extra in ipairs(Presets.extras) do
			local value = self.extras[extra.key]
			if value ~= nil and Presets.Available(extra, self) then extra.write(style, value, self:GetExtraChoice(extra.key)) end
		end
		Scale(style, Presets.SIZES[self:Choice("size")])
		ScaleText(style, Presets.TEXT_SIZES[self:Choice("textSize")])
		if self.preset.square then Square(style) end
		self.style = style
	end
	return self.style
end

function Pending:Resolved()
	if not self.resolved then self.resolved = Pending.Resolve(self:Style()) end
	return self.resolved
end

function Pending:GetTweak(key)
	return Presets.tweaksByKey[key].read(self:Resolved(), self)
end

function Pending:SetTweak(key, value)
	self.choices[key] = value
	self:Changed()
end

-- Whether the user changed anything this look would show differently.
function Pending:IsCustomised()
	return next(self.choices) ~= nil
end

function Pending:GetExtra(key)
	return Presets.extrasByKey[key].read(self:Resolved(), self)
end

function Pending:SetExtra(key, enabled)
	self.extras[key] = enabled
	self:Changed()
end

function Pending:GetExtraChoice(key)
	local extra = Presets.extrasByKey[key]
	if not extra.choices then return nil end
	return self.extraChoices[key] or extra.choice(self)
end

-- Picking a choice also switches its extra on.
function Pending:SetExtraChoice(key, value)
	self.extraChoices[key], self.extras[key] = value, true
	self:Changed()
end

--[[
Switches on, once, the extras recommended for the player's class and level
that are off and untouched. They stay ordinary choices: switching one off
keeps it off. Returns the keys it switched on.
]]
function Pending:Recommend()
	if self.recommended then return {} end
	self.recommended = true
	local keys = {}
	for _, extra in ipairs(Presets.extras) do
		if self.extras[extra.key] == nil and Presets.Recommended(extra, self) and not self:GetExtra(extra.key) then
			self.extras[extra.key] = true
			keys[#keys + 1] = extra.key
		end
	end
	if #keys > 0 then self:Changed() end
	return keys
end

function Pending:SetNewProfile(enabled)
	self.newProfile = enabled and true or false
end

-- The profile Apply would create.
function Pending:ProfileName()
	return UF.Profiles:UniqueName(self.preset.name .. " look")
end

--[[
Saves the composed style through the same validation as an imported string:
into a new profile named after the look (made active, keeping positions), or
over the active profile. Returns true and the profile's name, or false and a
reason; nothing is written when it fails or in combat, where restyling the
secure unit frames is protected.
]]
function Pending:Apply()
	if InCombatLockdown() then return false, "You can't change your frames in combat." end
	local apply, reason = UF.Profiles:Prepare("style", self:Style())
	if not apply then return false, reason end
	if self.newProfile then
		local ok, created = UF.Profiles:Create(self:ProfileName())
		if not ok then return false, created end
	end
	apply()
	UF.FirstRun:MarkDone()
	self.result = UF.Profiles:GetCurrent()
	return true, self.result
end
