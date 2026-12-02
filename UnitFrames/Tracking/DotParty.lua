local _, ns = ...

--[[
Shares DoT estimates with party members (ported from DoesItDie's Party.lua,
MIT, Licenses/DoesItDie-MIT.txt), so pending damage counts everyone's DoTs on
a mob. Forever hides party members' casts from addons and target auras can't
be read in combat, so each client sends what its own ns.DotTracker knows.
DoesItDie's probe on 1.60.1 found: addon messages on PARTY work in combat in
the open world; SendAddonMessage returns 3 after a burst of 10 (throttled) and
11 during boss encounters; messages over 255 bytes are cut without an error;
mob GUIDs match across clients in the open world but are secret in instances.
Hence: open world only, GUID keys only, one message per mob, a token bucket
below the throttle. Speaks DoesItDie's protocol version 1 (prefix "DoesItDie"):

  M;1;<guid>;<dots>  my DoTs on that mob, replacing what I sent before; dots =
                     spellID:school:damage:nextTickIn:ticksLeft:interval,
                     comma-separated; empty = none left
  H;1;q / H;1;a      hello query (I just turned it on or joined) / answer.
                     Nothing else is sent until someone answers.

Times travel as seconds from now; the receiver anchors them to its own clock
and steps the damage down tick by tick.

  Acquire(owner) / Release(owner)   runs only while a frame shares
  Encode(guid, dots) / Decode(msg)  the wire format

Received entries join DotTracker:Breakdown (withParty) marked remote, with
the sender. Fires ns.Events "DotsChanged"(guid) when a party member's DoTs on
a mob change or tick.
]]
local DotParty = ns.Object:Extend("DotParty")

local PREFIX = "DoesItDie"
local VERSION = 1
local MAX_BYTES = 255
local TICK_SECONDS = 0.2 -- how often own DoTs are looked at
local REFRESH_SECONDS = 6 -- resend unchanged DoTs this often (covers a lost message)
local BUCKET_SIZE, BUCKET_RATE = 6, 1 -- burst / per second; the client refuses after a burst of 10
local THROTTLE_BACKOFF = 1 -- result 3: wait this long
local REFUSED_PAUSE = 5 -- result 11 (boss encounter) or any other error: pause this long
local ANSWER_GAP = 5 -- answer one sender's hello query at most this often
local HELLO_RETRY = 20 -- ask again this often while nobody has answered
local EXPIRY_TOLERANCE = 1 -- tick re-anchoring nudges expiries; a recast moves them more
local TICK_TOLERANCE = 0.05 -- a learned tick size within 5% isn't worth a message
local THROTTLED = 3
-- Received fields are untrusted: anything outside these is dropped.
local MAX_GUID_LENGTH = 64
local MAX_DOTS = 32
local LIMITS = {
	spellID = { 1, 2147483647 }, school = { 1, 127 }, damage = { 0, 10000000 },
	nextTickIn = { 0, 600 }, ticksLeft = { 1, 200 }, interval = { 0.1, 60 },
}
local FIELDS = { "spellID", "school", "damage", "nextTickIn", "ticksLeft", "interval" }
-- A whisper or guild message from outside the group must not plant DoTs.
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

local function Plain(value)
	return not issecretvalue(value) and value or nil
end

local function Finite(value)
	return type(value) == "number" and not issecretvalue(value) and value == value
		and value ~= math.huge and value ~= -math.huge
end

-- A creature GUID ("Creature-0-6826-..."), the only mob key both clients share.
local function IsGuid(key)
	return type(key) == "string" and not issecretvalue(key) and #key <= MAX_GUID_LENGTH
		and key:match("^%a+%-%d+%-[%w%-]+$") ~= nil
end

-- A name without the realm: Forever has given both "Name Realm" and "Name-Realm".
local function BaseName(name)
	if type(name) ~= "string" or issecretvalue(name) then return nil end
	return name:match("^[^%-%s]+")
end

local function FormatNumber(value)
	if value == math.floor(value) then return string.format("%d", value) end
	return (string.format("%.1f", value):gsub("%.0$", ""))
end

local function Trace(self, fmt, ...)
	if self.trace then self.trace(string.format(fmt, ...)) end
end

-- Codec ----------------------------------------------------------------------------

-- dots: { spellID, school, damage, nextTickIn, ticksLeft, interval } each. Dots
-- with unreadable fields are skipped; what doesn't fit in 255 bytes is left out.
function DotParty.Encode(guid, dots)
	local msg = "M;" .. VERSION .. ";" .. guid .. ";"
	local first = true
	for _, dot in ipairs(dots) do
		if Finite(dot.spellID) and Finite(dot.school) and Finite(dot.damage) and Finite(dot.nextTickIn)
			and Finite(dot.ticksLeft) and Finite(dot.interval) then
			local item = string.format("%d:%d:%d:%s:%d:%s", dot.spellID, dot.school, math.floor(dot.damage + 0.5),
				FormatNumber(math.max(0, dot.nextTickIn)), dot.ticksLeft, FormatNumber(dot.interval))
			local candidate = msg .. (first and "" or ",") .. item
			if #candidate > MAX_BYTES then break end
			msg, first = candidate, false
		end
	end
	return msg
end

local function DecodeDot(item)
	local values = { item:match("^(%d+):(%d+):(%d+):(%d+%.?%d*):(%d+):(%d+%.?%d*)$") }
	if #values ~= #FIELDS then return nil end
	local dot = {}
	for i, field in ipairs(FIELDS) do
		local value, limit = tonumber(values[i]), LIMITS[field]
		if not value or value < limit[1] or value > limit[2] then return nil end
		dot[field] = value
	end
	return dot
end

-- kind, payload (M: { guid, dots }; H: { query }) or nil and why.
function DotParty.Decode(msg)
	if type(msg) ~= "string" or issecretvalue(msg) then return nil, "not a string" end
	if #msg > MAX_BYTES then return nil, "too long" end
	local kind, version, rest = msg:match("^(%a);(%d+);?(.*)$")
	if not kind or tonumber(version) ~= VERSION then return nil, "not ours or another version" end
	if kind == "H" then
		if rest ~= "q" and rest ~= "a" then return nil, "bad hello" end
		return "H", { query = rest == "q" }
	end
	if kind ~= "M" then return nil, "unknown kind" end
	local guid, list = rest:match("^([^;]+);(.*)$")
	if not IsGuid(guid) then return nil, "bad mob key" end
	local dots = {}
	for item in list:gmatch("[^,]+") do
		local dot = DecodeDot(item)
		if not dot or #dots >= MAX_DOTS then return nil, "bad dot" end
		dots[#dots + 1] = dot
	end
	return "M", { guid = guid, dots = dots }
end

-- Lifecycle ------------------------------------------------------------------------

function DotParty:Init()
	self.owners = {}
	self.remote = {} -- sender -> guid -> { stored dots }
	self.peers = {} -- sender -> true: answered or sent something
	self.sent = {} -- guid -> { shape = spellID -> { expiresAt, perTick }, at } as last sent
	self.pending = {} -- guid -> true: send when the bucket allows
	self.answeredAt = {}
	self.shown = {} -- guid -> remote ticks left last announced
	self.events = CreateFrame("Frame")
	self.events:SetScript("OnEvent", function(_, event, ...) self[event](self, ...) end)
	self.driver = CreateFrame("Frame")
	self.elapsed = 0
	self.onUpdate = function(_, elapsed)
		self.elapsed = self.elapsed + elapsed
		if self.elapsed < TICK_SECONDS - 0.001 then return end
		self.elapsed = 0
		self:Tick(GetTime())
	end
	self:Forget()
end

function DotParty:Acquire(owner)
	if not self:IsActive() then self:Start() end
	self.owners[owner] = true
end

function DotParty:Release(owner)
	if not self.owners[owner] then return end
	self.owners[owner] = nil
	if not self:IsActive() then self:Stop() end
end

function DotParty:IsActive()
	return next(self.owners) ~= nil
end

function DotParty:SetTrace(fn)
	self.trace = fn
end

function DotParty:Start()
	if not self.prefixRegistered then
		C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
		self.prefixRegistered = true
	end
	self.events:RegisterEvent("CHAT_MSG_ADDON")
	self.events:RegisterEvent("GROUP_ROSTER_UPDATE")
	self.elapsed = 0
	self.driver:SetScript("OnUpdate", self.onUpdate)
	ns.DotTracker:SetRemote(function(key, out, count) return self:AddRemote(key, out, count) end)
end

function DotParty:Stop()
	self.events:UnregisterAllEvents()
	self.driver:SetScript("OnUpdate", nil)
	ns.DotTracker:SetRemote(nil)
	local keys = self:Forget()
	for key in pairs(keys) do ns.Events:Fire("DotsChanged", key) end
end

-- Drops everything known and sent; returns the mobs that had party DoTs.
function DotParty:Forget()
	local keys = {}
	for _, mobs in pairs(self.remote) do
		for key in pairs(mobs) do keys[key] = true end
	end
	wipe(self.remote)
	wipe(self.peers)
	wipe(self.sent)
	wipe(self.pending)
	wipe(self.answeredAt)
	wipe(self.shown)
	self.tokens, self.tokensAt, self.pausedUntil, self.helloAt = BUCKET_SIZE, nil, 0, -math.huge
	return keys
end

-- Receiving ------------------------------------------------------------------------

-- Ticks still to come at `now`: the next was due at nextTickAt, then one every interval.
local function TicksLeftAt(dot, now)
	if now < dot.nextTickAt then return dot.ticksLeft end
	return math.max(0, dot.ticksLeft - (math.floor((now - dot.nextTickAt) / dot.interval) + 1))
end

function DotParty:Store(sender, guid, dots, now)
	local mobs = self.remote[sender]
	if #dots == 0 then
		if mobs then mobs[guid] = nil end
	else
		if not mobs then
			mobs = {}
			self.remote[sender] = mobs
		end
		local list = {}
		for i, dot in ipairs(dots) do
			local nextTickAt = now + dot.nextTickIn
			list[i] = { spellID = dot.spellID, school = dot.school, perTick = dot.damage / dot.ticksLeft,
				ticksLeft = dot.ticksLeft, interval = dot.interval, nextTickAt = nextTickAt, receivedAt = now,
				expiresAt = nextTickAt + (dot.ticksLeft - 1) * dot.interval }
		end
		mobs[guid] = list
	end
	self.shown[guid] = nil
	ns.Events:Fire("DotsChanged", guid)
end

local function SpellName(spellID)
	local name = Plain(C_Spell.GetSpellName(spellID))
	return name or ("Spell " .. spellID)
end

-- DotTracker:Breakdown's remote hook: appends party members' DoTs on `key` to
-- `out` (reused entries) after `count`. Returns the new count and their damage.
function DotParty:AddRemote(key, out, count)
	local total = 0
	if not IsGuid(key) then return count, total end
	local now = GetTime()
	for sender, mobs in pairs(self.remote) do
		for _, dot in ipairs(mobs[key] or {}) do
			local left = TicksLeftAt(dot, now)
			if left > 0 then
				count = count + 1
				local entry = out[count] or {}
				out[count] = entry
				entry.name, entry.spellID, entry.school = SpellName(dot.spellID), dot.spellID, dot.school
				entry.appliedAt, entry.damage = dot.receivedAt, dot.perTick * left
				entry.remote, entry.sender = true, sender
				total = total + entry.damage
			end
		end
	end
	return count, total
end

-- Announces mobs whose party DoTs ticked or ran out; drops expired ones.
function DotParty:Countdown(now)
	local left = {}
	for _, mobs in pairs(self.remote) do
		for guid, dots in pairs(mobs) do
			local any = false
			for _, dot in ipairs(dots) do
				local ticks = TicksLeftAt(dot, now)
				left[guid] = (left[guid] or 0) + ticks
				if ticks > 0 then any = true end
			end
			if not any then mobs[guid] = nil end
		end
	end
	for guid, ticks in pairs(left) do
		if self.shown[guid] ~= ticks then
			self.shown[guid] = ticks
			ns.Events:Fire("DotsChanged", guid)
		end
	end
	for guid in pairs(self.shown) do
		if not left[guid] then self.shown[guid] = nil end
	end
end

-- Sending ----------------------------------------------------------------------------

local function Channel()
	return IsInRaid() and "RAID" or "PARTY"
end

local function CanSend()
	if not IsInGroup() then return false end
	if IsInInstance() then return false end
	return not C_InstanceEncounter.IsEncounterInProgress()
end

-- One send through the bucket. True when the client accepted it.
function DotParty:Send(msg, now)
	if self.tokensAt then self.tokens = math.min(BUCKET_SIZE, self.tokens + (now - self.tokensAt) * BUCKET_RATE) end
	self.tokensAt = now
	if now < self.pausedUntil or self.tokens < 1 then return false end
	self.tokens = self.tokens - 1
	local result = C_ChatInfo.SendAddonMessage(PREFIX, msg, Channel())
	if result == Enum.SendAddonMessageResult.Success then return true end
	if result == THROTTLED then
		self.tokens, self.pausedUntil = 0, now + THROTTLE_BACKOFF
	else
		self.pausedUntil = now + REFUSED_PAUSE
	end
	Trace(self, "PARTY send refused (%s): %s", tostring(Plain(result)), msg:sub(1, 60))
	return false
end

function DotParty:SendHello(query, now)
	local ok = self:Send("H;" .. VERSION .. ";" .. (query and "q" or "a"), now)
	if ok and query then self.helloAt = now end
	return ok
end

-- Own DoTs on a mob as message dots, plus what the receiver's estimate
-- depends on (expiry, tick size), to tell a recast, a new or dropped DoT or a
-- new tick size from the damage running down.
local function Outgoing(list, now)
	local dots, shape = {}, {}
	for _, dot in ipairs(list) do
		if dot.interval > 0 and dot.damage > 0 and dot.nextTickAt <= dot.expiresAt + dot.interval / 2 then
			local ticksLeft = math.floor((dot.expiresAt - dot.nextTickAt) / dot.interval + 0.5) + 1
			dots[#dots + 1] = { spellID = dot.spellID, school = dot.school, damage = dot.damage,
				nextTickIn = dot.nextTickAt - now, ticksLeft = ticksLeft, interval = dot.interval }
			shape[dot.spellID] = { expiresAt = dot.expiresAt, perTick = dot.damage / ticksLeft }
		end
	end
	return dots, shape
end

local function Changed(shape, last)
	for spellID, s in pairs(shape) do
		local l = last[spellID]
		if not l or math.abs(s.expiresAt - l.expiresAt) > EXPIRY_TOLERANCE
			or math.abs(s.perTick - l.perTick) > math.max(1, l.perTick * TICK_TOLERANCE) then
			return true
		end
	end
	for spellID in pairs(last) do
		if not shape[spellID] then return true end
	end
	return false
end

function DotParty:SendOwn(now)
	local current = {}
	for key, list in pairs(ns.DotTracker:OwnDots()) do
		if IsGuid(key) then
			local dots, shape = Outgoing(list, now)
			if #dots > 0 then
				current[key] = { dots = dots, shape = shape }
				local last = self.sent[key]
				if not last or Changed(shape, last.shape) or now - last.at >= REFRESH_SECONDS then
					self.pending[key] = true
				end
			end
		end
	end
	for key in pairs(self.sent) do
		if not current[key] then self.pending[key] = true end -- gone: say so once
	end
	for key in pairs(self.pending) do
		local mob = current[key]
		local msg = DotParty.Encode(key, mob and mob.dots or {})
		if not self:Send(msg, now) then break end
		self.pending[key] = nil
		self.sent[key] = mob and { shape = mob.shape, at = now } or nil
		Trace(self, "PARTY send %s", msg)
	end
end

function DotParty:Tick(now)
	self:Countdown(now)
	if not CanSend() then return end
	if next(self.peers) == nil then
		-- Nobody known yet: ask now, then every HELLO_RETRY (a lost or throttled
		-- query, a /reload inside an instance).
		if now - self.helloAt >= HELLO_RETRY then self:SendHello(true, now) end
		return
	end
	self:SendOwn(now)
end

-- Events ----------------------------------------------------------------------------

-- Who is in the group now (names without realm).
local function GroupNames()
	local names = {}
	local raid = IsInRaid()
	for i = 1, raid and MAX_RAID_MEMBERS or MAX_PARTY_MEMBERS do
		local name = BaseName((UnitName((raid and "raid" or "party") .. i)))
		if name then names[name] = true end
	end
	return names
end

function DotParty:CHAT_MSG_ADDON(prefix, text, channel, sender)
	if issecretvalue(prefix) or prefix ~= PREFIX then return end
	if issecretvalue(channel) or not GROUP_CHANNELS[channel] then return end
	local who = BaseName(sender)
	if not who or who == BaseName((UnitName("player"))) or not GroupNames()[who] then return end
	local kind, payload = DotParty.Decode(text)
	if not kind then return end
	local now = GetTime()
	self.peers[who] = true
	if kind == "H" then
		if payload.query and now - (self.answeredAt[who] or -math.huge) >= ANSWER_GAP and CanSend() then
			self.answeredAt[who] = now
			self:SendHello(false, now)
		end
	else
		self:Store(who, payload.guid, payload.dots, now)
		Trace(self, "PARTY recv from %s: %s", who, text)
	end
end

function DotParty:GROUP_ROSTER_UPDATE()
	if not IsInGroup() then
		for key in pairs(self:Forget()) do ns.Events:Fire("DotsChanged", key) end
		return
	end
	local names = GroupNames()
	for who in pairs(self.peers) do
		if not names[who] then self.peers[who] = nil end
	end
	for who, mobs in pairs(self.remote) do
		if not names[who] then
			self.remote[who] = nil
			for key in pairs(mobs) do ns.Events:Fire("DotsChanged", key) end
		end
	end
	if next(self.peers) == nil then self.helloAt = -math.huge end -- ask on the next tick
end

ns.DotParty = DotParty:New()
