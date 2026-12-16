local _, wb = ...
local UF = UnitFrames
local Util = UF.Util
local Workbench = wb.Workbench

--[[
Quick settings: the Workbench's landing page. The nav lists Player, Target
and Focus; the page shows the common settings of the chosen frame beside its
preview. Every control reads and writes that unit's saved style through its
store (Config:UnitStore), so the unit's own pages, the live frame and this
page stay in step, and other units are never touched. The fields are its
own (a storeId of their own), so each real setting keeps one canonical page.
]]
local UNITS = { "player", "target", "focus" }
local TEXT_ROWS, TEXT_SLOTS = { "health", "power" }, { "left", "center", "right", "belowLeft", "belowRight" }
-- Where the health value usually sits, first match wins.
local VALUE_SLOTS = { "right", "belowRight", "belowLeft", "center", "left" }

local function Range(path)
	return UF.Schema.Find(UF.Units:GetSchema("player"), path)
end

local HEALTH_TEXTS = {
	{ "health:percent", "Percent" }, { "health:current", "Current" }, { "health:value", "Current / max" },
	{ "health:current:percent", "Current | percent" }, { "health:value:percent", "Current / max | percent" },
	{ "health:missing", "Missing" }, { "none", "Hidden" },
}

local PORTRAITS = { { "off", "Off" }, { "3D", "3D" }, { "2D", "Painted" }, { "class", "Class icon" } }

local SCHEMA = {
	{ key = "width", type = "range", label = "Width", min = Range("width").min, max = Range("width").max, step = 1 },
	{ key = "healthHeight", type = "range", label = "Health height", min = Range("health.height").min,
		max = Range("health.height").max, step = 1 },
	{ key = "textSize", type = "range", label = "Text size", min = 6, max = 40, step = 1,
		tooltip = "The health name text's size. Every other health and power text moves by as much, so their differences stay." },
	{ key = "healthColor", type = "select", label = "Health colour", values = UF.Units.HEALTH_COLOR_MODES },
	{ key = "healthText", type = "select", label = "Health text", values = HEALTH_TEXTS,
		tooltip = "What the text showing health shows. Other texts and custom texts stay as they are." },
	{ key = "portrait", type = "select", label = "Portrait", values = PORTRAITS },
	{ key = "power", type = "toggle", label = "Show power bar" },
	{ key = "auras", type = "toggle", label = "Show buffs and debuffs" },
	{ key = "castbar", type = "toggle", label = "Show cast bar" },
}
local Quick = { SCHEMA = SCHEMA }
wb.Quick = Quick

-- The health slot that shows a value, or nil.
local function ValueSlot(health)
	for _, key in ipairs(VALUE_SLOTS) do
		local slot = health[key]
		local format = slot.enabled and slot.format or ""
		if format:find("^health:") or format:find("^bar:") then return key, format:gsub("^bar:", "health:") end
	end
end

-- Fields with a single saved path; the rest read and write by hand below.
local PATHS = { width = "width", healthHeight = "health.height", healthColor = "health.colorMode",
	power = "power.enabled", auras = "auras.enabled", castbar = "castbar.enabled" }

local READ = {
	textSize = function(resolved) return resolved.health.left.size end,
	healthText = function(resolved)
		local _, format = ValueSlot(resolved.health)
		return format or "none"
	end,
	portrait = function(resolved) return resolved.portrait.enabled and resolved.portrait.mode or "off" end,
}

-- Explicit overrides behind a field, for the label's "changed" colour.
local SAVED = {
	textSize = "health.left.size",
	portrait = "portrait.enabled",
}

local WRITE = {
	-- Moves every health and power text by the same step.
	textSize = function(store, value)
		return store:Edit("", function(group, resolved)
			local step = value - resolved.health.left.size
			for _, row in ipairs(TEXT_ROWS) do
				for _, slot in ipairs(TEXT_SLOTS) do
					local size = resolved[row][slot].size
					Util.SetPath(group, row .. "." .. slot .. ".size", math.max(6, math.min(40, size + step)))
				end
			end
		end)
	end,
	healthText = function(store, value)
		return store:Edit("health", function(group, resolved)
			local key = ValueSlot(resolved)
			if value == "none" then
				if key then Util.SetPath(group, key .. ".format", "none") end
				return
			end
			key = key or "right"
			Util.SetPath(group, key .. ".format", value)
			Util.SetPath(group, key .. ".enabled", true)
		end)
	end,
	portrait = function(store, value)
		return store:Edit("portrait", function(group)
			group.enabled = value ~= "off"
			if value ~= "off" then group.mode = value end
		end)
	end,
}

-- The page's values from a unit's resolved style.
function Quick.Values(resolved)
	local values = {}
	for key, path in pairs(PATHS) do values[key] = Util.GetPath(resolved, path) end
	for key, read in pairs(READ) do values[key] = read(resolved) end
	return values
end

-- The inspector target for `unit`: every write goes through its store.
function Quick.Target(unit)
	local store = UF.Config:UnitStore(unit)
	return {
		schema = SCHEMA,
		resets = false,
		get = function(key)
			local path = PATHS[key] or SAVED[key]
			if not path then return nil end
			return store:Get(path)
		end,
		set = function(key, value)
			if PATHS[key] then return store:Set(PATHS[key], value) end
			return WRITE[key](store, value)
		end,
		resolved = function() return Quick.Values(store:Resolved()) end,
		source = function(key)
			local path = PATHS[key] or SAVED[key]
			return path and store:Get(path) ~= nil and "Saved in this profile" or "From the frame's defaults"
		end,
	}
end

-- The chosen frame, remembered with the entry.
local function Unit()
	local state = Workbench:GetState(Workbench.entries.quick)
	return state.unit or "player"
end

-- The frame with its saved style and sample values, refreshed on every apply.
local function Create(stage)
	local unit = Unit()
	local component = UF.Units:CreateFrame(unit, stage)
	local handle = Workbench.ComponentHandle("uf", component, function() return UF.Config:GetUnitConfig(unit) end)
	local apply = handle.Apply
	function handle.Apply(self, config)
		apply(self, config)
		local values = UF.Units:GetSample(unit)
		values.showCast = true
		values.health = math.floor(values.healthMax * 0.65)
		UF.Units:ShowSample(component, values)
	end
	handle.unit = unit
	return handle
end

Workbench:Register({
	id = "quick",
	category = "Quick settings",
	name = "Quick settings",
	scope = "The chosen frame in the active profile",
	settingsTargets = function() return { { id = "style", schema = SCHEMA } } end,
	navTitle = "Quick settings",
	navItems = function()
		local items = {}
		for _, unit in ipairs(UNITS) do items[#items + 1] = { value = unit, text = UF.Units:GetDefinition(unit).label } end
		return items
	end,
	navValue = Unit,
	onNavSelect = function(_, unit)
		Workbench:GetState(Workbench.entries.quick).unit = unit
		Workbench:Select("quick")
	end,
	autoSize = true,
	size = { 230, 60 },
	-- Its own and the unit pages' edits, and profile switches, restyle the preview.
	refreshOn = { "UnitConfigChanged", "ProfileChanged" },
	create = Create,
	styleTarget = function(handle) return Quick.Target(handle.unit) end,
})
