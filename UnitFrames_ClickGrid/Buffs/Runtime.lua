local _, CG = ...
local UF = CG.UF
local MissingBuffs, Scan, Button = CG.MissingBuffs, CG.BuffScan, CG.BuffButton

--[[
Runs the missing buff icons and the buff button. It works before the pull
only: combat stops it, and so do auras the game keeps secret. Range, life and
time left have no events, so a slow tick follows them; auras are read again
only for members whose auras changed.
]]
local TICK, SOON = 0.5, 0.1
local EVENTS = { "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "UPDATE_BINDINGS",
	"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }
-- Only wanted while it scans.
local SCAN_EVENTS = { "UNIT_AURA", "UI_ERROR_MESSAGE" }

local events = CreateFrame("Frame")
local rows = {}       -- [member frame] = its MissingBuffIcons
local missing = {}    -- [unit] = the buffs it misses
local ticker, soon
MissingBuffs.revision = 0

local function DrawCells()
	for _, frame in ipairs(CG.frames) do
		if CG:GetGridButton(frame).kind == "member" then
			local unit, row = frame.__unit, rows[frame]
			local buffs = unit and missing[unit]
			if buffs and not row then
				row = frame.uf:Own(CG.MissingBuffIcons:New(frame.uf:GetFrame(), MissingBuffs.config))
				rows[frame] = row
			end
			if row then row:ShowBuffs(buffs) end
		end
	end
end

local function Stop()
	if ticker then ticker:Cancel() end
	if soon then soon:Cancel() end
	ticker, soon = nil, nil
	for _, event in ipairs(SCAN_EVENTS) do events:UnregisterEvent(event) end
	events:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	Scan:Forget()
	missing = {}
	for _, row in pairs(rows) do row:ShowBuffs(nil) end
	for preview in pairs(CG.previews) do
		if preview.source == "live" then
			for _, cell in ipairs(preview.cells) do
				if cell.missingBuffs then cell.missingBuffs:ShowBuffs(nil) end
			end
		end
	end
	Button:Arm(nil)
end

function MissingBuffs:Update()
	if InCombatLockdown() then return Stop() end
	if soon then soon:Cancel() end
	soon = nil
	if Scan.CanRead() then
		missing = Scan:Missing(self.cfg)
	else
		Scan:Forget()
		missing = {}
	end
	DrawCells()
	Button:Arm(Scan:Next(self.cfg, missing))
end

-- Many auras change at once: one update follows them all.
local function UpdateSoon()
	soon = soon or C_Timer.NewTimer(SOON, function() MissingBuffs:Update() end)
end

local function Start()
	if ticker or InCombatLockdown() then return end
	for _, event in ipairs(SCAN_EVENTS) do events:RegisterEvent(event) end
	events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	ticker = C_Timer.NewTicker(TICK, function() MissingBuffs:Update() end)
	Scan:SetRoster()
	MissingBuffs:Update()
end

-- Follows the settings, out of combat (CG:Refresh).
function MissingBuffs:Refresh()
	local cfg = CG.Config:Resolved()
	self.cfg, self.config = cfg.missingBuffs, CG.Config:Get().missingBuffs or {}
	self.revision = self.revision + 1
	for _, row in pairs(rows) do row:Apply(self.config) end
	if not (self.cfg.enabled and cfg.panel.enabled) then
		events:UnregisterAllEvents()
		return Stop()
	end
	for _, event in ipairs(EVENTS) do events:RegisterEvent(event) end
	self:FollowSpells()
end

-- Classes without a raid buff build no button and scan nothing.
function MissingBuffs:FollowSpells()
	if InCombatLockdown() then return end
	if not Scan:SetSpells() then return Stop() end
	Button:Apply(self.cfg)
	if ticker then self:Update() else Start() end
end

events:SetScript("OnEvent", function(_, event, first, second, third)
	if event == "UNIT_AURA" then
		Scan:Forget(first)
		UpdateSoon()
	elseif event == "PLAYER_REGEN_DISABLED" then
		Stop()
	elseif event == "PLAYER_REGEN_ENABLED" or event == "SPELLS_CHANGED" then
		MissingBuffs:FollowSpells()
	elseif event == "UPDATE_BINDINGS" then
		Button:UpdateKey()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local action, spellID = Button:GetArmed(), third
		if not action or issecretvalue(spellID) then return end
		local info = C_Spell.GetSpellInfo(spellID)
		if info and not issecretvalue(info.name) and info.name == action.spell then
			Scan:CastDone(action)
			UpdateSoon()
		end
	elseif event == "UI_ERROR_MESSAGE" then
		local action = Button:GetArmed()
		if action and not issecretvalue(second) and second == SPELL_FAILED_LINE_OF_SIGHT then
			Scan:Blocked(action)
			UpdateSoon()
		end
	elseif ticker then
		Scan:SetRoster()
		UpdateSoon()
	end
end)

-- Sample members: the first misses every watched buff, every fourth from the
-- second misses one, the others are fine.
local function Sample(cfg, index, class)
	local buffs = {}
	if index ~= 1 and index % 4 ~= 2 then return buffs end
	local player = UF.BuffSpells.PlayerClass()
	for _, buff in ipairs(MissingBuffs.LIST) do
		if (player == nil or buff.class == player) and MissingBuffs.Wants(cfg, buff, class) then
			buffs[#buffs + 1] = buff
			if index ~= 1 then break end
		end
	end
	return buffs
end

-- Called for every fed preview cell (Preview:FeedCell).
function MissingBuffs:FeedPreview(cell, index, live, unit)
	local cfg, row = self.cfg, cell.missingBuffs
	if not row then
		if not cfg.enabled then return end
		row = cell.member:Own(CG.MissingBuffIcons:New(cell.member:GetFrame(), self.config))
		cell.missingBuffs, cell.missingBuffsRevision = row, self.revision
	elseif cell.missingBuffsRevision ~= self.revision then
		cell.missingBuffsRevision = self.revision
		row:Apply(self.config)
	end
	if live then row:ShowBuffs(unit and missing[unit])
	else row:ShowBuffs(Sample(cfg, index, cell.memberValues.class)) end
end
