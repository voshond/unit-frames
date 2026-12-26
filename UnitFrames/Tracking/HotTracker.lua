local _, ns = ...

--[[
Counts the ticks the player's heals over time still have to come per group
member or friendly player (Renew, Rejuvenation, Regrowth, Riptide; generated
HotCatalog). Heal amounts and auras are secret in combat, so nothing is
measured: a cast starts a heal and the clock counts its ticks down.

Whom a cast heals: UNIT_SPELLCAST_SENT names its target. Members are keyed by
their full name; a secret or ambiguous name shows nothing. The tracker cannot
see a dispel: the bar draws the estimate only while the aura is really on the
unit (Components/PendingHealing.lua).

Tick size: the higher of
  * the client data's base heal plus the player's healing power times the
    rank's coefficient, and
  * the tooltip's "N over S sec", which carries talents and may or may not
    carry healing power.
Neither counts a bonus twice, so the estimate errs low.

  Acquire(owner) / Release(owner)   events run only while someone listens
  Families()                        the player's heals: { { root, ids }, ... }, longest first
  KeyFor(unit)                      the member key behind a unit token, or nil
  Remaining(key, root)              the healing still to come, 0 for none

Fires ns.Events "HotsChanged"(key) when a member's healing changes; no key
means the roster changed. All values are the addon's own plain numbers.
]]
local HotTracker = ns.Object:Extend("HotTracker")

local SENT_TARGET_SECONDS = 10
-- A tooltip's duration may differ from the data's (talents, set bonuses), within reason.
local MAX_EXTRA_DURATION = 2

local function Trace(self, fmt, ...)
	if self.trace then self.trace(string.format(fmt, ...)) end
end

-- `value` when it is plain and of type `kind`, else nil.
local function Plain(kind, value)
	if issecretvalue(value) or type(value) ~= kind then return nil end
	return value
end

local function PlainName(value)
	value = Plain("string", value)
	if value == "" or value == UNKNOWNOBJECT then return nil end
	return value
end

function HotTracker:Init()
	self.owners, self.hots, self.sent = {}, {}, {}
	-- Group tokens -> key as last read; every way to write a name -> key, false when shared.
	self.keys, self.aliases = {}, {}
	self.healingPower, self.deadline = 0, 0
	self.events = CreateFrame("Frame")
	self.events:SetScript("OnEvent", function(_, event, ...) self[event](self, ...) end)
	self.driver = CreateFrame("Frame")
	self.onUpdate = function()
		local now = GetTime()
		if now >= self.deadline then self:Housekeep(now) end
	end
end

function HotTracker:SetTrace(fn)
	self.trace = fn
end

-- Lifecycle ------------------------------------------------------------------

function HotTracker:Acquire(owner)
	if not self:IsActive() and not self:Start() then return end
	self.owners[owner] = true
end

function HotTracker:Release(owner)
	if not self.owners[owner] then return end
	self.owners[owner] = nil
	if not self:IsActive() then self:Stop() end
end

function HotTracker:IsActive()
	return next(self.owners) ~= nil
end

function HotTracker:Start()
	if #self:Families() == 0 then return false end
	local events = self.events
	events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	events:RegisterEvent("GROUP_ROSTER_UPDATE")
	events:RegisterEvent("UNIT_NAME_UPDATE")
	events:RegisterEvent("PLAYER_REGEN_DISABLED")
	self:ReadHealingPower()
	self:ReadRoster()
	return true
end

function HotTracker:Stop()
	self.events:UnregisterAllEvents()
	self.driver:SetScript("OnUpdate", nil)
	wipe(self.hots)
	wipe(self.sent)
	wipe(self.keys)
	wipe(self.aliases)
end

-- Spells ---------------------------------------------------------------------

-- The catalogue's spell IDs only hold on its exact client build. Longest
-- first: on the bar, the heal that ends first then has nothing after it.
function HotTracker:Families()
	if not ns.DotSpells.IsCompatible() then return {} end
	local class = ns.BuffSpells.PlayerClass()
	if not class then return {} end
	if self.familiesClass == class then return self.families end
	local families, spells = {}, ns.HotCatalog.spells
	for root, family in pairs(ns.BuffCatalog.families) do
		if family.class == class and spells[root] then
			families[#families + 1] = { root = root, ids = ns.BuffSpells.Expand({ [root] = true }),
				duration = spells[root].durationMs }
		end
	end
	table.sort(families, function(a, b)
		if a.duration ~= b.duration then return a.duration > b.duration end
		return a.root < b.root
	end)
	self.familiesClass, self.families = class, families
	return families
end

-- Secret with the player's other stats in restricted combat: the last plain reading stays.
function HotTracker:ReadHealingPower()
	self.healingPower = Plain("number", GetSpellBonusHealing()) or self.healingPower
end

-- "... 98 over 21 sec": the periodic heal is the number right before the
-- duration. Other languages find nothing and keep the client data's estimate.
function HotTracker.ParseTooltip(text)
	text = Plain("string", text)
	if not text then return nil end
	local total, seconds = ns.ExecuteEstimate.PlainNumbers(text):match("(%d+)%D-over (%d+%.?%d*) sec")
	return tonumber(total), tonumber(seconds)
end

-- Healing per tick, ticks and seconds between them.
function HotTracker:Describe(spellID)
	local spell = ns.HotCatalog.spells[spellID]
	local interval, duration = spell.periodMs / 1000, spell.durationMs / 1000
	local total, seconds = HotTracker.ParseTooltip(C_Spell.GetSpellDescription(spellID))
	if seconds and seconds >= interval and seconds <= duration * MAX_EXTRA_DURATION then
		duration = seconds
	else
		total = nil
	end
	local ticks = math.max(1, math.floor(duration / interval + 0.5))
	local tick = spell.basePoints + spell.healingPowerCoefficient * self.healingPower
	if total then tick = math.max(tick, total / ticks) end
	return tick, ticks, interval
end

-- Names ----------------------------------------------------------------------

local function Learn(self, alias, key)
	local known = self.aliases[alias]
	if known == nil then
		self.aliases[alias] = key
	elseif known ~= key then
		self.aliases[alias] = false
	end
end

-- UnitName's second return is a surname on Forever, a realm elsewhere. The
-- cast may name its target with or without it.
local function ReadKey(self, unit)
	if not UnitExists(unit) or not UnitIsPlayer(unit) then return nil end
	local name, surname = UnitName(unit)
	if issecretvalue(surname) then return nil end
	name, surname = PlainName(name), PlainName(surname)
	if not name then return nil end
	local separators = Constants.CharacterNameSeparatorConsts
	local key = surname and name .. separators.CHARACTERNAME_SURNAME_SEPARATOR .. surname or name
	Learn(self, name, key)
	if surname then
		Learn(self, key, key)
		Learn(self, name .. separators.CHARACTERNAME_REALMNAME_SEPARATOR .. surname, key)
	end
	return key
end

-- The member a cast names; a friendly stranger is known from the target or focus.
local function ReadTarget(self, name)
	if self.aliases[name] == nil then
		ReadKey(self, "target")
		ReadKey(self, "focus")
	end
	return self.aliases[name] or nil
end

function HotTracker:KeyFor(unit)
	if not unit then return nil end
	return ReadKey(self, unit) or self.keys[unit]
end

-- Tokens change hands with the roster: one whose name cannot be read now
-- loses its old key rather than show another member's heals.
function HotTracker:ReadRoster()
	wipe(self.keys)
	wipe(self.aliases)
	self.keys.player = ReadKey(self, "player")
	local prefix, count = "party", GetNumSubgroupMembers()
	if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
	for index = 1, count do
		local unit = prefix .. index
		self.keys[unit] = ReadKey(self, unit)
	end
end

-- Heals ----------------------------------------------------------------------

local function TicksLeft(hot, now)
	return math.max(0, hot.ticks - math.floor((now - hot.appliedAt) / hot.interval + 0.001))
end

function HotTracker:Remaining(key, root)
	local hot = key and self.hots[key] and self.hots[key][root]
	return hot and hot.tick * TicksLeft(hot, GetTime()) or 0
end

function HotTracker:Changed(key)
	self.deadline = 0
	self.driver:SetScript("OnUpdate", self.onUpdate)
	ns.Events:Fire("HotsChanged", key)
end

-- Runs at the next tick of any heal: drops finished ones and announces the rest.
function HotTracker:Housekeep(now)
	local deadline, changed = math.huge, {}
	for key, hots in pairs(self.hots) do
		for root, hot in pairs(hots) do
			local left = TicksLeft(hot, now)
			if left ~= hot.left then
				hot.left, changed[key] = left, true
				Trace(self, "%s: %d tick(s) of %d left, %.0f each", key, left, hot.spellID, hot.tick)
			end
			if left == 0 then
				hots[root] = nil
			else
				deadline = math.min(deadline, hot.appliedAt + (hot.ticks - left + 1) * hot.interval)
			end
		end
		if not next(hots) then self.hots[key] = nil end
	end
	self.deadline = deadline
	if not next(self.hots) then self.driver:SetScript("OnUpdate", nil) end
	for key in pairs(changed) do ns.Events:Fire("HotsChanged", key) end
end

-- A new cast replaces the family's old heal on the member, whatever its rank.
function HotTracker:Apply(key, spellID)
	self:ReadHealingPower()
	local tick, ticks, interval = self:Describe(spellID)
	self.hots[key] = self.hots[key] or {}
	self.hots[key][ns.HotCatalog.spells[spellID].family] = {
		spellID = spellID, tick = tick, ticks = ticks, left = ticks, interval = interval, appliedAt = GetTime(),
	}
	Trace(self, "%s: %d for %d x %.0f every %.1fs", key, spellID, ticks, tick, interval)
	self:Changed(key)
end

-- Events ---------------------------------------------------------------------

function HotTracker:UNIT_SPELLCAST_SENT(_, target, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) or not ns.HotCatalog.spells[spellID] then return end
	local now = GetTime()
	for guid, sent in pairs(self.sent) do
		if now - sent.at > SENT_TARGET_SECONDS then self.sent[guid] = nil end
	end
	local name = PlainName(target)
	local key = name and ReadTarget(self, name)
	if not key then
		Trace(self, "%d: target name is %s", spellID, issecretvalue(target) and "secret" or "unknown or shared")
		return
	end
	self.sent[castGUID] = { key = key, at = now }
end

function HotTracker:UNIT_SPELLCAST_SUCCEEDED(_, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) or not castGUID then return end
	local sent = self.sent[castGUID]
	if not sent then return end
	self.sent[castGUID] = nil
	if ns.HotCatalog.spells[spellID] then self:Apply(sent.key, spellID) end
end

function HotTracker:GROUP_ROSTER_UPDATE()
	self:ReadRoster()
	if next(self.hots) then ns.Events:Fire("HotsChanged") end
end

-- A member's name can arrive after the roster.
function HotTracker:UNIT_NAME_UPDATE(unit)
	if issecretvalue(unit) or not (unit == "player" or unit:find("^party%d$") or unit:find("^raid%d+$")) then return end
	self.keys[unit] = ReadKey(self, unit)
	if next(self.hots) then ns.Events:Fire("HotsChanged") end
end

-- The last reading before the fight may hide the player's stats.
function HotTracker:PLAYER_REGEN_DISABLED()
	self:ReadHealingPower()
end

ns.HotTracker = HotTracker:New()
