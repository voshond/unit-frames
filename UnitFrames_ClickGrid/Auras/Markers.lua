local _, CG = ...
local UF = CG.UF
local Util = UF.Util

--[[
A member's buff markers: one spell or buff set each, placed anywhere on the
cell. They are an ordered list, the first on top where markers overlap.

The list is saved as the groups slots.slot1 to slots.slot8. The first three
are the fixed icon slots of older profiles, whose keys and defaults still
hold, so those show as icon markers without a migration.
]]
local Markers = {}
CG.Markers = Markers

Markers.MAX = 8
Markers.LOOKS = {
	{ "icon", "Icon" }, { "square", "Coloured square" }, { "bar", "Bar with time left" },
	{ "number", "Number with time left" }, { "health", "Colour over the health bar" },
}
Markers.SPELL = "spell"
-- The old slots' five places first, in the order new markers take them.
Markers.ANCHORS = {
	{ "TOPLEFT", "Top left" }, { "TOPRIGHT", "Top right" },
	{ "BOTTOMLEFT", "Bottom left" }, { "BOTTOMRIGHT", "Bottom right" }, { "CENTER", "Center" },
	{ "TOP", "Top" }, { "BOTTOM", "Bottom" }, { "LEFT", "Left" }, { "RIGHT", "Right" },
}

function Markers.Key(index)
	return "slot" .. index
end

-- Whether the list holds this marker, from its resolved settings. Old
-- profiles have no `listed`: their slots count once they are on or name a spell.
function Markers.Exists(marker)
	return marker.listed or marker.enabled or marker.spell ~= "" or marker.track ~= Markers.SPELL
end

function Markers.Count(slots)
	local count = 0
	for index = 1, Markers.MAX do
		if Markers.Exists(slots[Markers.Key(index)]) then count = count + 1 end
	end
	return count
end

function Markers.ParseIDs(text)
	local ids, count = {}, 0
	for token in text:gmatch("[^,%s]+") do
		local id = tonumber(token)
		if not id or id < 1 or id == math.huge or id ~= math.floor(id) then return nil, "Use positive numeric aura spell IDs" end
		ids[id], count = true, count + 1
	end
	return ids, count
end

-- Every rank a marker matches, or nil and what is wrong with its spell IDs.
function Markers.ResolveIDs(marker)
	if marker.track ~= Markers.SPELL then
		return UF.Components.Auras.IncludeSpellIDs(CG.BuffPresets.Get(marker.track).filter)
	end
	local ids, reason = Markers.ParseIDs(marker.spell)
	if not ids then return nil, reason end
	return UF.BuffSpells.Expand(ids)
end

-- What a marker tracks, in words.
local function Tracked(marker)
	if marker.track ~= Markers.SPELL then return CG.BuffPresets.Get(marker.track).label end
	local id = tonumber(marker.spell:match("%d+") or "")
	if not id then return "no spell" end
	local family = UF.BuffSpells.Family(id)
	return family and family.name or "spell " .. id
end

function Markers.Summary(marker)
	local text = Tracked(marker)
	for _, look in ipairs(Markers.LOOKS) do
		if look[1] == marker.look then text = text .. ", " .. look[2]:lower() end
	end
	return marker.enabled and text or text .. ", off"
end

-- The list's override tables, copied. The first three groups' default offsets
-- differ, so each marker keeps its own offset when it moves to another group.
local function Read(slots, resolved)
	local list = {}
	for index = 1, Markers.MAX do
		local key = Markers.Key(index)
		if Markers.Exists(resolved[key]) then
			local marker = Util.Copy(slots[key] or {})
			marker.listed, marker.offsetX = true, resolved[key].offsetX
			list[#list + 1] = marker
		end
	end
	return list
end

-- One saved change of the whole list. edit(list, position) gets the marker's
-- place in the list for group `index`, and returns the place to show next.
-- Returns that marker's settings path, or the list's own.
local function Edit(store, index, edit)
	local shown
	store:Edit("slots", function(slots, resolved)
		local position = 0
		for slot = 1, index do
			if Markers.Exists(resolved[Markers.Key(slot)]) then position = position + 1 end
		end
		local list = Read(slots, resolved)
		shown = edit(list, position)
		for slot = 1, Markers.MAX do slots[Markers.Key(slot)] = list[slot] end
		if #list == 0 then shown = nil end
	end)
	return shown and "slots." .. Markers.Key(shown) or "slots.add"
end

local function FreeAnchor(list)
	local taken = {}
	for _, marker in ipairs(list) do taken[marker.anchor or "TOPLEFT"] = true end
	for _, anchor in ipairs(Markers.ANCHORS) do
		if not taken[anchor[1]] then return anchor[1] end
	end
	return "CENTER"
end

function Markers.Add(store)
	return Edit(store, Markers.MAX, function(list)
		if #list < Markers.MAX then
			list[#list + 1] = { listed = true, enabled = true, anchor = FreeAnchor(list), offsetX = 0 }
		end
		return #list
	end)
end

function Markers.Remove(store, index)
	return Edit(store, index, function(list, position)
		table.remove(list, position)
		return math.min(position, #list)
	end)
end

-- step -1 moves the marker up the list, 1 down; the ends stay.
function Markers.Move(store, index, step)
	return Edit(store, index, function(list, position)
		local other = position + step
		if not list[other] then return position end
		list[position], list[other] = list[other], list[position]
		return other
	end)
end

-- Settings --------------------------------------------------------------------

local function FamilyValues()
	local values, classes = { { "", "Pick a spell" } }, LOCALIZED_CLASS_NAMES_MALE or {}
	for _, root in ipairs(UF.BuffSpells.Roots()) do
		local family = UF.BuffCatalog.families[root]
		values[#values + 1] = { root, family.name .. ": all ranks (" .. (classes[family.class] or family.class) .. ")" }
	end
	return values
end

local function TrackValues()
	local values = { { Markers.SPELL, "One spell" } }
	for _, preset in ipairs(CG.BuffPresets.LIST) do values[#values + 1] = { preset.id, preset.label } end
	return values
end

local function TracksSet(marker) return marker.track ~= Markers.SPELL end

-- Hides an option unless the marker has one of these looks.
local function Unless(...)
	local looks = {}
	for index = 1, select("#", ...) do looks[select(index, ...)] = true end
	return function(marker) return not looks[marker.look] end
end
local NotPlaced = Unless("icon", "square", "bar", "number")

local function MarkerAction(run)
	return function(store, path) return run(store, tonumber(path:match("^slots%.slot(%d+)%."))) end
end

local markerSchema = {
	{ key = "enabled", type = "toggle", label = "Enabled", default = false },
	-- Set by Add marker: keeps an empty, switched-off marker in the list.
	{ key = "listed", type = "toggle", label = "In the list", default = false, internal = true },
	{ key = "track", type = "select", label = "Show", default = Markers.SPELL, values = TrackValues,
		tooltip = "One spell, or a whole buff set. Both match every rank. A set shows its buff that ends first.",
		onSet = function(group, value)
			local preset = value and CG.BuffPresets.Get(value)
			if preset then group.own = CG.BuffPresets.Own(preset.id) end
		end },
	{ key = "spell", type = "text", label = "Friendly buff spell IDs", default = "", hidden = TracksSet,
		tooltip = "Comma-separated numeric aura spell IDs. Any rank of a known spell matches all its ranks. Markers are only for friendly buffs." },
	{ key = "family", type = "select", label = "Track a spell", default = "", values = FamilyValues, hidden = TracksSet,
		tooltip = "Pick a spell to track every rank of it. Replaces the spell IDs above with its first rank's ID.",
		onSet = function(group, value)
			group.family = nil
			if value and value ~= "" then group.spell = tostring(value) end
		end },
	{ key = "own", type = "toggle", label = "Only buffs cast by me", default = true },
	{ key = "look", type = "select", label = "Look", default = "icon", values = Markers.LOOKS,
		tooltip = "Bars and numbers count down the time left, so buffs without a time limit need another look." },
	{ key = "size", type = "range", label = "Size", min = 4, max = 40, step = 1, default = 14, hidden = Unless("icon", "square", "number") },
	{ key = "width", type = "range", label = "Bar width", min = 3, max = 200, step = 1, default = 30, hidden = Unless("bar"),
		tooltip = "A bar taller than it is wide drains downwards." },
	{ key = "height", type = "range", label = "Bar height", min = 3, max = 100, step = 1, default = 5, hidden = Unless("bar") },
	{ key = "color", type = "color", label = "Colour", default = { 0.3, 0.9, 0.35, 1 }, hidden = Unless("square", "bar", "number", "health") },
	{ key = "opacity", type = "range", label = "Opacity", min = 0.1, max = 1, step = 0.05, default = 0.6, hidden = Unless("health") },
	{ key = "anchor", type = "select", label = "Position", default = "TOPLEFT", values = Markers.ANCHORS, hidden = NotPlaced },
	{ key = "offsetX", type = "range", label = "Offset X", min = -100, max = 100, step = 1, default = 0, hidden = NotPlaced },
	{ key = "offsetY", type = "range", label = "Offset Y", min = -100, max = 100, step = 1, default = 0, hidden = NotPlaced },
	{ key = "up", type = "action", label = "Move up", tooltip = "Markers higher in the list cover the ones below them.",
		invoke = MarkerAction(function(store, index) return Markers.Move(store, index, -1) end) },
	{ key = "down", type = "action", label = "Move down",
		invoke = MarkerAction(function(store, index) return Markers.Move(store, index, 1) end) },
	{ key = "remove", type = "action", label = "Remove marker", invoke = MarkerAction(Markers.Remove) },
}

CG.SlotSchema = {
	{ key = "add", type = "action", label = "Add marker", tooltip = "Up to " .. Markers.MAX .. " markers on every member.",
		hidden = function(slots) return Markers.Count(slots) >= Markers.MAX end, invoke = Markers.Add },
}
for index = 1, Markers.MAX do
	local key = Markers.Key(index)
	CG.SlotSchema[index + 1] = { key = key, type = "group", label = "Buff marker " .. index, schema = markerSchema,
		-- The old slots stood side by side from the top left.
		defaults = index <= 3 and { offsetX = (index - 1) * 16 } or nil,
		hidden = function(slots) return not Markers.Exists(slots[key]) end, summary = Markers.Summary }
end
