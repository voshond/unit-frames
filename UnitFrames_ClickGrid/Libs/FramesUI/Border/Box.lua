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

Corner styles: "chamfer" (Blizzard's), "sharp", "join" and "joinChamfer"
(bottom corners only: the wall turns outwards into a rail, as a tab's walls
do into the header rail, sharply or with the chamfer's cut), or false for
nothing. joinShine draws a join's rail side like a shiny rail.

shine: cards and buttons; halo "outer": boxes with a bright fill (buttons,
checkboxes), where the line's inner halo would darken the fill's edge.
fillInset sets how far the fill sits inside the frame, in texels (3).

The lines, glow and inner shadow draw on the host's overlay frame
(Pieces.Overlay), above the host's content; the fill and outer shadow
under it.
]]
local Pieces = FUI.Pieces
local Motion = FUI.Motion

local Box = FUI.Class:Extend("Box")
FUI.Widgets.Box = Box

local CORNERS = {
	tl = { point = "TOPLEFT" },
	tr = { point = "TOPRIGHT" },
	bl = { point = "BOTTOMLEFT", join = "join.left" },
	br = { point = "BOTTOMRIGHT", join = "join.right" },
}
local CORNER_ORDER = { "tl", "tr", "bl", "br" }
local EDGE_ORDER = { "top", "bottom", "left", "right" }

local nextId = 0

function Box:New(context, host, opts)
	nextId = nextId + 1
	local box = setmetatable({
		context = context, host = host, opts = opts or {}, id = nextId,
		corners = {}, edges = {}, shadows = {}, shadowShown = {}, outline = {}, glows = {}, insets = {},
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
	local variant = self:Variant(corner == "tl" or corner == "tr")
	local shadowName
	if style == "chamfer" then
		Pieces.SetRail(texture, "chamfer." .. corner .. variant)
		shadowName = "chamfer." .. corner
	elseif style == "sharp" then
		Pieces.SetRail(texture, "corner." .. corner .. variant)
		shadowName = "corner." .. corner
	elseif style == "join" or style == "joinChamfer" then
		if not spec.join then error("FramesUI: only bottom corners can join a rail, not " .. corner, 3) end
		shadowName = spec.join .. (style == "joinChamfer" and ".chamfer" or "")
		Pieces.SetRail(texture, shadowName .. (self.opts.joinShine and ".shine" or ""))
	elseif style ~= false then
		error("FramesUI: unknown corner style " .. tostring(style), 3)
	end
	texture:ClearAllPoints()
	texture:SetPoint(spec.point, self.host, spec.point)
	texture:SetSize(size, size)
	texture:SetShown(style ~= false)
	self:ApplyShadow("corner." .. corner, texture, shadowName, texel)
end

local EDGE_POINTS = {
	top = function(size) return "TOPLEFT", size, 0, "TOPRIGHT", -size, -size end,
	bottom = function(size) return "BOTTOMLEFT", size, size, "BOTTOMRIGHT", -size, 0 end,
	left = function(size) return "TOPLEFT", 0, -size, "BOTTOMLEFT", size, size end,
	right = function(size) return "TOPRIGHT", -size, -size, "BOTTOMRIGHT", 0, size end,
}

function Box:ApplyEdge(edge, size, texel)
	local open = self.opts.open and self.opts.open[edge]
	local texture = Owned(self, self.edges, edge, "line")
	local fromPoint, fromX, fromY, toPoint, toX, toY = EDGE_POINTS[edge](size)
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
	local open = self.opts.open or {}
	-- Under an open edge the fill runs to the line of the rail it joins.
	local function Inset(edge) return open[edge] and size - inset or inset end
	fill:ClearAllPoints()
	fill:SetPoint("TOPLEFT", self.host, "TOPLEFT", Inset("left"), -Inset("top"))
	fill:SetPoint("BOTTOMRIGHT", self.host, "BOTTOMRIGHT", -Inset("right"), Inset("bottom"))
	if self.opts.bevel then
		Pieces.SetFill(fill)
	else
		fill:SetColorTexture(1, 1, 1, 1)
	end
	fill:SetShown(self.fillToken ~= false and self.shown ~= false)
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
			if list == self.edges then visible = shown and not (self.opts.open and self.opts.open[key]) end
			if list == self.corners then visible = shown and CornerStyle(self.opts, key) ~= false end
			texture:SetShown(visible)
		end
	end
	for key, texture in pairs(self.shadows) do texture:SetShown(shown and self.shadowShown[key]) end
	for key, texture in pairs(self.glows) do texture:SetShown(shown and self.outline[key] ~= nil) end
	for key, texture in pairs(self.insets) do
		texture:SetShown(shown and self.opts.inset and self.outline[key] ~= nil or false)
	end
	if self.fill then self.fill:SetShown(shown and self.fillToken ~= false) end
end

function Box:Release()
	if self.released then return end
	self:SetShown(false)
	self.released = true
	self.context:Unregister(self)
end
