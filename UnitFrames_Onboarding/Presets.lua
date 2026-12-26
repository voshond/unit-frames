local _, ob = ...
local UF = UnitFrames
local Util = UF.Util

--[[
Getting started data. A look's style has the shape of a style string's data
(Core/Profiles.lua: theme, units, sections such as timers), so it goes
through the same validation as an import. Missing parts mean defaults: every
look replaces the theme, all unit frames and the timers.

A look is composed from three parts, merged in this order:
  layout      frame sizes and where the texts sit, per unit
  appearance  theme, health colour and portraits
  gameplay    castbars, auras and timers
and offers three densities of text (Presets.DENSITIES) for the main frames.

Tweaks (Customise) and extras change a composed copy of a look:
  write(style, value, choice)       change the style table
  read(resolved, pending) -> value  the current choice, from Pending:Resolved()
A look lists the tweaks it can't honour in `incompatible`, with the reason.
Size and text size have no write: Pending scales the finished style once.
An extra may also offer `choices` (a placement, read by `choice(pending)`),
be `available(pending)` only for some looks or classes, and be
`recommended(pending)` for the player's class and level.
]]
local Presets = { byId = {}, tweaksByKey = {}, extrasByKey = {} }
ob.Presets = Presets

local MAIN, SMALL = { "player", "target", "focus" }, { "pet", "targettarget", "focustarget" }
Presets.MAIN_UNITS = MAIN

-- Per-unit configs: `main` for the main frames, `small` for the pet and the
-- target chains, then `each[unit]` on top.
local function Units(main, small, each)
	local units = {}
	for _, unit in ipairs(MAIN) do units[unit] = Util.Copy(main or {}) end
	for _, unit in ipairs(SMALL) do units[unit] = Util.Copy(small or {}) end
	for unit, config in pairs(each or {}) do Util.Merge(units[unit], config) end
	return units
end

local function EveryUnit(config)
	return Units(config, config)
end

-- A width and the health and power heights; power 0 switches the power bar off.
local function Size(width, health, power)
	local config = { width = width, health = { enabled = true, height = health } }
	config.power = power > 0 and { enabled = true, height = power } or { enabled = false }
	return config
end

-- Health texts: name and value slots, everything else off.
local function Texts(slots, layout)
	local health = { textLayout = layout or "edges" }
	for _, key in ipairs({ "left", "center", "right", "belowLeft", "belowRight" }) do
		health[key] = slots[key] and Util.Merge({ enabled = true }, slots[key]) or { enabled = false }
	end
	return health
end

local NO_POWER_TEXT = { left = { enabled = false }, center = { enabled = false }, right = { enabled = false } }
-- Aura icon frames take the theme's border art at their own size: a solid
-- pixel edge at the default 8 would cover small icons, so pixel looks keep it
-- at one pixel and the other borders bring the default back.
local AURA_PIXEL_BORDER = { border = { size = 1, padding = 1 } }
local AURA_ART_BORDER = { border = { size = 8, padding = 2 } }
local PIXEL = { borderTexture = "UnitFrames Pixel", borderSize = 1, borderColor = { 0, 0, 0, 1 }, auras = AURA_PIXEL_BORDER }
-- Every look sets its border: a profile's look never follows the theme default.
local FRAMESUI = { borderTexture = "FramesUI", borderSize = 12, borderColor = { 0.5, 0.5, 0.5, 1 }, auras = AURA_ART_BORDER }
local NO_PORTRAIT = { portrait = { enabled = false } }
-- Compact looks leave the XP bar to the Levelling extra.
local NO_EXPERIENCE = { player = { experience = { enabled = false } } }

-- Square: a name above the percentage, both centred.
local function Stacked(nameSize, valueSize)
	return Texts({
		left = { format = "name", justifyH = "CENTER", size = nameSize },
		belowLeft = { format = "health:percent", justifyH = "CENTER", size = valueSize },
	}, "centred")
end

local function Row(nameSize, valueSize)
	return Texts({ left = { format = "name", size = nameSize }, right = { format = "health:percent", size = valueSize } })
end

local function Merged(...)
	local out = {}
	for index = 1, select("#", ...) do Util.Merge(out, (select(index, ...))) end
	return out
end

-- Compact looks: no portrait, a one-pixel border, and a dead unit's texts
-- stay white, or the dead tint hides them on the tinted thin bar.
local COMPACT = Merged(NO_PORTRAIT, { border = { padding = 1, inset = 1 }, dead = { texts = false } })

--[[
Densities write the main frames' texts on top of a look:
  essential  the name and the health percentage
  balanced   adds the health value and the level
  detailed   adds the power value and secondary status, where there is room
A look's `densities[level]` is a unit config for the main frames; its own
texts are its `density` level.
]]
Presets.DENSITIES = { { "essential", "Essential" }, { "balanced", "Balanced" }, { "detailed", "Detailed" } }

-- Default's centred block keeps its texts; the levels turn its lines on and off.
local FULL_DENSITIES = {
	essential = { health = { belowLeft = { enabled = false }, belowRight = { enabled = false } },
		power = { left = { enabled = false }, right = { enabled = false } } },
	balanced = {},
	detailed = { health = { belowRight = { format = "health:value:percent" } },
		power = { left = { format = "power:value" }, right = { format = "power:percent" } } },
}

Presets.list = {
	{ id = "default", name = "Default", tags = { "Balanced", "3D portraits" },
		pitch = "The shared UnitFrames style: centred texts, 3D portraits and a standalone castbar.",
		layout = {}, appearance = { theme = Merged(FRAMESUI) }, gameplay = {},
		density = "balanced", densities = FULL_DENSITIES },
	{ id = "classic", name = "Classic", tags = { "Gold trim", "Portraits" },
		pitch = "A nod to the old frames: gold trim, painted portraits and green health bars.",
		layout = { units = EveryUnit({ border = { padding = 5, inset = 4 } }) },
		appearance = {
			theme = { font = "Friz Quadrata TT", fontSize = 12, borderTexture = "Blizzard Dialog Gold", borderSize = 16,
				borderColor = { 1, 1, 1, 1 }, barTexture = "Blizzard" },
			units = EveryUnit({ portrait = { mode = "2D" }, health = { colorMode = "theme" } }),
		},
		gameplay = {},
		density = "balanced", densities = FULL_DENSITIES },
	{ id = "healer", name = "Healer", tags = { "Tall health", "Shields" },
		pitch = "Tall class-coloured health with bright incoming heals and shields after the health. Pairs well with ClickGrid.",
		layout = { units = Units(Merged(Size(260, 40, 8), { power = NO_POWER_TEXT }), Size(150, 26, 5), {
			focus = Size(230, 34, 6), pet = Size(170, 28, 5),
			player = { health = { left = { size = 13 }, right = { size = 13 } } },
			target = { health = { left = { size = 13 }, right = { size = 13 } } },
		}) },
		appearance = {
			theme = Merged(FRAMESUI, { barTexture = "Blizzard Raid Bar", fontSize = 12,
				colors = { heal = { 0.25, 1, 0.35, 0.75 }, absorb = { 0.35, 0.8, 1, 0.9 } } }),
			units = EveryUnit(Merged(NO_PORTRAIT, { health = { colorMode = "class" } })),
		},
		gameplay = { units = EveryUnit({ health = { bar = { segments = { absorb = { placement = "append" } } } } }) },
		incompatible = { portrait = "Healer gives the portrait's room to health." },
		density = "balanced",
		densities = { essential = FULL_DENSITIES.essential, balanced = {},
			detailed = Merged(FULL_DENSITIES.detailed, { power = { height = 12, left = { enabled = true }, right = { enabled = true } } }) } },
	{ id = "minimal", name = "Minimal", tags = { "Thin bars", "No portraits" },
		pitch = "Thin flat bars with the name and percentage, and a narrow power strip. Calm and compact.",
		layout = { units = Units(Merged(Size(220, 20, 4), { health = Row(10, 10), power = NO_POWER_TEXT }),
			Merged(Size(140, 16, 3), { health = Row(9, 9), power = NO_POWER_TEXT }),
			{ focus = Size(190, 18, 3) }) },
		appearance = {
			theme = Merged(PIXEL, { barTexture = "Solid", backgroundColor = { 0.06, 0.06, 0.08, 0.85 } }),
			units = EveryUnit(COMPACT),
		},
		gameplay = { units = Units({ auras = { buffs = { size = 18 }, debuffs = { size = 20 } } }, nil, NO_EXPERIENCE) },
		incompatible = { portrait = "Minimal frames have no room for a portrait." },
		density = "essential",
		densities = {
			essential = {},
			balanced = { health = { left = { format = "level:name" }, right = { format = "health:current:percent" } } },
			detailed = { health = { left = { format = "level:name" }, right = { format = "health:value:percent" } },
				power = { height = 10, right = { enabled = true, format = "power:value", size = 8 } } },
		} },
	-- square: Pending makes every frame as tall as it is wide (border and power
	-- included); the health heights here are only where it starts. Fitted
	-- gallery cards show it at true size at most, so it reads as small.
	{ id = "square", name = "Square", tags = { "Compact", "Class colours" }, square = true, maxCardScale = 1,
		pitch = "Compact class-coloured squares: the name above the percentage, a thin power strip, casts and auras below.",
		layout = { units = Units(Merged(Size(50, 40, 3), { health = Stacked(10, 12), power = NO_POWER_TEXT }),
			Merged(Size(38, 30, 2), { health = Stacked(8, 9), power = NO_POWER_TEXT }),
			{ focus = Size(45, 36, 3) }) },
		appearance = {
			theme = Merged(PIXEL, { barTexture = "Blizzard Raid Bar", backgroundColor = { 0.05, 0.05, 0.07, 0.9 } }),
			units = EveryUnit(Merged(COMPACT, { health = { colorMode = "class" } })),
		},
		gameplay = { units = Units({
			castbar = { placement = "below", height = 12, border = { enabled = true }, name = { size = 9 }, time = { size = 9 } },
			-- Three icons to a row under a normal frame; times small enough to fit them.
			auras = { durationSize = 8, countSize = 8,
				buffs = { position = "bottom", size = 15, max = 6 }, debuffs = { position = "bottom", size = 15, max = 6 } },
		}, nil, Merged(NO_EXPERIENCE, { target = { castbar = { enabled = true } }, focus = { castbar = { enabled = true } } })) },
		incompatible = { portrait = "Square frames have no room for a portrait." },
		density = "essential",
		densities = {
			essential = {},
			balanced = { health = { belowLeft = { format = "health:current:percent" } } },
			detailed = { health = { left = { format = "level:name" }, belowLeft = { format = "health:current:percent" } },
				power = { height = 10, center = { enabled = true, format = "power:percent", size = 8 } } },
		} },
	{ id = "micro", name = "Micro", tags = { "One row", "Tiny" },
		pitch = "One slim health row per frame, the name and percentage on it. Power is optional, under Detailed.",
		-- The pet keeps a thin power strip: its power decides what it can do next.
		layout = { units = Units(Merged(Size(150, 14, 0), { health = Row(9, 9) }),
			Merged(Size(100, 12, 0), { health = Row(8, 8) }),
			{ pet = Merged(Size(100, 12, 3), { power = NO_POWER_TEXT }) }) },
		appearance = {
			theme = Merged(PIXEL, { barTexture = "Solid", backgroundColor = { 0.05, 0.05, 0.07, 0.9 } }),
			units = EveryUnit(COMPACT),
		},
		gameplay = { units = Units({
			castbar = { placement = "health" },
			auras = { buffs = { enabled = false }, debuffs = { size = 16, max = 6 } },
		}, nil, NO_EXPERIENCE) },
		incompatible = { portrait = "Micro frames are one row: there is no room for a portrait." },
		density = "essential",
		densities = {
			essential = {},
			balanced = { health = { left = { format = "level:name" } } },
			detailed = { health = { left = { format = "level:name" }, right = { format = "health:current:percent" } },
				power = Merged({ enabled = true, height = 3 }, NO_POWER_TEXT) },
		} },
}

-- A look as shipped: its parts merged, then its own density.
function Presets.Compose(preset, density)
	local style = { theme = {}, units = {}, timers = {} }
	for _, part in ipairs({ preset.layout, preset.appearance, preset.gameplay }) do Util.Merge(style, Util.Copy(part)) end
	for _, unit in ipairs(UF.Units.order) do style.units[unit] = style.units[unit] or {} end
	local texts = preset.densities[density or preset.density]
	for _, unit in ipairs(MAIN) do Util.Merge(style.units[unit], texts) end
	return style
end

-- Writes `path` = value into every unit frame of a style.
local function AllUnits(path)
	return function(style, value)
		for _, unit in ipairs(UF.Units.order) do Util.SetPath(style.units[unit], path, value) end
	end
end

local BORDERS = {
	framesui = FRAMESUI,
	none = { borderTexture = "None", borderSize = 1, auras = AURA_ART_BORDER },
	pixel = PIXEL,
	tooltip = { borderTexture = "Blizzard Tooltip", borderSize = 12, borderColor = { 0.5, 0.5, 0.5, 1 }, auras = AURA_ART_BORDER },
	gold = { borderTexture = "Blizzard Dialog Gold", borderSize = 16, borderColor = { 1, 1, 1, 1 }, auras = AURA_ART_BORDER },
}
local BORDER_OF = { FramesUI = "framesui", None = "none", ["UnitFrames Pixel"] = "pixel", ["Blizzard Tooltip"] = "tooltip", ["Blizzard Dialog Gold"] = "gold" }

Presets.SIZES = { compact = 0.85, normal = 1, large = 1.2 }
Presets.TEXT_SIZES = { small = 0.85, normal = 1, large = 1.25 }

-- Customise: the five that change the feel most first; `more` ones sit
-- under More appearance settings.
Presets.tweaks = {
	{ key = "size", label = "Frame size", choices = { { "compact", "Compact" }, { "normal", "Normal" }, { "large", "Large" } },
		read = function(_, pending) return pending:Choice("size") end },
	{ key = "textSize", label = "Text size", choices = { { "small", "Small" }, { "normal", "Normal" }, { "large", "Large" } },
		read = function(_, pending) return pending:Choice("textSize") end },
	{ key = "healthColor", label = "Health colour", choices = { { "class", "Class" }, { "theme", "Green" }, { "gradient", "Gradient" } },
		write = AllUnits("health.colorMode"),
		read = function(resolved) return resolved.units.player.health.colorMode end },
	{ key = "portrait", label = "Portraits", choices = { { "3D", "3D" }, { "2D", "Painted" }, { "class", "Class icon" }, { "off", "Off" } },
		write = function(style, value)
			AllUnits("portrait.enabled")(style, value ~= "off")
			if value ~= "off" then AllUnits("portrait.mode")(style, value) end
		end,
		read = function(resolved)
			local portrait = resolved.units.player.portrait
			return portrait.enabled and portrait.mode or "off"
		end },
	{ key = "density", label = "Information", choices = Presets.DENSITIES,
		read = function(_, pending) return pending:Choice("density") end },
	{ key = "font", label = "Font", media = "font", more = true, choices = {
		{ "Roboto Condensed Medium", "Roboto" }, { "Friz Quadrata TT", "Friz Quadrata" },
		{ "Arial Narrow", "Arial Narrow" }, { "Morpheus", "Morpheus" } },
		write = function(style, value) style.theme.font = value end,
		read = function(resolved) return resolved.theme.font end },
	{ key = "barTexture", label = "Bar texture", media = "statusbar", more = true, choices = {
		{ "Solid", "Flat" }, { "Blizzard Raid Bar", "Raid bar" }, { "Blizzard", "Classic" }, { "Blizzard Character Skills Bar", "Gloss" } },
		write = function(style, value) style.theme.barTexture = value end,
		read = function(resolved) return resolved.theme.barTexture end },
	{ key = "border", label = "Border", more = true,
		choices = { { "framesui", "FramesUI" }, { "none", "None" }, { "pixel", "Pixel" }, { "tooltip", "Tooltip" }, { "gold", "Gold" } },
		write = function(style, value) Util.Merge(style.theme, Util.Copy(BORDERS[value])) end,
		read = function(resolved) return BORDER_OF[resolved.theme.borderTexture] end },
}

-- Choices every look starts from unless the user picks another.
Presets.TWEAK_DEFAULTS = { size = "normal", textSize = "normal" }

local function UnitExtra(unit, path, extra)
	extra.write = function(style, value) Util.SetPath(style.units[unit], path, value) end
	extra.read = function(resolved) return Util.GetPath(resolved.units[unit], path) == true end
	return extra
end

-- The same switch on every main frame; on when the player's frame has it.
local function MainExtra(path, extra)
	extra.write = function(style, value)
		for _, unit in ipairs(MAIN) do Util.SetPath(style.units[unit], path, value) end
	end
	extra.read = function(resolved) return Util.GetPath(resolved.units.player, path) == true end
	return extra
end

local function TimerExtra(path, extra)
	extra.write = function(style, value) Util.SetPath(style.timers, path, value) end
	extra.read = function(resolved) return Util.GetPath(resolved.timers, path) == true end
	extra.standalone = true
	return extra
end

-- ClickGrid, once it has started, and its buff presets.
local function GroupPanel()
	local clickGrid = UF.ClickGrid
	return clickGrid and clickGrid.started and clickGrid or nil
end

local function GroupBuffs()
	local clickGrid = GroupPanel()
	return clickGrid and clickGrid.BuffPresets or nil
end

-- A switch of ClickGrid's settings, by its section and key. It shows what Apply
-- leaves behind: the section to be written, else a new profile's defaults or
-- the settings of the current profile. Like the heals, it writes a section only
-- when chosen.
local function PanelExtra(section, key, extra)
	extra.group, extra.accent, extra.panel = "party", "group", true
	local offered = extra.available
	extra.available = function() return GroupPanel() ~= nil and (offered == nil or offered()) end
	extra.write = function(style, value)
		style.clickgrid = style.clickgrid or UF.Profiles.sections.clickgrid.export()
		Util.SetPath(style.clickgrid, "settings." .. section .. "." .. key, value)
	end
	extra.read = function(_, pending)
		local clickGrid, written = GroupPanel(), pending:Style().clickgrid
		if not clickGrid then return false end
		if not written and not pending.newProfile then return clickGrid.Config:Resolved()[section][key] end
		local schema = UF.Schema.Find(clickGrid.Config.schema, section).schema
		return UF.Schema.Resolve(schema, written and written.settings[section])[key]
	end
	return extra
end

local HEALING_CLASSES = { DRUID = true, PRIEST = true, PALADIN = true, SHAMAN = true }
local MELEE_CLASSES = { WARRIOR = true, ROGUE = true, PALADIN = true, HUNTER = true, SHAMAN = true }
local DOT_CLASSES = { WARLOCK = true, PRIEST = true, DRUID = true, HUNTER = true }
local CASTER_CLASSES = { MAGE = true, WARLOCK = true, PRIEST = true, DRUID = true, SHAMAN = true }
-- Forever's level cap: experience matters below it.
Presets.MAX_LEVEL = 60

local function PlayerClass()
	return UF.BuffSpells.PlayerClass() or ""
end

local function ClassIn(set)
	return function() return set[PlayerClass()] == true end
end

local function Healing(pending)
	return pending.preset.id == "healer" or HEALING_CLASSES[PlayerClass()] == true
end

-- Where ClickGrid shows the player's heals now, or nil.
local function HealsPlacement()
	local buffs = GroupBuffs()
	if not buffs then return nil end
	local config = UF.ClickGrid.Config
	local found = buffs.Detect(config.styles.member:Resolved(), config:Resolved().slots)
	return found and found.preset == "heals" and found.placement or nil
end

-- The player's own heals on ClickGrid cells, in one of four placements. It
-- writes a ClickGrid section only when chosen, so ClickGrid stays as it is
-- otherwise; off drops only the heals set.
local groupHeals = { key = "groupHeals", label = "Heals on group frames", group = "party", accent = "group",
	hint = "Show my heals on group frames: your own HoTs and shields, every rank, on ClickGrid party and raid cells."
		.. " Pick where they sit below. Markers is a ready set of colours, bars and icons for your class.",
	choices = { { "outside", "Outside" }, { "inside", "Corners" }, { "bar", "Aura bar" }, { "markers", "Markers" } },
	available = function(pending) return GroupBuffs() ~= nil and Healing(pending) end,
	write = function(style, enabled, choice)
		local buffs = GroupBuffs()
		style.clickgrid = buffs.StyleSection("heals", enabled and choice or buffs.OFF, nil, style.clickgrid)
	end,
	read = function(_, pending)
		if pending.extras.groupHeals ~= nil then return pending.extras.groupHeals end
		return HealsPlacement() ~= nil
	end,
	choice = function() return HealsPlacement() or "outside" end,
	-- A new profile leaves the current one's markers alone.
	warning = function(pending)
		if pending.newProfile or not pending.extras.groupHeals then return nil end
		local count = GroupBuffs().Dropped("heals", pending:GetExtraChoice("groupHeals"),
			UF.ClickGrid.Config:Resolved().slots, UF.BuffSpells.PlayerClass())
		return count > 0 and ("This placement replaces %d of your own buff markers."):format(count) or nil
	end }

-- Extras by topic, in the order the page lists them.
Presets.EXTRA_GROUPS = {
	{ key = "casting", label = "Casting" },
	{ key = "auras", label = "Auras" },
	{ key = "healing", label = "Healing" },
	{ key = "party", label = "Party and raid" },
	{ key = "attack", label = "Damage and attack timing" },
	{ key = "levelling", label = "Levelling" },
}

-- `show` names what the preview shows while the extra is on (Steps/Extras.lua).
Presets.extras = {
	UnitExtra("player", "castbar.enabled", { key = "playerCast", label = "Player castbar", group = "casting", accent = "cast",
		hint = "A castbar attached to your own frame.", recommended = ClassIn(CASTER_CLASSES) }),
	UnitExtra("target", "castbar.enabled", { key = "targetCast", label = "Target castbar", group = "casting", accent = "cast",
		hint = "See what your target is casting, and whether you can interrupt it." }),
	UnitExtra("focus", "castbar.enabled", { key = "focusCast", label = "Focus castbar", group = "casting", accent = "cast",
		hint = "Keep an eye on your focus target's casts." }),
	TimerExtra("enabled", { key = "timers", label = "Timer bars", group = "casting", accent = "cast",
		hint = "A big standalone castbar in the middle of the screen." }),
	TimerExtra("castbar.gcd.enabled", { key = "gcd", label = "Global cooldown", group = "casting", accent = "cast",
		hint = "A thin global cooldown sweep under the timer castbar." }),
	MainExtra("auras.enabled", { key = "auras", label = "Buffs and debuffs", group = "auras", accent = "aura",
		hint = "Aura icons around your player, target and focus frames." }),
	MainExtra("categoryAuras.enabled", { key = "priorityAuras", label = "Crowd control and defensives", group = "auras",
		accent = "aura", hint = "One big icon on the frame for crowd control and defensive cooldowns." }),
	MainExtra("health.bar.segments.heal.enabled", { key = "incomingHeals", label = "Incoming heals", group = "healing",
		accent = "group", hint = "Heals on their way, drawn after the health.", recommended = Healing }),
	MainExtra("health.bar.segments.absorb.enabled", { key = "shields", label = "Shields", group = "healing", accent = "group",
		hint = "Absorb shields on the health bar.", recommended = Healing }),
	PanelExtra("panel", "enabled", { key = "groupPanel", label = "Group panel",
		hint = "ClickGrid's party and raid cells: range fade, debuffs you can dispel, threat and click casting." }),
	PanelExtra("panel", "hideBlizzardFrames", { key = "hideBlizzardGroups", label = "Hide Blizzard's frames",
		hint = "Hides Blizzard's party and raid frames while the group panel is on; a tab on the left screen edge has the raid tools. Switch it off to keep both." }),
	PanelExtra("missingBuffs", "enabled", { key = "missingBuffs", label = "Missing raid buffs",
		hint = "Out of combat, an icon for each of your raid buffs a member misses. A button and a key cast them one after the other.",
		available = function() return GroupPanel().MissingBuffs.ClassHasBuffs(PlayerClass()) end }),
	groupHeals,
	UnitExtra("target", "health.bar.pendingDamage.enabled", { key = "dotDamage", label = "DoT damage", group = "attack",
		hint = "Markers on the target's health for the damage your DoTs have left, with a skull when they will kill.",
		recommended = ClassIn(DOT_CLASSES) }),
	TimerExtra("mainHand.enabled", { key = "swing", label = "Swing timer", group = "attack",
		hint = "Main-hand swings, for melee classes.", recommended = ClassIn(MELEE_CLASSES) }),
	UnitExtra("player", "comboPoints.enabled", { key = "comboPoints", label = "Combo points", group = "attack",
		hint = "Pips for rogues and druids in cat form.", available = function() return UF.Units.PlayerHasComboPoints() end,
		recommended = function() return UF.Units.PlayerHasComboPoints() end }),
	UnitExtra("player", "experience.enabled", { key = "playerXP", label = "Experience", group = "levelling",
		hint = "Your XP and rested bar under the player frame.",
		recommended = function() return (UnitLevel("player") or Presets.MAX_LEVEL) < Presets.MAX_LEVEL end }),
}

-- Extras without `available` are always offered.
function Presets.Available(extra, pending)
	return not extra.available or extra.available(pending)
end

function Presets.Recommended(extra, pending)
	return extra.recommended ~= nil and Presets.Available(extra, pending) and extra.recommended(pending) == true
end

for _, preset in ipairs(Presets.list) do Presets.byId[preset.id] = preset end
for _, tweak in ipairs(Presets.tweaks) do Presets.tweaksByKey[tweak.key] = tweak end
for _, extra in ipairs(Presets.extras) do Presets.extrasByKey[extra.key] = extra end

-- Choices this client can show: media choices need their LibSharedMedia key.
function Presets.Choices(tweak)
	if not tweak.media then return tweak.choices end
	local choices = {}
	for _, choice in ipairs(tweak.choices) do
		if UF.Media.LSM:IsValid(tweak.media, choice[1]) then choices[#choices + 1] = choice end
	end
	return choices
end

-- The label of a tweak's choice.
function Presets.ChoiceLabel(key, value)
	for _, choice in ipairs(Presets.tweaksByKey[key].choices) do
		if choice[1] == value then return choice[2] end
	end
	return tostring(value)
end
