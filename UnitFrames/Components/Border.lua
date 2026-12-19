local _, ns = ...
local Media, Util = ns.Media, ns.Util
local Backdrop = ns.Components.Backdrop

--[[
The border facade: one entry for every component that draws a border. The
"FramesUI" border style draws with one FramesUI Box per frame; every other
style goes to Backdrop unchanged. A frame on a legacy style never gets a
FramesUI object, and a frame that leaves the FramesUI style hides its box.

Settings keep Backdrop's schema and units. The border size is the Box's
nominal size, which FramesUI snaps to whole physical pixels per texel. The
background inset (UI units) becomes the Box's fill inset in whole texels;
per-side insets are a Backdrop feature, so the FramesUI style uses the
uniform inset. Padding stays Backdrop.Padding, read from settings only.
]]
local Border = {}
ns.Components.Border = Border

-- A FramesUI border cell is 14 texels (FramesUI Border/Pieces.lua).
local TEXELS = 14

local boxes = setmetatable({}, { __mode = "k" })

-- Whether resolved settings draw with FramesUI: the "FramesUI" style while
-- the core accepts the loaded FramesUI copy (ns.UI:BorderKey).
function Border.IsFramesUI(cfg)
	return cfg.enabled ~= false and ns.UI.ready == true and ns.UI:BorderKey(cfg.border) == ns.UI.BORDER
end

-- The drawn size and one texel on a region, in its units. scale: the
-- region's effective scale when the caller knows it (it may be secret).
function Border.Metrics(region, cfg, scale)
	return ns.UI.context:BorderSize(region, cfg.size, scale)
end

-- The background inset as a fill inset in whole texels.
function Border.FillInset(cfg, texel)
	return math.max(0, math.floor(cfg.inset / texel + 0.5))
end

-- Per frame on the FramesUI style: its box, the overlay frame its lines draw
-- on, what the last ApplyTo drew from (signature) and its border colour.
local function State(frame)
	return boxes[frame]
end

-- The frame's FramesUI box, or nil when it never drew the FramesUI style.
function Border.BoxOf(frame)
	local state = boxes[frame]
	return state and state.box
end

local function HasBackground(cfg)
	return Media:Fetch("background", cfg.background) ~= ""
end

-- Lines above the frame's content, as Backdrop raises its edges: a frame of
-- the facade's, levelled with Border.SetLevel.
local function OwnOverlay(frame)
	local overlay = CreateFrame("Frame", nil, frame)
	overlay:SetAllPoints(frame)
	overlay:SetFrameLevel(frame:GetFrameLevel() + Backdrop.LEVELS.border)
	return overlay
end

-- A known height under two border cells (a castbar): the corners overlap,
-- so the box draws no side edges (FramesUI's thin box).
local function Thin(opts, size)
	return opts.height ~= nil and opts.height < 2 * size or nil
end

local function NewState(frame, opts, size, texel, inset)
	local overlay = opts.overlay
	if overlay == nil then overlay = opts.raiseBorder ~= false and OwnOverlay(frame) or false end
	local state = { signature = {}, color = {}, overlay = overlay, owned = opts.overlay == nil and overlay or nil }
	state.box = ns.UI.context:Box(frame, {
		instant = true, shadow = false, fillInset = inset, overlay = overlay, thin = Thin(opts, size),
		metrics = { size = size, texel = texel, width = opts.width, height = opts.height },
	})
	boxes[frame] = state
	return state
end

local NO_OPTIONS = {}

-- Whether anything the box draws from differs from the last ApplyTo.
local function Changed(state, cfg, opts, size, texel, inset, background)
	local r, g, b, a = Util.UnpackColor(cfg.backgroundColor)
	local lr, lg, lb, la = Util.UnpackColor(cfg.color)
	return ns.UI.lib.Pieces.Changed(state.signature, size, texel, inset, opts.width, opts.height, background,
		r, g, b, a, lr, lg, lb, la)
end

--[[
Draws resolved Backdrop settings on a frame. opts (all optional):
  raiseBorder  false keeps the edges at the frame's level (Backdrop.ApplyTo)
  width, height  known sizes: legacy styles use Backdrop.ApplyToFixedSize, and
                 the Box gets them as metrics, so a secret size is never read
  scale        the frame's effective scale, when the caller knows it
  overlay      the Box's overlay option (a frame of the caller's, or false);
               by default the facade's own frame (Border.SetLevel)
Returns the Backdrop info (legacy) or nil, and the Box (FramesUI) or nil.
Applying unchanged settings again makes no FramesUI call.
]]
function Border.ApplyTo(frame, cfg, opts)
	opts = opts or NO_OPTIONS
	local state = State(frame)
	if not Border.IsFramesUI(cfg) then
		if state then
			state.box:SetShown(false)
			state.signature.n = nil
		end
		if opts.width then
			return Backdrop.ApplyToFixedSize(frame, cfg, opts.width, opts.height, opts.raiseBorder), nil
		end
		return Backdrop.ApplyTo(frame, cfg, opts.raiseBorder), nil
	end
	local size, texel = Border.Metrics(frame, cfg, opts.scale)
	local inset = Border.FillInset(cfg, texel)
	local background = HasBackground(cfg)
	if state then
		state.cfg, state.opts, state.size, state.texel = cfg, opts, size, texel
		if not Changed(state, cfg, opts, size, texel, inset, background) then return nil, state.box end
		Backdrop.Clear(frame)
		state.box.opts.fillInset, state.box.opts.thin = inset, Thin(opts, size)
		state.box:SetMetrics(size, texel, opts.width, opts.height)
		state.box:SetShown(true)
	else
		Backdrop.Clear(frame)
		state = NewState(frame, opts, size, texel, inset)
		state.cfg, state.opts, state.size, state.texel = cfg, opts, size, texel
		Changed(state, cfg, opts, size, texel, inset, background)
	end
	state.color.n = nil
	Border.SetColor(frame, Util.UnpackColor(cfg.color))
	if background then
		state.box:SetFillColorRGBA(Util.UnpackColor(cfg.backgroundColor))
	else
		state.box:SetFillColorRGBA(0, 0, 0, 0)
	end
	return nil, state.box
end

-- The drawn size and texel of the frame's box from its last ApplyTo, read
-- without a FramesUI call (nil when it has no box).
function Border.MetricsOf(frame)
	local state = State(frame)
	if state then return state.size, state.texel end
end

-- Whether the frame draws its FramesUI box now.
local function Drawn(state)
	return state and state.box.shown ~= false
end

--[[
A border colour on whichever art the frame draws: raw on the Box, Backdrop's
edges otherwise. Plain colours only (settings, the resting pulse, state
tints): the Box skips a colour it already shows, which allocates nothing.
]]
function Border.SetColor(frame, r, g, b, a)
	local state = State(frame)
	if Drawn(state) then
		if ns.UI.lib.Pieces.Changed(state.color, r, g, b, a) then state.box:SetBorderColorRGBA(r, g, b, a) end
	else
		Backdrop.SetBorderColor(frame, r, g, b, a)
	end
end

-- Raises the border lines above the frame's content (Backdrop.SetBorderLevel
-- for legacy styles; the facade's overlay frame for FramesUI).
function Border.SetLevel(frame, level)
	local state = State(frame)
	if Drawn(state) then
		if state.owned then state.owned:SetFrameLevel(level or frame:GetFrameLevel() + Backdrop.LEVELS.border) end
	else
		Backdrop.SetBorderLevel(frame, level)
	end
end

-- Ends the frame's FramesUI box, when it has one (component Release).
function Border.Release(frame)
	local state = State(frame)
	if not state then return end
	state.box:Release()
	boxes[frame] = nil
end

-- A UI scale or screen size change moves the physical pixel: every box
-- takes new metrics. Its frame is never protected, so this may run in combat.
local scaleWatcher = CreateFrame("Frame")
scaleWatcher:RegisterEvent("UI_SCALE_CHANGED")
scaleWatcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
scaleWatcher:SetScript("OnEvent", function()
	for frame, state in pairs(boxes) do
		if Drawn(state) then Border.ApplyTo(frame, state.cfg, state.opts) end
	end
end)

-- The border size label in the inspector: in the FramesUI style it adds the
-- size drawn on screen (whole pixels per texel, at UIParent's scale), since
-- many slider steps draw the same. nil keeps the plain label.
function Border.SizeLabel(value, cfg)
	if not (cfg and Border.IsFramesUI(cfg)) then return nil end
	local unit = ns.UI.lib.Pixel.Unit(UIParent)
	local pixels = math.max(1, math.floor(value / TEXELS / unit + 0.5)) * TEXELS
	return ("Border size (%d px drawn)"):format(pixels)
end
