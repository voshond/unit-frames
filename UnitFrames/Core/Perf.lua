local _, ns = ...

--[[
Hooks for the performance tools, which are an addon of their own:
UnitFrames_Perf loads on demand, and releases leave it out. It adds the
/uf perf commands to this table, puts the in-game check at ns.InGameCheck
and replaces the hooks that do nothing here.

  Count(key[, amount])          a counter, while something keeps counters
  CountCaller(key[, level])     a counter per calling line
  Start() / Stop(key, started)  an event handler's time
  Begin(label) / End(label)     a phase of a measured call
  Startup(label, fn, ...)       fn(...), measured when the last session armed it
]]
local Perf = {}
ns.Perf = Perf

local TOOLS = "UnitFrames_Perf"
-- Where builds before UnitFrames_Perf kept reports: UnitFramesDB.global.
Perf.SAVED_KEYS = { "perfMeasurements", "perfSuiteReport", "perfSuiteBaselineReport", "perfText", "inGameCheck" }

function Perf:Count(key, amount)
	if self.counters then self.counters[key] = (self.counters[key] or 0) + (amount or 1) end
end

function Perf:CountCaller(key, level) end
function Perf:Start() end
function Perf:Stop(key, started) end
function Perf:Begin(label) end
function Perf:End(label) end

function Perf:Startup(label, fn, ...)
	if self.MeasureStartup then return self:MeasureStartup(label, fn, ...) end
	return fn(...)
end

-- Loads the tools. False when they are not installed, which it says unless
-- `quiet`.
function Perf:Load(quiet)
	if self.Command then return true end
	local loaded, reason = C_AddOns.LoadAddOn(TOOLS)
	if loaded then
		self:Ready()
		return true
	end
	if not quiet then
		ns:Print(("%s is not available (%s). Only development copies have it."):format(TOOLS, tostring(reason)))
	end
	return false
end

-- A login loads the tools for an armed startup measurement, an open in-game
-- check or reports an older build left behind. A copy without the tools
-- drops all three.
ns.Events.RegisterCallback(Perf, "Initialized", function()
	local global = ns.Config.db.global
	local wanted = global.measureStartup or global.inGameCheckOpen
	for _, key in ipairs(Perf.SAVED_KEYS) do wanted = wanted or global[key] ~= nil end
	if not wanted or Perf:Load(true) then return end
	global.measureStartup, global.inGameCheckOpen = nil, nil
	for _, key in ipairs(Perf.SAVED_KEYS) do global[key] = nil end
end)
