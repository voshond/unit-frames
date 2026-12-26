local _, ns = ...
-- What each unit frame is made of (rows, segments, default texts). Used for
-- the live oUF frames and for Workbench previews alike.
local Units = { definitions = {}, frames = {}, order = { "player", "pet", "target", "targettarget", "focus", "focustarget" } }
ns.Units = Units

Units.HEALTH_COLOR_MODES = {
	{ "class", "Class / reaction colour" },
	{ "gradient", "Health gradient" },
	{ "theme", "Theme colour" },
}

local HEALTH_ROW = {
	key = "health", label = "Health",
	spec = ns.UnitRows.Spec("health"),
	defaults = { height = 26 },
	options = {
		{ key = "colorMode", type = "select", label = "Bar colour", values = Units.HEALTH_COLOR_MODES, default = "class" },
	},
}

local POWER_ROW = {
	key = "power", label = "Power",
	spec = ns.UnitRows.Spec("power"),
	defaults = { height = 12, right = { size = 9 } },
}

-- Only the player's own casts tell when mana starts to come back.
local PLAYER_POWER_ROW = ns.Util.Copy(POWER_ROW)
PLAYER_POWER_ROW.spec.fiveSecondRule = true

local EXPERIENCE_ROW = {
	key = "experience", label = "Experience",
	spec = ns.UnitRows.Spec("experience"),
	defaults = { enabled = false, height = 10, center = { size = 8 } },
}

Units.definitions.player = {
	label = "Player",
	-- Its unit is always the player: player-only texts (XP, resting) apply.
	playerFrame = true,
	resting = true,
	blizzardAuras = true,
	width = 230,
	defaultPosition = { point = "CENTER", x = -280, y = -160 },
	rows = { HEALTH_ROW, PLAYER_POWER_ROW, EXPERIENCE_ROW },
	portrait = { defaults = { enabled = true } },
	-- Inside the unit frame the castbar uses the frame's border, not its own.
	-- playerCast: latency zone and global cooldown (Components/CastExtras.lua).
	castbar = { playerCast = true, defaults = { enabled = false, placement = "bottom", height = 18, border = { enabled = false },
		name = { size = 10 }, time = { size = 10 } } },
	-- Rogues and druids (Units.COMBO_POINT_CLASSES): the target's points, on
	-- request. The target frame shows them by default.
	comboPoints = { defaults = { enabled = false } },
	auras = { cancelBuffs = true, defaults = {} },
	restingIcon = { defaults = {} },
	-- Shamans (Units.PlayerHasTotems). Blizzard's TotemFrame hides with its PlayerFrame.
	totems = { defaults = {} },
	-- The only frame that offers the red screen edge: it shows the player's own health.
	lowHealth = { screen = true, defaults = {} },
}

-- Each definition owns its defaults; changing a compact row must not change
-- the player or the other units that share the same components.
local function HealthRow(height, compact)
	local row = ns.Util.Copy(HEALTH_ROW)
	row.defaults.height = height
	row.spec.textDefaults.belowLeft.format = "level:info"
	if compact then
		row.defaults.left = { size = 10 }
		row.defaults.right = { size = 9, format = "health:percent" }
	end
	return row
end

local function PowerRow(height, compact)
	local row = ns.Util.Copy(POWER_ROW)
	row.defaults.height = height
	if compact then row.defaults.right = { size = 8, format = "power:percent" } end
	return row
end

Units.definitions.pet = {
	label = "Player pet", width = 170,
	-- Below/right of the player, clear of the existing focus position.
	defaultPosition = { point = "CENTER", x = -90, y = -235 },
	rows = { HealthRow(22, true), PowerRow(10, true) },
	portrait = { defaults = { enabled = false } },
	castbar = { defaults = { enabled = false, placement = "bottom", height = 14, border = { enabled = false },
		name = { size = 9 }, time = { size = 9 } } },
	auras = { defaults = { durationSize = 9, countSize = 8,
		buffs = { max = 6, size = 18 }, debuffs = { max = 6, size = 18 } } },
	-- Only a hunter's pet has a mood.
	happiness = { defaults = {} },
	sample = { name = "Wolf", lastname = "", level = 42, isPlayer = false, creatureType = "Beast", classification = "normal",
		reaction = "friendly", healthMax = 6000, health = 3900, heal = 600, absorb = 900, healAbsorb = 0,
		powerType = "FOCUS", powerMax = 100, power = 70, cost = 20,
		spell = "Bite", spellIcon = [[Interface\Icons\Ability_Druid_FerociousBite]], castTime = 1.5,
		happiness = 3 },
}

Units.definitions.target = {
	label = "Target", width = 230,
	defaultPosition = { point = "CENTER", x = 280, y = -160 },
	rows = { HealthRow(26), PowerRow(12) },
	portrait = { defaults = { enabled = true, position = "RIGHT" } },
	castbar = { defaults = ns.Util.Copy(Units.definitions.player.castbar.defaults) },
	-- Combo points are stored on the target: the player's points on this unit.
	comboPoints = { defaults = {} },
	-- The player's execute ability, while its hit would kill the target.
	executeIcon = { defaults = {} },
	auras = { defaults = {} },
	threat = { defaults = {} },
	sample = { name = "Scarlet Myrmidon", lastname = "", level = 42, isPlayer = false, creatureType = "Humanoid",
		classification = "elite", reaction = "hostile", powerType = "RAGE", powerMax = 100, power = 70, cost = 15,
		spell = "Mortal Strike", spellIcon = [[Interface\Icons\Ability_Warrior_SavageBlow]], castTime = 1.5,
		threat = 100, threatStatus = 3 },
}

Units.definitions.targettarget = {
	label = "Target of target", width = 140,
	defaultPosition = { point = "CENTER", x = 510, y = -160 },
	rows = { HealthRow(20, true), PowerRow(8, true) },
	portrait = { defaults = { enabled = false } },
	castbar = { defaults = { enabled = false, placement = "bottom", height = 14, border = { enabled = false },
		name = { size = 9 }, time = { size = 9 } } },
	auras = { defaults = { enabled = false, durationSize = 9, countSize = 8,
		buffs = { max = 8, size = 16 }, debuffs = { max = 8, size = 18 } } },
	threat = { defaults = { enabled = false } },
	sample = { name = "Arthas", lastname = "Menethil", level = 44, className = "Warrior", class = "WARRIOR", isPlayer = true,
		powerType = "RAGE", powerMax = 100, power = 70, cost = 15 },
}

Units.definitions.focus = {
	label = "Focus", width = 200,
	defaultPosition = { point = "CENTER", x = -280, y = -290 },
	rows = { HealthRow(24), PowerRow(10) },
	portrait = { defaults = { enabled = false } },
	castbar = { defaults = ns.Util.Copy(Units.definitions.player.castbar.defaults) },
	auras = { defaults = {} },
	threat = { defaults = {} },
	sample = { name = "Jaina", lastname = "Proudmoore", level = 44, className = "Mage", class = "MAGE", isPlayer = true,
		spell = "Frostbolt", spellIcon = [[Interface\Icons\Spell_Frost_FrostBolt02]], castTime = 2.5 },
}

function Units:GetDefinition(unit)
	return self.definitions[unit]
end

-- Storage/import migrations: placement used to double as the enable switch.
-- Only the old Off value needs translating; other placements keep their value.
-- ClickGrid pets kept a flat hover toggle and colour before every frame
-- offered the mouseover highlight group.
function Units:MigrateConfig(config)
	if type(config) ~= "table" then return config end
	local castbar = config.castbar
	if type(castbar) == "table" and castbar.placement == "off" then
		castbar.placement = nil
		if castbar.enabled == nil then castbar.enabled = false end
	end
	local hover = config.hover
	if type(hover) == "boolean" or config.hoverColor ~= nil then
		local group = type(hover) == "table" and hover or {}
		if type(hover) == "boolean" then group.enabled = hover end
		if group.color == nil then group.color = config.hoverColor end
		config.hover, config.hoverColor = group, nil
	end
	return config
end

--[[
An independent copy of a definition (or unit key) with `overrides` merged in.
Row overrides are keyed by row key, never by position:
  Units:Derive("pet", { width = 150, rows = { power = { defaults = { enabled = false } } } })
Tables merge recursively; give a field a new value afterwards to replace it.
]]
function Units:Derive(base, overrides)
	local def = ns.Util.Copy(type(base) == "string" and assert(self.definitions[base], "Unknown unit: " .. base) or base)
	for key, value in pairs(overrides or {}) do
		if key == "rows" then
			for rowKey, rowOverride in pairs(value) do
				local found
				for _, row in ipairs(def.rows) do
					if row.key == rowKey then found = row end
				end
				ns.Util.Merge(assert(found, "Unknown row: " .. rowKey), rowOverride)
			end
		elseif type(value) == "table" and type(def[key]) == "table" then
			ns.Util.Merge(def[key], value)
		else
			def[key] = ns.Util.Copy(value)
		end
	end
	return def
end

-- Both target chains use the same compact style, with independent defaults.
Units.definitions.focustarget = Units:Derive("targettarget", {
	label = "Focus target",
	defaultPosition = { point = "CENTER", x = -60, y = -290 },
})
Units.definitions.focustarget.sample = {
	name = "Thrall", lastname = "", level = 44, className = "Shaman", class = "SHAMAN", isPlayer = true,
}

-- The target chain colours its level by difficulty in every text.
for _, row in ipairs(Units.definitions.targettarget.rows) do
	for _, slot in ipairs(ns.Components.TextBar.SLOTS) do
		row.defaults[slot.key] = ns.Util.Merge(row.defaults[slot.key] or {}, { levelColor = true })
	end
end

-- Builds the visual frame for `unit` (no data binding). `frame` is optional.
function Units:CreateFrame(unit, parent, frame)
	local def = self.definitions[unit]
	return self:CreateFromDefinition(def, parent, ns.Config:GetUnitConfig(unit), frame)
end

-- Companion styles have many instances and their own configuration keys.
-- A definition describes the visuals; the live unit token belongs to oUF.
function Units:CreateFromDefinition(def, parent, config, frame)
	local spec = self:GetSpec(def, frame)
	spec.schemaOwner = def
	return ns.Components.UnitFrame:New(parent, config or {}, spec)
end

-- What every unit frame offers, with default settings unless its definition
-- sets its own. Set on the definitions (not in GetSpec) so companion styles
-- deriving them can leave any out by setting the key to nil.
Units.COMMON = {
	-- The icon row can collapse into the health bar while it shows nothing.
	auraBar = { defaults = {}, collapsible = true },
	raidTarget = { defaults = {} },
	pvp = { defaults = {} },
	classification = { defaults = {} },
	readyCheck = true,
	readyCheckIcon = { defaults = {} },
	categoryAuras = { defaults = {} },
}

for _, unit in ipairs(Units.order) do
	local def = Units.definitions[unit]
	for key, value in pairs(Units.COMMON) do
		if def[key] == nil then def[key] = ns.Util.Copy(value) end
	end
end

-- The main frames share one look: centred health texts with the level and
-- cast below, power value and percentage, a 3D portrait,
-- combined auras and the icons on top. Frames you DoT from show the damage
-- still to come.
local MAIN_STYLE = {
	health = {
		textLayout = "centred",
		center = { format = "none", levelColor = true },
		right = { format = "health:percent" },
		belowLeft = { enabled = true, format = "level:info:cast", levelColor = true },
		belowRight = { enabled = true, format = "bar:value" },
		bar = { pendingDamage = { enabled = true } },
	},
	power = {
		left = { enabled = true, format = "power:value", size = 9 },
		right = { format = "power:percent" },
	},
	portrait = { mode = "3D", gap = 1 },
	auras = {
		sharedSide = "combined", font = "Roboto Condensed",
		buffs = { gap = 0 }, debuffs = { gap = 0, position = "top" },
	},
	classification = { anchor = "TOP" },
	readyCheckIcon = { anchor = "TOP" },
	pvp = { anchor = "TOP", background = false },
}

local UNIT_STYLES = {
	player = {
		experience = { enabled = true },
		restingIcon = { anchor = "TOP" },
	},
	target = {
		health = { bar = { pendingDamage = { lethalTint = true, lethalIconPosition = "TOP",
			edgeThickness = 1, edgeColor = { 1, 0, 0.035, 0.9 } } } },
		auras = { buffs = { position = "bottom" }, debuffs = { position = "bottom" } },
	},
	focus = {
		width = 230,
		health = { height = 26 },
		power = { height = 12 },
		portrait = { enabled = true, position = "RIGHT" },
	},
}

-- Merges `style` (option defaults keyed by row or part) into a definition.
local function ApplyStyle(def, style)
	for key, defaults in pairs(style) do
		if key == "width" then
			def.width = defaults
		else
			local target = def[key]
			for _, row in ipairs(def.rows) do
				if row.key == key then target = row end
			end
			target.defaults = ns.Util.Merge(target.defaults or {}, defaults)
		end
	end
end

for unit, style in pairs(UNIT_STYLES) do
	ApplyStyle(Units.definitions[unit], MAIN_STYLE)
	ApplyStyle(Units.definitions[unit], style)
end
ApplyStyle(Units.definitions.targettarget, { width = 108 })

-- Classes whose Forever UI shows combo points.
Units.COMBO_POINT_CLASSES = { ROGUE = true, DRUID = true }

-- Whether the player's class has combo points; an opaque class could.
function Units.PlayerHasComboPoints()
	local _, class = UnitClass("player")
	if issecretvalue(class) then return true end
	return Units.COMBO_POINT_CLASSES[class] == true
end

-- Whether the player's class has totems.
function Units.PlayerHasTotems()
	local _, class = UnitClass("player")
	return not issecretvalue(class) and class == "SHAMAN"
end

function Units:GetSpec(def, frame)
	local spec = { frame = frame, rows = def.rows, width = def.width, resting = def.resting, readyCheck = def.readyCheck,
		barLayout = def.barLayout, lazyParts = def.lazyParts,
		playerFrame = def.playerFrame, borderDefaults = def.borderDefaults, hoverDefaults = def.hoverDefaults,
		rangeDefaults = def.rangeDefaults,
		threat = def.threat, blizzardAuras = def.blizzardAuras }
	for _, part in ipairs(ns.Components.UnitFrame.PARTS) do spec[part.key] = def[part.key] end
	-- The class is fixed for the session: other classes' frames leave the row out.
	if spec.comboPoints then
		spec.comboPoints = ns.Util.Merge(ns.Util.Copy(spec.comboPoints), { available = Units.PlayerHasComboPoints() })
	end
	if spec.totems then
		spec.totems = ns.Util.Merge(ns.Util.Copy(spec.totems), { available = Units.PlayerHasTotems() })
	end
	return spec
end

-- Whether the unit button is spawned visible at all (Style.lua ApplyShown).
-- Unit-level: the UnitFrame component and its previews never read it.
Units.SHOWN_OPTION = { key = "shown", type = "toggle", label = "Show frame", default = true,
	tooltip = "Turn off to hide this frame entirely. Changes made in combat apply when combat ends." }

-- Frame-free style schema of a unit (cached; schemas are not mutated).
function Units:GetSchema(unit)
	self.schemas = self.schemas or {}
	if not self.schemas[unit] then
		local schema = { Units.SHOWN_OPTION }
		local def = self.definitions[unit]
		local spec = self:GetSpec(def)
		-- The same build as the unit's frame (CreateFromDefinition).
		spec.schemaOwner = def
		local style = ns.Components.UnitFrame:SchemaFor(spec)
		for _, opt in ipairs(style) do schema[#schema + 1] = opt end
		self.schemas[unit] = schema
	end
	return self.schemas[unit]
end

-- Sample values for previews and test frames.
Units.SAMPLE = {
	name = "Uther", lastname = "Lightbringer", level = 42, className = "Paladin",
	health = 15600, healthMax = 24000, heal = 2400, absorb = 3600, healAbsorb = 1200,
	pendingHealing = { 1800, 900 },
	power = 8400, powerMax = 12000, cost = 1500, powerType = "MANA",
	fiveSecondRule = 0.6, -- share of the five seconds; nil: no spark
	xp = 41000, xpMax = 98000, rested = 30000,
	comboPoints = 3, comboPointsMax = 5,
	-- In the order shown: earth, fire, water, air.
	totems = {
		{ icon = [[Interface\Icons\Spell_Nature_StoneSkinTotem]], duration = 120, remaining = 96 },
		{ icon = [[Interface\Icons\Spell_Fire_SearingTotem]], duration = 55, remaining = 31 },
		{ icon = [[Interface\Icons\INV_Spear_04]], duration = 60, remaining = 12 },
		{ icon = [[Interface\Icons\Spell_Nature_Windfury]], duration = 120, remaining = 74 },
	},
	class = "PALADIN",
	spell = "Flash of Light", spellIcon = [[Interface\Icons\Spell_Holy_FlashHeal]], castProgress = 0.6, castTime = 1.5,
	castLatency = 0.15, gcdProgress = 0.4,
	buffs = {
		{ icon = [[Interface\Icons\Spell_Holy_WordFortitude]], spellId = 1243, duration = 3600, remaining = 1800, sourceUnit = "player", isRaid = true },
		{ icon = [[Interface\Icons\Spell_Holy_MagicalSentry]], spellId = 1459, duration = 3600, remaining = 180, sourceUnit = "party1", isRaid = true },
		{ icon = [[Interface\Icons\Spell_Holy_Renew]], spellId = 139, duration = 15, remaining = 8, sourceUnit = "player", isRaidInCombat = true },
		{ icon = [[Interface\Icons\Spell_Nature_Rejuvenation]], spellId = 774, duration = 12, remaining = 5, sourceUnit = "party1", isRaidInCombat = true },
		{ icon = [[Interface\Icons\Spell_Nature_ResistNature]], spellId = 8936, duration = 20, remaining = 14, sourceUnit = "party1" },
		{ icon = [[Interface\Icons\Spell_Holy_PowerWordShield]], spellId = 17, duration = 30, remaining = 21, sourceUnit = "player" },
		{ icon = [[Interface\Icons\INV_Misc_Herb_Felblossom]], spellId = 408124, duration = 15, remaining = 9, applications = 3, sourceUnit = "player", isRaidInCombat = true },
		{ icon = [[Interface\Icons\Spell_Nature_Regeneration]], spellId = 1126, duration = 0, sourceUnit = "player", isRaid = true },
		{ icon = [[Interface\Icons\Spell_Holy_DivineIntervention]], spellId = 642, duration = 8, remaining = 5, sourceUnit = "player", isBigDefensive = true, isImportant = true },
		{ icon = [[Interface\Icons\Spell_Holy_SealOfProtection]], spellId = 1022, duration = 10, remaining = 4, sourceUnit = "party1", isExternalDefensive = true },
	},
	debuffs = {
		{ icon = [[Interface\Icons\Spell_Frost_FrostBolt02]], spellId = 116, duration = 15, remaining = 7, dispelName = "Magic", sourceUnit = "player", isRaid = true },
		{ icon = [[Interface\Icons\Spell_Shadow_CurseOfTounges]], spellId = 1714, duration = 24, remaining = 18, dispelName = "Curse", sourceUnit = "party1", isRaid = true },
		{ icon = [[Interface\Icons\Spell_Shadow_AbominationExplosion]], spellId = 7102, duration = 20, remaining = 13, dispelName = "Disease", applications = 2, sourceUnit = "party1", isRaid = true },
		{ icon = [[Interface\Icons\Spell_Nature_CorrosiveBreath]], spellId = 3396, duration = 12, remaining = 6, dispelName = "Poison", applications = 4, sourceUnit = "player", isRaid = true },
		{ icon = [[Interface\Icons\Ability_Gouge]], spellId = 1776, duration = 15, remaining = 11, sourceUnit = "party1", isCrowdControl = true },
	},
}

-- One sample aura per category (CategoryAuras), shown when a preview asks.
Units.CATEGORY_SAMPLES = {
	crowdControl = { icon = [[Interface\Icons\Ability_Gouge]], duration = 4, remaining = 3, sourceUnit = "party1" },
	bigDefensive = { icon = [[Interface\Icons\Spell_Holy_DivineIntervention]], duration = 8, remaining = 5, sourceUnit = "player" },
	externalDefensive = { icon = [[Interface\Icons\Spell_Holy_SealOfProtection]], duration = 10, remaining = 4, sourceUnit = "party1" },
	important = { icon = [[Interface\Icons\Spell_Holy_DivineIntervention]], duration = 8, remaining = 5, sourceUnit = "player" },
}

-- Explicit illustrative ranks for native/raid-priority row previews. Live
-- containers use Blizzard's comparators and never consult these fixture ranks.
for _, kind in ipairs({ "buffs", "debuffs" }) do
	for index, aura in ipairs(Units.SAMPLE[kind]) do
		aura.sampleNativePriority = index
		aura.sampleRaidPriority = aura.isRaid and index or 100 + index
	end
end

function Units:GetSample(unit)
	return ns.Util.Merge(ns.Util.Copy(self.SAMPLE), ns.Util.Copy(self.definitions[unit].sample or {}))
end
