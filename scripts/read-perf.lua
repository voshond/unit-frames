local usage = "luajit scripts/read-perf.lua [SavedVariables/UnitFrames.lua] [all|suite|saved|edits|check|raidfight|measurement title]"
local path, selection = arg[1], arg[2] or "all"
if path == "--help" then print(usage); return end
if not path or (not path:find("/", 1, true) and not path:match("%.lua$")) then
	selection = path or "all"
	local remembered = assert(io.open("plans/perf-saved-path", "rb"), "No remembered path; supply a SavedVariables file. " .. usage)
	path = assert(remembered:read("*l"), "Remembered SavedVariables path is empty")
	remembered:close()
end

-- The globals a SavedVariables file sets, or nil when there is no file.
local function Load(file)
	local handle = io.open(file, "rb")
	if not handle then return nil end
	local source = handle:read("*a")
	handle:close()
	assert(source:byte(1) ~= 27, "Expected text SavedVariables")
	local saved = {}
	local chunk = assert(loadstring(source, "@" .. file))
	setfenv(chunk, saved)
	chunk()
	return saved
end

-- Reports live in UnitFrames_Perf.lua (UnitFramesPerfDB); a UnitFrames.lua
-- path also reads the UnitFrames_Perf.lua next to it. Older files kept them in
-- UnitFramesDB.global.
local saved = assert(Load(path), "No file " .. path)
local global = saved.UnitFramesPerfDB
local sibling = path:gsub("UnitFrames%.lua$", "UnitFrames_Perf.lua")
if not global and sibling ~= path then
	global = (Load(sibling) or {}).UnitFramesPerfDB
	if global then path = sibling end
end
global = assert(global or (saved.UnitFramesDB and saved.UnitFramesDB.global),
	"No UnitFramesPerfDB or UnitFramesDB.global in " .. path)

local ns = { Perf = {}, Print = function(_, ...)
	local values = {}
	for index = 1, select("#", ...) do values[index] = tostring(select(index, ...)) end
	print((table.concat(values, " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
end }
for _, name in ipairs({ "Perf", "Phases", "SuiteReport", "RaidFightReport" }) do
	local chunk = assert(loadfile("UnitFrames_Perf/" .. name .. ".lua"))
	setfenv(chunk, setmetatable({ UnitFrames = ns }, { __index = _G }))()
end
-- Reading writes no text copy of the report (Text.lua).
function ns.Perf.StartText() end

local function Measurement(title, report)
	ns.Perf:Divider(title)
	ns:Print("timestamp", report.timestamp)
	local context = report.context
	if context then
		ns:Print("client", context.client.version, context.client.build, "addon", context.version,
			"commit", context.commit or "unavailable", "profile", context.profile)
	end
	ns:Print(string.format("%.3f ms; allocated %.1f KB; deallocated %.1f KB", report.ms,
		report.allocatedBytes / 1024, report.deallocatedBytes / 1024))
	local counters, keys = report.counters or {}, {}
	for key in pairs(counters) do keys[#keys + 1] = key end
	table.sort(keys)
	for _, key in ipairs(keys) do ns:Print(key, counters[key], "calls") end
	ns.Perf:ReportCacheReuse(counters)
	local phases = report.phases or {}
	ns.Perf:ReportPhases(phases, #phases)
	if report.edit then ns:Print("edit", report.edit.path, "restored", report.edit.restored) end
end

print("Saved diagnostics: " .. path)
if selection == "all" or selection == "suite" then ns.Perf:ReportSuite(global.perfSuiteReport) end
if selection == "saved" then
	ns.Perf:ReportSuite(global.perfSuiteBaselineReport, "saved comparison baseline")
elseif selection == "all" or selection == "edits" then
	local titles = {}
	for title in pairs(global.perfMeasurements or {}) do
		if selection == "all" or title:find("^edit ") then titles[#titles + 1] = title end
	end
	table.sort(titles)
	for _, title in ipairs(titles) do Measurement(title, global.perfMeasurements[title]) end
elseif selection == "raidfight" then
	-- /uf perf raidfight: the kept runs, newest first.
	local runs = assert(global.raidFights, "No raid fight in " .. path)
	for _, report in ipairs(runs) do ns.Perf:ReportRaidFight(report) end
elseif selection == "check" then
	-- /uf check: its answers, then each measured run's suite and reports.
	local state = assert(global.inGameCheck, "No in-game check in " .. path)
	print(("in-game check, client %s, addon %s, %s"):format(tostring(state.build), tostring(state.addon),
		state.done and "done" or ("stopped at step " .. state.step)))
	for _, line in ipairs(state.lines) do print("  " .. line) end
	local ids = {}
	for id in pairs(state.runs or {}) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local run = state.runs[id]
		print("== run " .. id)
		if run.suite then ns.Perf:ReportSuite(run.suite, id) end
		local titles = {}
		for title in pairs(run.text) do titles[#titles + 1] = title end
		table.sort(titles)
		for _, title in ipairs(titles) do
			print("-- " .. title)
			for _, line in ipairs(run.text[title].lines) do print("   " .. line) end
		end
	end
elseif selection ~= "suite" then
	local report = global.perfMeasurements and global.perfMeasurements[selection]
	assert(report, "No saved measurement: " .. selection)
	Measurement(selection, report)
end
