local Helpers = require("helpers")

describe("Frame queue", function()
	local ns, driver
	before_each(function()
		ns = Helpers.LoadAddon(true)
		driver = ns.FrameQueue.driver
	end)

	local function RunFrame() driver:RunScript("OnUpdate", 0.016) end
	local function Owner() return CreateFrame("Frame", nil, UIParent) end

	it("runs once per owner and frame, then stops its OnUpdate", function()
		local runs = {}
		local queue = ns.FrameQueue:New(function(owner) runs[owner] = (runs[owner] or 0) + 1 end)
		local a, b = Owner(), Owner()
		assert.is_false(driver:IsShown())
		for _ = 1, 5 do queue:Add(a) end
		queue:Add(b)
		assert.is_nil(runs[a], "nothing runs before the rendered frame")
		assert.is_true(driver:IsShown())
		RunFrame()
		assert.equals(1, runs[a])
		assert.equals(1, runs[b])
		assert.is_false(driver:IsShown())
		queue:Add(a)
		RunFrame()
		assert.equals(2, runs[a])
		assert.equals(1, runs[b])
	end)

	it("skips removed and hidden owners", function()
		local runs = 0
		local queue = ns.FrameQueue:New(function() runs = runs + 1 end)
		local removed, hidden = Owner(), Owner()
		queue:Add(removed)
		queue:Add(hidden)
		queue:Remove(removed)
		hidden:Hide()
		RunFrame()
		hidden:Show()
		RunFrame()
		assert.equals(0, runs)
	end)

	it("keeps the other owners after an error", function()
		local runs, failed = 0, false
		local queue = ns.FrameQueue:New(function()
			if not failed then
				failed = true
				error("broken update")
			end
			runs = runs + 1
		end)
		queue:Add(Owner())
		queue:Add(Owner())
		assert.has_error(RunFrame)
		assert.is_true(driver:IsShown(), "the next frame goes on")
		RunFrame()
		assert.equals(1, runs)
		assert.is_false(driver:IsShown())
	end)
end)
