local _, ns = ...
local DotSpells = ns.DotSpells

--[[
Estimates the hit of the player's execute ability (Execute, Hammer of Wrath,
Shadow Word: Death, Shadowburn, Ferocious Bite, Eviscerate), ported from
DoesItDie's Execute.lua (MIT, Licenses/DoesItDie-MIT.txt). The ranks come
from the generated catalogue (DotCatalog.executes); the hit is estimated low
on purpose, as a false kill icon costs more than a missing one:

  * the tooltip's low end ("474 to 522" -> 474), finishers the row for the
    current combo points, Execute and Ferocious Bite plus their damage per
    extra rage or energy when it can be read, times
  * a ratio learned from the damage meter after combat: the family's total
    over its casts, against the tooltip's average, crits taken out with the
    crit chance (plain out of combat). Saved account-wide per family.

  Acquire(owner) / Release(owner)   events and learning run only while someone listens
  GetAbility()                      { spellID, family, name, icon, finisher, melee, power } or nil
  Estimate()                        the hit (plain) and how it was made, or nil and why
  HitOn(unit)                       the hit for the icon on `unit`, or nil to hide it

Fires ns.Events "ExecuteChanged" when the hit or its visibility changes.
Target health is never read here: the icon compares through a StatusBar.
]]
local ExecuteEstimate = ns.Object:Extend("ExecuteEstimate")

local LEARN_RATIO_MIN, LEARN_RATIO_MAX = 0.5, 3
local LEARN_WEIGHT_CAP = 10
local METER_RETRY_SECONDS = 0.5
local METER_TRIES = 20
local SPELL_CRIT_MULTIPLIER, MELEE_CRIT_MULTIPLIER = 1.5, 2
local PHYSICAL = 1
local FULL_COMBO_POINTS = 5
local RATIOS_VERSION = 1
-- The power an execute's tooltip turns into extra damage, by class.
local EXTRA_POWER = { WARRIOR = "Rage", DRUID = "Energy" }

local function Trace(self, fmt, ...)
	if self.trace then self.trace(string.format(fmt, ...)) end
end

-- `value` when it is plain and of type `kind`, else nil.
local function Plain(kind, value)
	if issecretvalue(value) or type(value) ~= kind then return nil end
	return value
end

-- Tooltips ---------------------------------------------------------------------

-- Strips thousands separators ("1,020", "1.020", "1 020") and leaves decimals ("2.0").
local function PlainNumbers(text)
	for _ = 1, 2 do
		text = text:gsub("(%d),(%d%d%d)%f[^%d]", "%1%2")
		text = text:gsub("(%d)%.(%d%d%d)%f[^%d]", "%1%2")
		text = text:gsub("(%d)\194\160(%d%d%d)%f[^%d]", "%1%2")
		text = text:gsub("(%d) (%d%d%d)%f[^%d]", "%1%2")
	end
	return text
end
ExecuteEstimate.PlainNumbers = PlainNumbers

-- A tooltip's low end, high end and damage per extra rage or energy point.
-- Finishers ("1 point : 122-162 damage" ... "5 points: 490-530 damage") take
-- the row for `points` (clamped to the table; nil is 1). Other languages: the
-- first number (percentages left out) is the low end, a number right after it
-- the high end.
function ExecuteEstimate.ParseHit(text, points)
	text = Plain("string", text)
	if not text then return nil end
	text = PlainNumbers(text)
	local perPower = tonumber(text:match("each extra point of %a+ into (%d+%.?%d*)")) or 0
	local rows, highest = {}, 0
	for count, low, high in text:gmatch("(%d+)[^%d\n]-:%s*(%d+)%s*%-%s*(%d+)") do
		count = tonumber(count)
		rows[count] = { tonumber(low), tonumber(high) }
		highest = math.max(highest, count)
	end
	if highest > 0 then
		local row = rows[math.max(1, math.min(points or 1, highest))] or rows[1] or rows[highest]
		return row[1], row[2], perPower
	end
	local low, high = text:match("(%d+) to (%d+)")
	if not low then low = text:match("(%d+) damage") end
	if not low then
		local plain = text:gsub("%d+%s*%%", "")
		low, high = plain:match("(%d+)[^%d]-(%d+)")
		local between = low and plain:match(low .. "([^%d]-)" .. high)
		if not between or #between > 8 then low, high = plain:match("(%d+)"), nil end
	end
	low = tonumber(low)
	if not low then return nil end
	return low, tonumber(high) or low, perPower
end

local function HitOf(spellID, points)
	return ExecuteEstimate.ParseHit(C_Spell.GetSpellDescription(spellID), points)
end

-- Lifecycle ----------------------------------------------------------------------

function ExecuteEstimate:Init()
	self.owners, self.tally, self.atSend = {}, {}, {}
	self.events = CreateFrame("Frame")
	self.events:SetScript("OnEvent", function(_, event, ...) self[event](self, ...) end)
	self.meterDriver = CreateFrame("Frame")
	self.onMeterUpdate = function()
		if GetTime() >= self.meterAt then self:LearnAfterCombat() end
	end
end

function ExecuteEstimate:Acquire(owner)
	if not self:IsActive() and not self:Start() then return end
	self.owners[owner] = true
end

function ExecuteEstimate:Release(owner)
	if not self.owners[owner] then return end
	self.owners[owner] = nil
	if not self:IsActive() then self:Stop() end
end

function ExecuteEstimate:IsActive()
	return next(self.owners) ~= nil
end

-- The catalogue's spell IDs only hold on its exact client build.
function ExecuteEstimate:Start()
	if not DotSpells.IsCompatible() then return false end
	local events = self.events
	events:RegisterEvent("SPELLS_CHANGED")
	events:RegisterEvent("PLAYER_TARGET_CHANGED")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:RegisterEvent("SPELL_UPDATE_USABLE")
	events:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	self:UpdateAbility()
	return true
end

function ExecuteEstimate:Stop()
	self.events:UnregisterAllEvents()
	self.meterDriver:SetScript("OnUpdate", nil)
	wipe(self.tally)
	wipe(self.atSend)
	self.last = nil
end

function ExecuteEstimate:SetTrace(fn)
	self.trace = fn
end

-- Account-wide: the ratio belongs to the character's gear, not a style.
function ExecuteEstimate:LearnedRatios()
	local db = ns.Config.db
	if not db then
		self.unsaved = self.unsaved or {}
		return self.unsaved
	end
	local global = db.global
	if global.executeRatiosVersion ~= RATIOS_VERSION then
		global.executeRatios, global.executeRatiosVersion = {}, RATIOS_VERSION
	end
	return global.executeRatios
end

function ExecuteEstimate:ResetLearned()
	wipe(self:LearnedRatios())
	self:Changed()
end

-- The ability ----------------------------------------------------------------------

-- Every known rank of the class's execute, then the one whose tooltip hits
-- hardest at full combo points: Forever renumbers some ranks, so the
-- highest ID is not always the strongest.
function ExecuteEstimate:FindAbility()
	local _, class = UnitClass("player")
	if issecretvalue(class) then return nil end
	local best, bestLow
	for spellID, spell in pairs(ns.DotCatalog.executes) do
		if spell.class == class and C_SpellBook.IsSpellKnown(spellID) then
			local low = HitOf(spellID, FULL_COMBO_POINTS) or -1
			if not best or low > bestLow or (low == bestLow and spellID < best) then best, bestLow = spellID, low end
		end
	end
	if not best then return nil end
	local spell = ns.DotCatalog.executes[best]
	local power = EXTRA_POWER[class]
	return {
		spellID = best,
		family = spell.family,
		name = Plain("string", C_Spell.GetSpellName(best)) or tostring(best),
		icon = Plain("number", C_Spell.GetSpellTexture(best)),
		finisher = DotSpells.IsFinisher(best),
		melee = spell.school == PHYSICAL,
		power = power and Enum.PowerType[power],
	}
end

function ExecuteEstimate:UpdateAbility()
	local ability = self:FindAbility()
	local previous = self.ability
	self.ability = ability
	if (ability and ability.spellID) ~= (previous and previous.spellID) then
		Trace(self, "EXEC watching %s", ability and (ability.name .. " (" .. ability.spellID .. ")") or "nothing")
	end
	self:Changed()
end

function ExecuteEstimate:GetAbility()
	if not self.ability and not self:IsActive() then self.ability = self:FindAbility() end
	return self.ability
end

-- Rage or energy beyond the ability's cost, or nil when either can't be read.
local function ExtraPower(ability)
	if not ability.power then return 0 end
	local power = Plain("number", UnitPower("player", ability.power))
	if not power then return nil end
	local cost
	for _, entry in ipairs(Plain("table", C_Spell.GetSpellPowerCost(ability.spellID)) or {}) do
		if Plain("number", entry.type) == ability.power then cost = Plain("number", entry.cost) end
	end
	if not cost then return nil end
	return math.max(0, power - cost)
end

-- A finisher's combo points now and whether they were read (not counted).
local function ComboPoints()
	local points, source = ns.DotTracker:CurrentComboPoints()
	if not points then return 1, false end
	return points, source == "read"
end

function ExecuteEstimate:Ratio(family)
	local saved = self:LearnedRatios()[family]
	return saved and saved.ratio or 1
end

function ExecuteEstimate:Estimate()
	local ability = self:GetAbility()
	if not ability then return nil, "no execute ability known" end
	local points
	if ability.finisher then
		points = ComboPoints()
		if points <= 0 then return nil, ability.name .. ": no combo points" end
	end
	local low, _, perPower = HitOf(ability.spellID, points)
	if not low then return nil, ability.name .. ": no damage number in its tooltip" end
	local extra = perPower > 0 and ExtraPower(ability) or 0
	local ratio = self:Ratio(ability.family)
	local hit = (low + perPower * (extra or 0)) * ratio
	return hit, string.format("%s: %s%d%s x %.2f learned = %d", ability.name,
		points and string.format("%d point(s) ", points) or "", low,
		perPower > 0 and string.format(" + %d power x %g", extra or 0, perPower) or "", ratio, hit)
end

-- False only when the client plainly says it can't be cast now (Execute above
-- 20%, too little rage); unreadable counts as usable.
function ExecuteEstimate:IsUsable()
	local ability = self:GetAbility()
	return ability ~= nil and Plain("boolean", C_Spell.IsSpellUsable(ability.spellID)) ~= false
end

-- Only the target: combo points and usability are the target's.
function ExecuteEstimate:HitOn(unit)
	if unit ~= "target" or not UnitExists(unit) then return nil end
	if Plain("boolean", UnitIsDead(unit)) == true then return nil end
	if Plain("boolean", UnitCanAttack("player", unit)) == false then return nil end
	if not self:IsUsable() then return nil end
	return (self:Estimate())
end

-- Fires ExecuteChanged when what the target's icon shows has changed.
function ExecuteEstimate:Changed()
	local hit = self:HitOn("target") or false
	local icon = self.ability and self.ability.icon or false
	if self.last and self.last.hit == hit and self.last.icon == icon then return end
	self.last = { hit = hit, icon = icon }
	ns.Events:Fire("ExecuteChanged")
end

-- Learning from the damage meter -----------------------------------------------------

function ExecuteEstimate:OnCastSent(spellID, castGUID)
	local ability = self.ability
	if not ability or spellID ~= ability.spellID then return end
	local sent = { extra = ExtraPower(ability) or false }
	if ability.finisher then sent.points, sent.pointsRead = ComboPoints() end
	self.atSend[castGUID] = sent
end

-- Rage, energy and combo points are spent by the time the cast succeeds: the
-- readings at send count. Casts whose points were only counted mark the
-- fight unclear, as too few points would learn a ratio that is too high.
function ExecuteEstimate:OnCast(spellID, castGUID)
	local ability = self.ability
	if not ability or spellID ~= ability.spellID then return end
	local sent = self.atSend[castGUID]
	self.atSend[castGUID] = nil
	local low, high, perPower = HitOf(spellID, sent and sent.points)
	if not low then return end
	local tally = self.tally[ability.family]
	if not tally then
		tally = { name = ability.name, melee = ability.melee, casts = 0, expected = 0 }
		self.tally[ability.family] = tally
	end
	tally.casts = tally.casts + 1
	local extra = sent and sent.extra
	if perPower > 0 and not extra then
		tally.unclear = "extra power wasn't readable at a cast"
	elseif ability.finisher and not (sent and sent.pointsRead and sent.points > 0) then
		tally.unclear = "combo points weren't read at a cast"
	end
	tally.expected = tally.expected + (low + high) / 2 + perPower * (extra or 0)
end

-- How much crits add to an average hit: 1 + chance x (multiplier - 1).
local function CritFactor(melee)
	local chance = Plain("number", melee and GetCritChance() or GetSpellCritChance())
	local multiplier = melee and MELEE_CRIT_MULTIPLIER or SPELL_CRIT_MULTIPLIER
	return 1 + math.max(0, math.min(100, chance or 0)) / 100 * (multiplier - 1)
end

function ExecuteEstimate:LearnFromMeter(totals)
	local ratios = self:LearnedRatios()
	for family, tally in pairs(self.tally) do
		local total = 0
		for spellID, spell in pairs(ns.DotCatalog.executes) do
			if spell.family == family then total = total + (totals[spellID] or 0) end
		end
		if tally.unclear then
			Trace(self, "EXEC LEARN %s skipped: %s", tally.name, tally.unclear)
		elseif total <= 0 then
			Trace(self, "EXEC LEARN %s skipped: no damage meter total over %d cast(s)", tally.name, tally.casts)
		else
			local factor = CritFactor(tally.melee)
			local ratio = total / factor / tally.expected
			if ratio < LEARN_RATIO_MIN or ratio > LEARN_RATIO_MAX then
				Trace(self, "EXEC LEARN %s skipped: meter %d over %d cast(s) is %.2fx the tooltip", tally.name, total,
					tally.casts, ratio)
			else
				local old = ratios[family]
				local weight = old and math.min(old.weight, LEARN_WEIGHT_CAP) or 0
				local blended = ((old and old.ratio or 0) * weight + ratio * tally.casts) / (weight + tally.casts)
				ratios[family] = { ratio = math.floor(blended * 1000 + 0.5) / 1000, weight = weight + tally.casts }
				Trace(self, "EXEC LEARN %s: meter %d over %d cast(s), crits x%.2f = %.2fx the tooltip, saved %.3f",
					tally.name, total, tally.casts, factor, ratio, ratios[family].ratio)
			end
		end
	end
	wipe(self.tally)
	self:Changed()
end

function ExecuteEstimate:LearnAfterCombat()
	if InCombatLockdown() then
		self.meterDriver:SetScript("OnUpdate", nil)
		return
	end
	local totals, reason = ns.DotTracker.ReadMeterTotals()
	if not totals and reason == "secret" and self.meterTries > 0 then
		self.meterTries, self.meterAt = self.meterTries - 1, GetTime() + METER_RETRY_SECONDS
		return
	end
	self.meterDriver:SetScript("OnUpdate", nil)
	if not totals then
		Trace(self, "EXEC LEARN skipped: damage meter %s", reason)
		wipe(self.tally)
		return
	end
	self:LearnFromMeter(totals)
end

-- Events ---------------------------------------------------------------------------

function ExecuteEstimate:SPELLS_CHANGED()
	self:UpdateAbility()
end

function ExecuteEstimate:PLAYER_TARGET_CHANGED()
	self:Changed()
end

function ExecuteEstimate:SPELL_UPDATE_USABLE()
	self:Changed()
end

function ExecuteEstimate:UNIT_POWER_FREQUENT()
	self:Changed()
end

function ExecuteEstimate:PLAYER_REGEN_ENABLED()
	wipe(self.atSend)
	if not next(self.tally) then return end
	self.meterTries, self.meterAt = METER_TRIES, GetTime() + METER_RETRY_SECONDS
	self.meterDriver:SetScript("OnUpdate", self.onMeterUpdate)
end

-- Payloads are secret when spellcasts are restricted.
function ExecuteEstimate:UNIT_SPELLCAST_SENT(_, _, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) then return end
	self:OnCastSent(spellID, castGUID)
end

function ExecuteEstimate:UNIT_SPELLCAST_SUCCEEDED(_, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) then return end
	self:OnCast(spellID, castGUID)
end

ns.ExecuteEstimate = ExecuteEstimate:New()
