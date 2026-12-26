local Helpers = require("helpers")
local Mock = Helpers.Mock

local TICK = 1 / 60

describe("Member target turns", function()
	it("takes every member target off oUF's shared timer", function()
		local UF, CG = Helpers.LoadClickGrid()
		Helpers.JoinRaid({ 1 })
		local targets = 0
		for _, frame in ipairs(CG.frames) do
			if CG:GetGridButton(frame).kind == "target" then
				targets = targets + 1
				assert.equals(math.huge, UF.oUF.eventless[frame])
			end
		end
		assert.is_true(targets >= 40)
		assert.is_true(UF.PollTurns.driver:IsShown())
	end)

	describe("with polled frames", function()
		local driver, turns, updated

		local function AddFrames(count)
			local frames = {}
			for index = 1, count do
				local frame = Mock.NewObject("Button", UIParent)
				frame.UpdateAllElements = function(_, event)
					assert.equals("OnUpdate", event)
					updated[#updated + 1] = index
				end
				frames[index] = frame
				turns:Add(frame)
			end
			return frames
		end

		-- One rendered frame; returns how many frames it updated.
		local function Tick(seconds)
			local before = #updated
			driver:RunScript("OnUpdate", seconds or TICK)
			return #updated - before
		end

		before_each(function()
			turns = Helpers.LoadAddon(true, true).PollTurns
			driver, updated = turns.driver, {}
		end)

		it("does nothing until a frame is added", function()
			assert.is_false(driver:IsShown())
			AddFrames(1)
			assert.is_true(driver:IsShown())
		end)

		it("spreads a raid's 40 targets over the round", function()
			AddFrames(40)
			Tick(turns.ROUND_SECONDS) -- starts the first round
			for _ = 1, 31 do assert.is_true(Tick() <= 2) end
			local expected = {}
			for index = 1, 40 do expected[index] = index end
			assert.same(expected, updated)
		end)

		it("updates each target again in the next round", function()
			AddFrames(5)
			Tick(turns.ROUND_SECONDS)
			for _ = 1, 58 do assert.is_true(Tick() <= 1) end
			assert.same({ 1, 2, 3, 4, 5, 1, 2, 3, 4, 5 }, updated)
		end)

		it("never updates all of them in one frame, not even after a hitch", function()
			for _, count in ipairs({ 2, 5, 40 }) do
				turns = Helpers.LoadAddon(true, true).PollTurns
				driver, updated = turns.driver, {}
				AddFrames(count)
				Tick(turns.ROUND_SECONDS)
				assert.equals(math.ceil(count / 4), Tick(5), count .. " frames")
			end
		end)

		it("gives hidden frames no turn", function()
			local frames = AddFrames(4)
			frames[2]:Hide()
			Tick(turns.ROUND_SECONDS)
			frames[3]:Hide()
			for _ = 1, 31 do Tick() end
			assert.same({ 1, 4 }, updated)
		end)
	end)
end)
