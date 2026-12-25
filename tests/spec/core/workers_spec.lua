local Workers = dofile("tests/workers.lua")

describe("Test workers", function()
	local printed
	local function Arguments(list, env)
		printed = nil
		env = env or {}
		env.print = function(text) printed = text end
		env.answers = env.answers or function() return true end
		return table.concat(Workers.Arguments(list, env), " ")
	end
	local function Down() return false end

	it("offloads to arch when it answers, with one worker here", function()
		assert.equals("units/ --remote arch:16 -j 1", Arguments({ "units/" }))
		assert.equals("--times --remote arch:16 -j 1", Arguments({ "--times", "-j" }))
		assert.equals("--remote arch:16 -j 3", Arguments({ "-j", "3" }))
	end)

	it("runs here with few workers when arch does not answer", function()
		assert.equals("units/ -j 2", Arguments({ "units/", "-j" }, { answers = Down }))
		assert.equals("arch does not answer: running here with 2 workers", printed)
		assert.equals("-j 1", Arguments({ "-j", "1" }, { answers = Down }))
	end)

	it("keeps an explicit remote, also an empty one, without asking arch", function()
		local function Fail() error("asked arch") end
		assert.equals("--remote nas:2 -j 2", Arguments({ "--remote", "nas:2" }, { answers = Fail }))
		assert.equals("-j 2", Arguments({}, { remote = "", answers = Fail }))
	end)

	it("changes nothing in CI and on arch", function()
		assert.equals("--times -j", Arguments({ "--times", "-j" }, { ci = "true" }))
		assert.equals("-j", Arguments({ "-j" }, { hostname = "arch" }))
	end)
end)
