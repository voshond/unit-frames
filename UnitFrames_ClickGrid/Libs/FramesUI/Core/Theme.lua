local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Design tokens. A context's theme is the defaults, then a preset, then the
addon's own overrides, merged key by key (a colour is replaced whole).
Components name tokens ("surface", "accent"), never raw colours, so a theme
change restyles all of them.
]]
local Theme = {}
FUI.Theme = Theme

Theme.defaults = {
	border = {
		-- Nominal size in UI units, like a backdrop's edgeSize (the addons'
		-- tooltip borders use 12). A border cell is 14 texels, and each texel
		-- is drawn as the nearest whole number of physical pixels: one up to
		-- about 1.75 pixels per UI unit, two on a 4K screen.
		size = 12,
		-- Fill inset under the border, in texels (the tooltip backdrop's 3).
		inset = 3,
	},
	colors = {
		background = { 0.05, 0.05, 0.06, 0.94 },
		panel = { 0.08, 0.08, 0.09, 0.96 },
		surface = { 0.13, 0.13, 0.15, 1 },
		surfaceHover = { 0.19, 0.19, 0.22, 1 },
		surfacePressed = { 0.09, 0.09, 0.11, 1 },
		-- A disabled control's fill: dimmer than any other.
		surfaceDisabled = { 0.09, 0.09, 0.1, 0.6 },
		selected = { 0.31, 0.64, 1, 0.22 },
		border = { 0.5, 0.5, 0.5, 1 },
		borderHover = { 0.75, 0.75, 0.75, 1 },
		borderStrong = { 1, 1, 1, 1 },
		borderDisabled = { 0.32, 0.32, 0.32, 1 },
		text = { 0.92, 0.92, 0.92, 1 },
		textMuted = { 0.6, 0.6, 0.64, 1 },
		textDisabled = { 0.42, 0.42, 0.45, 1 },
		heading = { 1, 1, 1, 1 },
		-- Category headers, in the gold of Blizzard's settings sidebar
		-- (NORMAL_FONT_COLOR).
		category = { 1, 0.82, 0, 1 },
		accent = { 0.31, 0.64, 1, 1 },
		accentHover = { 0.45, 0.73, 1, 1 },
		accentPressed = { 0.24, 0.52, 0.86, 1 },
		accentMuted = { 0.31, 0.64, 1, 0.3 },
		onAccent = { 0.03, 0.05, 0.08, 1 },
		-- The line around an accent fill. The art's grey darkens a line
		-- (0.65 of its colour, 0.97 on a shiny top), so it starts light.
		accentBorder = { 0.8, 0.9, 1, 1 },
		-- The square of a close button, as on Blizzard's toasts.
		closeFill = { 0.24, 0.25, 0.28, 1 },
		closeFillHover = { 0.32, 0.33, 0.37, 1 },
		danger = { 1, 0.35, 0.3, 1 },
		-- A Toggle's track: green when on, red when off.
		toggleOn = { 0.2, 0.52, 0.27, 1 },
		toggleOnHover = { 0.25, 0.61, 0.32, 1 },
		toggleOff = { 0.5, 0.18, 0.16, 1 },
		toggleOffHover = { 0.6, 0.23, 0.2, 1 },
		-- The mouseover wash over a fill (unit-frames' default is 0.12).
		hover = { 1, 1, 1, 0.08 },
		-- A darker band over a fill: a scroll bar's gutter, a list's section
		-- headers.
		sunken = { 0, 0, 0, 0.28 },
		transparent = { 0, 0, 0, 0 },
	},
	fonts = {
		-- Roboto Condensed (Fonts/, as in unit-frames). A face is a file in
		-- the library's Fonts folder or a game font path ("Fonts\\FRIZQT__.TTF").
		faces = {
			regular = "RobotoCondensed-Regular.ttf",
			medium = "RobotoCondensed-Medium.ttf",
			bold = "RobotoCondensed-Bold.ttf",
		},
		-- Forever wants "" rather than "NONE" for no outline.
		flags = "",
		title = 20, h1 = 17, h2 = 15, h3 = 13, body = 13, label = 12, small = 11,
	},
	-- Each text style's size, face and colour.
	text = {
		title = { font = "title", face = "bold", color = "heading" },
		h1 = { font = "h1", face = "bold", color = "heading" },
		h2 = { font = "h2", face = "bold", color = "heading" },
		h3 = { font = "h3", face = "medium", color = "heading" },
		body = { font = "body", face = "regular", color = "text" },
		muted = { font = "body", face = "regular", color = "textMuted" },
		label = { font = "label", face = "medium", color = "text" },
		small = { font = "small", face = "regular", color = "textMuted" },
		-- A field's label above it, and the subtext under a control.
		formLabel = { font = "label", face = "medium", color = "textMuted" },
		description = { font = "small", face = "regular", color = "textMuted" },
	},
	spacing = { xs = 2, sm = 4, md = 8, lg = 12, xl = 16, xxl = 24 },
	-- Control heights; a control is at least two border sizes tall.
	controls = { xs = 18, sm = 24, md = 28, lg = 32, check = 20 },
	-- Button colours: variant, then state, then fill/border/text tokens, and
	-- glow: the colour of the glow around it in that state.
	buttons = {
		default = {
			normal = { fill = "surface", border = "border", text = "text" },
			hover = { fill = "surface", border = "borderHover", text = "heading" },
			pressed = { fill = "surfacePressed", border = "borderHover", text = "text" },
			selected = { fill = "selected", border = "accent", text = "heading", glow = "accent" },
			disabled = { fill = "surface", border = "borderDisabled", text = "textDisabled" },
		},
		primary = {
			normal = { fill = "accent", border = "accentBorder", text = "onAccent" },
			hover = { fill = "accentHover", border = "borderStrong", text = "onAccent" },
			pressed = { fill = "accentPressed", border = "accentBorder", text = "onAccent" },
			selected = { fill = "accentHover", border = "borderStrong", text = "onAccent", glow = "accent" },
			disabled = { fill = "surface", border = "borderDisabled", text = "textDisabled" },
		},
		-- The small close button on a card's corner, as on Blizzard's toasts.
		close = {
			normal = { fill = "closeFill", border = "border", text = "accentHover" },
			hover = { fill = "closeFillHover", border = "borderHover", text = "heading" },
			pressed = { fill = "surfacePressed", border = "borderHover", text = "accent" },
			disabled = { fill = "surface", border = "borderDisabled", text = "textDisabled" },
		},
		-- A side tab joined to a panel: the panel's fill and line in every
		-- state, so the two read as one shape. Hover shows as the wash.
		tab = {
			normal = { fill = "panel", border = "border", text = "text" },
			hover = { fill = "panel", border = "border", text = "heading" },
			pressed = { fill = "panel", border = "border", text = "text" },
			disabled = { fill = "panel", border = "border", text = "textDisabled" },
		},
		ghost = {
			normal = { fill = "transparent", border = "transparent", text = "textMuted" },
			hover = { fill = "transparent", border = "transparent", text = "heading" },
			pressed = { fill = "surfacePressed", border = "transparent", text = "text" },
			selected = { fill = "selected", border = "transparent", text = "heading" },
			disabled = { fill = "transparent", border = "transparent", text = "textDisabled" },
		},
	},
	-- The tick is Blizzard's own (checkmark-minimal, as in the addon list).
	checkbox = {
		normal = { fill = "surface", border = "border" },
		hover = { fill = "surfaceHover", border = "borderHover" },
		pressed = { fill = "surfacePressed", border = "borderHover" },
		checked = { fill = "surface", border = "borderHover" },
		disabled = { fill = "surfaceDisabled", border = "borderDisabled" },
	},
	-- Text fields: Input, SearchBox and the Select button.
	input = {
		normal = { fill = "background", border = "border", text = "text" },
		hover = { fill = "background", border = "borderHover", text = "text" },
		focused = { fill = "background", border = "accent", text = "heading", glow = "accent" },
		disabled = { fill = "surfaceDisabled", border = "borderDisabled", text = "textDisabled" },
	},
	-- Drag handles and resize grips: the colour of their glyph.
	handle = {
		normal = { text = "textMuted" },
		hover = { text = "heading" },
		pressed = { text = "accent" },
		disabled = { text = "textDisabled" },
	},
	-- Numbers and bullets of a List.
	list = { marker = "textMuted" },
	-- Rows of a Select's list.
	option = {
		normal = { fill = "transparent", text = "text" },
		hover = { fill = "hover", text = "heading" },
		selected = { fill = "selected", text = "heading" },
	},
	-- A SegmentButton: its rail, the indicator on the chosen segment, and the
	-- segments' text by state.
	segment = {
		rail = { fill = "background", border = "borderDisabled" },
		indicator = { fill = "selected", border = "accent", glow = "accent" },
		normal = { text = "textMuted" },
		hover = { text = "heading" },
		selected = { text = "heading" },
		disabled = { text = "textDisabled" },
	},
	-- Tabs on a header rail: the ones not chosen (the chosen tab takes the
	-- panel's fill and border, as it opens into the panel).
	tab = {
		normal = { fill = "background", border = "border", text = "textMuted" },
		hover = { fill = "surface", border = "borderHover", text = "heading" },
		selected = { fill = "panel", border = "border", text = "heading" },
		disabled = { fill = "background", border = "borderDisabled", text = "textDisabled" },
	},
	-- A Slider: its track (a segment rail), the filled part up to the thumb,
	-- and the thumb by state.
	slider = {
		track = { fill = "background", border = "borderDisabled" },
		fill = { normal = "accent", disabled = "borderDisabled" },
		normal = { fill = "surface", border = "borderHover" },
		hover = { fill = "surfaceHover", border = "borderStrong" },
		pressed = { fill = "surfacePressed", border = "accent", glow = "accent" },
		disabled = { fill = "surface", border = "borderDisabled" },
	},
	-- A Toggle: its track by value and state, and its knob by state.
	toggle = {
		on = { normal = { fill = "toggleOn", border = "border" }, hover = { fill = "toggleOnHover", border = "borderHover" } },
		off = { normal = { fill = "toggleOff", border = "border" }, hover = { fill = "toggleOffHover", border = "borderHover" } },
		disabled = { fill = "surfaceDisabled", border = "borderDisabled" },
		knob = {
			normal = { fill = "surface", border = "borderHover" },
			hover = { fill = "surfaceHover", border = "borderStrong" },
			disabled = { fill = "surface", border = "borderDisabled" },
		},
	},
	-- A ColorSwatch: the two tones of the checks under its colour, and its
	-- border by state (focused: the colour picker is open for it).
	swatch = {
		backing = { "textMuted", "textDisabled" },
		normal = { border = "border" },
		hover = { border = "borderHover" },
		pressed = { border = "borderHover" },
		focused = { border = "accent", glow = "accent" },
		disabled = { border = "borderDisabled" },
	},
	-- Rows of a NavList: the chosen one has the selected fill and an accent
	-- bar (marker), hover shows the wash. Headers are category labels over a
	-- rail with a soft halo (halo: its colour, at the glow's opacity); a
	-- header pinned to the top draws on backing first, as the rows scroll
	-- under it.
	nav = {
		normal = { fill = "transparent", text = "text" },
		hover = { fill = "transparent", text = "heading" },
		selected = { fill = "selected", text = "heading", marker = "accent" },
		disabled = { fill = "transparent", text = "textDisabled" },
		header = { fill = "transparent", text = "category", rail = "border", halo = "category", backing = "background" },
		-- The chevron of an item with deeper items.
		toggle = { normal = "textMuted", hover = "heading" },
	},
	-- A SplitPanel's rails and their grips: at rest, under the mouse, dragged.
	split = { normal = "border", hover = "borderHover", dragging = "accent" },
	-- A ScrollArea's bar: its gutter, the rail the thumb runs on, the thumb
	-- (under the mouse or dragged: thumbHover), and the arrows at its ends.
	scroll = {
		gutter = "sunken", rail = "borderDisabled", thumb = "border", thumbHover = "borderHover",
		stepper = { normal = "textMuted", hover = "heading", pressed = "accent", disabled = "textDisabled" },
	},
	-- The glow around selected and focused controls (its reach is in the art).
	glow = { opacity = 0.55 },
	-- duration: colour fades and scrolls. slide: the spring a SegmentButton's
	-- indicator moves on (Polymorph's "stiff", a little overshoot).
	motion = { duration = 0.12, slide = { stiffness = 210, damping = 20 } },
}

-- Presets: the grey of the addons' tooltip borders, Golddigger's bronze, and
-- BagSmith's modern skin (warm charcoal, one amber accent).
Theme.presets = {
	grey = {},
	gold = {
		colors = {
			background = { 0.055, 0.045, 0.035, 0.96 },
			panel = { 0.075, 0.062, 0.045, 0.97 },
			surface = { 0.12, 0.1, 0.07, 1 },
			surfaceHover = { 0.18, 0.15, 0.1, 1 },
			surfacePressed = { 0.08, 0.065, 0.045, 1 },
			selected = { 1, 0.79, 0.32, 0.2 },
			border = { 0.48, 0.38, 0.19, 1 },
			borderHover = { 0.72, 0.57, 0.29, 1 },
			borderStrong = { 1, 0.86, 0.5, 1 },
			borderDisabled = { 0.3, 0.25, 0.15, 1 },
			text = { 0.93, 0.89, 0.8, 1 },
			textMuted = { 0.65, 0.6, 0.5, 1 },
			textDisabled = { 0.42, 0.38, 0.3, 1 },
			heading = { 1, 0.95, 0.85, 1 },
			accent = { 1, 0.79, 0.32, 1 },
			accentHover = { 1, 0.86, 0.48, 1 },
			accentPressed = { 0.85, 0.65, 0.24, 1 },
			accentMuted = { 1, 0.79, 0.32, 0.28 },
			onAccent = { 0.1, 0.07, 0.02, 1 },
			accentBorder = { 1, 0.95, 0.8, 1 },
			closeFill = { 0.26, 0.22, 0.15, 1 },
			closeFillHover = { 0.35, 0.3, 0.2, 1 },
		},
	},
	-- BagSmith's palette (Core/Skins.lua): its bg is the panel, its chip the
	-- surface, its line the quiet border. Chosen controls take its active
	-- button fill with the amber border, as its buttons do.
	bagsmith = {
		colors = {
			background = { 0.075, 0.07, 0.06, 0.985 },
			panel = { 0.1, 0.095, 0.08, 0.985 },
			surface = { 0.15, 0.145, 0.13, 1 },
			surfaceHover = { 0.21, 0.205, 0.19, 1 },
			surfacePressed = { 0.11, 0.105, 0.09, 1 },
			selected = { 0.23, 0.22, 0.19, 1 },
			border = { 0.36, 0.33, 0.28, 1 },
			borderHover = { 0.52, 0.48, 0.41, 1 },
			borderStrong = { 0.93, 0.91, 0.88, 1 },
			borderDisabled = { 0.23, 0.22, 0.2, 1 },
			text = { 0.84, 0.83, 0.79, 1 },
			textMuted = { 0.56, 0.55, 0.51, 1 },
			textDisabled = { 0.38, 0.37, 0.34, 1 },
			heading = { 0.93, 0.91, 0.88, 1 },
			accent = { 0.98, 0.78, 0.46, 1 },
			accentHover = { 1, 0.85, 0.6, 1 },
			accentPressed = { 0.85, 0.65, 0.36, 1 },
			accentMuted = { 0.98, 0.78, 0.46, 0.25 },
			onAccent = { 0.12, 0.09, 0.05, 1 },
			accentBorder = { 1, 0.93, 0.8, 1 },
			closeFill = { 0.23, 0.22, 0.19, 1 },
			closeFillHover = { 0.29, 0.28, 0.24, 1 },
			hover = { 1, 1, 1, 0.1 },
		},
	},
}

local function IsColor(value)
	return type(value) == "table" and type(value[1]) == "number"
end

-- A deep copy of `base` with `override` merged in; colours are copied whole.
function Theme.Merge(base, override)
	local merged = {}
	for key, value in pairs(base) do
		merged[key] = type(value) == "table" and Theme.Merge(value, {}) or value
	end
	for key, value in pairs(override or {}) do
		if type(value) == "table" and not IsColor(value) and type(merged[key]) == "table" then
			merged[key] = Theme.Merge(merged[key], value)
		elseif type(value) == "table" then
			merged[key] = Theme.Merge(value, {})
		else
			merged[key] = value
		end
	end
	return merged
end

-- preset: a name in Theme.presets or a table; overrides go on top.
function Theme.Build(preset, overrides)
	if type(preset) == "string" then
		preset = assert(Theme.presets[preset], "FramesUI: unknown theme preset " .. preset)
	end
	return Theme.Merge(Theme.Merge(Theme.defaults, preset), overrides)
end
