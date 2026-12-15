local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A box border on a frame: four corners, four edges, a fill and a shadow,
laid out like BackdropTemplate's nine-slice (corners size x size at the
frame's corners, edges between them). With chamfered corners it draws the
tooltip border's line and halo, on whole pixels.

	local box = UI:Box(frame, {
		corners = "chamfer",          -- or "sharp", or { tl =, tr =, bl =, br = }
		open = { bottom = true },     -- edges left out
		edgeStart = { right = 64 },   -- where an edge starts, when not one cell in
		fill = "panel",               -- colour token, or false
		border = "border",            -- line colour token
		shadow = "outer",             -- "inner", "outer" or false
		shine = true,                 -- the tooltip border's brighter top edge
		halo = "outer",               -- "both" (default) or "outer": no dark ring over the fill
		inset = true,                 -- a soft inner shadow under the line (buttons, fields)
		bevel = true,                 -- a fill lighter at the top
	})
	box:SetColors("surfaceHover", "borderHover")   -- animated
	box:SetGlow(true, "accent")                     -- a glow that follows the corners

Corner styles:
- "chamfer" (Blizzard's) and "sharp".
- "join" and "joinChamfer": an inverted corner, sharp or with the
  chamfer's cut. Under an open bottom (or with no open side) a bottom
  corner's wall turns outwards into a rail, as a tab's walls do into the
  header rail; joinShine draws its rail side like a shiny rail. Under an
  open left (tl, bl) or right (tr, br) edge the box is a side tab, and the
  corner's edge turns along the wall it stands on: up from a top corner,
  down from a bottom one.
- "through": the closed edge beside the corner runs straight on through
  the cell to the frame's edge, as for a tab against the screen's edge.
  The corner needs exactly one open edge beside it.
- false: nothing; the edges still stop one cell in.

A side tab overlaps the box it joins by one cell: its open column is that
box's wall column, where its join pieces turn into the wall. Its tl corner
"through" carries the top line on across that column. The box gives its
wall to the tab: its own corner there is false, and edgeStart starts its
wall below the tab.

	-- A drawer with a tab on its right wall, top aligned, TAB tall.
	local drawer = UI:Box(panel, { corners = { tr = false }, edgeStart = { right = TAB }, shadow = "outer" })
	tab:SetPoint("TOPLEFT", panel, "TOPRIGHT", -drawer:GetMetrics(), 0)
	tabBox:SetShape({ corners = { tl = "through", bl = "joinChamfer" }, open = { left = true } })
	-- The tab alone, against the screen's left edge.
	tabBox:SetShape({ corners = { tl = "through", bl = "through" }, open = { left = true } })

Give the tab the box's shadow tier and halo, and a frame level under the
box's: the box's fill then covers the tab's shadow inside, and the lines
of both draw above both fills on their overlays. Its fill reaches the
box's fill (joined) or the frame's edge (through).

shine: cards and buttons; halo "outer": boxes with a bright fill (buttons,
checkboxes), where the line's inner halo would darken the fill's edge.
fillInset sets how far the fill sits inside the frame, in texels (3).
box:SetShape({ corners =, open =, edgeStart = }) restyles the box in place.

The lines, glow and inner shadow draw on the host's overlay frame
(Pieces.Overlay), above the host's content; the fill and outer shadow
under it.
]]
local Pieces = FUI.Pieces
local Motion = FUI.Motion

local Box = FUI.Class:Extend("Box")
FUI.Widgets.Box = Box

-- edges: the two edges a corner sits between. join: the bottom corners'
-- turn into a rail under an open bottom. side: the turn along the wall a
-- side tab stands on, under its open left or right edge.
local CORNERS = {
	tl = { point = "TOPLEFT", top = true, edges = { "top", "left" }, side = { left = "join.right" } },
	tr = { point = "TOPRIGHT", top = true, edges = { "top", "right" }, side = { right = "join.left" } },
	bl = { point = "BOTTOMLEFT", edges = { "bottom", "left" }, join = "join.left", side = { left = "join.se" } },
	br = { point = "BOTTOMRIGHT", edges = { "bottom", "right" }, join = "join.right", side = { right = "join.sw" } },
}
--[[
A chamfered side join's cut adds a notch to the inside that neither the
tab's fill nor the joined box's reaches: 2 x 2 texels from the turn's node
towards the cut, at these texels of the corner's cell.
]]
local NOTCHES = { tl = { 11, 1 }, tr = { 1, 1 }, bl = { 11, 11 }, br = { 1, 11 } }
local CORNER_ORDER = { "tl", "tr", "bl", "br" }
local EDGE_ORDER = { "top", "bottom", "left", "right" }
-- The corners at an edge's start (top or left end) and its end.
local EDGE_CORNERS = {
	top = { "tl", "tr" }, bottom = { "bl", "br" }, left = { "tl", "bl" }, right = { "tr", "br" },
}

local nextId = 0

function Box:New(context, host, opts)
	nextId = nextId + 1
	local box = setmetatable({
		context = context, host = host, opts = opts or {}, id = nextId,
		corners = {}, edges = {}, shadows = {}, shadowShown = {}, outline = {}, glows = {}, insets = {},
		notches = {}, notched = {},
	}, self)
	box.fillToken = box.opts.fill == nil and "panel" or box.opts.fill
	box.borderToken = box.opts.border or "border"
	context:Register(box)
	box:Apply()
	return box
end

local function CornerStyle(opts, corner)
	local corners = opts.corners
	if corners == nil then return "chamfer" end
	if type(corners) == "table" then
		local style = corners[corner]
		if style == nil then return "chamfer" end
		return style
	end
	return corners
end

local function IsOpen(opts, edge)
	return opts.open ~= nil and opts.open[edge] == true
end

local function IsJoin(style)
	return style == "join" or style == "joinChamfer"
end

-- Whether a corner draws a piece of its own ("through" and false leave the
-- cell to an edge, or empty).
local function Drawn(style)
	return style ~= false and style ~= "through"
end

-- The piece a join corner turns with, and whether it turns along a side.
local function JoinPiece(opts, corner)
	local spec = CORNERS[corner]
	local open = opts.open or {}
	if spec.join and (open.bottom or not (open.left or open.right)) then return spec.join, false end
	for edge, piece in pairs(spec.side) do
		if open[edge] then return piece, true end
	end
	error("FramesUI: corner " .. corner .. " joins a rail under an open bottom or a wall under an open side", 4)
end

-- A "through" corner needs one open edge beside it; the other runs through.
local function CheckThrough(opts, corner)
	local edges = CORNERS[corner].edges
	if IsOpen(opts, edges[1]) == IsOpen(opts, edges[2]) then
		error("FramesUI: a through corner needs exactly one open edge beside it, not at " .. corner, 4)
	end
end

local function Texture(box, key, layer)
	local texture = box[key]
	if not texture then
		texture = Pieces.Texture(box.host, layer)
		box[key] = texture
	end
	return texture
end

local function Owned(box, list, key, layer)
	local texture = list[key]
	if not texture then
		texture = Pieces.Texture(box.host, layer)
		list[key] = texture
	end
	return texture
end

-- The drawn size and one texel, in the host's units (see Pieces.Metrics).
-- opts.size is a nominal size like the theme's border.size.
function Box:GetMetrics()
	return Pieces.Metrics(self.host, self.opts.size or self.context.theme.border.size)
end

-- How far the fill sits inside the frame's edges.
function Box:GetInset()
	local _, texel = self:GetMetrics()
	return (self.opts.fillInset or self.context.theme.border.inset) * texel
end

-- The art variant of a piece: shiny on the top, solid with an outer halo.
function Box:Variant(top)
	local suffix = ""
	if top and self.opts.shine then suffix = ".shine" end
	if self.opts.halo == "outer" then suffix = suffix .. ".solid" end
	return suffix
end

function Box:ApplyCorner(corner, size, texel)
	local style = CornerStyle(self.opts, corner)
	local spec = CORNERS[corner]
	local texture = Owned(self, self.corners, corner, "line")
	self.notched[corner] = false
	local variant = self:Variant(spec.top)
	local shadowName
	if style == "chamfer" then
		Pieces.SetRail(texture, "chamfer." .. corner .. variant)
		shadowName = "chamfer." .. corner
	elseif style == "sharp" then
		Pieces.SetRail(texture, "corner." .. corner .. variant)
		shadowName = "corner." .. corner
	elseif IsJoin(style) then
		local piece, side = JoinPiece(self.opts, corner)
		shadowName = piece .. (style == "joinChamfer" and ".chamfer" or "")
		-- A side tab's top corner is its top edge; a rail join shines on request.
		local shine = side and spec.top and self.opts.shine or not side and self.opts.joinShine
		Pieces.SetRail(texture, shadowName .. (shine and ".shine" or ""))
		self.notched[corner] = side and style == "joinChamfer"
	elseif style == "through" then
		CheckThrough(self.opts, corner)
	elseif style ~= false then
		error("FramesUI: unknown corner style " .. tostring(style), 3)
	end
	texture:ClearAllPoints()
	texture:SetPoint(spec.point, self.host, spec.point)
	texture:SetSize(size, size)
	texture:SetShown(Drawn(style))
	self:ApplyShadow("corner." .. corner, texture, shadowName, texel)
end

-- start and finish: how far the edge stays from the frame's corners.
local EDGE_POINTS = {
	top = function(size, start, finish) return "TOPLEFT", start, 0, "TOPRIGHT", -finish, -size end,
	bottom = function(size, start, finish) return "BOTTOMLEFT", start, size, "BOTTOMRIGHT", -finish, 0 end,
	left = function(size, start, finish) return "TOPLEFT", 0, -start, "BOTTOMLEFT", size, finish end,
	right = function(size, start, finish) return "TOPRIGHT", -size, -start, "BOTTOMRIGHT", 0, finish end,
}

-- An edge leaves a corner's cell to it, runs on through a "through" corner,
-- and starts at edgeStart when set.
function Box:EdgeSpan(edge, size)
	local first, last = EDGE_CORNERS[edge][1], EDGE_CORNERS[edge][2]
	local start = CornerStyle(self.opts, first) == "through" and 0 or size
	local finish = CornerStyle(self.opts, last) == "through" and 0 or size
	local edgeStart = self.opts.edgeStart and self.opts.edgeStart[edge]
	return edgeStart or start, finish
end

function Box:ApplyEdge(edge, size, texel)
	local open = IsOpen(self.opts, edge)
	local texture = Owned(self, self.edges, edge, "line")
	local fromPoint, fromX, fromY, toPoint, toX, toY = EDGE_POINTS[edge](size, self:EdgeSpan(edge, size))
	texture:ClearAllPoints()
	texture:SetPoint("TOPLEFT", self.host, fromPoint, fromX, fromY)
	texture:SetPoint("BOTTOMRIGHT", self.host, toPoint, toX, toY)
	Pieces.SetStrip(texture, edge, self:Variant(edge == "top"))
	texture:SetShown(not open)
	self:ApplyShadow("edge." .. edge, texture, not open and Pieces.StripShadow(edge), texel)
end

-- The shadow of one piece; name false hides it.
function Box:ApplyShadow(key, target, name, texel)
	local tier = self.opts.shadow
	local shadow = self.shadows[key]
	self.outline[key] = name and { target = target, name = name, texel = texel } or nil
	self.shadowShown[key] = tier and name and true or false
	if not self.shadowShown[key] then
		if shadow then shadow:Hide() end
		return
	end
	shadow = shadow or Owned(self, self.shadows, key, "shadow")
	Pieces.SetShadow(shadow, tier, name)
	Pieces.PlaceShadow(shadow, target, texel)
	shadow:SetVertexColor(0, 0, 0, 1)
	shadow:SetShown(self.shown ~= false)
end

function Box:ApplyFill(size)
	local fill = Texture(self, "fill", "fill")
	local inset = self:GetInset()
	--[[
	Under an open edge the fill runs to the line of the rail it joins (or,
	for a side tab, to the fill of the box it joins), and to the frame's
	edge where the corners run through and nothing is joined.
	]]
	local function Inset(edge)
		if not IsOpen(self.opts, edge) then return inset end
		local first = CornerStyle(self.opts, EDGE_CORNERS[edge][1])
		local last = CornerStyle(self.opts, EDGE_CORNERS[edge][2])
		if not IsJoin(first) and not IsJoin(last) and (first == "through" or last == "through") then return 0 end
		return size - inset
	end
	fill:ClearAllPoints()
	fill:SetPoint("TOPLEFT", self.host, "TOPLEFT", Inset("left"), -Inset("top"))
	fill:SetPoint("BOTTOMRIGHT", self.host, "BOTTOMRIGHT", -Inset("right"), Inset("bottom"))
	if self.opts.bevel then
		Pieces.SetFill(fill)
	else
		fill:SetColorTexture(1, 1, 1, 1)
	end
	fill:SetShown(self.fillToken ~= false and self.shown ~= false)
	self:ApplyNotches()
end

-- The fill in the notches of chamfered side joins (see NOTCHES).
function Box:ApplyNotches()
	local _, texel = self:GetMetrics()
	for corner, at in pairs(NOTCHES) do
		local notch = self.notches[corner]
		if self.notched[corner] then
			notch = notch or Owned(self, self.notches, corner, "fill")
			notch:ClearAllPoints()
			notch:SetPoint("TOPLEFT", self.corners[corner], "TOPLEFT", at[1] * texel, -at[2] * texel)
			notch:SetSize(2 * texel, 2 * texel)
			notch:SetColorTexture(1, 1, 1, 1)
		end
		if notch then notch:SetShown(self.notched[corner] and self.fillToken ~= false and self.shown ~= false) end
	end
end

--[[
A new shape: corners, open and edgeStart as in the options. One left out
goes back to its default. Restyles at once; safe to call again, also in
combat on a frame that is not protected.
]]
function Box:SetShape(shape)
	self.opts.corners, self.opts.open, self.opts.edgeStart = shape.corners, shape.open, shape.edgeStart
	self:Apply()
end

function Box:Apply()
	if self.released then return end
	local size, texel = self:GetMetrics()
	self.size = size
	for _, corner in ipairs(CORNER_ORDER) do self:ApplyCorner(corner, size, texel) end
	for _, edge in ipairs(EDGE_ORDER) do self:ApplyEdge(edge, size, texel) end
	Pieces.Overlay(self.host)
	self:ApplyFill(size)
	self:ApplyInset()
	self:ApplyColors()
	self:ApplyGlow()
	if self.shown == false then self:SetShown(false) end
end

-- The inner shadow: each piece's halo in the inset tier, inside only.
function Box:ApplyInset()
	for key, part in pairs(self.outline) do
		if self.opts.inset then
			local inset = Owned(self, self.insets, key, "inset")
			Pieces.SetShadow(inset, "inset", part.name)
			Pieces.PlaceShadow(inset, part.target, part.texel)
			inset:SetVertexColor(0, 0, 0, 1)
			inset:SetShown(self.shown ~= false)
		end
	end
	for key, inset in pairs(self.insets) do
		if not self.opts.inset or not self.outline[key] then inset:Hide() end
	end
end

--[[
A glow around the box: each piece's halo in the glow tier, tinted and added
over the line, so it rises out of the line and follows chamfers and sharp
corners. The glow art only covers the outside of the box, so a translucent
fill never shows a second band inside. token: a colour token, the theme's
accent by default.
]]
function Box:SetGlow(shown, token)
	self.glowShown = shown == true
	if token then self.glowToken = token end
	if self.released then return end
	self:ApplyGlow()
end

function Box:ApplyGlow()
	if not self.glowShown and not next(self.glows) then return end
	for key, part in pairs(self.outline) do
		local glow = Owned(self, self.glows, key, "glow")
		Pieces.SetShadow(glow, "glow", part.name)
		Pieces.PlaceShadow(glow, part.target, part.texel)
		glow:SetBlendMode("ADD")
		glow:SetShown(self.shown ~= false)
	end
	for key, glow in pairs(self.glows) do
		if not self.outline[key] then glow:Hide() end
	end
	local color = self.context:Color(self.glowToken or "accent")
	local alpha = self.glowShown and (color[4] or 1) * self.context.theme.glow.opacity or 0
	Motion.Color(self.context, self.host, "glow" .. self.id, { color[1], color[2], color[3], alpha }, function(r, g, b, a)
		for _, glow in pairs(self.glows) do glow:SetVertexColor(r, g, b, a) end
	end)
end

function Box:ApplyColors()
	local context = self.context
	local lines = { self.corners, self.edges }
	local function WriteBorder(r, g, b, a)
		for _, list in ipairs(lines) do
			for _, texture in pairs(list) do texture:SetVertexColor(r, g, b, a) end
		end
	end
	local function WriteFill(r, g, b, a)
		if self.fill then self.fill:SetVertexColor(r, g, b, a) end
		for _, notch in pairs(self.notches) do notch:SetVertexColor(r, g, b, a) end
	end
	local border = context:Color(self.borderToken)
	local fill = self.fillToken and context:Color(self.fillToken)
	Motion.Color(context, self.host, "border" .. self.id, border, WriteBorder)
	if fill then Motion.Color(context, self.host, "fill" .. self.id, fill, WriteFill) end
end

-- New fill and line colours (tokens or colour tables), animated where motion
-- is on. fill false keeps the current fill token.
function Box:SetColors(fill, border)
	if fill then self.fillToken = fill end
	if border then self.borderToken = border end
	if self.released then return end
	self:ApplyColors()
end

function Box:SetShown(shown)
	self.shown = shown
	for _, list in ipairs({ self.corners, self.edges }) do
		for key, texture in pairs(list) do
			local visible = shown
			if list == self.edges then visible = shown and not IsOpen(self.opts, key) end
			if list == self.corners then visible = shown and Drawn(CornerStyle(self.opts, key)) end
			texture:SetShown(visible)
		end
	end
	for key, texture in pairs(self.shadows) do texture:SetShown(shown and self.shadowShown[key]) end
	for key, texture in pairs(self.glows) do texture:SetShown(shown and self.outline[key] ~= nil) end
	for key, texture in pairs(self.insets) do
		texture:SetShown(shown and self.opts.inset and self.outline[key] ~= nil or false)
	end
	if self.fill then self.fill:SetShown(shown and self.fillToken ~= false) end
	for key, notch in pairs(self.notches) do notch:SetShown(shown and self.notched[key] and self.fillToken ~= false) end
end

function Box:Release()
	if self.released then return end
	self:SetShown(false)
	self.released = true
	self.context:Unregister(self)
end
