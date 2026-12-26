local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("Slash command help", function()
	local ns, messages
	before_each(function()
		ns = Helpers.LoadAddon()
		messages = {}
		ns.Print = function(_, ...) messages[#messages + 1] = { ... } end
	end)

	it("announces the version in green once after its own initialization", function()
		Mock.FireEvent("ADDON_LOADED", "OtherAddon")
		assert.equals(0, #messages)
		Mock.FireEvent("ADDON_LOADED", "UnitFrames")
		assert.same({ { "|cff00ff00" .. ns.version .. "|r loaded. Use /uf for a list of commands." } }, messages)
		Mock.FireEvent("ADDON_LOADED", "UnitFrames_Workbench")
		Mock.FireEvent("ADDON_LOADED", "UnitFrames")
		assert.equals(1, #messages)
	end)

	it("captures client chat across initialized addon loads", function()
		local initialized = Helpers.LoadAddon(true)
		assert.same({ {
			"|cff4fa3ffUnitFrames|r:",
			"|cff00ff00" .. initialized.version .. "|r loaded. Use /uf for a list of commands.",
		} }, Mock.messages)
		initialized:Print("test message", 42)
		assert.same({ "|cff4fa3ffUnitFrames|r:", "test message", 42 }, Mock.messages[2])
		Helpers.LoadAddon()
		assert.same({}, Mock.messages)
	end)

	it("shows the same concise help for /uf, /uf help and unknown commands", function()
		SlashCmdList.UNITFRAMES("")
		local help = messages
		assert.same({
			{ "version", ns.version },
			{ "/uf help - show this list of commands" },
			{ "/uf wb - open settings and previews" },
			{ "/uf welcome - walk through presets and the first setup again" },
			{ "/uf unhide - show the spell again that you hid last with Shift + left-click on its icon" },
			{ "/uf minimap - show or hide the minimap icon" },
			{ "/uf logs [clear] - show or clear saved diagnostic entries" },
			{ "/uf dots [reset] - toggle DoT tracking with its trace in chat, or forget learned tick sizes" },
			{ "/uf perf help - show developer performance commands" },
			{ "/uf check [reset] - walk through the in-game checks and save the results" },
		}, help)
		for _, command in ipairs({ "  HELP  ", "unknown" }) do
			messages = {}
			SlashCmdList.UNITFRAMES(command)
			assert.same(help, messages)
		end
		assert.is_nil(ns.Workbench)
	end)

	it("lists the development commands only in development copies", function()
		ns = Helpers.LoadAddon(false, false, nil, nil, nil, function()
			local read = C_AddOns.GetAddOnMetadata
			C_AddOns.GetAddOnMetadata = function(name, field)
				if field == "X-Build-Channel" then return "release" end
				return read(name, field)
			end
		end)
		messages = {}
		ns.Print = function(_, ...) messages[#messages + 1] = { ... } end
		SlashCmdList.UNITFRAMES("help")
		assert.equals(8, #messages)
		for _, message in ipairs(messages) do assert.is_nil(message[1]:find("/uf perf", 1, true) or message[1]:find("/uf check", 1, true)) end
	end)

	it("shows performance subcommands only through perf help without measuring", function()
		ns.Config:Initialize()
		assert.is_true(ns.Perf:Load())
		ns.Perf.Snapshot = function() error("help must not snapshot") end
		ns.Perf.Measure = function() error("help must not measure") end
		ns.Perf.MeasureEdit = function() error("help must not edit settings") end
		ns.Perf.StartSuite = function() error("help must not start a suite") end
		SlashCmdList.UNITFRAMES("perf help")
		assert.equals(14, #messages)
		assert.is_not_nil(messages[1][1]:find("=|r performance help |c", 1, true))
		table.remove(messages, 1)
		assert.equals("/uf perf - performance snapshot", messages[1][1])
		assert.equals("/uf perf edit <operation> - measure a ClickGrid settings edit, then restore its overrides", messages[6][1])
		assert.equals("/uf perf startup - measure startup and cold preview creation after the next /reload", messages[7][1])
		assert.equals("/uf perf suite baseline - run the out-of-combat baseline suite", messages[8][1])
		assert.equals("/uf perf suite report - show the last saved suite report", messages[9][1])
		assert.equals("/uf perf suite save | saved - preserve or show a comparison baseline", messages[10][1])
		assert.equals("/uf perf capture - run the baseline, detailed refresh reports and ClickGrid edit probes together", messages[11][1])
		assert.equals("/uf perf raid40 - the migration baseline: a 40-member preview, the saved suite and detailed reports", messages[12][1])
		assert.equals("/uf perf raidfight [seconds] - a fake 40-player fight on the real raid cells, solo and out of combat", messages[13][1])
		assert.is_nil(ns.Workbench)
	end)
end)
