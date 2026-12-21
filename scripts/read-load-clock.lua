-- Reads the load clock (scripts/load-clock.py) from a SavedVariables file.
-- usage: luajit scripts/read-load-clock.lua <SavedVariables/UnitFrames.lua> [run index]
local env = {}
local chunk = assert(loadfile(arg[1])); setfenv(chunk, env); chunk()
local runs = env.UnitFramesDB.global.loadClockRuns
print("runs saved:", #runs)
for index = tonumber(arg[2]) or 1, tonumber(arg[2]) or #runs do
	local run = runs[index]
	local marks = run.marks
	print(("==== run %d  border=%s profiler=%s ===="):format(index, tostring(run.border), tostring(run.profiler)))
	local groups, order, addonLoad, events = {}, {}, {}, {}
	local function add(key, ms)
		if not groups[key] then groups[key] = 0; order[#order + 1] = key end
		groups[key] = groups[key] + ms
	end
	local files = {}
	local previousAddonEvent
	for i = 1, #marks - 2, 2 do
		local label, at, nextAt = marks[i], marks[i + 1], marks[i + 3]
		local delta = nextAt - at
		local kind = label:sub(1, 1)
		if kind == "@" then
			events[#events + 1] = { label, at }
		elseif kind == "!" or kind == ">" or kind == "<" then
			events[#events + 1] = { label, at }
		else
			-- time from this file's first line to the next mark: its body plus the next file's compile
			local group = label:match("^(.-/Libs/FramesUI)/") or label:match("^(UnitFrames/Libs/[^/]+)") or label:match("^([^/]+)/")
			add(group, delta)
			files[#files + 1] = { label, delta }
		end
	end
	local t0 = marks[2]
	print("-- file groups: ms from each file's first line to the next mark. The last file of an addon also holds what loads after it (its other files, SavedVariables, ADDON_LOADED handlers)")
	for _, key in ipairs(order) do print(("%9.1f  %s"):format(groups[key], key)) end
	table.sort(files, function(a, b) return a[2] > b[2] end)
	print("-- slowest files")
	for i = 1, 25 do if files[i] then print(("%9.1f  %s"):format(files[i][2], files[i][1])) end end
	print("-- timeline (ms since first mark)")
	local last
	for _, event in ipairs(events) do
		print(("%10.1f  %+9.1f  %s"):format(event[2] - t0, last and event[2] - last or 0, event[1]))
		last = event[2]
	end
	local list = {}
	for name, addon in pairs(run.addons) do list[#list + 1] = { name, addon } end
	table.sort(list, function(a, b) return (a[2].PeakTime or 0) > (b[2].PeakTime or 0) end)
	print("-- addons by profiler peak tick (ms), session avg, recent avg, memory KB, ticks over 5/50/500 ms")
	for i = 1, 14 do local a = list[i]; if a then print(("%9.1f %8.3f %8.3f %9.0f  %s/%s/%s  %s"):format(a[2].PeakTime or -1, a[2].SessionAverageTime or -1, a[2].RecentAverageTime or -1, a[2].mem or -1, tostring(a[2].CountTimeOver5Ms), tostring(a[2].CountTimeOver50Ms), tostring(a[2].CountTimeOver500Ms), a[1])) end end
	table.sort(list, function(a, b) return (a[2].mem or 0) > (b[2].mem or 0) end)
	print("-- addons by Lua memory KB")
	for i = 1, 8 do print(("%9.0f  %s"):format(list[i][2].mem, list[i][1])) end
	print("-- overall"); for key, value in pairs(run.overall) do print("  ", key, value) end
end
