local _, CG = ...
local UF = CG.UF
local BuffSpells = UF.BuffSpells

--[[
The raid buffs that MissingBuffs watches, and their settings. Ranks come from
the generated BuffCatalog; this list only pairs each single buff with its
group version.

  id        catalogue family of the single buff
  group     first rank of the group version
  watch     watched by default
  perClass  a blessing: one per class, its group version covers one class
  area      no target: covers the group around the player
  mana      only useful with mana

Prayers, Gift of the Wild and Arcane Brilliance cover the whole party or raid
around the player on Forever, not one subgroup (client data, build 70888:
implicit target 56).
]]
local MissingBuffs = {}
CG.MissingBuffs = MissingBuffs

MissingBuffs.LIST = {
	{ key = "fortitude", id = 1243, group = 21562, watch = true },
	{ key = "spirit", id = 14752, group = 27681, watch = true, mana = true },
	{ key = "shadow", id = 976, group = 27683, watch = false },
	{ key = "wild", id = 1126, group = 21849, watch = true },
	{ key = "thorns", id = 467, watch = false },
	{ key = "intellect", id = 1459, group = 23028, watch = true, mana = true },
	{ key = "shout", id = 5242, watch = false, area = true },
	{ key = "trueshot", id = 19506, watch = true, area = true },
	{ key = "might", id = 19740, group = 25782, perClass = true },
	{ key = "wisdom", id = 19742, group = 25894, perClass = true },
	{ key = "kings", id = 20217, group = 25898, perClass = true },
}

local NO_MANA = { WARRIOR = true, ROGUE = true }
-- Each class with its default blessing.
local BLESSED = {
	{ "WARRIOR", "might" }, { "ROGUE", "might" }, { "HUNTER", "might" }, { "PALADIN", "wisdom" }, { "SHAMAN", "wisdom" },
	{ "DRUID", "wisdom" }, { "PRIEST", "wisdom" }, { "MAGE", "wisdom" }, { "WARLOCK", "wisdom" },
}
local UNKNOWN_ICON = [[Interface\Icons\INV_Misc_QuestionMark]]

local byRoot, casters = {}, {}
for _, buff in ipairs(MissingBuffs.LIST) do
	local family = UF.BuffCatalog.families[buff.id]
	buff.class, buff.label = family.class, family.name
	byRoot[buff.id], casters[buff.class] = buff, true
	-- The catalogue keeps Prayer of Spirit among the ranks of Divine Spirit.
	if buff.group then byRoot[UF.BuffCatalog.byId[buff.group]] = buff end
end

-- The watched buff that an aura of this spell gives, in any rank or version.
function MissingBuffs.FromSpell(spellID)
	local root = UF.BuffCatalog.byId[spellID]
	return root and byRoot[root]
end

function MissingBuffs.ClassHasBuffs(class)
	return casters[class] == true
end

function MissingBuffs.Icon(buff)
	return C_Spell.GetSpellTexture(buff.id) or UNKNOWN_ICON
end

-- Whether the settings want this buff on a member of `class` (nil: unknown).
function MissingBuffs.Wants(cfg, buff, class)
	if buff.perClass then return class ~= nil and cfg.blessings[class] == buff.key end
	if not cfg.watch[buff.key] then return false end
	return not (buff.mana and cfg.manaOnly and class and NO_MANA[class])
end

-- An unknown player class (nil) hides nothing.
local function OtherClass(class)
	return function()
		local player = BuffSpells.PlayerClass()
		return player ~= nil and player ~= class
	end
end

local watchSchema, blessingSchema = {}, {}
local blessingValues = { { "none", "None" } }
for _, buff in ipairs(MissingBuffs.LIST) do
	if buff.perClass then blessingValues[#blessingValues + 1] = { buff.key, buff.label }
	else
		watchSchema[#watchSchema + 1] = { key = buff.key, type = "toggle", label = buff.label, default = buff.watch,
			hidden = OtherClass(buff.class) }
	end
end
for _, entry in ipairs(BLESSED) do
	local class = entry[1]
	blessingSchema[#blessingSchema + 1] = { key = class, type = "select", default = entry[2], values = blessingValues,
		label = (LOCALIZED_CLASS_NAMES_MALE or {})[class] or class, hidden = OtherClass("PALADIN") }
end

local function Off(c) return not c.enabled end

MissingBuffs.schema = {
	{ key = "enabled", type = "toggle", label = "Show missing raid buffs", default = false,
		tooltip = "Out of combat, each member shows an icon for every raid buff that you can cast and that they miss."
			.. " A key casts them one after the other: set it in the game's key bindings, under UnitFrames,"
			.. " Cast next missing buff. The game hides buffs from addons in combat, boss fights and PvP, so"
			.. " icons and button hide there." },
	{ key = "watch", type = "group", label = "Buffs to watch", schema = watchSchema, hidden = Off },
	{ key = "blessings", type = "group", label = "Blessing per class", schema = blessingSchema, hidden = Off },
	{ key = "manaOnly", type = "toggle", label = "Skip mana buffs for warriors and rogues", default = true, hidden = Off,
		tooltip = "Arcane Intellect and Divine Spirit are not missed on classes without mana." },
	{ key = "expiring", type = "toggle", label = "Count buffs that end soon", default = false, hidden = Off },
	{ key = "expiringMinutes", type = "range", label = "Ends within (minutes)", min = 1, max = 30, step = 1, default = 5,
		hidden = function(c) return not c.enabled or not c.expiring end },
	{ key = "groupVersion", type = "toggle", label = "Use group versions", default = true, hidden = Off,
		tooltip = "Casts Prayer of Fortitude and the like when you know it, carry the reagent and enough members in range"
			.. " miss the buff. A greater blessing counts the members of one class." },
	{ key = "groupMin", type = "range", label = "Members for a group version", min = 2, max = 10, step = 1, default = 3,
		hidden = function(c) return not c.enabled or not c.groupVersion end },
	{ key = "size", type = "range", label = "Icon size", min = 6, max = 32, step = 1, default = 12, hidden = Off },
	{ key = "max", type = "range", label = "Maximum icons", min = 1, max = 6, step = 1, default = 4, hidden = Off },
	-- The one corner the heal markers (BuffPresets.CORNERS) leave free.
	{ key = "anchor", type = "select", label = "Icon position", default = "BOTTOMLEFT", hidden = Off, values = {
		{ "TOPLEFT", "Top left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top right" }, { "LEFT", "Left" }, { "CENTER", "Center" },
		{ "RIGHT", "Right" }, { "BOTTOMLEFT", "Bottom left" }, { "BOTTOM", "Bottom" }, { "BOTTOMRIGHT", "Bottom right" },
	} },
	{ key = "offsetX", type = "range", label = "Horizontal offset", min = -100, max = 100, step = 1, default = 0, hidden = Off },
	{ key = "offsetY", type = "range", label = "Vertical offset", min = -100, max = 100, step = 1, default = 0, hidden = Off },
	{ key = "button", type = "toggle", label = "Show the buff button", default = true, hidden = Off,
		tooltip = "A button with the next buff and its member. Move it in Edit Mode. The key also works without it." },
	{ key = "buttonSize", type = "range", label = "Button size", min = 20, max = 64, step = 1, default = 36,
		hidden = function(c) return not c.enabled or not c.button end },
}
