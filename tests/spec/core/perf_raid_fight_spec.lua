local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("Fake raid fight", function()
	local UF, CG, messages, received, sharedCalls, collector, realCollect, realPrint

	-- A stand-in for a frame the client lists for an event.
	local function Listener(options)
		return {
			IsForbidden = function() return options.forbidden == true end,
			GetParent = function() return options.parent end,
			GetSourceLocation = function() return options.location or "Interface/AddOns/Blizzard_Other/Other.lua:1" end,
			IsEventRegistered = function() return true, options.unit end,
			GetScript = function() return options.script end,
		}
	end

	-- What the client would list: a frame per cell, the tag text's one shared
	-- frame, an aura container per cell, and frames the fight must leave alone.
	local function RegisteredFrames(event)
		local frames = {}
		local function Refuse() error("the fight reached a frame that is not a raid cell's") end
		for index, cell in ipairs(UF.Perf.fight.cells) do
			frames[#frames + 1] = Listener({ parent = cell.Member, unit = "player", script = function(_, name, unit)
				assert(name == event)
				assert(unit == cell:GetAttribute("unit"))
				received[event] = received[event] or {}
				received[event][index] = (received[event][index] or 0) + 1
			end })
			if event == "UNIT_AURA" then frames[#frames + 1] = Listener({ parent = cell.Member, unit = "player" }) end
		end
		frames[#frames + 1] = Listener({ location = "Interface/AddOns/UnitFrames/Libs/oUF/elements/tags.lua:575",
			script = function() sharedCalls = sharedCalls + 1 end })
		frames[#frames + 1] = Listener({ script = Refuse })
		frames[#frames + 1] = Listener({ forbidden = true, script = Refuse })
		frames[#frames + 1] = Listener({ location = "Interface/AddOns/UnitFrames/Units/Style.lua:1", unit = "player", script = Refuse })
		return unpack(frames)
	end

	local function Tick(count, elapsed)
		for _ = 1, count do
			local tick = UF.Perf.driver and UF.Perf.driver:GetScript("OnUpdate")
			if not tick then return end
			tick(UF.Perf.driver, elapsed or 0.05)
		end
	end

	local function TickTo(stage)
		for _ = 1, 200 do
			if not UF.Perf.fight or UF.Perf.fight.stage == stage then return end
			Tick(1)
		end
		error("the fight never came to " .. stage)
	end

	-- Every finished frame of the measured addons takes this long.
	local function SetFrameTime(ms)
		Mock.profilerMetrics.UnitFrames = { [Enum.AddOnProfilerMetric.LastTime] = ms }
	end

	local function Printed(text)
		for _, line in ipairs(messages) do if line:find(text, 1, true) then return line end end
	end

	local function Load(saved)
		UF, CG = Helpers.WithPerf(Helpers.LoadClickGrid(false, saved))
		messages, received, sharedCalls, collector = {}, {}, 0, {}
		realPrint = UF.Print
		UF.Print = function(_, ...)
			local words = {}
			for index = 1, select("#", ...) do words[index] = tostring(select(index, ...)) end
			messages[#messages + 1] = table.concat(words, " ")
		end
		Mock.profilerEnabled = true
		_G.GetFramesRegisteredForEvent = RegisteredFrames
		_G.collectgarbage = function(option, ...)
			if option == "count" then return realCollect(option, ...) end
			collector[#collector + 1] = option
			return 0
		end
		-- One call costs 0.001 ms and 10 bytes per event sent.
		C_AddOnProfiler.MeasureCall = function(fn, fight, event, first, count)
			fn(fight, event, first, count)
			return { elapsedMilliseconds = count / 1000, allocatedBytes = count * 10, deallocatedBytes = 0, events = {} }
		end
	end

	before_each(function()
		realCollect = collectgarbage
		Load()
	end)

	after_each(function()
		_G.collectgarbage = realCollect
		-- Not in the API snapshot: other specs must not see it.
		_G.GetFramesRegisteredForEvent = nil
	end)

	local function AssertPanelBack()
		assert.is_nil(UF.Perf.fight)
		assert.is_nil(UF.Perf.driver:GetScript("OnUpdate"))
		assert.is_nil(UF.Perf.driver:GetScript("OnEvent"))
		assert.equals(1, CG:Roster().count)
		assert.is_false(CG:Roster().raid)
		assert.equals(1, CG.roster.count)
		assert.is_not_nil(CG.panel.__state.drivers.roster:find("solo", 1, true))
		assert.equals("custom [@raid1,exists] hide; show", CG.headers.party.visibility)
		for group = 1, 8 do
			local header = CG.headers["group" .. group]
			assert.equals("custom [@raid1,exists] show; hide", header.visibility)
			assert.is_nil(header:GetAttribute("_ignore"))
			for index = 1, 5 do
				local cell = header:GetAttribute("child" .. index)
				assert.is_nil(cell:GetAttribute("unit"))
				assert.is_false(cell:IsShown())
			end
		end
	end

	it("gives each cell its own spelling of the player token", function()
		local seen = {}
		for index = 1, 40 do
			local token = UF.Perf.RaidFightToken(index)
			assert.equals("player", token:lower())
			assert.is_true(token ~= "player")
			assert.is_nil(seen[token])
			seen[token] = true
		end
	end)

	it("shows forty real raid cells on the player and no preview", function()
		UF.Perf:Command("raidfight 10")
		TickTo("settle")
		local fight = UF.Perf.fight
		assert.equals(40, #fight.cells)
		assert.equals(8, #fight.headers)
		assert.is_nil(next(CG.previews))
		for index, cell in ipairs(fight.cells) do
			assert.equals(fight.tokens[index], cell:GetAttribute("unit"))
			assert.equals("member", CG:GetGridButton(cell.Member).kind)
			assert.is_true(cell.Member:IsVisible())
		end
		assert.equals("custom hide", CG.headers.party.visibility)
		assert.equals("raid", CG.panel.__state.drivers.roster)
	end)

	it("builds the flat grid, and leaves the tank section out of the fight", function()
		Load({ settings = { panel = { mode = "flat", tanks = true } } })
		UF.Perf:Command("raidfight 10")
		TickTo("settle")
		assert.is_not_nil(CG.headers.tanks)
		assert.is_true(CG.raidReady)
		assert.same({ CG.headers.raid }, UF.Perf.fight.headers)
		assert.equals(40, #UF.Perf.fight.cells)
	end)

	it("sends the same number of events at any frame rate, evenly to all cells", function()
		for _, elapsed in ipairs({ 0.05, 0.013 }) do
			UF.Perf:Command("raidfight 10")
			TickTo("fight")
			received, sharedCalls = {}, 0
			Tick(1000, elapsed)
			local report = UF.Perf:Saved().raidFights[1]
			assert.equals("completed", report.status)
			local total = 0
			for index, event in ipairs(UF.Perf.RAID_FIGHT_EVENTS) do
				local expected = event.perSecond * 10
				assert.equals(expected, report.events[index].calls, event.name)
				total = total + expected
				local least, most, sum = math.huge, 0, 0
				for cell = 1, 40 do
					local count = received[event.name][cell] or 0
					least, most, sum = math.min(least, count), math.max(most, count), sum + count
				end
				assert.equals(expected, sum, event.name)
				assert.is_true(most - least <= 1, event.name)
			end
			assert.equals(total, sharedCalls)
		end
	end)

	it("adds the handlers' time and memory when they are booked on this addon", function()
		UF.Perf:Command("raidfight 10")
		TickTo("fight")
		SetFrameTime(2)
		Tick(1000)
		local report = UF.Perf:Saved().raidFights[1]
		assert.is_true(math.abs(report.duration - 10) < 0.06)
		assert.is_true(report.frames >= 200 and report.frames <= 201)
		-- 537 events per second at 0.001 ms and 10 bytes each.
		assert.is_true(math.abs(report.ms - (2 * report.frames + 5.37)) < 1e-6)
		assert.is_true(math.abs(report.bytes - 53700) < 1e-6)
		assert.is_true(report.longestFrameMS > 2 and report.longestFrameMS < 2.1)
	end)

	it("does not count the handlers twice when the profiler books them on UnitFrames", function()
		UF.Perf:Command("raidfight 10")
		TickTo("calibrate")
		local memory = 0
		local measure = C_AddOnProfiler.MeasureCall
		C_AddOnProfiler.MeasureCall = function(...)
			local result = measure(...)
			SetFrameTime(result.elapsedMilliseconds)
			memory = memory + result.allocatedBytes / 1024
			Mock.addonMemory.UnitFrames = memory
			return result
		end
		TickTo("fight")
		assert.is_false(UF.Perf.fight.addTime)
		assert.is_false(UF.Perf.fight.addMemory)
		SetFrameTime(2)
		C_AddOnProfiler.MeasureCall = measure
		Mock.addonMemory.UnitFrames = memory + 100
		Tick(1000)
		local report = UF.Perf:Saved().raidFights[1]
		assert.is_true(math.abs(report.ms - 2 * report.frames) < 1e-6)
		assert.equals(2, report.longestFrameMS)
		assert.is_true(math.abs(report.bytes - 100 * 1024) < 1e-3)
	end)

	it("reports, saves and offers the result as text, then compares the next run", function()
		UF.Perf:Command("raidfight 10")
		TickTo("fight")
		-- The real one also writes the text copy.
		UF.Print = realPrint
		SetFrameTime(1)
		Tick(1000)
		local text = table.concat(UF.Perf:Saved().perfText["raid fight"].lines, "\n")
		assert.is_not_nil(text:find("raid fight completed", 1, true))
		assert.is_not_nil(text:find("40 cells (subgroups)", 1, true))
		assert.is_not_nil(text:find("CPU: %d+%.%d%d ms per second; average frame %d+%.%d+ ms; longest frame %d+%.%d+ ms"))
		assert.is_not_nil(text:find("memory: %d+%.%d KB per second"))
		assert.is_not_nil(text:find("UNIT_AURA: 2150 calls (215 per second), 2.15 ms, 0.0010 ms per call, 21.0 KB, 1 shared listeners", 1, true))
		assert.is_not_nil(text:find("in 40 aura containers", 1, true))
		assert.is_nil(text:find("previous run", 1, true))
		UF.Perf:ShowText()
		assert.is_not_nil(UF.Perf.textFrame.report:find("raid fight completed", 1, true))

		UF.Perf:Command("raidfight 10")
		Tick(1000)
		local runs = UF.Perf:Saved().raidFights
		assert.equals(2, #runs)
		assert.equals(runs[2].ms / runs[2].duration, runs[1].previous.msPerSecond)
		text = table.concat(UF.Perf:Saved().perfText["raid fight"].lines, "\n")
		assert.is_not_nil(text:find("previous run", 1, true))
	end)

	it("puts the panel back after a complete run", function()
		UF.Perf:Command("raidfight 10")
		Tick(1000)
		assert.equals("completed", UF.Perf:Saved().raidFights[1].status)
		AssertPanelBack()
		assert.equals("restart", collector[#collector])
	end)

	it("puts the panel and the collector back after a cancelled run, and saves no result", function()
		for _, stage in ipairs({ "settle", "calm", "fight" }) do
			UF.Perf:Command("raidfight 10")
			TickTo(stage)
			Tick(1)
			UF.Perf:Command("cancel")
			AssertPanelBack()
			assert.is_not_nil(Printed("raid fight cancelled"))
			assert.is_nil(UF.Perf:Saved().raidFights)
			if stage ~= "settle" then assert.equals("restart", collector[#collector]) end
		end
	end)

	it("ends when combat starts, the group changes or a setting changes", function()
		local ends = {
			PLAYER_REGEN_DISABLED = function() Mock.FireEvent("PLAYER_REGEN_DISABLED") end,
			GROUP_ROSTER_UPDATE = function() Mock.FireEvent("GROUP_ROSTER_UPDATE") end,
			["configuration changed"] = function() UF.Config:SetUnitValue("player", "width", UF.Config:GetUnitConfig("player").width == 310 and 311 or 310) end,
		}
		for reason, trigger in pairs(ends) do
			messages = {}
			UF.Perf:Command("raidfight 10")
			TickTo("fight")
			trigger()
			AssertPanelBack()
			assert.is_not_nil(Printed("raid fight cancelled " .. reason))
		end
	end)

	it("waits for the end of combat to put the cells back when they are locked", function()
		UF.Perf:Command("raidfight 10")
		TickTo("fight")
		local cell = UF.Perf.fight.cells[1]
		Mock.inCombat = true
		Tick(1)
		assert.is_nil(UF.Perf.fight)
		assert.equals("restart", collector[#collector])
		assert.is_not_nil(cell:GetAttribute("unit"))
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		AssertPanelBack()
	end)

	it("puts the panel back when a handler fails", function()
		UF.Perf:Command("raidfight 10")
		TickTo("fight")
		C_AddOnProfiler.MeasureCall = function() error("handler failed") end
		Tick(1)
		AssertPanelBack()
		assert.equals("restart", collector[#collector])
		assert.is_not_nil(Printed("handler failed"))
		assert.is_nil(UF.Perf:Saved().raidFights)
	end)

	it("fails instead of measuring fewer cells", function()
		UF.Perf:Command("raidfight 10")
		TickTo("settle")
		UF.Perf.fight.cells[7]:SetAttribute("unit", nil)
		Tick(200)
		assert.is_not_nil(Printed("39 of 40 cells show the player"))
		AssertPanelBack()
	end)

	it("refuses a group, combat, a bad duration and a second observation", function()
		local function Refused(command)
			UF.Perf:Command(command or "raidfight")
			assert.is_nil(UF.Perf.fight)
		end
		Refused("raidfight 5")
		Refused("raidfight 10.5")
		Refused("raidfight long")
		Mock.inParty = true
		Refused()
		Mock.inParty = false
		Mock.inCombat = true
		Refused()
		Mock.inCombat = false
		Mock.profilerEnabled = false
		Refused()
		Mock.profilerEnabled = true
		UF.Perf:Watch(10)
		Refused()
		UF.Perf:Cancel()
		UF.Perf:Command("raidfight")
		local fight = UF.Perf.fight
		assert.equals(30, fight.report.seconds)
		UF.Perf:StartSuite()
		assert.is_nil(UF.Perf.suite)
		assert.equals(fight, UF.Perf.fight)
		UF.Perf:Cancel()
	end)
end)
