local _, ns = ...

--[[
DoTs no cast of the player announces (procs and poisons, ported from
DoesItDie's Procs.lua, MIT): Deadly Poison, Explosive Trap and spread
Devouring Plague. Their sizes come from the generated catalogue
(DotCatalog.procs); this picks the rank: the one last cast (or coated with,
kept per character), else the highest known. Poisons are item spells, never
known: their size starts with the first coating.

  ForPlayer()             the key and catalogue entry of the player's class, or nil
  Size(key, entries, n)   damage per application, 0 while unknown or already tracked
  Acquire(owner) / Release(owner)

Fires ns.Events "ProcsChanged" when a cast or new spells change a size.
]]
local ProcSpells = ns.Object:Extend("ProcSpells")

function ProcSpells:Init()
	self.owners = {}
	self.events = CreateFrame("Frame")
	self.events:SetScript("OnEvent", function(_, event, ...) self[event](self, ...) end)
end

function ProcSpells:Acquire(owner)
	if not next(self.owners) then
		self.events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
		self.events:RegisterEvent("SPELLS_CHANGED")
	end
	self.owners[owner] = true
end

function ProcSpells:Release(owner)
	self.owners[owner] = nil
	if not next(self.owners) then self.events:UnregisterAllEvents() end
end

function ProcSpells:ForPlayer()
	if not ns.DotSpells.IsCompatible() then return nil end
	local _, class = UnitClass("player")
	if issecretvalue(class) then return nil end
	for key, proc in pairs(ns.DotCatalog.procs) do
		if proc.class == class then return key, proc end
	end
end

-- Per character: the coating on a rogue's weapons belongs to that rogue.
function ProcSpells:LastCasts()
	local db = ns.Config.db
	if not db then return {} end
	db.char.procRanks = db.char.procRanks or {}
	return db.char.procRanks
end

function ProcSpells:Rank(key)
	local ranks, last = ns.DotCatalog.procs[key].ranks, self:LastCasts()[key]
	for _, rank in ipairs(ranks) do
		if rank.cast == last then return rank end
	end
	for index = #ranks, 1, -1 do
		if C_SpellBook.IsSpellKnown(ranks[index].cast) then return ranks[index] end
	end
end

-- entries (n of them): the tracker's breakdown for the unit. A DoT it already draws (a
-- Devouring Plague you cast) steps aside, so it never counts twice.
function ProcSpells:Size(key, entries, count)
	local proc = ns.DotCatalog.procs[key]
	for index = 1, count or 0 do
		local entry = entries[index]
		for _, rank in ipairs(proc.ranks) do
			if entry.spellID == rank.aura then return 0 end
		end
	end
	local rank = self:Rank(key)
	return rank and rank.damage or 0
end

function ProcSpells:UNIT_SPELLCAST_SUCCEEDED(_, _, spellID)
	if issecretvalue(spellID) then return end
	local key = self:ForPlayer()
	if not key then return end
	for _, rank in ipairs(ns.DotCatalog.procs[key].ranks) do
		if rank.cast == spellID then
			local casts = self:LastCasts()
			if casts[key] ~= spellID then
				casts[key] = spellID
				ns.Events:Fire("ProcsChanged")
			end
			return
		end
	end
end

function ProcSpells:SPELLS_CHANGED()
	ns.Events:Fire("ProcsChanged")
end

ns.ProcSpells = ProcSpells:New()
