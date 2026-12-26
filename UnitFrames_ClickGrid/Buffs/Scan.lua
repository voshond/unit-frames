local _, CG = ...
local MissingBuffs = CG.MissingBuffs

--[[
Who misses what, and what to cast next. Plain data only: addon code may read
auras outside combat, boss fights and PvP. An aura it cannot read makes the
member unknown, never "missing".
]]
local Scan = {}
CG.BuffScan = Scan

-- A group cast that leaves a member without the buff (too far away) is not
-- repeated for this long: single casts cover the rest.
local GROUP_REST = 60
-- A member out of line of sight waits this long while others get their turn.
local BLOCKED_REST = 5
-- CheckInteractDistance's follow distance, 28 yards: buffs without a target
-- have no range check of their own.
local FOLLOW_DISTANCE = 4

local units = {}   -- the group's unit tokens in roster order
local auras = {}   -- [unit] = { [buff key] = expiration time }, nil: read it again
local spells = {}  -- the player's castable buffs: { buff, name, group }
local resting, blocked = {}, {}

function Scan:SetRoster()
	wipe(units)
	wipe(auras)
	wipe(blocked)
	if IsInRaid() then
		for index = 1, GetNumGroupMembers() do units[index] = "raid" .. index end
	else
		units[1] = "player"
		for index = 1, GetNumGroupMembers() - 1 do units[index + 1] = "party" .. index end
	end
end

-- Any known rank counts: casts go by name, which picks the highest rank. The
-- root's name is the spell's own, also where an odd rank has another.
local function KnownName(root, ids, except)
	for _, id in ipairs(ids) do
		if id ~= except then
			local known = C_SpellBook.IsSpellKnown(id)
			if not issecretvalue(known) and known then
				local info = C_Spell.GetSpellInfo(root)
				if info and not issecretvalue(info.name) then return info.name end
			end
		end
	end
end

-- Reads the spellbook. Returns whether the player can cast any raid buff.
function Scan:SetSpells()
	wipe(spells)
	local class = CG.UF.BuffSpells.PlayerClass()
	if not class or not CG.Caps.spellKnown or not CG.Caps.spellInfo then return false end
	local families = CG.UF.BuffCatalog.families
	for _, buff in ipairs(MissingBuffs.LIST) do
		if buff.class == class then
			local name = KnownName(buff.id, families[buff.id].ids, buff.group)
			if name then
				local group = buff.group
				spells[#spells + 1] = { buff = buff, name = name,
					group = group and KnownName(group, families[group] and families[group].ids or { group }) }
			end
		end
	end
	return #spells > 0
end

function Scan:Forget(unit)
	if unit then auras[unit] = nil else wipe(auras) end
end

function Scan.CanRead()
	return not InCombatLockdown() and not (C_Secrets and C_Secrets.ShouldAurasBeSecret())
end

local function ReadAuras(unit)
	local found = {}
	for _, aura in ipairs(C_UnitAuras.GetUnitAuras(unit, "HELPFUL")) do
		if issecretvalue(aura.spellId) or issecretvalue(aura.expirationTime) then return nil end
		local buff = MissingBuffs.FromSpell(aura.spellId)
		if buff then
			local expires = aura.expirationTime
			if not expires or expires == 0 then expires = math.huge end
			found[buff.key] = math.max(found[buff.key] or 0, expires)
		end
	end
	return found
end

local function MemberClass(unit)
	local _, class = UnitClass(unit)
	if issecretvalue(class) then return nil end
	return class
end

-- The buffs a member misses: a list, also keyed by buff. The client has no
-- auras of members out of sight, and dead members cannot be buffed: both nil.
local function Missing(cfg, unit)
	if not UnitIsConnected(unit) or UnitIsDeadOrGhost(unit) or not UnitIsVisible(unit) then
		auras[unit] = nil
		return nil
	end
	auras[unit] = auras[unit] or ReadAuras(unit)
	local found = auras[unit]
	if not found then return nil end
	local class, missing = MemberClass(unit), {}
	local limit = GetTime() + (cfg.expiring and cfg.expiringMinutes * 60 or 0)
	for _, spell in ipairs(spells) do
		local buff = spell.buff
		if MissingBuffs.Wants(cfg, buff, class) and (found[buff.key] or 0) <= limit then
			missing[#missing + 1] = buff
			missing[buff] = true
		end
	end
	return #missing > 0 and missing or nil
end

-- [unit] = the buffs it misses, for every member that misses one.
function Scan:Missing(cfg)
	local missing = {}
	for _, unit in ipairs(units) do missing[unit] = Missing(cfg, unit) end
	return missing
end

local function InRange(spell, unit)
	local own = UnitIsUnit(unit, "player")
	if unit == "player" or not issecretvalue(own) and own then return true end
	if spell.buff.area then return CheckInteractDistance(unit, FOLLOW_DISTANCE) == true end
	return C_Spell.IsSpellInRange(spell.name, unit) == true
end

local function HasReagent(name)
	if not C_Spell.IsConsumableSpell(name) then return true end
	local count = C_Spell.GetSpellCastCount(name)
	return not issecretvalue(count) and count > 0
end

local function Rests(list, key)
	return list[key] ~= nil and list[key] > GetTime()
end

-- The group version for these members in range, or nil. Greater blessings go
-- to one member and cover its class; the others are cast around the player.
local function GroupCast(cfg, spell, targets)
	if not cfg.groupVersion or not spell.group or #targets < cfg.groupMin then return nil end
	if not HasReagent(spell.group) then return nil end
	if not spell.buff.perClass then
		if Rests(resting, spell.group) then return nil end
		return { buff = spell.buff, spell = spell.group, unit = "player", rest = spell.group, group = true }
	end
	local counts = {}
	for _, unit in ipairs(targets) do
		local class = MemberClass(unit)
		local rest = class and spell.group .. ":" .. class
		if class and not Rests(resting, rest) then
			counts[class] = (counts[class] or 0) + 1
			if counts[class] >= cfg.groupMin then
				return { buff = spell.buff, spell = spell.group, unit = unit, rest = rest, group = true }
			end
		end
	end
end

-- The next cast: { buff, spell = name, unit, group = group version or area
-- buff }, or nil. Buff by buff, each over the members in roster order.
function Scan:Next(cfg, missing)
	for _, spell in ipairs(spells) do
		local targets = {}
		for _, unit in ipairs(units) do
			if missing[unit] and missing[unit][spell.buff] and not Rests(blocked, unit) and InRange(spell, unit) then
				targets[#targets + 1] = unit
			end
		end
		if #targets > 0 then
			if spell.buff.area then
				if not Rests(resting, spell.name) then
					return { buff = spell.buff, spell = spell.name, unit = "player", rest = spell.name, group = true }
				end
			else
				return GroupCast(cfg, spell, targets) or { buff = spell.buff, spell = spell.name, unit = targets[1] }
			end
		end
	end
end

function Scan:CastDone(action)
	if action.rest then resting[action.rest] = GetTime() + GROUP_REST end
end

function Scan:Blocked(action)
	if not action.group then blocked[action.unit] = GetTime() + BLOCKED_REST end
end
