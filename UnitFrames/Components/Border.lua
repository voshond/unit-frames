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

-- The frame's FramesUI box, or nil when it never drew the FramesUI style.
function Border.BoxOf(frame)
	return boxes[frame]
end

local function HasBackground(cfg)
	return Media:Fetch("background", cfg.background) ~= ""
end

--[[
Draws resolved Backdrop settings on a frame. opts (all optional):
  raiseBorder  false keeps legacy edges at the frame's level (Backdrop.ApplyTo)
  width, height  known sizes: legacy styles use Backdrop.ApplyToFixedSize, and
                 the Box gets them as metrics, so a secret size is never read
  scale        the frame's effective scale, when the caller knows it
  overlay      the Box's overlay option (a frame of the caller's, or false)
Returns the Backdrop info (legacy) or nil, and the Box (FramesUI) or nil.
]]
function Border.ApplyTo(frame, cfg, opts)
	opts = opts or {}
	local box = boxes[frame]
	if not Border.IsFramesUI(cfg) then
		if box then box:SetShown(false) end
		if opts.width then
			return Backdrop.ApplyToFixedSize(frame, cfg, opts.width, opts.height, opts.raiseBorder), nil
		end
		return Backdrop.ApplyTo(frame, cfg, opts.raiseBorder), nil
	end
	Backdrop.Clear(frame)
	local size, texel = Border.Metrics(frame, cfg, opts.scale)
	local inset = Border.FillInset(cfg, texel)
	if box then
		box.opts.fillInset = inset
		box:SetMetrics(size, texel, opts.width, opts.height)
		box:SetShown(true)
	else
		box = ns.UI.context:Box(frame, {
			instant = true, shadow = false, fillInset = inset, overlay = opts.overlay,
			metrics = { size = size, texel = texel, width = opts.width, height = opts.height },
		})
		boxes[frame] = box
	end
	box:SetBorderColorRGBA(Util.UnpackColor(cfg.color))
	if HasBackground(cfg) then
		box:SetFillColorRGBA(Util.UnpackColor(cfg.backgroundColor))
	else
		box:SetFillColorRGBA(0, 0, 0, 0)
	end
	return nil, box
end

-- A border colour on whichever art the frame draws: raw on the Box (secret
-- values pass through), Backdrop's edges otherwise.
function Border.SetColor(frame, r, g, b, a)
	local box = boxes[frame]
	if box and box.shown ~= false then
		box:SetBorderColorRGBA(r, g, b, a)
	else
		Backdrop.SetBorderColor(frame, r, g, b, a)
	end
end

-- The border size label in the inspector: in the FramesUI style it adds the
-- size drawn on screen (whole pixels per texel, at UIParent's scale), since
-- many slider steps draw the same. nil keeps the plain label.
function Border.SizeLabel(value, cfg)
	if not (cfg and Border.IsFramesUI(cfg)) then return nil end
	local unit = ns.UI.lib.Pixel.Unit(UIParent)
	local pixels = math.max(1, math.floor(value / TEXELS / unit + 0.5)) * TEXELS
	return ("Border size (%d px drawn)"):format(pixels)
end
