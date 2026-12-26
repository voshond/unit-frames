local _, ns = ...

--[[
Soft glows around a frame, drawn with FramesUI glow art in every border
style. A holder frame carries the glow; toggle the holder, never its pieces.

- Glow.Box: the outer glow of a FramesUI Box with no fill and a transparent
  line, coloured raw (secret threat colours). Its size picks a reach step
  and its corners the box's corners, as on the unit frames' FramesUI border.
- Glow.Edge: a coloured line on the frame's outermost pixels with a glow
  towards the middle, drawn over the frame's bars: for cells that touch, where
  a glow around the frame has no room. Raw colours (secret values pass).
- Glow.Beam: light from the frame's top or bottom edge, one texture. Takes raw
  colours, or the engine's dispel tint once the caller registers it.
- Glow.Compact: the glow pieces of a FramesUI compact border with its lines
  hidden, handed to the caller (tint = false) for the engine's dispel tint.

Sizes are the owner's known configured sizes; no dimensions are read. The
art follows the FramesUI border's metrics in its style and the theme's
nominal border size otherwise. While the core refuses the loaded FramesUI
copy (ns.UI.ready false) no glow draws.
]]
local Glow = {}
ns.Glow = Glow

Glow.schema = {
	{ key = "size", type = "range", label = "Glow size", min = 4, max = 32, step = 1, default = 12,
		tooltip = "How far the glow reaches outside the frame. It never covers the frame itself." },
	{ key = "opacity", type = "range", label = "Glow opacity", min = 0.1, max = 1, step = 0.05, default = 1 },
}

-- Corner shapes of glows drawn under a frame (Create with `under`).
Glow.CORNERS_OPTION = { key = "corners", type = "select", label = "Glow corners", default = "soft", values = {
	{ "sharp", "Sharp" }, { "soft", "Slightly rounded" }, { "round", "Rounded" },
}, tooltip = "Sharp corners follow the frame's corners. Slightly rounded and rounded draw a cut corner." }

Glow.UNDER_SCHEMA = ns.Schema.Concat(Glow.schema, { Glow.CORNERS_OPTION })

-- The Box corner for each corner setting: its glow follows the box's corners.
Glow.BOX_CORNERS = { sharp = "sharp", soft = "chamfer", round = "chamfer" }

-- Holders levelled by a frame -> that frame, and their levels above it.
local levelFrames = setmetatable({}, { __mode = "k" })
local levelOffsets = setmetatable({}, { __mode = "k" })

-- Below its frame, or `offset` levels above it. The level is fixed: the
-- client re-levels children above their parent whenever the parent's level
-- changes, which would lift a glow over the frame. Owners call this after
-- re-levelling.
function Glow.SyncLevel(holder)
	local frame = levelFrames[holder]
	if not frame then return end
	holder:SetFrameLevel(math.max(0, frame:GetFrameLevel() + levelOffsets[holder]))
	holder:SetFixedFrameLevel(true)
end
local SyncLevel = Glow.SyncLevel

--[[
A hidden holder. With `frame` (the frame the glow belongs to)
it covers that frame one frame level below it, so the frame's backdrop and
contents sit on top of the glow, or `offset` levels above it (Glow.Edge).
It stays `parent`'s child for its visibility either way. Its art comes with
the first Glow.Box, Glow.Edge, Glow.Beam or Glow.Compact.
]]
function Glow.Create(parent, frame, offset)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetAllPoints(frame or parent)
	holder.textures = {}
	levelFrames[holder], levelOffsets[holder] = frame, offset or -1
	SyncLevel(holder)
	holder:Hide()
	return holder
end

-- The drawn border size and texel the glow art uses on `region`: the
-- FramesUI border's for resolved `border` settings in the FramesUI style,
-- the theme's nominal size otherwise.
function Glow.Metrics(region, border)
	if border and ns.UI:BorderKey(border.border) == ns.UI.BORDER then
		return ns.Components.Border.Metrics(region, border)
	end
	return ns.UI.context:BorderSize(region)
end

-- A holder Box's transparent lines are hidden: only its glow pieces draw.
-- Its layout shows them again, so this follows every layout call.
local function HideLines(box)
	for _, texture in pairs(box.corners) do texture:Hide() end
	for _, texture in pairs(box.edges) do texture:Hide() end
end

-- The holder's line-less glow Box for these metrics, made on first use; nil
-- while FramesUI is refused.
function Glow.Box(holder, size, texel, width, height)
	if not ns.UI.ready then return nil end
	local box = holder.box
	local thin = height < 2 * size or nil
	if not box then
		ns.Perf:Count("glowBox")
		box = ns.UI.context:Box(holder, {
			fill = false, border = "transparent", shadow = false, instant = true, overlay = false,
			corners = "chamfer", thin = thin,
			metrics = { size = size, texel = texel, width = width, height = height },
		})
		holder.box, holder.signature, holder.metrics = box, {}, {}
		ns.UI.lib.Pieces.Changed(holder.metrics, size, texel, width, height)
	elseif ns.UI.lib.Pieces.Changed(holder.metrics, size, texel, width, height) then
		box.opts.thin = thin
		box:SetMetrics(size, texel, width, height)
	end
	HideLines(box)
	return box
end

--[[
Places glow settings (Glow.UNDER_SCHEMA) on a box as its outer glow: the
size picks a reach step, capped by the shorter side; the opacity is the
pieces' alpha; the corners set the box's corners while the glow is on.
signature: the caller's table, so unchanged settings make no FramesUI call.
Returns true when it placed the glow: its raw colour then needs writing
again (SetGlow ends a raw colour).
]]
function Glow.Place(box, signature, cfg, width, height, texel, enabled)
	local corners = enabled and Glow.BOX_CORNERS[cfg.corners or "sharp"] or "chamfer"
	local short = math.min(width, height)
	if not ns.UI.lib.Pieces.Changed(signature, enabled, cfg.size, cfg.opacity, corners, texel, short) then
		return false
	end
	box:SetShape({ corners = corners })
	box:SetGlowReach(ns.UI.context:GlowReach(cfg.size, texel, short))
	box:SetGlow(enabled, "accent", "outer", cfg.opacity)
	ns.Perf:Count("glowLayoutWrite")
	return true
end

-- Glow.Place on the holder's Box, its lines kept hidden.
function Glow.PlaceOnHolder(holder, cfg, width, height, texel, enabled)
	local placed = Glow.Place(holder.box, holder.signature, cfg, width, height, texel, enabled)
	if placed then HideLines(holder.box) end
	return placed
end

-- The holder's glow Box with glow settings placed, its raw colour kept.
function Glow.Apply(holder, cfg, width, height, size, texel)
	local box = Glow.Box(holder, size, texel, width, height)
	if box and Glow.PlaceOnHolder(holder, cfg, width, height, texel, true) and holder.color then
		local color = holder.color
		box:SetGlowColor(color[1], color[2], color[3], color[4])
	end
	return box
end

-- The Box's line lies this many texels inside its frame.
local LINE_INSET = 2
local LINE_TEXELS = 2

local function EdgeLines(holder)
	local lines = {}
	for index = 1, 4 do lines[index] = holder:CreateTexture(nil, "OVERLAY") end
	local top, bottom, left, right = unpack(lines)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	bottom:SetPoint("BOTTOMLEFT")
	bottom:SetPoint("BOTTOMRIGHT")
	left:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
	left:SetPoint("BOTTOMLEFT", bottom, "TOPLEFT")
	right:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT")
	right:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
	for _, line in ipairs(lines) do line:SetColorTexture(1, 1, 1, 1) end
	return lines
end

--[[
The holder's line on the outermost pixels of its frame, made on first use.
The inner glow is that of a FramesUI Box whose own line would lie there
(nothing while FramesUI is refused). The holder keeps its
colour.
]]
function Glow.Edge(holder, width, height, size, texel, opacity)
	if not holder.lines then holder.lines = EdgeLines(holder) end
	if holder.lineTexel ~= texel then
		holder.lineTexel = texel
		for index, line in ipairs(holder.lines) do
			if index <= 2 then line:SetHeight(LINE_TEXELS * texel) else line:SetWidth(LINE_TEXELS * texel) end
		end
	end
	if ns.UI.ready then
		local grow = LINE_INSET * texel
		if not holder.glowHost then
			holder.glowHost = CreateFrame("Frame", nil, holder)
			holder.glowHost:SetFrameLevel(holder:GetFrameLevel())
			holder.metrics = {}
		end
		width, height = width + 2 * grow, height + 2 * grow
		if ns.UI.lib.Pieces.Changed(holder.metrics, size, texel, width, height) then
			holder.glowHost:SetPoint("TOPLEFT", -grow, grow)
			holder.glowHost:SetPoint("BOTTOMRIGHT", grow, -grow)
			if holder.box then
				holder.box.opts.thin = height < 2 * size or nil
				holder.box:SetMetrics(size, texel, width, height)
			end
		end
		if not holder.box then
			ns.Perf:Count("glowBox")
			holder.box = ns.UI.context:Box(holder.glowHost, {
				lines = false, fill = false, shadow = false, instant = true, overlay = false, corners = "sharp",
				thin = height < 2 * size or nil,
				metrics = { size = size, texel = texel, width = width, height = height },
			})
		end
		holder.box:SetGlow(true, "accent", "inner", opacity)
	end
	local color = holder.color
	if color then Glow.SetColor(holder, color[1], color[2], color[3], color[4]) end
end

-- The holder's light from its "TOP" or "BOTTOM" edge, `height` deep, made on
-- first use (nil while FramesUI is refused). With a texel it starts at a solid
-- line on that edge.
function Glow.Beam(holder, edge, height, texel)
	if not ns.UI.ready then return nil end
	if not holder.beam then
		holder.beam = holder:CreateTexture(nil, "ARTWORK")
		holder.beam:SetPoint(edge .. "LEFT")
		holder.beam:SetPoint(edge .. "RIGHT")
		ns.UI.lib.Pieces.SetBeam(holder.beam, edge:lower(), "strong")
		holder.textures = { holder.beam }
	end
	holder.beam:SetHeight(height)
	if texel then
		if not holder.source then
			holder.source = holder:CreateTexture(nil, "OVERLAY")
			holder.source:SetPoint(edge .. "LEFT")
			holder.source:SetPoint(edge .. "RIGHT")
			holder.source:SetColorTexture(1, 1, 1, 1)
			holder.textures[2] = holder.source
		end
		holder.source:SetHeight(LINE_TEXELS * texel)
	end
	return holder.beam
end

--[[
The holder's compact glow for this size and border cell, made on first use
(nil while FramesUI is refused). Its pieces are handed to the caller
(tint = false): its lines stay hidden, and holder.textures lists its glow
pieces. The opacity is the holder's alpha: the client keeps one alpha per
texture, so the engine's dispel tint (a vertex colour with alpha) would
replace an alpha set on the pieces, while frame alpha multiplies them. Returns the glow and the one it replaced: the caller removes the
old pieces from the engine, if it registered them, and hides them (the
engine owns the shown state of registered pieces).
]]
function Glow.Compact(holder, width, height, cell, opacity)
	if not ns.UI.ready then return nil end
	local key = width .. "x" .. height .. "@" .. cell
	local previous = holder.compact
	if not (previous and holder.compactKey == key) then
		ns.Perf:Count("glowCompact")
		holder.compact = ns.UI.context:CompactBorder(holder, {
			anchor = holder, width = width, height = height, borderSize = cell,
			tint = false, layer = "ARTWORK", glow = true,
		})
		holder.compactKey = key
		for _, line in ipairs((holder.compact:GetTextures())) do line:Hide() end
		holder.textures = select(2, holder.compact:GetTextures())
		-- The border wrote its theme opacity into the pieces; the holder carries ours.
		for _, piece in ipairs(holder.textures) do piece:SetAlpha(1) end
	end
	holder:SetAlpha(opacity)
	if previous == holder.compact then previous = nil end
	return holder.compact, previous
end

-- Blizzard's action button spell alert (ActionButtonSpellAlerts.xml): a burst
-- flipbook once, then a looping one at 1.4 times the square button. The burst
-- is 150px around a 45px button. Desaturated, so owners can tint the gold art.
local PROC_START = "UI-HUD-ActionBar-Proc-Start-Flipbook"
local PROC_LOOP = "UI-HUD-ActionBar-Proc-Loop-Flipbook"
local PROC_SCALE, PROC_START_SCALE = 1.4, 150 / 45

local function FlipBook(group, texture, duration)
	local flip = group:CreateAnimation("FlipBook")
	flip:SetTarget(texture)
	flip:SetDuration(duration)
	flip:SetFlipBookRows(6)
	flip:SetFlipBookColumns(5)
	flip:SetFlipBookFrames(30)
	flip:SetFlipBookFrameWidth(0)
	flip:SetFlipBookFrameHeight(0)
end

-- A hidden holder for square owners; every show replays the burst.
function Glow.CreateProc(parent)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetPoint("CENTER", parent, "CENTER")
	local start = holder:CreateTexture(nil, "OVERLAY")
	start:SetAtlas(PROC_START)
	start:SetPoint("CENTER", holder, "CENTER")
	local loop = holder:CreateTexture(nil, "OVERLAY")
	loop:SetAtlas(PROC_LOOP)
	loop:SetAllPoints(holder)
	holder.Start, holder.Loop, holder.textures = start, loop, { start, loop }
	for _, texture in ipairs(holder.textures) do texture:SetDesaturated(true) end

	holder.LoopAnim = holder:CreateAnimationGroup()
	holder.LoopAnim:SetLooping("REPEAT")
	FlipBook(holder.LoopAnim, loop, 1)
	holder.StartAnim = holder:CreateAnimationGroup()
	FlipBook(holder.StartAnim, start, 0.7)
	holder.StartAnim:SetScript("OnFinished", function()
		start:SetAlpha(0)
		loop:SetAlpha(1)
		holder.LoopAnim:Play()
	end)
	holder:SetScript("OnShow", function()
		holder.LoopAnim:Stop()
		start:SetAlpha(1)
		loop:SetAlpha(0)
		holder.StartAnim:Play()
	end)
	holder:SetScript("OnHide", function()
		holder.StartAnim:Stop()
		holder.LoopAnim:Stop()
	end)
	holder:Hide()
	return holder
end

-- width, height: the owner's known configured size.
function Glow.ApplyProc(holder, cfg, width, height)
	holder:SetSize(width * PROC_SCALE, height * PROC_SCALE)
	holder.Start:SetSize(width * PROC_START_SCALE, height * PROC_START_SCALE)
	holder:SetAlpha(cfg.opacity)
end

--[[
A colour on the holder's glow: raw on its Box (secret values pass), on the
compact glow's pieces, or on a proc's textures. The holder keeps it for the
next Glow.Apply.
]]
function Glow.SetColor(holder, r, g, b, a)
	local color = holder.color or {}
	holder.color = color
	color[1], color[2], color[3], color[4] = r, g, b, a
	ns.Perf:Count("glowColorWrite")
	for _, line in ipairs(holder.lines or {}) do line:SetVertexColor(r, g, b, a) end
	if holder.box then
		holder.box:SetGlowColor(r, g, b, a)
		return
	end
	for _, texture in ipairs(holder.textures) do texture:SetVertexColor(r, g, b, a) end
end

-- Ends the holder's glow Box (its owner's Release).
function Glow.Release(holder)
	if not holder.box then return end
	holder.box:Release()
	holder.box, holder.signature, holder.metrics = nil, nil, nil
end
