local _, ns = ...

--[[
Spell lists of the aura rows: which spells a row hides or shows.

A list is saved as spell IDs in one string ("139,17"): the client filters by
ID, and IDs mean the same in every client language. One entry stands for
every aura spell of its name (all ranks and variants, ns.AuraCatalog).
]]
local AuraSpells = {}
ns.AuraSpells = AuraSpells

AuraSpells.MAX_ENTRIES = 100

local function Name(spellID)
	local name = C_Spell.GetSpellName(spellID)
	if issecretvalue(name) then return nil end
	return name
end

-- The IDs sharing `spellID`'s name as the catalogue's line ("17 592 600"), or nil.
local function Line(spellID)
	local names = ns.AuraCatalog.names
	local at = names:find("%f[%d]" .. spellID .. "%f[%D]")
	if not at then return nil end
	local first = at
	while first > 1 and names:byte(first - 1) ~= 10 do first = first - 1 end
	return names:sub(first, names:find("\n", at, true) - 1)
end

-- The aura spell named `name` in the client's language (any case), or nil.
local function Find(name)
	name = name:lower()
	for first in ns.AuraCatalog.names:gmatch("(%d+)[^\n]*\n") do
		local id = tonumber(first)
		local other = Name(id)
		if other and other:lower() == name then return id end
	end
end

function AuraSpells.IDs(list)
	local ids = {}
	for id in (list or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
	return ids
end

-- Whether `list` is a string this module writes (imported profiles).
function AuraSpells.IsList(list)
	if list == "" then return true end
	if (list .. ","):gsub("%d+,", "") ~= "" then return false end
	local ids = AuraSpells.IDs(list)
	for _, id in ipairs(ids) do
		if id < 1 or id > 2147483647 then return false end
	end
	return #ids <= AuraSpells.MAX_ENTRIES
end

-- Every spell ID `list` covers as a set for the native filters, or nil for an
-- empty list. Shared between callers: read-only.
local expanded = setmetatable({}, { __mode = "v" })
function AuraSpells.Expand(list)
	if not list or list == "" then return nil end
	local set = expanded[list]
	if not set then
		set = {}
		for _, id in ipairs(AuraSpells.IDs(list)) do
			set[id] = true
			for member in (Line(id) or ""):gmatch("%d+") do set[tonumber(member)] = true end
		end
		-- Class families also hold ranks the client names differently.
		set = ns.BuffSpells.Expand(set)
		expanded[list] = set
	end
	return set
end

function AuraSpells.Contains(list, spellID)
	local set = AuraSpells.Expand(list)
	return set ~= nil and set[spellID] == true
end

-- `list` with `spellID`; unchanged when an entry covers it already. Or nil
-- and a reason.
function AuraSpells.Add(list, spellID)
	list = list or ""
	if AuraSpells.Contains(list, spellID) then return list end
	if #AuraSpells.IDs(list) >= AuraSpells.MAX_ENTRIES then
		return nil, "A list holds at most " .. AuraSpells.MAX_ENTRIES .. " spells."
	end
	return list == "" and tostring(spellID) or list .. "," .. spellID
end

-- `list` without every entry that covers `spellID`.
function AuraSpells.Remove(list, spellID)
	local kept = {}
	for _, id in ipairs(AuraSpells.IDs(list)) do
		if not AuraSpells.Contains(tostring(id), spellID) then kept[#kept + 1] = id end
	end
	return table.concat(kept, ",")
end

-- The aura spell a typed name or ID, or a dropped spell's ID, stands for; or
-- nil and a reason. A cast whose aura is another spell of the same name gives
-- that aura.
function AuraSpells.Resolve(text)
	text = strtrim(tostring(text))
	local id = tonumber(text:match("^%d+$"))
	if not id then
		id = Find(text)
		if not id then return nil, 'No buff or debuff is named "' .. text .. '". Check the spelling or use its spell ID.' end
		return id
	end
	if id >= 1 and id <= 2147483647 then
		if Line(id) then return id end
		local name = Name(id)
		if name then return Find(name) or id end
	end
	return nil, "No spell has the ID " .. text .. "."
end

-- `list` with what a player typed: one spell, or several separated by commas.
-- Or nil and a reason, when any of them is unknown.
function AuraSpells.AddText(list, text)
	if strtrim(text) == "" then return list end
	local id = AuraSpells.Resolve(text)
	if id then return AuraSpells.Add(list, id) end
	for part in text:gmatch("[^,]+") do
		if strtrim(part) ~= "" then
			local reason
			id, reason = AuraSpells.Resolve(part)
			if not id then return nil, reason end
			list, reason = AuraSpells.Add(list, id)
			if not list then return nil, reason end
		end
	end
	return list
end

-- The spell on the cursor, or nil and a reason (no reason: nothing on it).
function AuraSpells.FromCursor()
	local kind, _, _, spellID = GetCursorInfo()
	if not kind then return nil end
	if kind ~= "spell" or issecretvalue(spellID) or type(spellID) ~= "number" then
		return nil, "Only spells can be dropped here."
	end
	return AuraSpells.Resolve(spellID)
end

function AuraSpells.Describe(spellID)
	return Name(spellID) or "Spell " .. spellID, C_Spell.GetSpellTexture(spellID)
end
