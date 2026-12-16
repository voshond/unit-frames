-- Run with luajit scripts/generate-threat.lua <frames-ui-lib checkout at 6bcd6cd>.
-- Keep the core independent of the optional addons that load FramesUI.
local art = assert(arg[1], "Pass the FramesUI repository root") .. "/FramesUI/Art/"
local fui = { __building = true }
local loadAtlas = assert(loadfile(art .. "Atlas.lua"))
setfenv(loadAtlas, { LibStub = function() return fui end })()
local atlas = fui.Atlas
local shadows = atlas.shadows
local file = assert(io.open(art .. "Shadows.tga", "rb"))
local bytes = file:read("*a")
file:close()
assert(bytes:byte(3) == 2 and bytes:byte(17) == 32 and bytes:byte(18) == 40)

-- Mirror the top left cell into four corners. Its straight ends form
-- the stretched sides. Texel 11 is the last lit texel on the rail.
local function Bake(name, piece, radius)
	local cell = shadows.tiers.glow[piece]
	local span = atlas.cell + 2 * atlas.pad
	-- Sample at the default 12-unit reach. Keep the brightest texel
	-- just under the border to avoid a filtering gap at fractional scales.
	local function Coord(n)
		return math.floor((math.min(n, 63 - n) - 13) * 7 / 12 + 0.5)
	end
	local function Alpha(x, y)
		-- For rounded corners sample the straight rail at radial distance.
		if radius and x < radius and y < radius then
			y = math.floor(radius - math.sqrt((radius - x)^2 + (radius - y)^2) + 0.5)
			x = radius
			if y < -7 then return 0 end
		end
		local u = cell[1] * span + 11 + math.min(x, 8)
		local v = cell[2] * span + 11 + math.min(y, 8)
		return bytes:byte(22 + (v * shadows.width + u) * 4)
	end
	local out = assert(io.open("UnitFrames/Media/Threat" .. name .. ".tga", "wb"))
	out:write(bytes:sub(1, 12), string.char(64, 0, 64, 0, 32, 40))
	for y = 0, 63 do
		for x = 0, 63 do
			out:write(string.char(255, 255, 255, Alpha(Coord(x), Coord(y))))
		end
	end
	out:close()
end

Bake("Sharp", "corner.tl")
Bake("Soft", "chamfer.tl")
Bake("Round", "chamfer.tl", 5)
