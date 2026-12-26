local ns = UnitFrames
local Perf = ns.Perf

--[[
A fake 40-player fight, solo and out of combat: /uf perf raidfight [seconds].

It builds the raid headers as a raid does, shows their 40 real cells on the
player, and sends the cells the events of a fight at fixed rates
(Perf.RAID_FIGHT_EVENTS). Then the group panel goes back to the real roster.

A run goes through these stages, one OnUpdate at a time:
  build      raid headers and cells, one group of cells per frame
  settle     the secure drivers show the cells
  calibrate  finds who gets which event, and where the profiler and the
             memory counter book handlers called from this addon
  calm       the calibration's delayed updates pass
  fight      sends the events and samples every frame

Only this file knows ClickGrid's internals (headers, layout, roster). It
uses what v1.9.0 has, so that older and newer builds can be compared.
]]
local CELLS, GROUP_SIZE = 40, 5
local SETTLE_SECONDS, CALM_SECONDS = 2, 0.5
local DEFAULT_SECONDS, MIN_SECONDS, MAX_SECONDS = 30, 10, 300
local CALIBRATION_ROUNDS = 20
-- Steps through the cells out of order, as a raid's events come. It has no
-- common factor with CELLS, so every cell gets the same number of events.
local STRIDE = 7
local HISTORY = 5

-- The addons whose time and memory count. FramesUI draws the cells' borders
-- and glows.
local MEASURED = { "UnitFrames", "UnitFrames_ClickGrid", "FramesUI" }

-- What an event carries after its unit.
local PAYLOADS = {
	UNIT_AURA = { isFullUpdate = true },
	UNIT_POWER_UPDATE = "MANA",
	UNIT_POWER_FREQUENT = "MANA",
}

-- Unit tokens ignore case, so each cell gets its own spelling of "player".
-- Handlers that compare or index the unit then see 40 members, not one.
local PLAYER = "player"
local function Token(index)
	return (PLAYER:gsub("()(%a)", function(position, letter)
		return math.floor(index / 2 ^ (position - 1)) % 2 == 1 and letter:upper() or letter
	end))
end
Perf.RaidFightToken = Token

-- The panel's roster for the run: a full raid.
local function FullRaid()
	return { count = CELLS, groups = { 1, 2, 3, 4, 5, 6, 7, 8 }, raid = true }
end

-- The headers a raid of 40 needs. The tank section repeats members, so its
-- cells are built but take no part.
local function RaidHeaders(CG)
	local panel, list = CG.Config:Resolved().panel, {}
	if panel.mode == "flat" then
		list[1] = { key = "raid", capacity = CELLS }
	else
		for group = 1, CELLS / GROUP_SIZE do
			list[group] = { key = "group" .. group, capacity = GROUP_SIZE, filter = tostring(group) }
		end
	end
	if panel.tanks then
		local columns, rows = CG.Layout.TankGrid(panel)
		list[#list + 1] = { key = "tanks", capacity = columns * rows, role = "TANK", idle = true }
	end
	return list
end

local function BuildStep(CG, wanted, count)
	local header = CG.headers[wanted.key]
	if header then CG:GrowHeader(header, count)
	else CG:CreateHeader(wanted.key, count, wanted.filter, wanted.role) end
end

-- Shows the 40 cells on the player. "_ignore" keeps the secure headers from
-- taking the units away again: solo, they have no raid members.
local function ShowCells(fight)
	local CG = ns.ClickGrid
	local panel, layout = CG.panelConfig, CG.layout
	RegisterAttributeDriver(CG.panel, "state-visibility", "show")
	RegisterStateDriver(CG.panel, "roster", "raid")
	CG.headers.party:SetVisibility("custom hide")
	for _, wanted in ipairs(fight.wanted) do
		if not wanted.idle then
			local header, grid = CG.headers[wanted.key], layout.sections[wanted.key].grid
			fight.headers[#fight.headers + 1] = header
			header:SetAttribute("_ignore", true)
			header:SetVisibility("custom show")
			header:Show()
			for index = 1, wanted.capacity do
				local cell = header:GetAttribute("child" .. index)
				local x, y = CG.Layout.Cell(index, grid.columns, grid.rows, panel.flow, layout.cellWidth, layout.cellHeight,
					panel.spacingX, panel.spacingY)
				local number = #fight.cells + 1
				fight.cells[number], fight.numbers[cell], fight.tokens[number] = cell, number, Token(number)
				cell:ClearAllPoints()
				cell:SetPoint("TOPLEFT", header, "TOPLEFT", x, -y)
				cell:SetAttribute("unit", fight.tokens[number])
				cell:Show()
			end
		end
	end
end

-- Gives the panel back to the real roster, as after leaving a raid.
local function Restore(fight)
	for _, cell in ipairs(fight.cells) do
		cell:Hide()
		cell:ClearAllPoints()
		cell:SetAttribute("unit", nil)
	end
	for _, header in ipairs(fight.headers) do header:SetAttribute("_ignore", nil) end
	ns.ClickGrid:RequestRefresh()
end

local function CheckCells(fight)
	local ready = 0
	for number, cell in ipairs(fight.cells) do
		if cell:GetAttribute("unit") == fight.tokens[number] and cell.Member:IsVisible() then ready = ready + 1 end
	end
	if ready ~= CELLS then error(("%d of %d cells show the player"):format(ready, CELLS), 0) end
end

-- The number of the cell a frame belongs to.
local function CellOf(fight, frame)
	while frame and not frame:IsForbidden() do
		if fight.numbers[frame] then return fight.numbers[frame] end
		frame = frame:GetParent()
	end
end

local function IsOurs(frame)
	local location = frame:GetSourceLocation()
	return not issecretvalue(location) and location ~= nil and location:find("AddOns[/\\]UnitFrames") ~= nil
end

--[[
Who gets an event, as the client would deliver it:
  cells[n]  frames registered for cell n's unit: only n's own events
  shared    our frames registered for every unit: each event of each member
  native    the cells' frames without a Lua handler of ours (Blizzard's aura
            containers); addon code cannot send them events
]]
local function Route(fight, event)
	local route = { cells = {}, shared = {}, native = 0 }
	for number = 1, CELLS do route.cells[number] = {} end
	-- Not in Blizzard's API documentation; the Forever client has it (1.60.1).
	for _, frame in ipairs({ GetFramesRegisteredForEvent(event) }) do
		local cell = CellOf(fight, frame)
		if cell or not frame:IsForbidden() and IsOurs(frame) then
			local _, unit = frame:IsEventRegistered(event)
			local script = frame:GetScript("OnEvent")
			local list
			if not unit then list = route.shared
			elseif cell and unit:lower() == PLAYER then list = route.cells[cell] end
			if script and list then list[#list + 1] = { frame = frame, script = script }
			elseif cell and list then route.native = route.native + 1 end
		end
	end
	return route
end

-- Sends events number `first` to `first + count - 1` of one type.
local function Send(fight, event, first, count)
	local route, payload = fight.routes[event], PAYLOADS[event]
	for number = first, first + count - 1 do
		local cell = number * STRIDE % CELLS + 1
		local unit = fight.tokens[cell]
		for _, listener in ipairs(route.cells[cell]) do listener.script(listener.frame, event, unit, payload) end
		for _, listener in ipairs(route.shared) do listener.script(listener.frame, event, unit, payload) end
	end
end

-- The measured addons' milliseconds in the last finished frame.
local function FrameTime(fight)
	local total = 0
	for _, name in ipairs(fight.addons) do
		total = total + C_AddOnProfiler.GetAddOnMetric(name, Enum.AddOnProfilerMetric.LastTime)
	end
	return total
end

local function MemoryBytes(fight)
	UpdateAddOnMemoryUsage()
	local total = 0
	for _, name in ipairs(fight.addons) do total = total + GetAddOnMemoryUsage(name) * 1024 end
	return total
end

local function Enter(fight, stage)
	fight.stage, fight.elapsed = stage, 0
end

local Stages = {}

function Stages.build(fight)
	local CG = ns.ClickGrid
	fight.step = fight.step + 1
	local step = fight.steps[fight.step]
	if step then
		ns.Schema.Shared(BuildStep, CG, step.wanted, step.count)
		return
	end
	CG:Refresh()
	ShowCells(fight)
	Enter(fight, "settle")
end

function Stages.settle(fight)
	if fight.elapsed >= SETTLE_SECONDS then Enter(fight, "calibrate") end
end

--[[
The profiler and the memory counter book a handler this addon calls either
on the handler's addon or on this one. A burst of known size tells which:
what the measured addons do not show has to be added from MeasureCall.
The burst's time shows only in the next frame.
]]
function Stages.calibrate(fight)
	if fight.burst then
		fight.addTime = FrameTime(fight) - fight.idleTime < fight.burst.elapsedMilliseconds / 2
		Enter(fight, "calm")
		return
	end
	CheckCells(fight)
	for _, event in ipairs(Perf.RAID_FIGHT_EVENTS) do fight.routes[event.name] = Route(fight, event.name) end
	-- Without collections the memory counters only grow, so their growth is
	-- what the run allocated.
	collectgarbage("collect")
	collectgarbage("stop")
	fight.collectorStopped = true
	fight.idleTime = FrameTime(fight)
	local before = MemoryBytes(fight)
	fight.burst = C_AddOnProfiler.MeasureCall(Send, fight, "UNIT_HEALTH", 0, CALIBRATION_ROUNDS * CELLS)
	fight.addMemory = MemoryBytes(fight) - before < fight.burst.allocatedBytes / 2
end

function Stages.calm(fight)
	if fight.elapsed < CALM_SECONDS then return end
	fight.startBytes = MemoryBytes(fight)
	Enter(fight, "fight")
end

local function SendDue(fight, report)
	local at, sentMS = math.min(fight.elapsed, report.seconds), 0
	for _, event in ipairs(report.events) do
		local due = math.floor(event.perSecond * at + 1e-6) - event.calls
		if due > 0 then
			local result = C_AddOnProfiler.MeasureCall(Send, fight, event.name, event.calls, due)
			event.calls = event.calls + due
			event.ms = event.ms + result.elapsedMilliseconds
			event.bytes = event.bytes + result.allocatedBytes
			sentMS = sentMS + result.elapsedMilliseconds
		end
	end
	return sentMS
end

-- The profiler knows a frame's time one frame later, so each tick first
-- closes the frame before it.
function Stages.fight(fight)
	local report = fight.report
	if fight.sentMS then
		local ms = FrameTime(fight) + (fight.addTime and fight.sentMS or 0)
		report.frames, report.ms = report.frames + 1, report.ms + ms
		report.longestFrameMS = math.max(report.longestFrameMS, ms)
	end
	if not report.duration then
		fight.sentMS = SendDue(fight, report)
		if fight.elapsed >= report.seconds then report.duration = fight.elapsed end
		return
	end
	report.bytes = MemoryBytes(fight) - fight.startBytes
	if fight.addMemory then
		for _, event in ipairs(report.events) do report.bytes = report.bytes + event.bytes end
	end
	CheckCells(fight)
	for _, event in ipairs(report.events) do
		local route = fight.routes[event.name]
		event.shared, event.native = #route.shared, route.native
	end
	Perf:FinishRaidFight("completed")
end

function Perf:TickRaidFight(elapsed)
	local fight = self.fight
	if InCombatLockdown() then self:FinishRaidFight("cancelled", "combat started"); return end
	if not C_AddOnProfiler.IsEnabled() then self:FinishRaidFight("cancelled", "profiler disabled"); return end
	fight.elapsed = fight.elapsed + elapsed
	local ok, err = pcall(Stages[fight.stage], fight)
	if ok then return end
	-- An error after the finish has no run left to end.
	if self.fight ~= fight then error(err, 0) end
	self:FinishRaidFight("failed", tostring(err))
end

function Perf:FinishRaidFight(status, reason)
	local fight = self.fight
	if not fight then return end
	self.fight = nil
	if fight.collectorStopped then collectgarbage("restart") end
	self:Cancel()
	ns.Events.UnregisterAllCallbacks(self)
	ns.ClickGrid.Roster = fight.roster
	if InCombatLockdown() then ns.AfterCombat:Queue("layout", fight, Restore) else Restore(fight) end
	local report, saved = fight.report, self:Saved()
	report.status, report.reason = status, reason
	if status == "completed" then
		saved.raidFights = saved.raidFights or {}
		local previous = saved.raidFights[1]
		report.previous = previous and { msPerSecond = previous.ms / previous.duration,
			version = previous.context.version, commit = previous.context.commit }
		table.insert(saved.raidFights, 1, report)
		saved.raidFights[HISTORY + 1] = nil
	end
	if status == "failed" then ns.Logs:Error("raid fight", reason)
	else ns.Logs:Info("raid fight", status .. (reason and ": " .. reason or "")) end
	self:ReportRaidFight(report)
end

local function NewReport(self, seconds)
	local report = { format = 1, status = "running", timestamp = GetServerTime(), context = self:SuiteContext(),
		cells = CELLS, seconds = seconds, frames = 0, ms = 0, longestFrameMS = 0, bytes = 0, events = {} }
	for index, event in ipairs(self.RAID_FIGHT_EVENTS) do
		report.events[index] = { name = event.name, perSecond = event.perSecond, calls = 0, ms = 0, bytes = 0 }
	end
	return report
end

function Perf:RaidFight(value)
	self:Divider("raid fight start")
	local seconds = value == "" and DEFAULT_SECONDS or tonumber(value)
	if not seconds or seconds ~= math.floor(seconds) or seconds < MIN_SECONDS or seconds > MAX_SECONDS then
		ns:Print(("raid fight duration must be %d to %d whole seconds"):format(MIN_SECONDS, MAX_SECONDS))
		return
	end
	local CG = ns.ClickGrid
	if not (CG and CG.started) then ns:Print("turn ClickGrid on first: /ufcg on"); return end
	if IsInGroup() then ns:Print("leave the group first: the raid fight runs solo"); return end
	if not UIParent:IsVisible() then ns:Print("show the interface first (Alt-Z)"); return end
	if not GetFramesRegisteredForEvent then ns:Print("this client does not tell which frames get an event"); return end
	if not ns.Caps.addonMemory then ns:Print("this client has no addon memory counters"); return end
	if not self:CanMeasure() then return end

	local fight = { report = NewReport(self, seconds), stage = "build", elapsed = 0, step = 0, steps = {},
		wanted = RaidHeaders(CG), headers = {}, cells = {}, numbers = {}, tokens = {}, routes = {}, addons = {},
		roster = CG.Roster }
	for _, wanted in ipairs(fight.wanted) do
		for count = GROUP_SIZE, wanted.capacity + GROUP_SIZE - 1, GROUP_SIZE do
			fight.steps[#fight.steps + 1] = { wanted = wanted, count = math.min(count, wanted.capacity) }
		end
	end
	for _, name in ipairs(MEASURED) do
		if C_AddOns.IsAddOnLoaded(name) then fight.addons[#fight.addons + 1] = name end
	end
	self.fight = fight
	-- For the whole run: a pet that comes or goes lays the panel out again.
	CG.Roster = FullRaid
	self.driver = self.driver or CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "GROUP_ROSTER_UPDATE", "PLAYER_LEAVING_WORLD" }) do
		self.driver:RegisterEvent(event)
	end
	self.driver:SetScript("OnEvent", function(_, event) self:FinishRaidFight("cancelled", event) end)
	self.driver:SetScript("OnUpdate", function(_, elapsed) self:TickRaidFight(elapsed) end)
	for _, event in ipairs({ "ThemeChanged", "UnitConfigChanged", "ClickGridConfigChanged" }) do
		ns.Events.RegisterCallback(self, event, function() self:FinishRaidFight("cancelled", "configuration changed") end)
	end
	self.driver:Show()
	ns:Print(("building %d raid cells, then a fight of %d seconds"):format(CELLS, seconds))
	ns:Print("stand still with full health and mana, and change nothing; /uf perf cancel stops it")
end
