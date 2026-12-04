local _, ns = ...
local DotSpells = ns.DotSpells

--[[
Estimates the damage the player's DoTs still have to deal per mob (ported
from DoesItDie, MIT, Licenses/DoesItDie-MIT.txt). Target health, auras and
combat logs are out of reach on Forever, so the pinned catalogue gives the
first estimate and UNIT_COMBAT hits on the target, focus or a nameplate,
matched by school, rhythm and size, replace it with the real tick size.
Mobs are keyed by GUID; where it is secret, by nameplate token while the
plate is up (see KeyFor). In combat the
hit amounts are secret: those hits match on school and rhythm alone and are
counted, and after combat the damage meter's per-spell totals over the
counted ticks give the real average tick.

  Acquire(owner) / Release(owner)   events run only while someone listens
  Breakdown(key, waitMode, out)     total, count and per-DoT entries for a mob
  KeyFor(unit)                      the mob key behind a unit token

Fires ns.Events "DotsChanged"(key) whenever a mob's estimate changes. Work
only happens on events and at the next deadline (a late tick, an expiry).
All values are the addon's own plain numbers; no secret is ever compared.
]]
local DotTracker = ns.Object:Extend("DotTracker")

-- Ticks land within ~0.1s of their rhythm; tight windows keep same-school melee out.
local TICK_MATCH_WINDOW = 0.45
local TICK_MATCH_WINDOW_ANCHORED = 0.25
local MISSED_TICKS_BEFORE_DROP = 2
local TICK_AMOUNT_TOLERANCE = 0.25
local FIRST_TICK_AMOUNT_TOLERANCE = 0.3
local CRIT_MIN_RATIO, CRIT_MAX_RATIO = 1.3, 2.3
local SAME_SLOT_SECONDS = 0.2
-- A cast's own outcome arrives almost at once, sometimes just before the cast event.
local OUTCOME_WINDOW = 0.4
local OUTCOME_LOOKBACK = 0.25
local SENT_TARGET_SECONDS = 10
local COMBO_CAP = 5
local COMBO_CACHE_SECONDS = 3
local TICKS_VERSION = 1
local PHYSICAL = 1
local LEARN_MIN_FACTORS = 2
local LEARN_RATIO_MIN, LEARN_RATIO_MAX = 0.5, 2.5
local LEARN_WEIGHT_CAP = 20
local METER_RETRY_SECONDS = 0.5
local METER_TRIES = 6
-- Count crits: a spell's seen crit rate, pulled toward the character sheet's
-- until CRIT_PRIOR_TICKS are seen; old fights fade past CRIT_KEEP_TICKS.
local CRIT_PRIOR_TICKS, CRIT_KEEP_TICKS = 10, 200
local SPELL_CRIT_MULTIPLIER, PHYSICAL_CRIT_MULTIPLIER = 1.5, 2
-- Nature's Grasp's roots tick about one interval after the melee hit that set them off.
local GRASP_TICK_WINDOW = 0.75
local MELEE_HITS = { WOUND = true, ABSORB = true, BLOCK = true }
-- A channel stopping this close after a tick slot still lands that tick.
local CHANNEL_END_SLACK = 0.15

DotTracker.WAIT_MODES = {
	{ "off", "Never (estimate straight away)" },
	{ "unsure", "When unsure" },
	{ "always", "Always (real ticks only)" },
}

local AVOIDED = {
	MISS = true, DODGE = true, PARRY = true, EVADE = true, IMMUNE = true, DEFLECT = true, RESIST = true, REFLECT = true,
}
local MELEE_ONLY_AVOIDS = { DODGE = true, PARRY = true, DEFLECT = true }

local function Trace(self, fmt, ...)
	if self.trace then self.trace(string.format(fmt, ...)) end
end

local function ByApplied(a, b)
	return a.appliedAt < b.appliedAt
end

-- The token a nameplate frame shows: NamePlateBaseMixin:SetUnit stores it as
-- unitToken; namePlateUnitToken and UnitFrame.unit cover replaced plates.
local function PlateToken(plate)
	if not plate or issecretvalue(plate) then return nil end
	local token = plate.unitToken or plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
	if type(token) ~= "string" or issecretvalue(token) or not token:find("^nameplate%d+$") then return nil end
	return token
end

-- GetNamePlateForUnit rejects compound tokens (pettarget, targettarget).
local function PlateTokenFor(unit)
	if unit:find("^nameplate%d+$") then return unit end
	if unit:find(".target") then return nil end
	return PlateToken(C_NamePlate.GetNamePlateForUnit(unit))
end

function DotTracker:Init()
	self.owners, self.dots, self.sentTargets, self.hits = {}, {}, {}, {}
	self.observableSince, self.tally, self.outcomes, self.amps = {}, {}, {}, {}
	-- Shown nameplates: token -> mob key, and mob key -> token.
	self.plates, self.plated = {}, {}
	self.ticks, self.tickWeights, self.crits, self.sheetCrit, self.deadline = {}, {}, {}, {}, 0
	self:ResetCombat()
	self.events = CreateFrame("Frame")
	self.events:SetScript("OnEvent", function(_, event, ...) self[event](self, ...) end)
	-- Hits on the player, only while Nature's Grasp is armed (two units per registration).
	self.playerEvents = CreateFrame("Frame")
	self.playerEvents:SetScript("OnEvent", function(_, _, _, action, _, _, school) self:OnPlayerHit(action, school) end)
	self.driver = CreateFrame("Frame")
	self.onUpdate = function()
		local now = GetTime()
		if now >= self.deadline then self:Housekeep(now) end
	end
	self.meterDriver = CreateFrame("Frame")
	self.onMeterUpdate = function()
		if GetTime() >= self.meterAt then self:LearnAfterCombat() end
	end
end

function DotTracker:ResetCombat()
	self.countedPoints, self.comboAtSend, self.lastComboPoints, self.lastComboAt = 0, nil, nil, 0
	self.lastBuilder, self.lastDotCast, self.lastAmpCast = nil, nil, nil
	wipe(self.outcomes)
end

-- Lifecycle ------------------------------------------------------------------

function DotTracker:Acquire(owner)
	if not self:IsActive() and not self:Start() then return end
	self.owners[owner] = true
end

function DotTracker:Release(owner)
	if not self.owners[owner] then return end
	self.owners[owner] = nil
	if not self:IsActive() then self:Stop() end
end

function DotTracker:IsActive()
	return next(self.owners) ~= nil
end

function DotTracker:Start()
	if not DotSpells.IsCompatible() then
		if not self.buildWarning then
			ns:Print("DoT tracking requires Forever " .. ns.DotCatalog.build .. "; update the addon for this client build.")
			self.buildWarning = true
		end
		return false
	end
	self.ticks, self.tickWeights, self.crits = self:LearnedTicks()
	local events = self.events
	events:RegisterEvent("PLAYER_TARGET_CHANGED")
	events:RegisterEvent("PLAYER_FOCUS_CHANGED")
	events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
	events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
	events:RegisterEvent("UNIT_COMBAT")
	events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	local _, class = UnitClass("player")
	if not issecretvalue(class) and ns.Units.COMBO_POINT_CLASSES[class] then
		events:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
	end
	for _, plate in pairs(C_NamePlate.GetNamePlates()) do
		local token = PlateToken(plate)
		if token then self:AddPlate(token) end
	end
	self:RefreshObservability(GetTime())
	return true
end

function DotTracker:Stop()
	self.events:UnregisterAllEvents()
	self:Disarm()
	self.channel = nil
	self.driver:SetScript("OnUpdate", nil)
	self:StopMeter()
	wipe(self.dots)
	wipe(self.sentTargets)
	wipe(self.observableSince)
	wipe(self.tally)
	wipe(self.plates)
	wipe(self.plated)
	wipe(self.amps)
	self:ResetCombat()
end

-- Account-wide: tick sizes belong to the character's spells, not a style.
function DotTracker:LearnedTicks()
	local db = ns.Config.db
	if not db then return self.ticks, self.tickWeights, self.crits end
	local global = db.global
	if global.dotTicksVersion ~= TICKS_VERSION then
		global.dotTicks, global.dotTickWeights, global.dotTicksVersion = {}, {}, TICKS_VERSION
	end
	global.dotTickWeights = global.dotTickWeights or {}
	global.dotCrits = global.dotCrits or {}
	return global.dotTicks, global.dotTickWeights, global.dotCrits
end

function DotTracker:ResetLearned()
	local ticks, weights, crits = self:LearnedTicks()
	wipe(ticks)
	wipe(weights)
	wipe(crits)
end

function DotTracker:SetTrace(fn)
	self.trace = fn
end

-- A hidden GUID (restricted content) falls back to the mob's nameplate token,
-- which stays the mob's until NAME_PLATE_UNIT_REMOVED (see ForgetPlate).
-- Without a plate only the current target is trackable.
function DotTracker:KeyFor(unit)
	local guid = UnitGUID(unit)
	if not issecretvalue(guid) then return guid end
	local token = PlateTokenFor(unit)
	if token then return "plate:" .. token end
	return unit == "target" and "target" or nil
end

-- A mob is observable while it is the target, the focus or has a nameplate.
function DotTracker:RefreshObservability(now)
	local since, target, focus = self.observableSince, self:KeyFor("target"), self:KeyFor("focus")
	for key in pairs(since) do
		if key ~= target and key ~= focus and not self.plated[key] then since[key] = nil end
	end
	if target and not since[target] then since[target] = now end
	if focus and not since[focus] then since[focus] = now end
	for key in pairs(self.plated) do
		if not since[key] then since[key] = now end
	end
end

function DotTracker:Changed(key)
	self.deadline = 0
	self.driver:SetScript("OnUpdate", self.onUpdate)
	ns.Events:Fire("DotsChanged", key)
end

-- Tick arithmetic --------------------------------------------------------------

local function ExpectedTick(self, dot)
	if dot.normalTicks > 0 then return dot.tickSum / dot.normalTicks end
	return (dot.tickKey and self.ticks[dot.tickKey]) or dot.total / dot.totalTicks
end

local function TickNumberAt(dot, when)
	return math.max(1, math.floor((when - dot.appliedAt) / dot.interval + 0.5))
end

-- A stacking DoT's ticks are one application's times its stacks, so sizes
-- are learned and tallied per application.
local function TickShape(dot, number)
	local shape, stacks = dot.shape, dot.stacks or 1
	if not shape then return stacks end
	local i = math.ceil(math.min(math.max(number, 1), dot.totalTicks) / dot.totalTicks * #shape)
	return shape[math.max(1, math.min(i, #shape))] * stacks
end

-- Debuffs of the player's (Hemorrhage) raising this DoT's tick landing at `when`.
local function AmplifierFactor(self, dot, when)
	local amps = self.amps[dot.key]
	if not amps then return 1 end
	local factor = 1
	for _, amp in pairs(amps) do
		if amp.families[dot.family] and when >= amp.appliedAt and when <= amp.expiresAt then factor = factor * amp.factor end
	end
	return factor
end

-- What the tick landing at `when` is, in average ticks of one application.
local function TickFactor(self, dot, when)
	return TickShape(dot, TickNumberAt(dot, when)) * AmplifierFactor(self, dot, when)
end

-- Anchored on the first tick once seen, else on the cast; a projectile may
-- still be in flight for up to its travel time.
local function DistanceToExpectedTick(dot, now)
	local anchor = dot.firstTickAt or dot.appliedAt
	if not dot.firstTickAt and dot.travel then
		local late = now - (anchor + dot.interval)
		if late > 0 then anchor = anchor + math.min(late, dot.travel) end
	end
	local k = math.max(1, math.floor((now - anchor) / dot.interval + 0.5))
	return math.abs(now - (anchor + k * dot.interval)), k
end

local function PlausibleTickAmount(self, dot, amount, isCrit, now)
	local known, tolerance
	if dot.normalTicks > 0 then
		known, tolerance = dot.tickSum / dot.normalTicks, TICK_AMOUNT_TOLERANCE
	else
		known, tolerance = dot.tickKey and self.ticks[dot.tickKey], FIRST_TICK_AMOUNT_TOLERANCE
	end
	if not known then return true end
	known = known * TickFactor(self, dot, now)
	if isCrit then
		return amount >= known * CRIT_MIN_RATIO - 1 and amount <= known * CRIT_MAX_RATIO + 1
	end
	return math.abs(amount - known) <= math.max(1, known * tolerance)
end

-- Never the learned size: that is what a collision corrupts.
local function ReferenceTickSize(dot)
	if dot.normalTicks > 1 then
		return (dot.tickSum - dot.lastTickAmount / dot.lastTickShape) / (dot.normalTicks - 1)
	end
	return dot.total / dot.totalTicks
end

local function SaveLearnedTick(self, dot)
	if dot.tickKey and dot.normalTicks > 0 then
		self.ticks[dot.tickKey] = math.floor(dot.tickSum / dot.normalTicks * 10 + 0.5) / 10
	end
end

local function AnchorTick(dot, index, now)
	dot.missed = 0
	if dot.firstTickAt then
		dot.lastTickIndex = index
	else
		dot.firstTickAt, dot.lastTickIndex = now, 0
		if dot.travel then dot.appliedAt = now - index * dot.interval end
	end
	dot.lastTickAt = now
	dot.nextTickAt = now + dot.interval
	-- Ticks arrive slightly late; expiry from the cast would cut off the last one.
	local tickIndex = math.max(1, math.floor((now - dot.appliedAt) / dot.interval + 0.5))
	dot.expiresAt = now + (dot.totalTicks - tickIndex) * dot.interval
	if dot.endCap then dot.expiresAt = math.min(dot.expiresAt, math.max(now, dot.endCap)) end
	return tickIndex
end

local function OpenSlot(dot, now)
	local distance, index = DistanceToExpectedTick(dot, now)
	local window = dot.firstTickAt and TICK_MATCH_WINDOW_ANCHORED or TICK_MATCH_WINDOW
	if distance > window or (dot.firstTickAt and index <= dot.lastTickIndex) then return nil end
	return distance, index
end

local function TallyFor(self, dot)
	local tally = self.tally[dot.spellID]
	if not tally then
		tally = { name = dot.name, keys = {}, keyCount = 0, factors = 0, ticks = 0, direct = 0,
			baseTick = dot.total / dot.totalTicks }
		self.tally[dot.spellID] = tally
	end
	local key = dot.tickKey or false
	if not tally.keys[key] then tally.keys[key], tally.keyCount = true, tally.keyCount + 1 end
	return tally
end

local function TallyDirect(self, dot, times)
	local tally = TallyFor(self, dot)
	tally.direct = tally.direct + times * dot.direct
end

local function TallyUnseen(self, dot)
	TallyFor(self, dot).unseen = true
end

local function TallyTick(self, dot, factor)
	local tally = TallyFor(self, dot)
	tally.factors, tally.ticks = tally.factors + factor, tally.ticks + 1
end

-- isCrit nil: the tick's crit flag was not readable, so it is not counted.
local function NoteCrit(self, dot, isCrit)
	if isCrit == nil then return end
	local seen = self.crits[dot.family]
	if not seen then
		seen = { ticks = 0, crits = 0 }
		self.crits[dot.family] = seen
	end
	seen.ticks = seen.ticks + 1
	if isCrit then seen.crits = seen.crits + 1 end
	if seen.ticks > CRIT_KEEP_TICKS then seen.ticks, seen.crits = seen.ticks / 2, seen.crits / 2 end
end

local function RecordTick(self, dot, amount, isCrit, index, now)
	local factor = TickFactor(self, dot, now)
	NoteCrit(self, dot, isCrit)
	dot.ticksSeen = dot.ticksSeen + 1
	dot.lastTickAmount, dot.lastTickShape, dot.lastTickCrit = amount, factor, isCrit
	dot.offBeatCandidate = nil
	if amount and not isCrit then
		dot.tickSum = dot.tickSum + amount / factor
		dot.normalTicks = dot.normalTicks + 1
		SaveLearnedTick(self, dot)
	end
	TallyTick(self, dot, factor)
	return AnchorTick(dot, index, now), factor
end

-- Two same-school hits in one tick slot: the one closer to the expected size is the tick.
local function TrySwapSameSlot(self, dot, name, amount, isCrit, now)
	if isCrit or dot.lastTickCrit or not dot.lastTickAmount or not dot.lastTickAt or now - dot.lastTickAt > SAME_SLOT_SECONDS then
		return false
	end
	local factor = dot.lastTickShape
	local reference = ReferenceTickSize(dot) * factor
	if math.abs(amount - reference) >= math.abs(dot.lastTickAmount - reference) then return false end
	Trace(self, "SWAP %s tick: %d was another hit, %d is the tick", name, dot.lastTickAmount, amount)
	dot.tickSum = dot.tickSum + (amount - dot.lastTickAmount) / factor
	dot.lastTickAmount = amount
	SaveLearnedTick(self, dot)
	return true
end

-- A wrong learned size rejects every real tick: two agreeing hits in
-- consecutive slots on the DoT's rhythm are the real ticks.
local function TryRelearn(self, dot, name, amount, isCrit, index, distance, now)
	local window = dot.firstTickAt and TICK_MATCH_WINDOW_ANCHORED or TICK_MATCH_WINDOW
	local freshSlot = not dot.firstTickAt or index > dot.lastTickIndex
	if isCrit or not freshSlot or distance > window then return false end
	local previous = dot.offBeatCandidate
	local factor = TickFactor(self, dot, now)
	local average = amount / factor
	dot.offBeatCandidate = { index = index, amount = amount, average = average, at = now }
	if not previous or index ~= previous.index + 1
		or math.abs(average - previous.average) > math.max(1, previous.average * TICK_AMOUNT_TOLERANCE) then
		return false
	end
	Trace(self, "RELEARN %s: ticks of %d and %d on its rhythm didn't fit %.1f/tick", name,
		previous.amount, amount, ExpectedTick(self, dot))
	dot.offBeatCandidate = nil
	dot.tickSum, dot.normalTicks = previous.average + average, 2
	dot.ticksSeen = dot.ticksSeen + 2
	dot.lastTickAmount, dot.lastTickShape, dot.lastTickCrit = amount, factor, false
	SaveLearnedTick(self, dot)
	TallyTick(self, dot, previous.amount / previous.average)
	TallyTick(self, dot, factor)
	if not dot.firstTickAt then
		dot.firstTickAt, dot.lastTickIndex = previous.at, 0
		index = 1
	end
	AnchorTick(dot, index, now)
	return true
end

local function RemainingDamage(self, dot)
	if dot.nextTickAt > dot.expiresAt + dot.interval / 2 then return 0 end
	local ticksLeft = math.floor((dot.expiresAt - dot.nextTickAt) / dot.interval + 0.5) + 1
	local average, total = ExpectedTick(self, dot), 0
	for i = 1, ticksLeft do
		local when = dot.nextTickAt + (i - 1) * dot.interval
		total = total + average * TickShape(dot, dot.totalTicks - ticksLeft + i) * AmplifierFactor(self, dot, when)
	end
	return total
end

-- A new stack keeps the running tick rhythm and refreshes the duration from
-- the latest tick slot (seen on Forever with Lacerate, DoesItDie 2026-11-13).
-- The earlier DoT's ticks carry over; it stays `previous` so an avoided stack
-- puts it back.
local function StackOnto(dot, previous)
	local anchor = previous.firstTickAt or previous.appliedAt
	local slot = anchor + math.max(0, math.floor((dot.appliedAt - anchor) / previous.interval)) * previous.interval
	-- A tick for the next slot that landed slightly early stays in the past.
	while slot + dot.interval < previous.nextTickAt - TICK_MATCH_WINDOW do slot = slot + dot.interval end
	dot.stacks = math.min(dot.stackCap, (previous.stacks or 1) + 1)
	dot.appliedAt, dot.nextTickAt, dot.expiresAt = slot, slot + dot.interval, slot + dot.duration
	if previous.firstTickAt then dot.firstTickAt, dot.lastTickIndex = slot, 0 end
	dot.ticksSeen, dot.tickSum, dot.normalTicks = previous.ticksSeen, previous.tickSum, previous.normalTicks
	dot.lastTickAt, dot.lastTickAmount = previous.lastTickAt, previous.lastTickAmount
	dot.lastTickShape, dot.lastTickCrit = previous.lastTickShape, previous.lastTickCrit
	dot.missed, dot.doubtful = previous.missed, previous.doubtful
end

-- Combo points ---------------------------------------------------------------

local function ReadComboPoints()
	local points = GetComboPoints("player", "target")
	if issecretvalue(points) then return nil end
	return points
end

-- The player's combo points on the target now: read, else counted from
-- builders while the tracker runs. Returns points and "read" or "counted",
-- or nil when neither is known.
function DotTracker:CurrentComboPoints()
	local points = ReadComboPoints()
	if points then return points, "read" end
	if self:IsActive() and self.countedPoints > 0 then return self.countedPoints, "counted" end
end

function DotTracker:ComboPointsForCast()
	local points, source = self.comboAtSend, "read"
	if not (points and points > 0) then
		if self.lastComboPoints and GetTime() - self.lastComboAt <= COMBO_CACHE_SECONDS then
			points, source = self.lastComboPoints, "cached"
		elseif self.countedPoints > 0 then
			points, source = self.countedPoints, "counted"
		else
			points, source = nil, "unknown"
		end
	end
	self.comboAtSend = nil
	self.countedPoints, self.lastBuilder = 0, nil
	return points, source
end

-- Cast outcomes ----------------------------------------------------------------

function DotTracker:AvoidJustBefore(key)
	local outcome = self.outcomes[key]
	if outcome and outcome.avoided and GetTime() - outcome.at <= OUTCOME_LOOKBACK then
		return outcome
	end
end

-- Per mob: hits on other mobs in view must not hide an avoid on this one.
function DotTracker:NoteOutcome(key, avoided, action, school, now)
	local outcome = self.outcomes[key] or {}
	self.outcomes[key] = outcome
	outcome.avoided, outcome.action, outcome.school, outcome.at = avoided, action, school, now
end

function DotTracker:OnBuilderCast(key, points)
	local avoided = self:AvoidJustBefore(key)
	if avoided then
		Trace(self, "COMBO builder %s (before cast event), counted=%d", avoided.action, self.countedPoints)
		return
	end
	self.countedPoints = math.min(COMBO_CAP, self.countedPoints + points)
	self.lastBuilder = { key = key, points = points, at = GetTime() }
end

-- An avoided DoT cast is not on the mob; a recast puts the earlier DoT back.
-- Spell DoTs ignore melee-only avoids (usually the pet's) and wait for their
-- first tick after an avoid outside their school. False: the avoid was not
-- this cast's, so its own outcome may still come.
function DotTracker:RemoveAvoidedDot(cast, action, school)
	local dot, dots = cast.dot, self.dots[cast.key]
	if not dots or dots[cast.family] ~= dot then return true end
	if dot.school ~= PHYSICAL and school ~= dot.school then
		if MELEE_ONLY_AVOIDS[action] then
			Trace(self, "AVOID %s (school %s) right after %s: not the spell, ignored", action, tostring(school), cast.name)
			return false
		end
		if not cast.previous then
			dot.doubtful = true
			Trace(self, "AVOID %s (school %s) right after %s: may be someone else's, waiting for its first tick",
				action, tostring(school), cast.name)
			self:Changed(cast.key)
			return true
		end
	end
	TallyDirect(self, dot, -1)
	if cast.previous then
		dots[cast.family] = cast.previous
		Trace(self, "AVOID %s (school %s) right after %s recast; keeping the earlier one", action, tostring(school), cast.name)
	else
		dots[cast.family] = nil
		Trace(self, "AVOID %s (school %s) right after %s; dropped", action, tostring(school), cast.name)
	end
	self:Changed(cast.key)
	return true
end

function DotTracker:OnAvoided(key, action, school)
	local now = GetTime()
	self:NoteOutcome(key, true, action, school, now)
	local builder = self.lastBuilder
	if builder and builder.key == key then
		if now - builder.at <= OUTCOME_WINDOW then
			self.countedPoints = math.max(0, self.countedPoints - builder.points)
			Trace(self, "COMBO builder %s, counted=%d", action, self.countedPoints)
		end
		self.lastBuilder = nil
	end
	local ampCast = self.lastAmpCast
	if ampCast and ampCast.key == key then
		if now - ampCast.at <= OUTCOME_WINDOW then self:RemoveAvoidedAmplifier() else self.lastAmpCast = nil end
	end
	local cast = self.lastDotCast
	if cast and cast.key == key then
		if now - cast.at > OUTCOME_WINDOW or self:RemoveAvoidedDot(cast, action, school) then
			self.lastDotCast = nil
		end
	end
end

-- A hit lands the pending casts; for a spell DoT only a hit in its school does.
function DotTracker:OnHit(key, school)
	self:NoteOutcome(key, false, nil, nil, GetTime())
	if self.lastAmpCast and self.lastAmpCast.key == key and school == PHYSICAL then self.lastAmpCast = nil end
	if self.lastBuilder and self.lastBuilder.key == key then self.lastBuilder = nil end
	local cast = self.lastDotCast
	if cast and cast.key == key and (cast.dot.school == PHYSICAL or cast.dot.school == school) then
		self.lastDotCast = nil
	end
end

-- Casts ------------------------------------------------------------------------

-- Instants confirm a round trip after the press; tab-dotters have moved on by then.
function DotTracker:CastTargetKey(castGUID)
	local sent = castGUID and self.sentTargets[castGUID]
	if not sent then return self:KeyFor("target") end
	self.sentTargets[castGUID] = nil
	return sent.key
end

function DotTracker:OnCastSent(spellID, castGUID)
	local now = GetTime()
	for guid, sent in pairs(self.sentTargets) do
		if now - sent.at > SENT_TARGET_SECONDS then self.sentTargets[guid] = nil end
	end
	for key, outcome in pairs(self.outcomes) do
		if now - outcome.at > OUTCOME_LOOKBACK then self.outcomes[key] = nil end
	end
	self.sentTargets[castGUID] = { key = self:KeyFor("target"), at = now }
	if not DotSpells.IsFinisher(spellID) then return end
	self.comboAtSend = ReadComboPoints()
	Trace(self, "COMBO at send: %s, counted=%d", tostring(self.comboAtSend), self.countedPoints)
end

local function SpellName(spellID)
	local name = C_Spell.GetSpellName(spellID)
	if issecretvalue(name) or not name then return tostring(spellID) end
	return name
end

-- Puts `dot` on the mob from `now`; a stacking family adds to the one there.
-- Returns the DoT it replaced and the learned tick size it starts from.
function DotTracker:ApplyDot(key, spellID, dot, tickKey, now)
	dot.spellID, dot.tickKey, dot.name, dot.key = spellID, tickKey, SpellName(spellID), key
	dot.appliedAt, dot.expiresAt, dot.nextTickAt = now, now + dot.duration, now + dot.interval
	dot.tickSum, dot.normalTicks, dot.ticksSeen, dot.missed = 0, 0, 0, 0
	local learned = tickKey and self.ticks[tickKey]
	dot.unsure = not learned
	local dots = self.dots[key] or {}
	self.dots[key] = dots
	local previous = dots[dot.family]
	if dot.stackCap and previous and now <= previous.expiresAt then StackOnto(dot, previous) end
	dots[dot.family] = dot
	TallyDirect(self, dot, 1)
	return previous, learned
end

-- The cast's own outcome may still come, or have come just before it.
function DotTracker:AwaitOutcome(key, dot, previous)
	self.lastDotCast = { key = key, name = dot.name, family = dot.family, dot = dot, previous = previous, at = GetTime() }
	local avoided = self:AvoidJustBefore(key)
	if avoided and self:RemoveAvoidedDot(self.lastDotCast, avoided.action, avoided.school) then
		self.lastDotCast = nil
		return
	end
	self:Changed(key)
end

function DotTracker:OnCast(spellID, castGUID, unit)
	self:RefreshObservability(GetTime())
	if unit == "pet" then return self:OnPetCast(spellID) end
	-- A channel's start and its cast's success both report it, in either order.
	if castGUID and self.channel and self.channel.castGUID == castGUID then return end
	local key = self:CastTargetKey(castGUID)
	if not C_SpellBook.IsSpellKnown(spellID) then return end
	local awarded = DotSpells.AwardedComboPoints(spellID)
	if awarded then self:OnBuilderCast(key, awarded) end
	local isFinisher = DotSpells.IsFinisher(spellID)
	local comboPoints, comboSource
	if isFinisher then comboPoints, comboSource = self:ComboPointsForCast() end
	local arming = DotSpells.Arming(spellID)
	if arming then return self:Arm(arming) end
	local amplifier = DotSpells.Amplifier(spellID)
	if amplifier and key then return self:OnAmplifierCast(key, spellID, amplifier) end
	local dot = DotSpells.Describe(spellID, comboPoints or 1)
	if not dot or not key then return end

	local tickKey = spellID
	if isFinisher then tickKey = comboPoints and (spellID .. "x" .. comboPoints) or nil end
	local previous, learned = self:ApplyDot(key, spellID, dot, tickKey, GetTime())
	if dot.channel then dot.castGUID, self.channel = castGUID, dot end
	if self.trace then
		Trace(self, "CAST %s (id %d)%s: %d dmg over %ss, school %d, tick every %ss, per-tick %s%s", dot.name, spellID,
			isFinisher and string.format(" %s combo points (%s)", tostring(comboPoints or "?"), comboSource) or "",
			dot.total, dot.duration, dot.school, dot.interval, learned and ("learned " .. learned) or "catalogue baseline",
			key ~= self:KeyFor("target") and (" on " .. tostring(key) .. ", the target when sent") or "")
	end
	self:AwaitOutcome(key, dot, previous)
end

-- Channels -----------------------------------------------------------------------

-- Pushback, moving or an interrupt ends the player's channel at `endAt`: only
-- tick slots up to then still land. One cut before its first tick drops it.
function DotTracker:CutChannel(endAt, why)
	local dot = self.channel
	local dots = dot and self.dots[dot.key]
	if not dots or dots[dot.family] ~= dot then
		self.channel = nil
		return
	end
	local anchor, first = dot.firstTickAt or dot.appliedAt, dot.firstTickAt and 0 or 1
	local lastSlot = anchor + math.floor((endAt + CHANNEL_END_SLACK - anchor) / dot.interval) * dot.interval
	if lastSlot < anchor + first * dot.interval then
		dots[dot.family] = nil
		TallyDirect(self, dot, -1)
		self.channel = nil
		Trace(self, "CHANNEL %s %s before its first tick; dropped", dot.name, why)
	else
		dot.endCap = lastSlot
		dot.expiresAt = math.min(dot.expiresAt, lastSlot)
		Trace(self, "CHANNEL %s %s; ticks until %.2f", dot.name, why, lastSlot)
	end
	self:Changed(dot.key)
end

-- Traps and Nature's Grasp ------------------------------------------------------

-- Placing a trap or casting Nature's Grasp only arms its DoT: the trap or the
-- buff casts it on whichever mob sets it off, and no cast event says which.
function DotTracker:Arm(arming)
	local now = GetTime()
	self.armed = { spellID = arming.dot, melee = arming.melee, expiresAt = now + arming.seconds }
	if arming.melee then self.playerEvents:RegisterUnitEvent("UNIT_COMBAT", "player") end
	Trace(self, "ARM %s for %ss%s", SpellName(arming.dot), arming.seconds, arming.melee and ", set off by a melee hit" or "")
end

function DotTracker:Disarm()
	self.armed = nil
	self.playerEvents:UnregisterAllEvents()
end

-- The next melee hit on the player sets Nature's Grasp off on the attacker.
function DotTracker:OnPlayerHit(action, school)
	local armed = self.armed
	if not armed or not armed.melee or armed.triggeredAt then return end
	if issecretvalue(action) or issecretvalue(school) or not MELEE_HITS[action] or school ~= PHYSICAL then return end
	armed.triggeredAt = GetTime()
	self.playerEvents:UnregisterAllEvents()
	Trace(self, "GRASP set off by a melee hit")
end

-- An unmatched tick of the armed DoT's school puts it on that mob: a trap's
-- at once, Nature's Grasp's only one interval after its melee hit, since a
-- druid's Wrath and Moonfire are Nature too.
function DotTracker:TrySpring(key, unit, amount, isCrit, school, now)
	local armed = self.armed
	local dot = armed and DotSpells.Describe(armed.spellID)
	if not dot then return false end
	-- Set off, Nature's Grasp is spent: its roots tick within one interval or never.
	local deadline = armed.triggeredAt and armed.triggeredAt + dot.interval + GRASP_TICK_WINDOW or armed.expiresAt
	if now > deadline then
		Trace(self, "DISARM %s: %s", dot.name or SpellName(armed.spellID), armed.triggeredAt and "its roots never ticked" or "expired")
		self:Disarm()
		return false
	end
	if dot.school ~= school then return false end
	local appliedAt = now - dot.interval
	if armed.melee then
		if not armed.triggeredAt or math.abs(appliedAt - armed.triggeredAt) > GRASP_TICK_WINDOW then return false end
		appliedAt = armed.triggeredAt
	end
	local learned = self.ticks[armed.spellID]
	if amount and learned and not isCrit and math.abs(amount - learned) > math.max(1, learned * FIRST_TICK_AMOUNT_TOLERANCE) then
		return false
	end
	self:Disarm()
	self:ApplyDot(key, armed.spellID, dot, armed.spellID, appliedAt)
	RecordTick(self, dot, amount, isCrit, 1, now)
	Trace(self, "SPRING %s on %s by its first tick%s", dot.name, unit, amount and (" of " .. amount) or "")
	self:Changed(key)
	return true
end

-- Hemorrhage raises the ticks of Garrote and Rupture that land while it is up.
function DotTracker:OnAmplifierCast(key, spellID, amplifier)
	local now = GetTime()
	local amps = self.amps[key] or {}
	self.amps[key] = amps
	local previous = amps[spellID]
	amps[spellID] = { factor = 1 + amplifier.bonus, families = amplifier.families, appliedAt = now,
		expiresAt = now + amplifier.seconds }
	self.lastAmpCast = { key = key, spellID = spellID, previous = previous, at = now }
	Trace(self, "AMPLIFY %s on %s: +%d%% for %ss", SpellName(spellID), tostring(key), amplifier.bonus * 100, amplifier.seconds)
	if self:AvoidJustBefore(key) then return self:RemoveAvoidedAmplifier() end
	self:Changed(key)
end

function DotTracker:RemoveAvoidedAmplifier()
	local cast = self.lastAmpCast
	self.lastAmpCast = nil
	self.amps[cast.key][cast.spellID] = cast.previous
	Trace(self, "AVOID right after %s; amplifier %s", SpellName(cast.spellID), cast.previous and "kept the earlier one" or "dropped")
	self:Changed(cast.key)
end

-- The pet's DoTs (Scorpid Poison) land on the pet's target; pet spells are
-- not in the player's spellbook.
function DotTracker:OnPetCast(spellID)
	local dot, key = DotSpells.Describe(spellID), self:KeyFor("pettarget")
	if not dot or not key then return end
	local previous, learned = self:ApplyDot(key, spellID, dot, spellID, GetTime())
	Trace(self, "PET CAST %s (id %d) on %s: %d dmg over %ss, per-tick %s%s", dot.name, spellID, tostring(key),
		dot.total, dot.duration, learned and ("learned " .. learned) or "catalogue baseline",
		dot.stacks and (", " .. dot.stacks .. " stacks") or "")
	self:AwaitOutcome(key, dot, previous)
end

-- Ticks ------------------------------------------------------------------------

function DotTracker:HitRecord(signature, unit, now)
	if self.hitsAt ~= now then
		wipe(self.hits)
		self.hitsAt = now
	end
	local hit = self.hits[signature]
	if not hit then
		hit = { unit = unit, fed = {} }
		self.hits[signature] = hit
	elseif hit.unit ~= unit then
		return nil
	end
	return hit
end

function DotTracker:OnCombat(unit, action, flag, amount, school)
	if issecretvalue(action) then return end
	local avoided, absorbed = AVOIDED[action], action == "ABSORB"
	if not avoided and not absorbed and action ~= "WOUND" then return end
	local key = self:KeyFor(unit)
	if not key then return end
	if issecretvalue(school) then school = nil end
	if avoided then return self:OnAvoided(key, action, school) end
	self:OnHit(key, school)
	if not school or not (self.dots[key] or self.armed) then return end
	local now = GetTime()
	local isCrit = nil
	if not issecretvalue(flag) then isCrit = flag == "CRITICAL" end
	if issecretvalue(amount) then return self:OnHiddenTick(key, unit, school, isCrit, now) end
	if type(amount) ~= "number" then return end
	local hit = self:HitRecord(key .. ":" .. amount .. ":" .. school, unit, now)
	if not hit then return end
	local dots, zeroAbsorb = self.dots[key] or {}, absorbed and amount == 0

	local best, bestFamily, bestDistance, bestIndex
	local candidates = 0
	for family, dot in pairs(dots) do
		if not hit.fed[family] and dot.school == school
			and (zeroAbsorb or PlausibleTickAmount(self, dot, amount, isCrit, now)) then
			local distance, index = OpenSlot(dot, now)
			if distance then
				candidates = candidates + 1
				if not bestDistance or distance < bestDistance then
					best, bestFamily, bestDistance, bestIndex = dot, family, distance, index
				end
			end
		end
	end
	if zeroAbsorb and candidates ~= 1 then return end
	if not best then
		for family, dot in pairs(dots) do
			if not hit.fed[family] and dot.school == school then
				local distance, index = DistanceToExpectedTick(dot, now)
				if TrySwapSameSlot(self, dot, dot.name, amount, isCrit, now)
					or TryRelearn(self, dot, dot.name, amount, isCrit, index, distance, now) then
					hit.fed[family] = true
					self:Changed(key)
					return
				end
			end
		end
		if not zeroAbsorb and self:TrySpring(key, unit, amount, isCrit, school, now) then return end
		Trace(self, "HIT %d%s school %d on %s not matched to a DoT", amount, isCrit and " (crit)" or "", school, unit)
		return
	end

	hit.fed[bestFamily] = true
	local tickAmount, tickCrit = amount, isCrit
	if zeroAbsorb then tickAmount, tickCrit = nil, nil end
	local tickIndex, factor = RecordTick(self, best, tickAmount, tickCrit, bestIndex, now)
	Trace(self, "TICK %s %d%s%s on %s (tick %d/%d, expecting %.1f for this tick)", best.name, amount,
		isCrit and " CRIT" or "", zeroAbsorb and " ABSORBED" or "", unit, tickIndex, best.totalTicks,
		ExpectedTick(self, best) * factor)
	self:Changed(key)
end

function DotTracker:OnHiddenTick(key, unit, school, isCrit, now)
	local hit = self:HitRecord(key .. ":hidden:" .. school, unit, now)
	if not hit then return end
	local best, bestFamily, bestDistance, bestIndex
	for family, dot in pairs(self.dots[key] or {}) do
		if not hit.fed[family] and dot.school == school then
			local distance, index = OpenSlot(dot, now)
			if distance and (not bestDistance or distance < bestDistance) then
				best, bestFamily, bestDistance, bestIndex = dot, family, distance, index
			end
		end
	end
	if not best then
		if self:TrySpring(key, unit, nil, isCrit, school, now) then return end
		Trace(self, "HIT (amount hidden) school %d on %s not matched to a DoT", school, unit)
		return
	end
	hit.fed[bestFamily] = true
	local tickIndex, factor = RecordTick(self, best, nil, isCrit, bestIndex, now)
	Trace(self, "TICK %s (amount hidden) on %s (tick %d/%d, expecting %.1f for this tick)", best.name, unit,
		tickIndex, best.totalTicks, ExpectedTick(self, best) * factor)
	self:Changed(key)
end

-- Late ticks and expiry ----------------------------------------------------------

-- Only a tick that could have been seen counts as missed: a mob that is not
-- the target or focus and has no nameplate keeps its DoTs until they expire.
function DotTracker:Housekeep(now)
	self:RefreshObservability(now)
	for key, amps in pairs(self.amps) do
		for spellID, amp in pairs(amps) do
			if now > amp.expiresAt then amps[spellID] = nil end
		end
		if next(amps) == nil then self.amps[key] = nil end
	end
	local deadline
	for key, dots in pairs(self.dots) do
		local changed, observableSince = false, self.observableSince[key]
		for name, dot in pairs(dots) do
			local late = (dot.ticksSeen == 0 and dot.travel) or 0
			while dot.nextTickAt < now - TICK_MATCH_WINDOW - late and dot.nextTickAt <= dot.expiresAt do
				local observable = observableSince and dot.nextTickAt >= observableSince
				if not observable then TallyUnseen(self, dot) end
				if dot.ticksSeen == 0 then dot.missed = observable and dot.missed + 1 or 0 end
				dot.nextTickAt = dot.nextTickAt + dot.interval
				changed = true
			end
			if now > dot.expiresAt + TICK_MATCH_WINDOW then
				dots[name], changed = nil, true
				Trace(self, "EXPIRE %s", dot.name)
			elseif dot.ticksSeen == 0 and dot.missed >= MISSED_TICKS_BEFORE_DROP then
				dots[name], changed = nil, true
				Trace(self, "DROP %s never ticked (resisted or immune?)", dot.name)
			else
				local due = dot.expiresAt + TICK_MATCH_WINDOW
				if dot.nextTickAt <= dot.expiresAt then due = math.min(due, dot.nextTickAt + TICK_MATCH_WINDOW + late) end
				deadline = math.min(deadline or due, due)
			end
		end
		if next(dots) == nil then self.dots[key] = nil end
		if changed then ns.Events:Fire("DotsChanged", key) end
	end
	self.deadline = deadline or 0
	if not deadline then self.driver:SetScript("OnUpdate", nil) end
end

-- Damage meter -------------------------------------------------------------------

local function ReadMeterTotals()
	local player = UnitGUID("player")
	if issecretvalue(player) then return nil, "secret" end
	local source = C_DamageMeter.GetCombatSessionSourceFromType(Enum.DamageMeterSessionType.Current,
		Enum.DamageMeterType.DamageDone, player)
	if issecretvalue(source) then return nil, "secret" end
	local spells = source and source.combatSpells
	if not spells then return nil, "empty" end
	if issecretvalue(spells) then return nil, "secret" end
	local totals = {}
	for _, spell in ipairs(spells) do
		if issecretvalue(spell.spellID) or issecretvalue(spell.totalAmount) then return nil, "secret" end
		totals[spell.spellID] = spell.totalAmount
	end
	return totals
end
-- Shared with the execute estimate: spellID -> plain total, or nil and why.
DotTracker.ReadMeterTotals = ReadMeterTotals

function DotTracker:LearnTick(key, tick, factors)
	local old = self.ticks[key]
	local weight = old and math.min(self.tickWeights[key] or 0, LEARN_WEIGHT_CAP) or 0
	local blended = ((old or 0) * weight + tick * factors) / (weight + factors)
	self.ticks[key] = math.floor(blended * 10 + 0.5) / 10
	self.tickWeights[key] = weight + factors
end

function DotTracker:LearnFromMeter(totals)
	for spellID, tally in pairs(self.tally) do
		local key, total = next(tally.keys), totals[spellID]
		local baseline = tally.baseTick * tally.factors
		if tally.factors < LEARN_MIN_FACTORS then
			if tally.ticks > 0 then Trace(self, "LEARN %s skipped: only %d tick(s) counted", tally.name, tally.ticks) end
		elseif tally.keyCount ~= 1 or not key then
			Trace(self, "LEARN %s skipped: several or unknown combo point sizes share one meter total", tally.name)
		elseif tally.unseen then
			Trace(self, "LEARN %s skipped: some ticks were out of sight", tally.name)
		elseif not total then
			Trace(self, "LEARN %s skipped: no readable damage meter total", tally.name)
		elseif tally.direct >= baseline then
			Trace(self, "LEARN %s skipped: its upfront hit outweighs its ticks", tally.name)
		else
			local ratio = total / (tally.direct + baseline)
			if ratio < LEARN_RATIO_MIN or ratio > LEARN_RATIO_MAX then
				Trace(self, "LEARN %s skipped: meter %d over %d tick(s) is %.2fx the catalogue", tally.name, total,
					tally.ticks, ratio)
			else
				self:LearnTick(key, ratio * tally.baseTick, tally.factors)
				Trace(self, "LEARN %s: meter %d over %d tick(s)%s, %.1f per tick (catalogue %.1f), saved %.1f",
					tally.name, total, tally.ticks, tally.direct > 0 and " minus upfront hit" or "",
					ratio * tally.baseTick, tally.baseTick, self.ticks[key])
			end
		end
	end
	wipe(self.tally)
end

function DotTracker:StopMeter()
	self.meterDriver:SetScript("OnUpdate", nil)
end

function DotTracker:LearnAfterCombat()
	if InCombatLockdown() then return self:StopMeter() end
	local totals, reason = ReadMeterTotals()
	if not totals and reason == "secret" and self.meterTries > 0 then
		self.meterTries, self.meterAt = self.meterTries - 1, GetTime() + METER_RETRY_SECONDS
		return
	end
	self:StopMeter()
	if not totals then
		Trace(self, "LEARN skipped: damage meter %s", reason)
		wipe(self.tally)
		return
	end
	self:LearnFromMeter(totals)
end

-- Reading ------------------------------------------------------------------------

-- waitMode (WAIT_MODES): whether a DoT counts before its first tick. One
-- doubted by an avoid right after its cast always waits.
function DotTracker:IsWaiting(dot, waitMode)
	if dot.ticksSeen > 0 then return false end
	if dot.doubtful or waitMode == "always" then return true end
	return waitMode == "unsure" and dot.unsure == true
end

-- The character sheet's crit chance (0-1): melee for Physical, else spells.
-- Secret in combat, so the last plain reading stands in.
function DotTracker:SheetCritChance(school)
	local physical = school == PHYSICAL
	local reader = physical and GetCritChance or GetSpellCritChance
	local chance = reader and reader()
	if chance ~= nil and not issecretvalue(chance) and type(chance) == "number" then
		self.sheetCrit[physical] = math.max(0, math.min(100, chance)) / 100
	end
	return self.sheetCrit[physical] or 0
end

-- Count crits: the remaining damage times 1 + crit rate x (multiplier - 1).
function DotTracker:CritFactor(dot)
	local seen = self.crits[dot.family]
	local ticks, crits = seen and seen.ticks or 0, seen and seen.crits or 0
	local rate = (crits + CRIT_PRIOR_TICKS * self:SheetCritChance(dot.school)) / (ticks + CRIT_PRIOR_TICKS)
	local multiplier = dot.school == PHYSICAL and PHYSICAL_CRIT_MULTIPLIER or SPELL_CRIT_MULTIPLIER
	return 1 + rate * (multiplier - 1)
end

-- Fills `out` (reused) with { name, spellID, school, appliedAt, damage } per
-- counted DoT, oldest first. Returns the rounded total, the count and `out`.
-- countCrits: each DoT's average with crits instead of without. withParty:
-- party members' DoTs too (ns.DotParty), marked remote with their sender.
function DotTracker:Breakdown(key, waitMode, out, countCrits, withParty)
	out = out or {}
	local count, total = 0, 0
	local dots = key and self.dots[key]
	if dots then
		for name, dot in pairs(dots) do
			if not self:IsWaiting(dot, waitMode) then
				count = count + 1
				local entry = out[count] or {}
				out[count] = entry
				entry.name, entry.spellID, entry.school, entry.appliedAt = dot.name, dot.spellID, dot.school, dot.appliedAt
				entry.damage = RemainingDamage(self, dot) * (countCrits and self:CritFactor(dot) or 1)
				entry.remote, entry.sender = nil, nil
				total = total + entry.damage
			end
		end
	end
	if withParty and self.remote then
		local added
		count, added = self.remote(key, out, count)
		total = total + added
	end
	for i = #out, count + 1, -1 do out[i] = nil end
	if count > 1 then table.sort(out, ByApplied) end
	return math.floor(total + 0.5), count, out
end

-- Own DoTs per mob for party members (ns.DotParty): key -> { spellID, school,
-- damage, nextTickAt, expiresAt, interval } each, those that count straight away.
function DotTracker:OwnDots()
	local out = {}
	for key, dots in pairs(self.dots) do
		local list = {}
		for _, dot in pairs(dots) do
			if not self:IsWaiting(dot, "off") then
				list[#list + 1] = { spellID = dot.spellID, school = dot.school, damage = RemainingDamage(self, dot),
					nextTickAt = dot.nextTickAt, expiresAt = dot.expiresAt, interval = dot.interval }
			end
		end
		if #list > 0 then out[key] = list end
	end
	return out
end

-- fn(key, out, count) appends other entries to a breakdown: new count, their damage.
function DotTracker:SetRemote(fn)
	self.remote = fn
end

-- Events -------------------------------------------------------------------------

function DotTracker:PLAYER_TARGET_CHANGED()
	self.observableSince.target = nil
	self:RefreshObservability(GetTime())
	if self.dots.target then
		for _, dot in pairs(self.dots.target) do TallyUnseen(self, dot) end
		self.dots.target = nil
		ns.Events:Fire("DotsChanged", "target")
	end
	self.amps.target = nil
	self.countedPoints, self.lastBuilder = 0, nil
	Trace(self, "TARGET changed to %s", tostring(self:KeyFor("target")))
end

-- Moves a mob's DoTs to its new key, or drops them (from) when `to` is nil.
function DotTracker:MoveDots(from, to, why)
	local dots = self.dots[from]
	if not dots then return end
	self.dots[from] = nil
	if to then
		self.dots[to] = dots
		Trace(self, "PLATE %s: DoTs on %s now on %s", why, from, to)
		ns.Events:Fire("DotsChanged", to)
	else
		for _, dot in pairs(dots) do TallyUnseen(self, dot) end
		Trace(self, "PLATE %s: DoTs on %s dropped, the token moves to another mob", why, from)
	end
	ns.Events:Fire("DotsChanged", from)
end

function DotTracker:AddPlate(token)
	self:ForgetPlate(token, "reused")
	local key = self:KeyFor(token)
	if not key then return end
	self.plates[token], self.plated[key] = key, token
	-- The secret-GUID target just got its plate: its DoTs follow it.
	if key ~= "target" and PlateTokenFor("target") == token then self:MoveDots("target", key, token .. " shown") end
end

-- A recycled token must never carry the old mob's DoTs, casts, outcomes or amplifiers.
function DotTracker:ForgetPlate(token, why)
	local key = self.plates[token]
	if key then self.plates[token], self.plated[key] = nil, nil end
	local plateKey = "plate:" .. token
	self.outcomes[plateKey], self.amps[plateKey] = nil, nil
	if self.lastAmpCast and self.lastAmpCast.key == plateKey then self.lastAmpCast = nil end
	for castGUID, sent in pairs(self.sentTargets) do
		if sent.key == plateKey then self.sentTargets[castGUID] = nil end
	end
	if self.lastDotCast and self.lastDotCast.key == plateKey then self.lastDotCast = nil end
	local target = why == "removed" and PlateTokenFor("target") == token and "target" or nil
	self:MoveDots(plateKey, target, token .. " " .. why)
end

function DotTracker:PLAYER_REGEN_ENABLED()
	if not next(self.tally) then return end
	self.meterTries, self.meterAt = METER_TRIES, GetTime() + METER_RETRY_SECONDS
	self.meterDriver:SetScript("OnUpdate", self.onMeterUpdate)
end

function DotTracker:PLAYER_FOCUS_CHANGED()
	self:RefreshObservability(GetTime())
end

-- Payloads are secret when spellcasts are restricted.
function DotTracker:UNIT_SPELLCAST_SENT(_, _, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) then return end
	self:OnCastSent(spellID, castGUID)
end

function DotTracker:UNIT_SPELLCAST_SUCCEEDED(unit, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) then return end
	self:OnCast(spellID, castGUID, unit)
end

function DotTracker:UNIT_SPELLCAST_CHANNEL_START(unit, castGUID, spellID)
	if issecretvalue(castGUID) or issecretvalue(spellID) then return end
	self:OnCast(spellID, castGUID, unit)
end

-- The new end is only known while the channel info is readable.
function DotTracker:UNIT_SPELLCAST_CHANNEL_UPDATE()
	if not self.channel then return end
	local _, _, _, _, endMS = UnitChannelInfo("player")
	if endMS == nil or issecretvalue(endMS) or type(endMS) ~= "number" then return end
	if endMS / 1000 < self.channel.expiresAt then self:CutChannel(endMS / 1000, "pushed back") end
end

function DotTracker:UNIT_SPELLCAST_CHANNEL_STOP()
	if not self.channel then return end
	self:CutChannel(GetTime(), "stopped")
	self.channel = nil
end

-- Party, raid and boss tokens repeat what the target, focus and plates report.
function DotTracker:UNIT_COMBAT(unit, action, flag, amount, school)
	if unit ~= "target" and unit ~= "focus" and not self.plates[unit] then return end
	self:OnCombat(unit, action, flag, amount, school)
end

function DotTracker:NAME_PLATE_UNIT_ADDED(token)
	if issecretvalue(token) then return end
	self:AddPlate(token)
	self:RefreshObservability(GetTime())
end

function DotTracker:NAME_PLATE_UNIT_REMOVED(token)
	if issecretvalue(token) then return end
	self:ForgetPlate(token, "removed")
	self:RefreshObservability(GetTime())
end

-- Spent by the time a finisher's cast succeeds: a recent reading backs up the one at send.
function DotTracker:UNIT_POWER_FREQUENT(_, powerType)
	if issecretvalue(powerType) or powerType ~= "COMBO_POINTS" then return end
	local points = ReadComboPoints()
	if points and points > 0 then self.lastComboPoints, self.lastComboAt = points, GetTime() end
end

ns.DotTracker = DotTracker:New()
