local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("In-game check #check", function()
	local UF, check, saved, reloads

	local function Tick(count)
		for _ = 1, count do
			local driver = UF.Perf.driver
			local tick = driver and driver:GetScript("OnUpdate")
			if tick then tick(driver, 0.1) end
		end
	end

	local function Click(name)
		check.window[name]:GetFrame():Click()
	end

	before_each(function()
		local _
		UF, _, _ = Helpers.LoadClickGrid(true)
		check, saved = UF.InGameCheck, UF.Perf:Saved()
		Mock.profilerEnabled = true
		UF.Print = function() end
		UF.Units.Refresh = function() end
		local calls = 0
		C_AddOnProfiler.MeasureCall = function(fn)
			calls = calls + 1
			fn()
			return { elapsedMilliseconds = calls, allocatedBytes = 0, deallocatedBytes = 0, events = {} }
		end
		reloads = 0
		ReloadUI = function() reloads = reloads + 1 end
	end)

	it("walks every step, keeps each raid40 run apart and saves the answers", function()
		SlashCmdList.UNITFRAMES("check")
		local state = saved.inGameCheck
		assert.equals(1, state.step)
		assert.is_true(check.window:IsShown())
		assert.is_false(check.window.ok:GetFrame():IsShown(), "a measured step has no answer buttons")

		-- Startup: armed, the click reloads, and the next load goes on.
		Click("start")
		assert.equals(1, reloads)
		assert.is_true(UF.Config.db.global.measureStartup)
		check:Resume()
		assert.equals(2, state.step)
		assert.is_not_nil(state.lines[1]:find("Startup cost: measured", 1, true))

		Click("start")
		assert.equals(3, state.step)
		assert.is_not_nil(state.runs.snapshot.text.snapshot)

		-- Two raid40 runs: the border style is set for each and comes back.
		UF.Config:SetThemeValue("borderTexture", "UnitFrames Pixel")
		Click("start")
		assert.equals(UF.UI.LEGACY_BORDER, UF.Config:GetTheme().borderTexture)
		assert.is_true(state.running)
		assert.is_false(check.window.start:GetFrame():IsShown(), "no second start while it runs")
		Tick(60)
		assert.equals(4, state.step)
		local first = state.runs["raid40-legacy"]
		assert.equals("completed", first.suite.status)
		assert.is_not_nil(first.text["measure auras"])
		Click("start")
		assert.equals(UF.UI.BORDER, UF.Config:GetTheme().borderTexture)
		Tick(60)
		assert.equals(5, state.step)
		assert.equals("UnitFrames Pixel", UF.Config:GetTheme().borderTexture)
		local second = state.runs["raid40-framesui"]
		assert.is_true(second.suite.timestamp >= first.suite.timestamp)
		assert.is_true(first.text["measure auras"] ~= second.text["measure auras"], "each run keeps its own copy")
		-- The aura measure follows the style: only the FramesUI run builds compact borders.
		local function Count(run, name)
			return run.measurements["measure auras"].counters[name] or 0
		end
		assert.equals(0, Count(first, "auraCompactBorder"))
		assert.is_true(Count(second, "auraCompactBorder") > 0)
		-- The card hides the report box that each step opens.
		Mock.RunTimers()
		assert.is_true(UF.Perf.textFrame == nil or not UF.Perf.textFrame:IsShown())

		-- By-eye steps: OK, Problem with its note, Skip; also in combat.
		assert.is_true(check.window.ok:GetFrame():IsShown())
		Click("ok")
		Mock.inCombat = true
		check.window.note:SetText("halo stays grey")
		Click("problem")
		Mock.inCombat = false
		for _ = state.step, #check.STEPS do Click("skip") end
		assert.is_true(state.done)
		assert.is_not_nil(state.lines[5]:find("Profile border: ok", 1, true))
		assert.is_not_nil(state.lines[6]:find("Threat glow: problem: halo stays grey", 1, true))
		local text = saved.perfText["in-game check"]
		assert.is_not_nil(text)
		assert.equals(#check.STEPS + 2, #text.lines)
		assert.is_false(check.window:IsShown())
		-- Players' loads parse UnitFramesDB: the reports live in UnitFramesPerfDB.
		assert.equals(UnitFramesPerfDB, saved)
		local global = UF.Config.db.global
		for _, key in ipairs({ "perfMeasurements", "perfSuiteReport", "perfSuiteBaselineReport", "perfText", "inGameCheck" }) do
			assert.is_nil(global[key], key)
		end
		assert.is_nil(global.inGameCheckOpen)
	end)

	it("puts an unset border style back to the default after the runs", function()
		SlashCmdList.UNITFRAMES("check")
		saved.inGameCheck.step = 3
		Click("start")
		Tick(60)
		Click("start")
		Tick(60)
		assert.equals(5, saved.inGameCheck.step)
		-- AceDB drops a value equal to its default when it saves.
		assert.equals(UF.Config:GetThemeDefaults().borderTexture, UF.Config:GetTheme().borderTexture)
	end)

	it("resumes where it stopped and starts over on reset", function()
		SlashCmdList.UNITFRAMES("check")
		Click("start")
		check:Resume()
		check.window:Hide()
		SlashCmdList.UNITFRAMES("check")
		assert.equals(2, saved.inGameCheck.step)
		assert.is_true(check.window:IsShown())
		SlashCmdList.UNITFRAMES("check reset")
		assert.equals(1, saved.inGameCheck.step)
		assert.same({}, saved.inGameCheck.lines)
	end)

	it("goes on after a load only while a check is open, and reads the perf file only then", function()
		local loads = {}
		local function Load(open)
			local perf = { inGameCheck = { step = 2, lines = {}, runs = {}, started = 0 } }
			UF = Helpers.LoadAddon(false, false, { global = { inGameCheckOpen = open } }, nil, perf)
			Helpers.StubLoadAddOn(function(name) loads[#loads + 1] = name; return true end)
			Mock.FireEvent("ADDON_LOADED", "UnitFrames")
			Mock.FireEvent("PLAYER_ENTERING_WORLD")
			Mock.RunTimers()
		end
		Load(nil)
		assert.same({}, loads)
		assert.is_nil(UF.InGameCheck.window)
		Load(true)
		assert.same({ "UnitFrames_Perf" }, loads)
		assert.is_true(UF.InGameCheck.window:IsShown())
	end)

	it("moves the reports older builds kept in UnitFramesDB and goes on with their check", function()
		local legacy = { step = 2, lines = {}, runs = {}, started = 0 }
		UF = Helpers.LoadAddon(true, false, { global = { inGameCheck = legacy, perfText = { snapshot = { lines = {} } },
			perfSuiteReport = { status = "completed" }, minimap = { hide = true } } })
		local global = UF.Config.db.global
		assert.equals(legacy, UnitFramesPerfDB.inGameCheck)
		assert.equals("completed", UnitFramesPerfDB.perfSuiteReport.status)
		assert.is_not_nil(UnitFramesPerfDB.perfText.snapshot)
		assert.is_nil(global.inGameCheck)
		assert.is_nil(global.perfText)
		assert.is_nil(global.perfSuiteReport)
		assert.is_true(global.minimap.hide)
		assert.is_true(global.inGameCheckOpen)
	end)

	it("keeps reports for the session and says so when UnitFrames_Perf is missing", function()
		UF = Helpers.LoadAddon(true, true)
		Helpers.StubLoadAddOn(function() return false, "MISSING" end)
		UnitFramesPerfDB = nil
		local printed = {}
		UF.Print = function(_, message) printed[#printed + 1] = message end
		SlashCmdList.UNITFRAMES("perf")
		assert.is_nil(UnitFramesPerfDB)
		assert.is_not_nil(UF.Perf:Saved().perfText.snapshot)
		assert.is_not_nil(printed[1]:find("UnitFrames_Perf is not available (MISSING)", 1, true))
		assert.is_nil(UF.Config.db.global.perfText)
	end)

	it("refuses to start a measured step in combat and keeps its place when the suite cannot start", function()
		SlashCmdList.UNITFRAMES("check")
		saved.inGameCheck.step = 3
		Mock.inCombat = true
		check:Start()
		assert.is_nil(saved.inGameCheck.running)
		Mock.inCombat = false
		Mock.profilerEnabled = false
		check:Start()
		assert.equals(3, saved.inGameCheck.step)
		assert.is_nil(saved.inGameCheck.running)
		assert.is_nil(UF.Perf.onSuiteFinished)
	end)
end)
