local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Texture pieces of the border, all from Art/Rails.tga and Art/Shadows.tga,
and the glyphs of Art/Icons.tga (see scripts/generate-art.lua). A piece is one 14 texel cell drawn
size x size at its anchor, its line 2.5 texels inside its outer edge, as in
Blizzard's tooltip border.

The border is drawn on whole pixels: each texel covers a whole number of
physical pixels (Pieces.Metrics), so lines never fall between two pixels.
]]
local Pieces = {}
FUI.Pieces = Pieces

local TEXELS = 14

-- Straight strips: their atlas line, and whether they run horizontally.
local STRIPS = {
	top = { name = "strip.h3", horizontal = true },
	bottom = { name = "strip.h12", horizontal = true },
	left = { name = "strip.v3" },
	right = { name = "strip.v12" },
	-- Rails: the line at texel 3, like top and left edges.
	h = { name = "strip.h3", horizontal = true },
	v = { name = "strip.v3" },
}
Pieces.STRIPS = STRIPS

--[[
Layers. The box's outer shadow, fill and hover wash stay on the host, under
its content. Everything on `top` goes on the host's overlay frame, above
its content, as unit-frames lifts its borders: a bar or an icon inside a
box never covers the line or shows a shadow over it.
]]
Pieces.LAYERS = {
	shadow = { "BACKGROUND", -8 },
	fill = { "BACKGROUND", -7 },
	wash = { "BACKGROUND", -5 },
	inset = { "BORDER", -3, top = true },
	railShadow = { "BORDER", -2, top = true },
	line = { "BORDER", 0, top = true },
	glow = { "BORDER", 1, top = true },
	overlay = { "BORDER", 2, top = true },
}

-- How far above its host the overlay frame sits, at least.
local OVERLAY_LEVELS = 10
local overlays = setmetatable({}, { __mode = "k" })

-- The highest frame level in a frame's subtree, the frame included.
local function DeepestLevel(frame)
	local deepest = frame:GetFrameLevel() or 0
	for _, child in ipairs({ frame:GetChildren() }) do
		if child.IsObjectType and child:IsObjectType("Frame") then deepest = math.max(deepest, DeepestLevel(child)) end
	end
	return deepest
end

--[[
Keeps the overlays of the hosts around `frame` above it, however deep its
frame levels go (a ScrollArea's rows, a pinned header, the overlays of boxes
inside): a host's lines always draw over its content. Overlays only move up,
so only the new content's levels are measured. Widgets call it once built;
content that changes levels later calls it again.
]]
function Pieces.RaiseAbove(frame)
	if not (frame and frame.GetParent and frame.GetFrameLevel) then return end
	local level = DeepestLevel(frame)
	local parent = frame:GetParent()
	while parent do
		local overlay = overlays[parent]
		if overlay and overlay ~= frame then
			if overlay:GetFrameLevel() <= level then overlay:SetFrameLevel(level + 1) end
			level = math.max(level, overlay:GetFrameLevel())
		end
		parent = parent:GetParent()
	end
end

-- The frame a host's border lines draw on, above the host's content.
function Pieces.Overlay(host)
	local overlay = overlays[host]
	if not overlay then
		overlay = CreateFrame("Frame", nil, host)
		overlay:SetAllPoints(host)
		overlays[host] = overlay
		overlay:SetFrameLevel(host:GetFrameLevel() + OVERLAY_LEVELS)
		-- Above what the host holds already, and below the boxes around it.
		for _, child in ipairs({ host:GetChildren() }) do
			if child ~= overlay and child.IsObjectType and child:IsObjectType("Frame") then Pieces.RaiseAbove(child) end
		end
		Pieces.RaiseAbove(overlay)
	elseif overlay:GetFrameLevel() < host:GetFrameLevel() + OVERLAY_LEVELS then
		overlay:SetFrameLevel(host:GetFrameLevel() + OVERLAY_LEVELS)
	end
	return overlay
end

function Pieces.Texture(host, layer)
	local spec = Pieces.LAYERS[layer]
	local parent = spec.top and Pieces.Overlay(host) or host
	local texture = parent:CreateTexture(nil, spec[1])
	texture:SetDrawLayer(spec[1], spec[2])
	return texture
end

-- Moves a texture made with Pieces.Texture to another layer.
function Pieces.SetLayer(texture, layer)
	local spec = Pieces.LAYERS[layer]
	texture:SetDrawLayer(spec[1], spec[2])
end

-- A button's bevelled background (Art/Fill.tga): tint it with SetVertexColor.
function Pieces.SetFill(texture)
	local fill = FUI.Atlas.fill
	local middle = fill.width / 2
	texture:SetTexture(FUI:Media(fill.file))
	texture:SetTexCoord((middle - 1) / fill.width, (middle + 1) / fill.width, 0, 1)
end

-- One physical pixel in the region's units.
local function PixelUnit(region)
	return FUI.Pixel.Unit(region)
end

--[[
The drawn size of a border on `region` for a nominal size in UI units: the
nearest whole number of physical pixels per texel (at least one), times
the cell's 14 texels. Returns the size and one texel, in the region's units.
]]
function Pieces.Metrics(region, nominal)
	local unit = PixelUnit(region)
	local pixels = math.max(1, math.floor(nominal / TEXELS / unit + 0.5))
	local texel = pixels * unit
	return TEXELS * texel, texel
end

local function AtlasCoords(file, cell, crop, span)
	local column, row = cell[1], cell[2]
	local left = (column * span + crop) / file.width
	local right = ((column + 1) * span - crop) / file.width
	local top = (row * span + crop) / file.height
	local bottom = ((row + 1) * span - crop) / file.height
	return left, right, top, bottom
end

--[[
A line piece ("chamfer.tl", "corner.tl", "tee.h3.s", ...). Sampled nearest:
each texel is whole pixels, so filtering only blurs. With linear filtering a
tee's stem blended into the hole it leaves over its base line, and the base
line's dark halo showed through at the junction.
]]
function Pieces.SetRail(texture, name)
	local rails = FUI.Atlas.rails
	local cell = rails.pieces[name]
	if not cell then error("FramesUI: no border piece " .. tostring(name), 2) end
	texture:SetTexture(FUI:Media(rails.file), "CLAMP", "CLAMP", "NEAREST")
	texture:SetTexCoord(AtlasCoords(rails, cell, FUI.Atlas.crop, FUI.Atlas.cell))
end

-- A straight line of `kind` ("top", "bottom", "left", "right", "h", "v").
-- Its cell is the same along its whole length, so it stretches.
-- suffix picks a variant (".shine", ".solid", ".shine.solid").
function Pieces.SetStrip(texture, kind, suffix)
	Pieces.SetRail(texture, STRIPS[kind].name .. (suffix or ""))
end

-- Shadow texture -> the bounds of its quad in its piece's cell, in texels.
local shadowBounds = setmetatable({}, { __mode = "k" })

--[[
The shadow (or glow) of a piece or strip in a tier ("inner", "outer",
"glow"). The art is the piece's cell grown by the shadow padding; where the
line continues into the next piece the quad stops at the cell's edge, and
the next piece's shadow carries on. The art itself runs on past that edge,
so filtering never dims the seam.
]]
function Pieces.SetShadow(texture, tier, name)
	local Atlas = FUI.Atlas
	local shadows = Atlas.shadows
	local cells = shadows.tiers[tier]
	if not cells then error("FramesUI: no shadow tier " .. tostring(tier), 2) end
	local cell = cells[name]
	if not cell then error("FramesUI: no shadow for " .. tostring(name), 2) end
	local clip, pad, crop = cell[3], Atlas.pad, Atlas.crop
	local near, far = crop, Atlas.cell - crop
	local bounds = {
		left = clip:find("W") and near or near - pad,
		right = clip:find("E") and far or far + pad,
		top = clip:find("N") and near or near - pad,
		bottom = clip:find("S") and far or far + pad,
	}
	shadowBounds[texture] = bounds
	local span = Atlas.cell + 2 * pad
	local x, y = cell[1] * span + pad, cell[2] * span + pad
	texture:SetTexture(FUI:Media(shadows.file))
	texture:SetTexCoord((x + bounds.left) / shadows.width, (x + bounds.right) / shadows.width,
		(y + bounds.top) / shadows.height, (y + bounds.bottom) / shadows.height)
end

-- The shadow of a strip kind.
function Pieces.StripShadow(kind)
	return STRIPS[kind].name
end

-- Anchors a shadow set with SetShadow around the piece or strip it belongs to.
function Pieces.PlaceShadow(shadow, target, texel)
	local Atlas = FUI.Atlas
	local bounds = shadowBounds[shadow]
	local near, far = Atlas.crop, Atlas.cell - Atlas.crop
	shadow:ClearAllPoints()
	shadow:SetPoint("TOPLEFT", target, "TOPLEFT", (bounds.left - near) * texel, (near - bounds.top) * texel)
	shadow:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", (bounds.right - far) * texel, (far - bounds.bottom) * texel)
end

-- A glyph of Art/Icons.tga ("check", "chevron", "close", "search", "grip",
-- "resize", "bullet"); white,
-- tint it with SetVertexColor.
function Pieces.SetIcon(texture, name)
	local icons = FUI.Atlas.icons
	local index = icons.glyphs[name]
	if not index then error("FramesUI: no icon " .. tostring(name), 2) end
	texture:SetTexture(FUI:Media(icons.file))
	texture:SetTexCoord(index * icons.cell / icons.width, (index + 1) * icons.cell / icons.width, 0, 1)
end

-- A baked symbol of Art/Symbols.tga (scripts/bake-symbols.lua) by its
-- Material name, in a finish: "gold" (default) or "plain" (white, for
-- SetVertexColor). The cell is baked at four times its native 20 pixels,
-- so it is filtered like Blizzard's map tiles, which also show smaller.
function Pieces.SetSymbol(texture, name, finish)
	local symbols = FUI.Atlas.symbols
	local cells = symbols.finishes[finish or "gold"]
	if not cells then error("FramesUI: no symbol finish " .. tostring(finish), 2) end
	local cell = cells[name]
	if not cell then error("FramesUI: no symbol " .. tostring(name), 2) end
	local size = symbols.cell
	texture:SetTexture(FUI:Media(symbols.file), nil, nil, "TRILINEAR")
	texture:SetTexCoord(cell[1] * size / symbols.width, (cell[1] + 1) * size / symbols.width,
		cell[2] * size / symbols.height, (cell[2] + 1) * size / symbols.height)
end

--[[
A scroll bar's thumb, three-sliced from the "scroll_thumb" symbol (plain
finish) like Blizzard's minimal scroll bar: the round top end, a band of
the middle that stretches, the bottom end. Rows and columns are texels of
its 80 texel cell as baked, shadow included; the ends are 14 texels of 29
wide (Pieces.THUMB_END: an end's height per unit of the thumb's width).
]]
local THUMB = { left = 27, right = 56, top = { 6, 20 }, middle = { 39, 41 }, bottom = { 64, 78 } }
Pieces.THUMB_END = (THUMB.top[2] - THUMB.top[1]) / (THUMB.right - THUMB.left)

function Pieces.SetThumb(top, middle, bottom)
	local symbols = FUI.Atlas.symbols
	local cell = symbols.finishes.plain.scroll_thumb
	local x, y = cell[1] * symbols.cell, cell[2] * symbols.cell
	local function Slice(texture, rows)
		texture:SetTexture(FUI:Media(symbols.file), nil, nil, "TRILINEAR")
		texture:SetTexCoord((x + THUMB.left) / symbols.width, (x + THUMB.right) / symbols.width,
			(y + rows[1]) / symbols.height, (y + rows[2]) / symbols.height)
	end
	Slice(top, THUMB.top)
	Slice(middle, THUMB.middle)
	Slice(bottom, THUMB.bottom)
end

function Pieces.IsHorizontal(kind)
	return STRIPS[kind].horizontal == true
end
