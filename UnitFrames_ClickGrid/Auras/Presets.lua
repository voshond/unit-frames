local _, CG = ...
local UF = CG.UF
local Auras, BuffSpells, Util = UF.Components.Auras, UF.BuffSpells, UF.Util
local Presets = {}
CG.BuffPresets = Presets

-- Named buff sets for ClickGrid members, built from catalogue family kinds
-- (BuffSpells.SETS): users pick a set and a placement, never spell IDs.
Presets.LIST = {
	{ id = "heals", label = "My heals & shields", filter = Auras.MY_HEALS },
	{ id = "externals", label = "Externals & defensives", filter = Auras.EXTERNALS },
	{ id = "raid", label = "Raid buffs", filter = Auras.RAID_BUFFS },
}
Presets.PLACEMENTS = {
	{ "outside", "Outside: icons along the cell" },
	{ "inside", "Inside: one spell per corner" },
	{ "bar", "Aura bar under health" },
	{ "markers", "Markers: ready set for your class" },
}
Presets.SIDES = { { "top", "Top" }, { "bottom", "Bottom" } }
Presets.OFF = "off"
Presets.DEFAULT = { preset = "heals", placement = "outside", side = "top" }
-- Bottom left keeps clear of the member's level and class text.
Presets.CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMRIGHT" }

-- The ready marker sets of the healing classes, each marker by its family's
-- first rank. Anyone's shields and externals count; your own heals otherwise.
local GREEN, BLUE, YELLOW, PURPLE = { 0.3, 0.9, 0.35, 1 }, { 0.35, 0.7, 1, 1 }, { 1, 0.85, 0.2, 1 }, { 0.75, 0.45, 1, 1 }
Presets.READY = {
	DRUID = {
		{ spell = "774", look = "square", size = 9, color = GREEN, anchor = "TOPLEFT" }, -- Rejuvenation
		{ spell = "8936", look = "square", size = 9, color = YELLOW, anchor = "TOPLEFT", offsetX = 10 }, -- Regrowth
		{ spell = "408124", look = "icon", size = 14, anchor = "TOPRIGHT" }, -- Lifebloom, with its stacks
		{ spell = "408120", look = "bar", width = 30, height = 5, color = BLUE, anchor = "BOTTOMRIGHT" }, -- Wild Growth
	},
	PRIEST = {
		{ spell = "139", look = "bar", width = 30, height = 5, color = GREEN, anchor = "TOPLEFT" }, -- Renew
		{ spell = "17", look = "square", size = 9, color = BLUE, anchor = "TOPRIGHT", own = false }, -- Power Word: Shield
		{ spell = "401859", look = "icon", size = 14, anchor = "BOTTOMRIGHT" }, -- Prayer of Mending
		{ spell = "402004", look = "health", color = PURPLE, opacity = 0.6, own = false }, -- Pain Suppression
	},
	PALADIN = {
		{ spell = "412020", look = "square", size = 9, color = YELLOW, anchor = "TOPLEFT" }, -- Flash of Light
		{ spell = "412019", look = "icon", size = 14, anchor = "TOPRIGHT" }, -- Sacred Shield
		{ spell = "6940", look = "square", size = 9, color = PURPLE, anchor = "BOTTOMRIGHT", own = false }, -- Blessing of Sacrifice
		{ spell = "1022", look = "health", color = YELLOW, opacity = 0.6, own = false }, -- Blessing of Protection
	},
	SHAMAN = {
		{ spell = "408521", look = "number", size = 11, color = BLUE, anchor = "TOPLEFT" }, -- Riptide
		{ spell = "408514", look = "icon", size = 14, anchor = "TOPRIGHT", own = false }, -- Earth Shield, with its charges
		{ spell = "408696", look = "square", size = 9, color = YELLOW, anchor = "BOTTOMRIGHT" }, -- Spirit of the Alpha
	},
}

local byId, byFilter = {}, {}
for _, preset in ipairs(Presets.LIST) do byId[preset.id], byFilter[preset.filter] = preset, preset end

function Presets.Get(id)
	return byId[id]
end

-- Whether a set means the player's own casts.
function Presets.Own(id)
	return BuffSpells.SETS[byId[id].filter].own == true
end

function Presets.Values()
	local values = {}
	for i, preset in ipairs(Presets.LIST) do values[i] = { preset.id, preset.label } end
	return values
end

local function Set(id)
	return BuffSpells.SETS[byId[id].filter]
end

-- The set's families, the class's own first, then by rank count (core
-- spells have the most ranks) and name. Own sets keep to the class; an
-- unknown class keeps every class, like BuffSpells.SetIDs.
function Presets.Families(id, class)
	local set, families, roots = Set(id), UF.BuffCatalog.families, {}
	for root, family in pairs(families) do
		if set.kinds[family.kind] and (not set.own or class == nil or family.class == class) then roots[#roots + 1] = root end
	end
	table.sort(roots, function(a, b)
		local left, right = families[a], families[b]
		local leftOwn, rightOwn = left.class == class, right.class == class
		if leftOwn ~= rightOwn then return leftOwn end
		if #left.ids ~= #right.ids then return #left.ids > #right.ids end
		if left.name ~= right.name then return left.name < right.name end
		return a < b
	end)
	return roots
end

-- What a preset means for the player: the native filter string, every rank
-- ID it matches and its families in slot order.
function Presets.Resolve(id)
	local preset = byId[id]
	return {
		filter = Auras.GroupFilter("buffs", preset.filter),
		ids = Auras.IncludeSpellIDs(preset.filter),
		own = Set(id).own == true,
		families = Presets.Families(id, BuffSpells.PlayerClass()),
	}
end

-- The marker lists a placement writes: one icon per corner, or the ready set.
-- Only healing classes have ready heals; the other sets are one icon each.
local function Corners(id, class)
	local list = {}
	local roots = Presets.Families(id, class)
	for index, anchor in ipairs(Presets.CORNERS) do
		if roots[index] then
			list[index] = { spell = tostring(roots[index]), own = Presets.Own(id), anchor = anchor, offsetX = 0, offsetY = 0 }
		end
	end
	return list
end

local function Ready(id, class)
	if id ~= "heals" then return { { track = id, own = Presets.Own(id), anchor = "TOPLEFT", offsetX = 0 } } end
	local list = Util.Copy(class and Presets.READY[class] or {})
	-- The first three groups' default offsets differ (Markers.lua).
	for _, marker in ipairs(list) do marker.offsetX = marker.offsetX or 0 end
	return list
end

function Presets.Markers(id, placement, class)
	local list = placement == "inside" and Corners(id, class) or placement == "markers" and Ready(id, class) or {}
	for _, marker in ipairs(list) do marker.enabled, marker.listed = true, true end
	return list
end

-- The buff set a marker belongs to.
local function SlotPreset(slot)
	if slot and slot.track ~= nil and slot.track ~= CG.Markers.SPELL then return byId[slot.track] end
	local id = slot and slot.spell and tonumber(slot.spell:match("%d+") or "")
	local family = id and BuffSpells.Family(id)
	if not family then return nil end
	for _, preset in ipairs(Presets.LIST) do
		if Set(preset.id).kinds[family.kind] then return preset end
	end
end

-- Writes a placement into member style overrides. The set shows in one
-- placement: the aura block and the aura bar drop their buffs otherwise.
-- OFF only drops them where they show this same set.
function Presets.EditStyle(style, resolved, id, placement, side)
	local filter = byId[id].filter
	local function Leaves(group) return placement ~= Presets.OFF or group.filter == filter end
	if placement == "outside" then
		Util.SetPath(style, "auras.buffs.enabled", true)
		Util.SetPath(style, "auras.buffs.filter", filter)
		Util.SetPath(style, "auras.buffs.position", side or Presets.DEFAULT.side)
	elseif Leaves(resolved.auras.buffs) then
		Util.SetPath(style, "auras.buffs.enabled", false)
	end
	-- Markers share the aura block's on/off state.
	if placement ~= "bar" and placement ~= Presets.OFF then Util.SetPath(style, "auras.enabled", true) end
	if placement == "bar" then
		if not resolved.auraBar.enabled then Util.SetPath(style, "auraBar.debuffs.enabled", false) end
		Util.SetPath(style, "auraBar.enabled", true)
		Util.SetPath(style, "auraBar.buffs.enabled", true)
		Util.SetPath(style, "auraBar.buffs.filter", filter)
	elseif Leaves(resolved.auraBar.buffs) then
		Util.SetPath(style, "auraBar.buffs.enabled", false)
		if resolved.auraBar.enabled and not resolved.auraBar.debuffs.enabled then Util.SetPath(style, "auraBar.enabled", false) end
	end
end

-- Whether a marker came from the class's ready set, which also holds spells
-- outside its buff set.
local function FromReady(slot, id, class)
	for _, marker in ipairs(Ready(id, class)) do
		if marker.spell and marker.spell == slot.spell and marker.look == slot.look then return true end
	end
	return false
end

local function Belongs(slot, id, class)
	return SlotPreset(slot) == byId[id] or FromReady(slot, id, class)
end

-- How many markers outside this set a placement would drop from the list.
function Presets.Dropped(id, placement, slots, class)
	local count = 0
	if #Presets.Markers(id, placement, class) == 0 then return count end
	for index = 1, CG.Markers.MAX do
		local slot = slots[CG.Markers.Key(index)]
		if CG.Markers.Exists(slot) and not Belongs(slot, id, class) then count = count + 1 end
	end
	return count
end

-- Writes the marker list: inside and markers replace it with theirs. The
-- other placements, and a class with nothing to place, only switch off the
-- markers that show this same set.
function Presets.EditSlots(slots, resolved, id, placement, class)
	local placed = Presets.Markers(id, placement, class)
	for index = 1, CG.Markers.MAX do
		local key = CG.Markers.Key(index)
		local slot = resolved and resolved[key]
		if #placed > 0 then
			slots[key] = placed[index]
		elseif slot and CG.Markers.Exists(slot) and Belongs(slot, id, class) then
			slots[key] = slots[key] or {}
			slots[key].enabled = false
		end
	end
end

function Presets.Apply(id, placement, side)
	local class = BuffSpells.PlayerClass()
	local ok, reason = CG.Config.styles.member:Edit("", function(style, resolved)
		Presets.EditStyle(style, resolved, id, placement, side)
	end)
	if not ok then return false, reason end
	return CG.Config.settings:Edit("slots", function(slots, resolved)
		Presets.EditSlots(slots, resolved, id, placement, class)
	end)
end

-- A style string's ClickGrid section (Integration/Profiles.lua) with the set
-- placed: it replaces every store, so it carries all of them as saved, or as
-- in `data`, a section to add the set to.
function Presets.StyleSection(id, placement, side, data)
	data = data or UF.Profiles.sections.clickgrid.export()
	Presets.EditStyle(data.member, CG.Config.styles.member:Resolved(), id, placement, side)
	data.settings.slots = data.settings.slots or {}
	Presets.EditSlots(data.settings.slots, CG.Config:Resolved().slots, id, placement, BuffSpells.PlayerClass())
	return data
end

-- The set and placement the saved settings show, or nil for a custom setup.
-- Markers follow the first in the list.
function Presets.Detect(member, slots)
	local bar, auras = member.auraBar, member.auras
	if bar.enabled and bar.buffs.enabled and byFilter[bar.buffs.filter] then
		return { preset = byFilter[bar.buffs.filter].id, placement = "bar" }
	end
	if auras.enabled and auras.buffs.enabled and byFilter[auras.buffs.filter] then
		local side = auras.buffs.position == "bottom" and "bottom" or "top"
		return { preset = byFilter[auras.buffs.filter].id, placement = "outside", side = side }
	end
	local first = slots.slot1
	local preset = auras.enabled and first.enabled and SlotPreset(first)
	if preset then
		local corner = first.look == "icon" and first.track == CG.Markers.SPELL
		return { preset = preset.id, placement = corner and "inside" or "markers" }
	end
end

function Presets.Current()
	local found = Presets.Detect(CG.Config.styles.member:Resolved(), CG.Config:Resolved().slots) or {}
	return Util.Merge(Util.Copy(Presets.DEFAULT), found)
end

-- Plain sample art for showcases when the client has no spell texture.
local SAMPLE_ICONS = {
	["Rejuvenation"] = [[Interface\Icons\Spell_Nature_Rejuvenation]],
	["Regrowth"] = [[Interface\Icons\Spell_Nature_ResistNature]],
	["Lifebloom"] = [[Interface\Icons\INV_Misc_Herb_Felblossom]],
	["Wild Growth"] = [[Interface\Icons\Ability_Druid_Flourish]],
	["Renew"] = [[Interface\Icons\Spell_Holy_Renew]],
	["Power Word: Shield"] = [[Interface\Icons\Spell_Holy_PowerWordShield]],
	["Prayer of Mending"] = [[Interface\Icons\Spell_Holy_PrayerOfMendingtga]],
	["Riptide"] = [[Interface\Icons\Spell_Nature_Riptide]],
	["Earth Shield"] = [[Interface\Icons\Spell_Nature_SkinofEarth]],
	["Innervate"] = [[Interface\Icons\Spell_Nature_Lightning]],
	["Barkskin"] = [[Interface\Icons\Spell_Nature_StoneClawTotem]],
	["Blessing of Protection"] = [[Interface\Icons\Spell_Holy_SealOfProtection]],
	["Divine Shield"] = [[Interface\Icons\Spell_Holy_DivineIntervention]],
	["Power Infusion"] = [[Interface\Icons\Spell_Holy_PowerInfusion]],
	["Sacred Shield"] = [[Interface\Icons\Ability_Paladin_BlessedMending]],
	["Flash of Light"] = [[Interface\Icons\Spell_Holy_FlashHeal]],
	["Pain Suppression"] = [[Interface\Icons\Spell_Holy_PainSupression]],
	["Mark of the Wild"] = [[Interface\Icons\Spell_Nature_Regeneration]],
	["Gift of the Wild"] = [[Interface\Icons\Spell_Nature_Regeneration]],
	["Thorns"] = [[Interface\Icons\Spell_Nature_Thorns]],
	["Power Word: Fortitude"] = [[Interface\Icons\Spell_Holy_WordFortitude]],
	["Arcane Intellect"] = [[Interface\Icons\Spell_Holy_MagicalSentry]],
	["Battle Shout"] = [[Interface\Icons\Ability_Warrior_BattleShout]],
}
local UNKNOWN_ICON = [[Interface\Icons\INV_Misc_QuestionMark]]
local SAMPLE_TIMES = { { 15, 9 }, { 21, 14 }, { 7, 3 }, { 30, 22 } }

local function Icon(root, family)
	local texture = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(root)
	return texture or family and SAMPLE_ICONS[family.name] or UNKNOWN_ICON
end

-- The sample aura of a marker whose spell the sample unit lacks. index varies
-- the timing.
function Presets.MarkerSample(marker, index)
	local id
	if marker.track ~= CG.Markers.SPELL then
		id = Presets.Families(marker.track, BuffSpells.PlayerClass())[1]
	else
		id = tonumber(marker.spell:match("%d+") or "")
	end
	if not id then return nil end
	local family, root = BuffSpells.Family(id)
	local timing = SAMPLE_TIMES[(index - 1) % #SAMPLE_TIMES + 1]
	return { spellId = id, icon = Icon(root or id, family), duration = timing[1], remaining = timing[2], sourceUnit = "player" }
end

-- One plain sample aura per family, keyed by its first rank, as cast by the
-- player for own sets and by a party member otherwise.
function Presets.Samples(id, class)
	local own, auras = Set(id).own, {}
	for i, root in ipairs(Presets.Families(id, class)) do
		local timing = SAMPLE_TIMES[i]
		if not timing then break end
		local family = UF.BuffCatalog.families[root]
		auras[i] = { spellId = root, name = family.name, icon = Icon(root, family), duration = timing[1], remaining = timing[2],
			sourceUnit = own and "player" or "party1" }
	end
	return auras
end
