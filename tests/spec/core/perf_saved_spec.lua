describe("Saved performance diagnostics reader", function()
	local function Read(selection, path)
		local messages = {}
		local chunk = assert(loadfile("scripts/read-perf.lua"))
		setfenv(chunk, setmetatable({
			arg = { path or "tests/fixtures/perf_saved.lua", selection },
			print = function(message) messages[#messages + 1] = message end,
		}, { __index = _G }))
		chunk()
		return messages
	end

	it("reads saved suites and complete measurement rankings without exposing unrelated data or replacing globals", function()
		local db, logs = UnitFramesDB, UnitFramesLogs
		local output = table.concat(Read("all"), "\n")
		assert.is_not_nil(output:find("============ baseline suite ============", 1, true))
		assert.is_not_nil(output:find("median 285.554 ms", 1, true))
		assert.is_not_nil(output:find("============ measure clickgrid ============", 1, true))
		assert.is_not_nil(output:find("283.138 ms", 1, true))
		assert.is_not_nil(output:find("1762 shared hits", 1, true))
		assert.is_not_nil(output:find("phases by time", 1, true))
		assert.is_not_nil(output:find("phases by allocation", 1, true))
		assert.is_nil(output:find("unrelated profile data", 1, true))
		assert.is_nil(output:find("unrelated log data", 1, true))
		assert.equals(db, UnitFramesDB)
		assert.equals(logs, UnitFramesLogs)
	end)

	it("selects an individual measurement or suite and reports absent selections clearly", function()
		local measurement = table.concat(Read("measure clickgrid"), "\n")
		assert.is_nil(measurement:find("baseline suite completed", 1, true))
		local suite = table.concat(Read("suite"), "\n")
		assert.is_nil(suite:find("measure clickgrid", 1, true))
		assert.is_not_nil(suite:find("edit probes: titles", 1, true))
		local edits = table.concat(Read("edits"), "\n")
		assert.is_not_nil(edits:find("============ edit titles ============", 1, true))
		assert.is_not_nil(edits:find("edit titles.enabled restored true", 1, true))
		assert.is_nil(edits:find("measure clickgrid", 1, true))
		assert.is_nil(edits:find("baseline suite completed", 1, true))
		local saved = table.concat(Read("saved"), "\n")
		assert.is_not_nil(saved:find("============ saved comparison baseline ============", 1, true))
		assert.is_not_nil(saved:find("no saved baseline suite report", 1, true))
		local ok, err = pcall(Read, "missing")
		assert.is_false(ok)
		assert.is_not_nil(err:find("No saved measurement: missing", 1, true))
	end)

	it("reads UnitFrames_Perf.lua next to a UnitFrames.lua path", function()
		local output = Read("measure units", "tests/fixtures/perf_split/UnitFrames.lua")
		assert.equals("Saved diagnostics: tests/fixtures/perf_split/UnitFrames_Perf.lua", output[1])
		assert.is_not_nil(table.concat(output, "\n"):find("26.500 ms", 1, true))
		local direct = Read("measure units", "tests/fixtures/perf_split/UnitFrames_Perf.lua")
		assert.equals("Saved diagnostics: tests/fixtures/perf_split/UnitFrames_Perf.lua", direct[1])
	end)

	it("prints the kept raid fights", function()
		local output = table.concat(Read("raidfight", "tests/fixtures/perf_raid_fight.lua"), "\n")
		assert.is_not_nil(output:find("raid fight completed", 1, true))
		assert.is_not_nil(output:find("CPU: 12.00 ms per second; average frame 0.200 ms; longest frame 1.500 ms", 1, true))
		assert.is_not_nil(output:find("memory: 100.0 KB per second", 1, true))
		assert.is_not_nil(output:find("this run +20.0%", 1, true))
	end)

	it("uses the local remembered path when only a selection is supplied", function()
		for _, selection in ipairs({ "suite", "all" }) do
			local chunk = assert(loadfile("scripts/read-perf.lua"))
			local output = {}
			setfenv(chunk, setmetatable({
				arg = selection == "all" and {} or { selection },
				print = function(message) output[#output + 1] = message end,
				io = { open = function(path, mode)
					if path == "plans/perf-saved-path" then
						return { read = function() return "tests/fixtures/perf_saved.lua" end, close = function() end }
					end
					return io.open(path, mode)
				end },
			}, { __index = _G }))
			chunk()
			assert.equals("Saved diagnostics: tests/fixtures/perf_saved.lua", output[1])
			assert.is_not_nil(table.concat(output, "\n"):find("baseline suite completed", 1, true))
		end
	end)
end)
