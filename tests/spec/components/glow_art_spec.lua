describe("Generated glow artwork #glow", function()
	local function Read(path)
		local file = assert(io.open(path, "rb"))
		local bytes = file:read("*a")
		file:close()
		return bytes
	end

	it("matches the generator: a 64x64 32-bit top-left TGA, clear inside and brightest at the inner edge", function()
		local output = os.tmpname()
		local chunk = assert(loadfile("scripts/generate-glow.lua"))
		setfenv(chunk, setmetatable({ arg = { output }, print = function() end }, { __index = _G }))
		chunk()
		local generated, committed = Read(output), Read("UnitFrames/Media/Glow.tga")
		os.remove(output)
		assert.equals(generated, committed, "regenerate with luajit scripts/generate-glow.lua")
		assert.equals(2, committed:byte(3))
		assert.equals(64, committed:byte(13) + committed:byte(14) * 256)
		assert.equals(64, committed:byte(15) + committed:byte(16) * 256)
		assert.equals(32, committed:byte(17))
		assert.equals(0x28, committed:byte(18))
		local function Alpha(x, y) return committed:byte(18 + (y * 64 + x) * 4 + 4) end
		assert.equals(0, Alpha(32, 32))
		assert.equals(0, Alpha(0, 0))
		assert.is_true(Alpha(30, 32) > 150)
		assert.is_true(Alpha(30, 32) > Alpha(20, 32) and Alpha(20, 32) > Alpha(10, 32))
		assert.is_true(Alpha(1, 32) < 5)
	end)

	it("matches the generator for glows under a frame: lit under its edge, clear further in, dimmer at rounded corners", function()
		for file, radius in pairs({ GlowFrame = 0, GlowFrameSoft = 12, GlowFrameRound = 24 }) do
			local output = os.tmpname()
			local chunk = assert(loadfile("scripts/generate-glow.lua"))
			setfenv(chunk, setmetatable({ arg = { output, tostring(radius), "8" }, print = function() end }, { __index = _G }))
			chunk()
			local generated, committed = Read(output), Read("UnitFrames/Media/" .. file .. ".tga")
			os.remove(output)
			assert.equals(generated, committed, "regenerate with luajit scripts/generate-glow.lua UnitFrames/Media/"
				.. file .. ".tga " .. radius .. " 8")
			local size = committed:byte(13) + committed:byte(14) * 256
			assert.equals(128, size, file)
			local function Alpha(x, y) return committed:byte(18 + (y * size + x) * 4 + 4) end
			local mid = size / 2
			-- The frame's edge is texel 31: full strength there, running on
			-- under it to the inset and gone a little further in.
			assert.is_true(Alpha(30, mid) > 180, file)
			assert.is_true(Alpha(34, mid) >= Alpha(30, mid), file)
			assert.equals(0, Alpha(44, mid), file)
			assert.equals(0, Alpha(mid, mid), file)
			assert.is_true(Alpha(30, mid) > Alpha(20, mid) and Alpha(20, mid) > Alpha(10, mid), file)
			assert.is_true(Alpha(1, mid) < 5, file)
			if radius > 0 then assert.is_true(Alpha(30, 30) < Alpha(30, mid), file) end
		end
	end)

	-- Slice margins of Glow.THREAT_SHAPES; each draws 12 texels past the frame.
	local THREAT = {
		ThreatSharp = { radius = 0, margin = 18 },
		ThreatSoft = { radius = 4, margin = 18 },
		ThreatRound = { radius = 9, margin = 24 },
	}
	-- The largest step between neighbours along a row before the corner's
	-- diagonal. The arc there turns less than 45 degrees from the edge, so a
	-- continuous falloff stays under it; the old baked art stepped by 35 and 48.
	local MAX_STEP = 22

	it("matches the generator for threat glows: a 12 texel quadratic falloff, brightest under the border", function()
		for file, shape in pairs(THREAT) do
			local output = os.tmpname()
			local chunk = assert(loadfile("scripts/generate-glow.lua"))
			setfenv(chunk, setmetatable({ arg = { output, "threat", tostring(shape.radius) }, print = function() end },
				{ __index = _G }))
			chunk()
			local generated, committed = Read(output), Read("UnitFrames/Media/" .. file .. ".tga")
			os.remove(output)
			assert.equals(generated, committed, "regenerate with luajit scripts/generate-glow.lua UnitFrames/Media/"
				.. file .. ".tga threat " .. shape.radius)
			assert.equals(64, committed:byte(13) + committed:byte(14) * 256, file)
			local function Alpha(x, y) return committed:byte(18 + (y * 64 + x) * 4 + 4) end
			-- Texels 0 to 11 lie outside the frame, 12 and 13 under its border.
			assert.equals(179, Alpha(32, 13), file)
			assert.equals(0, Alpha(32, 14), file)
			assert.equals(0, Alpha(32, 1), file)
			assert.is_true(Alpha(32, 2) > 0, file)
			for y = 2, 12 do assert.is_true(Alpha(32, y) < Alpha(32, y + 1), file) end
			assert.equals(0, Alpha(shape.margin, shape.margin), file)
		end
	end)

	it("runs the threat glow's edges into its corners without a step", function()
		for file, shape in pairs(THREAT) do
			local committed = Read("UnitFrames/Media/" .. file .. ".tga")
			local function Alpha(x, y) return committed:byte(18 + (y * 64 + x) * 4 + 4) end
			for y = 0, 63 do
				for x = 0, 63 do
					local alpha = Alpha(x, y)
					assert.equals(alpha, Alpha(63 - x, y), file)
					assert.equals(alpha, Alpha(x, 63 - y), file)
					assert.equals(alpha, Alpha(y, x), file)
				end
			end
			for y = 0, 13 do
				-- The stretched edge slice is uniform from the margin on.
				for x = shape.margin, 63 - shape.margin do
					assert.equals(Alpha(32, y), Alpha(x, y), file .. " row " .. y)
				end
				-- Towards the corner each row dims gradually, never by a step.
				for x = y, shape.margin - 1 do
					local step = Alpha(x + 1, y) - Alpha(x, y)
					assert.is_true(step >= 0 and step <= MAX_STEP,
						string.format("%s row %d: %d to %d at texel %d", file, y, Alpha(x, y), Alpha(x + 1, y), x))
				end
			end
		end
	end)
end)
