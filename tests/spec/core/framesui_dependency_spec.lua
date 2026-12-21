local Helpers = require("helpers")
local Mock = Helpers.Mock

local ADDONS = { "UnitFrames", "UnitFrames_Workbench", "UnitFrames_ClickGrid", "UnitFrames_Onboarding" }

local function TocLines(addon)
	local lines = {}
	for line in io.lines(addon .. "/" .. addon .. ".toc") do
		lines[#lines + 1] = line:gsub("\r$", "")
	end
	return lines
end

-- The non-comment lines of .framesui-version, without their comments.
local function PinLines()
	local lines = {}
	for line in io.lines(".framesui-version") do
		line = line:gsub("%s*#.*$", "")
		if line:match("%S") then lines[#lines + 1] = line end
	end
	return lines
end

describe("FramesUI addon dependency #framesui", function()
	it("pins one FramesUI commit fetched into .framesui", function()
		local lines = PinLines()
		assert.equals(1, #lines)
		assert.is_not_nil(lines[1]:match("^%x+$"))
		assert.is_not_nil(io.open(Helpers.FRAMESUI_TOC))
		assert.is_not_nil(io.open(Helpers.WIDGETS_TOC))
	end)

	it("is a dependency of the core, which loads no FramesUI file", function()
		local depends
		for _, line in ipairs(TocLines("UnitFrames")) do
			if line:match("^## Dependencies:") then depends = line end
		end
		assert.is_not_nil(depends and depends:find("FramesUI", 1, true))
		for _, addon in ipairs(ADDONS) do
			assert.is_nil(io.open(addon .. "/Libs/FramesUI/lib.xml"), addon .. " has its own FramesUI copy")
			for _, line in ipairs(TocLines(addon)) do
				if not line:match("^#") then
					assert.is_nil(line:find("FramesUI", 1, true), addon .. ".toc loads " .. line)
				end
			end
		end
	end)

	it("needs at least the pinned MINOR", function()
		local ns = Helpers.LoadAddon(true)
		assert.equals(Helpers.FramesUIMinor(), ns.UI.REQUIRED_MINOR)
		assert.equals(Helpers.FramesUIMinor(), LibStub("FramesUI-1.0").MINOR)
		assert.is_true(ns.UI.ready)
	end)

	-- An existing install: a fresh one opens Getting started, a window.
	it("leaves FramesUI_Widgets unloaded at login with frames and ClickGrid", function()
		local _, CG = Helpers.LoadClickGrid(false, {})
		CG.Config:Set("panel.hideBlizzardFrames", true)
		Mock.FireEvent("PLAYER_ENTERING_WORLD", true, false)
		Mock.RunTimers()
		assert.is_false(Helpers.WidgetsLoaded())
	end)

	it("loads FramesUI_Widgets when /uf check opens its window", function()
		local ns = Helpers.LoadAddon(true, true)
		Mock.FireEvent("PLAYER_ENTERING_WORLD", true, false)
		assert.is_false(Helpers.WidgetsLoaded())
		SlashCmdList.UNITFRAMES("check")
		assert.is_true(Helpers.WidgetsLoaded())
		assert.is_true(ns.InGameCheck.window:IsShown())
	end)
end)
