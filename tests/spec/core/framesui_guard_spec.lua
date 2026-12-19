local Helpers = require("helpers")
local Mock = Helpers.Mock

local function Messages()
	local lines = {}
	for _, message in ipairs(Mock.messages) do lines[#lines + 1] = table.concat(message, " ") end
	return table.concat(lines, "\n")
end

-- A deep copy, to see that the guard writes no setting.
local function Copy(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, item in pairs(value) do copy[key] = Copy(item) end
	return copy
end

-- The core with the FramesUI copy changed before Initialized, as when another
-- addon's copy won: change(FUI) edits the library table LibStub returns.
local function LoadWith(change)
	local ns = Helpers.LoadAddon(false)
	local FUI = LibStub("FramesUI-1.0")
	if change then change(FUI) end
	LibStub("LibSharedMedia-3.0"):Register("border", "FramesUI", "Interface\\FramesUI\\Border")
	Mock.FireEvent("ADDON_LOADED", "UnitFrames")
	return ns, FUI
end

local function EdgeFile(ns, border)
	local Backdrop = ns.Components.Backdrop
	local frame = CreateFrame("Frame", nil, nil, "BackdropTemplate")
	local cfg = ns.Schema.Resolve(Backdrop.schema, { border = border }, ns.Config:GetTheme())
	Backdrop.ApplyTo(frame, cfg)
	return frame.backdropInfo.edgeFile
end

-- MagicMap's older copy, loaded first with the same MINOR.
local function Losing(FUI)
	FUI.New = nil
	FUI.mediaPath = "Interface\\AddOns\\MagicMap\\Libs\\FramesUI\\Art\\"
end

describe("Core FramesUI guard #framesui", function()
	it("creates the core context from a copy that has what it needs", function()
		local ns, FUI = LoadWith()
		assert.is_true(ns.UI.ready)
		assert.equals(FUI, ns.UI.lib)
		assert.equals("UnitFrames", ns.UI.context.name)
		-- FramesUI draws its own edge: the backdrop never takes LSM's fallback.
		assert.is_nil(EdgeFile(ns, "FramesUI"))
		assert.is_nil(Messages():find("FramesUI", 1, true))
	end)

	it("refuses a losing copy with one chat line, a log entry and the legacy border", function()
		local ns = LoadWith(Losing)
		assert.is_false(ns.UI.ready)
		assert.is_nil(ns.UI.context)
		local lines = 0
		for _, message in ipairs(Mock.messages) do
			if table.concat(message, " "):find("FramesUI", 1, true) then lines = lines + 1 end
		end
		assert.equals(1, lines)
		assert.is_not_nil(Messages():find("MagicMap\\Libs\\FramesUI", 1, true))
		local errors = UnitFramesLogs.errors
		assert.equals("FramesUI", errors[#errors].context)
		assert.is_not_nil(errors[#errors].message:find("MagicMap\\Libs\\FramesUI: it has no New", 1, true))
		assert.equals(ns.Media:Fetch("border", "Blizzard Tooltip"), EdgeFile(ns, "FramesUI"))
	end)

	it("refuses a copy older than the required MINOR", function()
		local ns = LoadWith(function(FUI) FUI.MINOR = 1 end)
		assert.is_false(ns.UI.ready)
		assert.is_not_nil(UnitFramesLogs.errors[1].message:find("older than", 1, true))
	end)

	it("writes no setting when it refuses a copy", function()
		local ns = LoadWith(Losing)
		local before = Copy(UnitFramesDB)
		ns.UI:Check()
		assert.same(before, UnitFramesDB)
	end)

	it("logs and counts FramesUI combat deferrals, keeping an earlier handler", function()
		local earlier = {}
		local ns, FUI = LoadWith(function(FUI)
			FUI.OnDeferred = function(context, reason) earlier[#earlier + 1] = reason end
		end)
		ns.UI:Check()
		ns.Perf.counters = {}
		FUI.OnDeferred(ns.UI.context, "theme")
		assert.equals(1, ns.Perf.counters.fuiDeferred)
		assert.same({ "theme" }, earlier)
		local general = UnitFramesLogs.general
		assert.equals("FramesUI", general[#general].context)
		assert.is_not_nil(general[#general].message:find("UnitFrames deferred a theme refresh", 1, true))
	end)
end)
