local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A straight rail: a line of size-wide art between two ends, drawn on a host
frame. Rails are lines inside or between boxes: header rails, dividers,
segment separators, a tab's link to its header.

	UI:Rail(frame, {
		axis = "h",
		from = { frame, "TOPLEFT", 0, -28 },    -- the rail's left end, top edge
		to = { frame, "TOPRIGHT", 0, -28 },     -- its right end, top edge
		ends = "tee",                           -- or { "tee", "fade" }
		shadow = "inner",
		shine = true,                           -- a brighter line, for a rail that is a top edge itself
		shadowColor = "category",               -- the shadow as added light in a colour token: a halo
	})

A horizontal rail spans from the top-left corner of its first end piece to
the top-right corner of its last; a vertical one from the top-left to the
bottom-left. It is size wide, like a box edge, so a rail placed where a box
edge would be lines up with the box's walls.

End styles:
- "tee": the rail meets a continuous line there (a box wall or another rail)
  and the end piece turns that line into a junction. It goes on top of the
  line, which stays whole. bases gives the texel of that line in its cell:
  3 for left and top walls and for rails, 12 for right and bottom walls.
- "cap": the line stops with a rounded halo.
- "fade": the line fades out over one piece.
- "none": the line runs to the end with no piece (it joins a box's "join"
  corner, or another rail that continues it).
]]
local Pieces = FUI.Pieces
local Motion = FUI.Motion

local Rail = FUI.Class:Extend("Rail")
FUI.Widgets.Rail = Rail

local END_STYLES = { tee = true, cap = true, fade = true }

-- End piece names: axis, end ("from" or "to"), style, base texel.
local function EndPiece(axis, side, style, base)
	if style == "none" then return nil end
	if not END_STYLES[style] then error("FramesUI: unknown rail end " .. tostring(style), 3) end
	local horizontal = axis == "h"
	if style == "tee" then
		if horizontal then
			return "tee.v" .. base .. (side == "from" and ".e" or ".w")
		end
		return "tee.h" .. base .. (side == "from" and ".s" or ".n")
	end
	local direction
	if horizontal then direction = side == "from" and "e" or "w" else direction = side == "from" and "s" or "n" end
	return (style == "cap" and "end." or "fade.") .. direction
end

local nextId = 0

function Rail:New(context, host, opts)
	nextId = nextId + 1
	local rail = setmetatable({ context = context, host = host, opts = opts, id = nextId, textures = {} }, self)
	assert(opts.axis == "h" or opts.axis == "v", "FramesUI: a rail needs axis \"h\" or \"v\"")
	assert(opts.from and opts.to, "FramesUI: a rail needs from and to anchors")
	rail.borderToken = opts.border or "border"
	context:Register(rail)
	rail:Apply()
	return rail
end

-- The drawn size and one texel (see Pieces.Metrics).
function Rail:GetMetrics()
	return Pieces.Metrics(self.host, self.opts.size or self.context.theme.border.size)
end

function Rail:Texture(key, layer)
	local texture = self.textures[key]
	if not texture then
		texture = Pieces.Texture(self.host, layer)
		self.textures[key] = texture
	end
	return texture
end

local function Ends(opts)
	local ends = opts.ends or "cap"
	if type(ends) == "string" then return ends, ends end
	return ends[1] or "cap", ends[2] or "cap"
end

local function Bases(opts)
	local bases = opts.bases or {}
	return bases[1] or 3, bases[2] or 12
end

-- Places the end piece of one side; returns its texture or nil.
function Rail:ApplyEnd(side, style, base, size, texel)
	local name = EndPiece(self.opts.axis, side, style, base)
	local key = side .. "Piece"
	if not name then
		if self.textures[key] then self.textures[key]:Hide() end
		self:ApplyShadow(side .. "Shadow")
		return nil
	end
	local texture = self:Texture(key, style == "tee" and "overlay" or "line")
	Pieces.SetLayer(texture, style == "tee" and "overlay" or "line")
	Pieces.SetRail(texture, name .. self:Variant())
	local anchor = side == "from" and self.opts.from or self.opts.to
	local point = side == "from" and "TOPLEFT" or (self.opts.axis == "h" and "TOPRIGHT" or "BOTTOMLEFT")
	texture:ClearAllPoints()
	texture:SetPoint(point, anchor[1], anchor[2], anchor[3] or 0, anchor[4] or 0)
	texture:SetSize(size, size)
	texture:Show()
	self:ApplyShadow(side .. "Shadow", texture, name, texel)
	return texture
end

-- Only horizontal rails can be shiny.
function Rail:Variant()
	return (self.opts.shine and self.opts.axis == "h") and ".shine" or ""
end

function Rail:ApplyShadow(key, target, name, texel)
	local tier = self.opts.shadow
	local shadow = self.textures[key]
	if not tier or not name then
		if shadow then shadow:Hide() end
		return
	end
	shadow = shadow or self:Texture(key, "railShadow")
	Pieces.SetShadow(shadow, tier, name)
	Pieces.PlaceShadow(shadow, target, texel)
	if self.opts.shadowColor then
		-- A halo, added like a box's glow.
		local color = self.context:Color(self.opts.shadowColor)
		shadow:SetBlendMode("ADD")
		shadow:SetVertexColor(color[1], color[2], color[3], (color[4] or 1) * self.context.theme.glow.opacity)
	else
		shadow:SetBlendMode("BLEND")
		shadow:SetVertexColor(0, 0, 0, 1)
	end
	shadow:Show()
end

function Rail:Apply()
	if self.released then return end
	local opts = self.opts
	local size, texel = self:GetMetrics()
	local horizontal = opts.axis == "h"
	local fromStyle, toStyle = Ends(opts)
	local fromBase, toBase = Bases(opts)
	local first = self:ApplyEnd("from", fromStyle, fromBase, size, texel)
	local last = self:ApplyEnd("to", toStyle, toBase, size, texel)

	local strip = self:Texture("strip", "line")
	strip:ClearAllPoints()
	if first then
		strip:SetPoint("TOPLEFT", first, horizontal and "TOPRIGHT" or "BOTTOMLEFT")
	else
		local from = opts.from
		strip:SetPoint("TOPLEFT", from[1], from[2], from[3] or 0, from[4] or 0)
	end
	if last then
		strip:SetPoint("BOTTOMRIGHT", last, horizontal and "BOTTOMLEFT" or "TOPRIGHT")
	else
		local to = opts.to
		local x, y = to[3] or 0, to[4] or 0
		if horizontal then y = y - size else x = x + size end
		strip:SetPoint("BOTTOMRIGHT", to[1], to[2], x, y)
	end
	Pieces.SetStrip(strip, opts.axis, self:Variant())
	strip:Show()
	self:ApplyShadow("stripShadow", strip, Pieces.StripShadow(opts.axis), texel)
	self:ApplyColors()
	if self.hidden then
		for _, texture in pairs(self.textures) do texture:Hide() end
	end
end

local LINES = { "fromPiece", "toPiece", "strip" }

function Rail:ApplyColors()
	local function Write(r, g, b, a)
		for _, key in ipairs(LINES) do
			local texture = self.textures[key]
			if texture then texture:SetVertexColor(r, g, b, a) end
		end
	end
	Motion.Color(self.context, self.host, "rail" .. self.id, self.context:Color(self.borderToken), Write)
end

function Rail:SetColor(token)
	self.borderToken = token
	if not self.released then self:ApplyColors() end
end

function Rail:SetShown(shown)
	self.hidden = not shown
	if shown then
		self:Apply()
	else
		for _, texture in pairs(self.textures) do texture:Hide() end
	end
end

function Rail:Release()
	if self.released then return end
	self:SetShown(false)
	self.released = true
	self.context:Unregister(self)
end

--[[
One loose piece at an anchor (its top-left corner), for junctions no rail
end makes: a cross where two rails meet, a corner of a custom outline.
Names are the atlas pieces ("cross.h3", "chamfer.tl", "corner.br", ...).

	UI:Piece(frame, { name = "cross.h3", at = { frame, "TOPLEFT", 80, -40 }, shadow = "inner" })
]]
local Piece = FUI.Class:Extend("Piece")
FUI.Widgets.Piece = Piece

function Piece:New(context, host, opts)
	local piece = setmetatable({ context = context, host = host, opts = opts }, self)
	local overlay = opts.name:match("^tee%.") or opts.name:match("^cross%.")
	piece.texture = Pieces.Texture(host, overlay and "overlay" or "line")
	if opts.shadow then piece.shadow = Pieces.Texture(host, "railShadow") end
	context:Register(piece)
	piece:Apply()
	return piece
end

function Piece:Apply()
	if self.released then return end
	local opts = self.opts
	local size, texel = Pieces.Metrics(self.host, opts.size or self.context.theme.border.size)
	local at = opts.at
	Pieces.SetRail(self.texture, opts.name)
	local base = opts.name:gsub("%.shine$", ""):gsub("%.solid$", "")
	self.texture:ClearAllPoints()
	self.texture:SetPoint("TOPLEFT", at[1], at[2], at[3] or 0, at[4] or 0)
	self.texture:SetSize(size, size)
	self.texture:SetVertexColor(self.context:ColorRGBA(opts.border or "border"))
	if self.shadow then
		Pieces.SetShadow(self.shadow, opts.shadow, base)
		Pieces.PlaceShadow(self.shadow, self.texture, texel)
		self.shadow:SetVertexColor(0, 0, 0, 1)
	end
end

function Piece:SetShown(shown)
	self.texture:SetShown(shown)
	if self.shadow then self.shadow:SetShown(shown) end
end

function Piece:Release()
	if self.released then return end
	self.released = true
	self.texture:Hide()
	if self.shadow then self.shadow:Hide() end
	self.context:Unregister(self)
end
