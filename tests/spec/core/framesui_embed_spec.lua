local Helpers = require("helpers")

local companions = { "UnitFrames_Workbench", "UnitFrames_ClickGrid", "UnitFrames_Onboarding" }

-- The MINOR of the core's pinned copy, read from its source.
local function CoreMinor()
	local file = assert(io.open("UnitFrames/Libs/FramesUI/Core/Init.lua"))
	local minor = tonumber(file:read("*a"):match('"FramesUI%-1%.0", (%d+)'))
	file:close()
	return minor
end

local function TocLines(addon)
	local lines = {}
	for line in io.lines(addon .. "/" .. addon .. ".toc") do
		lines[#lines + 1] = line:gsub("\r$", "")
	end
	return lines
end

local function IndexOf(lines, wanted)
	for i, line in ipairs(lines) do
		if line == wanted then return i end
	end
end

describe("One embedded FramesUI copy #framesui", function()
	it("is pinned to the core folder only", function()
		local folders = {}
		for line in io.lines(".framesui-version") do
			line = line:gsub("%s*#.*$", "")
			if line:match("%S") then folders[#folders + 1] = line end
		end
		assert.equals(2, #folders)
		assert.equals("UnitFrames/Libs/FramesUI", folders[2])
	end)

	it("loads from the core TOC right after LibStub", function()
		local lines = TocLines("UnitFrames")
		local libStub = IndexOf(lines, "Libs\\LibStub\\LibStub.lua")
		assert.is_not_nil(libStub)
		assert.equals(libStub + 1, IndexOf(lines, "Libs\\FramesUI\\lib.xml"))
	end)

	it("is not embedded or loaded by the companion addons", function()
		for _, addon in ipairs(companions) do
			assert.is_nil(io.open(addon .. "/Libs/FramesUI/lib.xml"), addon .. " has its own FramesUI copy")
			for _, line in ipairs(TocLines(addon)) do
				assert.is_nil(line:find("FramesUI", 1, true), addon .. ".toc loads " .. line)
			end
		end
	end)

	it("gives the companions the core's MINOR", function()
		Helpers.LoadClickGrid(true)
		Helpers.LoadToc("UnitFrames_Onboarding/UnitFrames_Onboarding.toc", "UnitFrames_Onboarding")
		assert.equals(CoreMinor(), LibStub("FramesUI-1.0").MINOR)
	end)
end)
