local _, ns = ...
local Media, Backdrop, Glow = ns.Media, ns.Components.Backdrop, ns.Glow

-- Shared fixed-size aura artwork. Owners supply style/size and retain native
-- selection, container layout, combat deferral and lifetime responsibilities.
local AuraIcon = {}
ns.AuraIcon = AuraIcon

local DISPEL_TYPES = { "Magic", "Curse", "Disease", "Poison", "None" }
local dispelColorSchema = {}
for _, kind in ipairs(DISPEL_TYPES) do
	dispelColorSchema[#dispelColorSchema + 1] = {
		key = kind, type = "color", label = kind == "None" and "No dispel type" or kind,
		default = { AuraUtil.GetAuraBorderColor(kind):GetRGBA() },
	}
end

local durationFormatter
local function DurationFormatter()
	if not durationFormatter then
		durationFormatter = C_StringUtil.CreateSecondsFormatter()
		durationFormatter:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
		durationFormatter:SetRounding(Enum.SecondsFormatterRounding.Truncate)
		durationFormatter:SetCanRoundUpLastUnit(true)
		durationFormatter:SetMinInterval(Enum.SecondsFormatterInterval.Seconds)
		durationFormatter:SetMaxIntervalCurve(AuraContainerInbound.GetDefaultAuraDurationFormatter():GetMaxIntervalCurve())
		durationFormatter:SetDesiredUnitCount(1)
		durationFormatter:SetStripIntervalWhitespace(Enum.SecondsFormatterIntervalWhitespace.StripIgnoreLocale)
	end
	return durationFormatter
end
AuraIcon.DurationFormatter = DurationFormatter

AuraIcon.TEXT_POSITIONS = {
	{ "TOPLEFT", "Inside: top left" }, { "TOP", "Inside: top" }, { "TOPRIGHT", "Inside: top right" },
	{ "LEFT", "Inside: left" }, { "CENTER", "Inside: centre" }, { "RIGHT", "Inside: right" },
	{ "BOTTOMLEFT", "Inside: bottom left" }, { "BOTTOM", "Inside: bottom" }, { "BOTTOMRIGHT", "Inside: bottom right" },
}
AuraIcon.DURATION_POSITIONS = { { "below", "Below the icon" } }
for _, position in ipairs(AuraIcon.TEXT_POSITIONS) do AuraIcon.DURATION_POSITIONS[#AuraIcon.DURATION_POSITIONS + 1] = position end

-- Inside texts keep a 2px inset from the edges they sit on.
function AuraIcon.TextOffset(point)
	local x = point:find("LEFT") and 2 or point:find("RIGHT") and -2 or 0
	local y = point:find("TOP") and -2 or point:find("BOTTOM") and 2 or 0
	return x, y
end

function AuraIcon.PlaceText(text, region, point)
	text:ClearAllPoints()
	text:SetPoint(point, region, point, AuraIcon.TextOffset(point))
end

AuraIcon.GLOW_STYLES = { { "halo", "Soft halo" }, { "proc", "Proc flash" } }

-- The proc flash follows the icon size, and the halo is FramesUI compact
-- glow art whose reach is the art's: no style takes a glow size.
local function Hidden() return true end
local glowSchema = ns.Schema.Override(Glow.schema, "size", { hidden = Hidden })

-- Edited globally as the theme's "auras" group; every aura icon option
-- inherits from there unless a frame sets its own value.
local iconSchema = {
	{ key = "showDuration", type = "toggle", label = "Show time left", default = true },
	{ key = "durationPosition", type = "select", label = "Time position", values = AuraIcon.DURATION_POSITIONS, default = "CENTER" },
	{ key = "durationSize", type = "range", label = "Time text size", min = 6, max = 32, step = 1, default = 10 },
	{ key = "showCount", type = "toggle", label = "Show stacks", default = true },
	{ key = "countPosition", type = "select", label = "Stack position", values = AuraIcon.TEXT_POSITIONS, default = "BOTTOMRIGHT" },
	{ key = "countSize", type = "range", label = "Stack text size", min = 6, max = 32, step = 1, default = 10 },
	{ key = "font", type = "font", label = "Font", inherit = "font" },
	{ key = "fontOutline", type = "select", label = "Font outline", values = ns.Theme.OUTLINES, default = "OUTLINE" },
	{ key = "dispelBorder", type = "toggle", label = "Colour debuff border by type", default = true,
		tooltip = "Tint the entire icon frame using Debuff border colours. Disable to use Icon frame > Border colour for every icon. Works in combat." },
	{ key = "dispelColors", type = "group", label = "Debuff border colours", schema = dispelColorSchema },
	{ key = "dispelGlow", type = "group", label = "Debuff glow", defaults = { size = 8 },
		schema = ns.Schema.Concat({
			{ key = "enabled", type = "toggle", label = "Glow by debuff type", default = false,
				tooltip = "A soft glow around debuffs that have a dispel type, in its Debuff border colour. Debuffs without a type stay unlit. Works in combat." },
			{ key = "style", type = "select", label = "Glow style", values = AuraIcon.GLOW_STYLES, default = "halo",
				tooltip = "Soft halo: a soft glow just outside the icon. Proc flash: Blizzard's animated action button proc glow, tinted by debuff type." },
		}, glowSchema) },
	{ key = "border", type = "group", label = "Icon frame", schema = Backdrop.auraSchema,
		defaults = { size = 8, inset = 1, padding = 2, background = "None" } },
}

local themeSchema
AuraIcon.schema, themeSchema = ns.Schema.Inheriting(iconSchema, "auras.")
ns.Theme.schema[#ns.Theme.schema + 1] = { key = "auras", type = "group", label = "Aura icons", schema = themeSchema }

local dispelCurves = setmetatable({}, { __mode = "k" })
function AuraIcon.DispelColors(cfg, previous)
	if previous then
		local same = true
		for _, kind in ipairs(DISPEL_TYPES) do
			local r, g, b, a = ns.Util.UnpackColor(cfg.dispelColors[kind])
			local pr, pg, pb, pa = previous[kind]:GetRGBA()
			if r ~= pr or g ~= pg or b ~= pb or a ~= pa then same = false; break end
		end
		if same then return previous end
	end
	local colors = {}
	for _, kind in ipairs(DISPEL_TYPES) do colors[kind] = CreateColor(ns.Util.UnpackColor(cfg.dispelColors[kind])) end
	return colors
end

-- alpha (optional, below 1): every colour's alpha times it. The client keeps
-- one alpha per texture, so a glow registered for the engine's tint takes its
-- opacity from the curve, not from SetAlpha (the tint would replace it).
local function Faded(color, alpha)
	if alpha == 1 then return color end
	local r, g, b, a = color:GetRGBA()
	return CreateColor(r, g, b, (a or 1) * alpha)
end

function AuraIcon.DispelCurve(colors, alpha)
	alpha = alpha or 1
	local curves = dispelCurves[colors]
	if not curves then
		curves = {}
		dispelCurves[colors] = curves
	end
	if curves[alpha] then return curves[alpha] end
	local curve = C_CurveUtil.CreateColorCurve()
	curve:SetType(Enum.LuaCurveType.Step)
	curve:AddPoint(0, Faded(colors.None, alpha))
	curve:AddPoint(1, Faded(colors.Magic, alpha))
	curve:AddPoint(2, Faded(colors.Curse, alpha))
	curve:AddPoint(3, Faded(colors.Disease, alpha))
	curve:AddPoint(4, Faded(colors.Poison, alpha))
	curve:AddPoint(5, Faded(AuraUtil.GetAuraBorderColor("None"), alpha))
	curve:AddPoint(11, Faded(AuraUtil.GetAuraBorderColor("Bleed"), alpha))
	curve:AddPoint(12, Faded(AuraUtil.GetAuraBorderColor("None"), alpha))
	curves[alpha] = curve
	return curve
end

-- Hands the artwork to the engine, which fills it with the button's aura.
-- A button that shows another look meanwhile (ClickGrid's markers) lets go
-- of it with Unbind: the engine drives one duration text per button.
function AuraIcon.Bind(button)
	button:SetIcon(button.ufIcon)
	button:SetDurationCooldown(button.ufCooldown)
	button:SetApplicationCount(button.ufCount, {})
	button:SetDurationText(button.ufTime, { textFormatter = DurationFormatter() })
end

function AuraIcon.Unbind(button)
	button:ClearIcon()
	button:ClearDurationCooldown()
	button:ClearApplicationCount()
	button:ClearDurationText()
end

-- kind: the owner's key for this button's settings ("buffs", "slot1", ...).
-- opts: harmful (debuff art and dispel tint), clickThrough, cancelBuffs,
-- metricsRegion (a plain owner frame at the icon's scale).
function AuraIcon.Create(button, kind, preview, opts)
	ns.Perf:Count(preview and "sampleAuraButtonCreate" or "auraButtonCreate")
	opts = opts or {}
	button.ufKind = kind
	button.ufHarmful = opts.harmful == true
	button.ufPreview = preview and true or false
	-- The button includes the below-icon timer in its layout bounds. The
	-- artwork keeps its configured size, even when the container flows upwards.
	local iconFrame = CreateFrame("Frame", nil, button, "BackdropTemplate")
	iconFrame:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
	button.ufIconFrame = iconFrame

	local icon = iconFrame:CreateTexture(nil, "ARTWORK")
	button.ufIcon = icon

	local cooldown = CreateFrame("Cooldown", nil, iconFrame, "CooldownFrameTemplate")
	cooldown:SetHideCountdownNumbers(true)
	button.ufCooldown = cooldown
	-- A plain frame of the owner's, at the icon's scale: FramesUI border
	-- metrics are measured on it, never on the native button.
	button.ufMetricsRegion = opts.metricsRegion

	local cover = CreateFrame("Frame", nil, iconFrame)
	cover:SetAllPoints(iconFrame)
	button.ufCover = cover

	-- The engine fills registered texts immediately, before OnApply. It only
	-- sets the count's text, never its shown state, so Apply toggles the
	-- font string itself (no holder frame).
	button.ufCount = cover:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	button.ufCount:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -2, 2)
	button.ufTime = cover:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	if not preview then AuraIcon.Bind(button) end

	button.ufDispelTextures = {}
	button.ufCancels = opts.cancelBuffs and not button.ufHarmful or false
	button.ufClickThrough = opts.clickThrough == true
	if preview then
		button:EnableMouse(false)
	else
		button:EnableMouse(true)
		if opts.clickThrough then button:SetMouseClickEnabled(false) end
		button:SetTooltipAnchorPoint("ANCHOR_BOTTOMRIGHT", 0, 0)
		-- The native secure click handler cancels the button's current aura;
		-- addon code never reads its unit data or secret instance ID.
		-- Cancel on press before propagated input can start world mouselook.
		if button.ufCancels then
			button:SetCancelAuraButtons("RightButtonDown")
		end
	end
end

-- Mouse input on a live button. Without tooltips no hit tests run, except
-- the clicks that cancel a player buff. Out of combat only, as every restyle.
function AuraIcon.ApplyMouse(button, tooltips)
	if button.ufPreview or button.ufTooltips == tooltips then return end
	button.ufTooltips = tooltips
	local mouse = tooltips or button.ufCancels
	button:EnableMouse(mouse)
	if mouse then
		button:SetMouseMotionEnabled(tooltips)
		button:SetMouseClickEnabled(not button.ufClickThrough)
	end
end

function AuraIcon.TextRoom(cfg)
	return cfg.showDuration and cfg.durationPosition == "below" and cfg.durationSize + 2 or 0
end

function AuraIcon.ApplySwipe(button, swipe, showSwipeEdge)
	local enabled = swipe ~= "none"
	button.ufCooldown:SetDrawSwipe(enabled)
	button.ufCooldown:SetDrawEdge(enabled and showSwipeEdge ~= false)
	button.ufCooldown:SetDrawBling(enabled)
	button.ufCooldown:SetReverse(swipe == "reverse")
end

-- The icon artwork's inset inside its frame border. Keep a drawable centre
-- even at the smallest icon size.
local function ArtPadding(cfg, width, height)
	return cfg.border.enabled and math.min(cfg.border.padding, (math.min(width, height) - 2) / 2) or 0
end

-- Trims Blizzard's baked icon edge, then crops the longer side so the
-- artwork fills a non-square icon without stretching.
local ICON_TRIM = 0.08
function AuraIcon.TexCoords(width, height)
	local cropX, cropY = ICON_TRIM, ICON_TRIM
	if width > height then
		cropY = 0.5 - (0.5 - ICON_TRIM) * height / width
	elseif height > width then
		cropX = 0.5 - (0.5 - ICON_TRIM) * width / height
	end
	return cropX, 1 - cropX, cropY, 1 - cropY
end

-- Stacked above the artwork and swipe: the frame's border edges, then the
-- texts. Levels are set on every apply, since owners may relevel the button.
local function ApplyLayers(button, backdrop)
	local level = button.ufCooldown:GetFrameLevel()
	if backdrop and (backdrop.edgeFile or backdrop.raidBorder) then
		Backdrop.SetBorderLevel(button.ufIconFrame, level + 1)
	end
	button.ufCover:SetFrameLevel(level + 2)
end

function AuraIcon.Apply(button, cfg, width, height, dispelColors, swipe, showSwipeEdge)
	AuraIcon.ApplySwipe(button, swipe, showSwipeEdge)
	button:SetSize(width, height + AuraIcon.TextRoom(cfg))
	button.ufIconFrame:SetSize(width, height)
	ApplyLayers(button, Backdrop.ApplyToFixedSize(button.ufIconFrame, cfg.border, width, height, false))
	local pad = ArtPadding(cfg, width, height)
	button.ufIcon:SetTexCoord(AuraIcon.TexCoords(width - 2 * pad, height - 2 * pad))
	for _, region in ipairs({ button.ufIcon, button.ufCooldown }) do
		region:ClearAllPoints()
		region:SetPoint("TOPLEFT", button.ufIconFrame, "TOPLEFT", pad, -pad)
		region:SetPoint("BOTTOMRIGHT", button.ufIconFrame, "BOTTOMRIGHT", -pad, pad)
	end
	for _, entry in ipairs({ { button.ufCount, cfg.countSize }, { button.ufTime, cfg.durationSize } }) do
		Media:ApplyFont(entry[1], cfg.font, entry[2], cfg.fontOutline)
	end
	AuraIcon.PlaceText(button.ufCount, button.ufIconFrame, cfg.countPosition)
	if cfg.durationPosition == "below" then
		button.ufTime:ClearAllPoints()
		button.ufTime:SetPoint("TOP", button.ufIconFrame, "BOTTOM", 0, -1)
	else
		AuraIcon.PlaceText(button.ufTime, button.ufIconFrame, cfg.durationPosition)
	end
	button.ufCount:SetShown(cfg.showCount)
	button.ufTime:SetShown(cfg.showDuration)
	AuraIcon.ApplyDispelBorder(button, cfg, width, height, dispelColors)
	AuraIcon.ApplyDispelGlow(button, cfg, width, height, dispelColors)
end

-- Per button: which style drew the border last (LEGACY or FRAMESUI), what
-- its dispel textures were registered with, and for the legacy style the
-- reused border settings (the icon border without a background).
local LEGACY, FRAMESUI = "legacy", "framesui"
local dispelBorders = setmetatable({}, { __mode = "k" })
-- Per button: its FramesUI compact borders by size and border cell. A
-- border's pieces cannot be resized or released, so each size keeps its own.
local compactBorders = setmetatable({}, { __mode = "k" })

local function DispelState(button)
	local state = dispelBorders[button]
	if not state then
		state = { border = {} }
		dispelBorders[button] = state
	end
	return state
end

-- Registration is expensive in the engine (options are copied and the
-- button redrawn per texture): callers register only when the texture set,
-- its geometry or the colours change.
-- Unregisters the border pieces (ufDispelTextures) and the FramesUI
-- halo's glow pieces (ufGlowTextures).
local function UnregisterDispel(button)
	if not button.ufPreview then
		for _, texture in ipairs(button.ufDispelTextures) do button:RemoveDispelTypeTexture(texture) end
		for _, texture in ipairs(button.ufGlowTextures or {}) do button:RemoveDispelTypeTexture(texture) end
	end
	button.ufDispelTextures, button.ufGlowTextures = {}, nil
end

-- typedOnly: debuffs without a dispel type leave the pieces unlit (glow).
-- alpha: the glow's opacity, carried by the curve (AuraIcon.DispelCurve).
local function RegisterDispel(button, textures, dispelColors, list, typedOnly, alpha)
	if not button.ufPreview then ns.Perf:Begin("dispel registration") end
	for _, texture in ipairs(textures) do
		list[#list + 1] = texture
		if not button.ufPreview then
			button:AddDispelTypeTexture(texture, {
				style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
				showWhenHarmful = true, showWhenHelpful = false, showWithoutDispelType = not typedOnly,
				customDispelColorCurve = AuraIcon.DispelCurve(dispelColors, alpha),
			})
			ns.Perf:Count("auraDispelRegister")
			if typedOnly then ns.Perf:Count("auraGlowRegister") end
		end
	end
	if not button.ufPreview then ns.Perf:End("dispel registration") end
end

-- The button's compact border for this size, made on first use; with glow
-- pieces when it shows the halo. Its pieces sit on ufCover, above the
-- cooldown swipe, under the texts. They are handed to us (tint = false): we
-- colour and show them while unregistered.
local function CompactBorderFor(button, cfg, width, height, halo)
	local cell = ns.Components.Border.Metrics(button.ufMetricsRegion or button.ufIconFrame, cfg)
	local key = width .. "x" .. height .. "@" .. cell .. (halo and "+glow" or "")
	local borders = compactBorders[button]
	if not borders then
		borders = {}
		compactBorders[button] = borders
	end
	if not borders[key] then
		ns.Perf:Count("auraCompactBorder")
		borders[key] = ns.UI.context:CompactBorder(button.ufCover, {
			anchor = button.ufIconFrame, width = width, height = height, borderSize = cell,
			tint = false, layer = "ARTWORK", glow = halo or nil,
		})
		-- The halo's opacity rides in its colour (one alpha per texture): drop
		-- the theme opacity the border wrote into its glow pieces.
		for _, piece in ipairs(select(2, borders[key]:GetTextures()) or {}) do piece:SetAlpha(1) end
	end
	return borders[key]
end

local function SetPiecesShown(textures, shown)
	for _, texture in ipairs(textures or {}) do texture:SetShown(shown) end
end

-- Hides every compact border of the button but `keep`. Call it only after
-- UnregisterDispel: the engine owns the shown state of registered pieces.
local function HideCompactBorders(button, keep)
	for _, border in pairs(compactBorders[button] or {}) do
		if border ~= keep then
			local lines, glows = border:GetTextures()
			SetPiecesShown(lines, false)
			SetPiecesShown(glows, false)
		end
	end
end

-- Whether the button shows its dispel glow as the FramesUI halo: the compact
-- border's glow pieces, with no holder frame (FUM-41).
local function CompactHalo(button, cfg)
	local glow = cfg.dispelGlow
	return button.ufHarmful and glow and glow.enabled and glow.style ~= "proc"
		and ns.Components.Border.IsFramesUI(cfg.border) or false
end

-- The legacy style's dispel border: a second backdrop over the icon frame,
-- made the first time a legacy harmful icon needs it.
local function LegacyBorderFrame(button)
	if not button.ufBorder then
		ns.Perf:Begin("aura dispel border frame")
		button.ufBorder = CreateFrame("Frame", nil, button.ufCover, "BackdropTemplate")
		button.ufBorder:SetAllPoints(button.ufIconFrame)
		ns.Perf:End("aura dispel border frame")
	end
	return button.ufBorder
end

-- The FramesUI style: one compact border of 4 corners (8 pieces above two
-- cells) is the whole edge. On a harmful icon with type colouring the
-- engine tints its pieces; otherwise they take the border colour. The halo
-- is the same border's glow pieces, tinted for typed debuffs only; its
-- opacity changes keep the registration.
local function ApplyCompactBorder(button, cfg, width, height, dispelColors, state)
	-- What the border drew from, for a re-measure after a scale change.
	state.cfg, state.width, state.height = cfg, width, height
	local halo = CompactHalo(button, cfg)
	local border = CompactBorderFor(button, cfg.border, width, height, halo)
	local tinted = cfg.dispelBorder and button.ufHarmful or false
	local lines, glows = border:GetTextures()
	local opacity = glows and cfg.dispelGlow.opacity or nil
	button.ufGlowAlpha = opacity
	local same = state.style == FRAMESUI and state.compact == border and state.tinted == tinted
		and state.colors == dispelColors
	-- Only the halo's opacity changed: renew the glow pieces' curve alone.
	if same and glows and state.glowOpacity ~= opacity and not button.ufPreview then
		for _, texture in ipairs(button.ufGlowTextures or {}) do button:RemoveDispelTypeTexture(texture) end
		button.ufGlowTextures = {}
		RegisterDispel(button, glows, dispelColors, button.ufGlowTextures, true, opacity)
		state.glowOpacity = opacity
	end
	if not (same and state.glowOpacity == opacity) then
		state.style, state.compact, state.tinted, state.colors = FRAMESUI, border, tinted, dispelColors
		state.glowOpacity = opacity
		UnregisterDispel(button)
		HideCompactBorders(button, border)
		if button.ufBorder then button.ufBorder:Hide() end
		SetPiecesShown(lines, true)
		SetPiecesShown(glows, true)
		if tinted then RegisterDispel(button, lines, dispelColors, button.ufDispelTextures) end
		if glows then
			button.ufGlowTextures = {}
			RegisterDispel(button, glows, dispelColors, button.ufGlowTextures, true, opacity)
		end
	end
	state.halo = glows and border or nil
	if not tinted then
		local r, g, b, a = ns.Util.UnpackColor(cfg.border.color)
		for _, line in ipairs(lines) do line:SetVertexColor(r, g, b, a) end
	end
end

function AuraIcon.ApplyDispelBorder(button, cfg, width, height, dispelColors)
	local state = DispelState(button)
	if ns.Components.Border.IsFramesUI(cfg.border) then
		return ApplyCompactBorder(button, cfg, width, height, dispelColors, state)
	end
	if state.style == FRAMESUI then
		UnregisterDispel(button)
		HideCompactBorders(button)
	end
	state.halo, button.ufGlowAlpha = nil, nil
	local enabled = cfg.border.enabled and cfg.dispelBorder and button.ufHarmful or false
	local border = state.border
	for key, value in pairs(cfg.border) do border[key] = value end
	border.background = "None"
	local info = enabled and Backdrop.Info(border) or nil
	-- Unchanged artwork, size and colours keep the engine's tint; only the
	-- icon frame's border, which applying the icon backdrop recoloured, is
	-- hidden again.
	if state.style == LEGACY and state.enabled == enabled and state.info == info and state.width == width
		and state.height == height and state.colors == dispelColors then
		if state.registered then Backdrop.SetBorderColor(button.ufIconFrame, 0, 0, 0, 0) end
		return
	end
	state.style, state.enabled, state.info, state.colors = LEGACY, enabled, info, dispelColors
	state.width, state.height, state.compact = width, height, nil
	state.registered = false
	-- Re-register after applying the backdrop: its setters reset vertex
	-- colours, and inbound options are copied by the engine, not shared.
	UnregisterDispel(button)
	if not enabled then
		if button.ufBorder then
			button.ufBorder:Hide()
			Backdrop.ApplyTo(button.ufBorder, { enabled = false })
		end
		return
	end
	local frame = LegacyBorderFrame(button)
	frame:Show()
	local backdrop = Backdrop.ApplyToFixedSize(frame, border, width, height, false)
	if backdrop and (backdrop.edgeFile or backdrop.raidBorder) then
		state.registered = true
		Backdrop.SetBorderColor(button.ufIconFrame, 0, 0, 0, 0)
		RegisterDispel(button, Backdrop.BorderTextures(frame), dispelColors, button.ufDispelTextures)
	end
end

-- A new physical pixel (ns.UI:OnPixelChange): every FramesUI aura border
-- takes a new cell from its owner frame, with the configured sizes it last
-- drew, never the button's own (secret) size. Aura buttons are forbidden in
-- combat, so the re-measure waits for its end.
local scaleWatcher = {}
function AuraIcon.RemeasureBorders()
	if InCombatLockdown() then
		ns.AfterCombat:Queue("restyle", scaleWatcher, AuraIcon.RemeasureBorders)
		return
	end
	local denied = false
	for button, state in pairs(dispelBorders) do
		if state.style == FRAMESUI then
			local ok = pcall(AuraIcon.ApplyDispelBorder, button, state.cfg, state.width, state.height, state.colors)
			denied = denied or not ok
		end
	end
	if denied then ns.AfterCombat:Queue("restyle", scaleWatcher, AuraIcon.RemeasureBorders) end
end

ns.UI:OnPixelChange(function() AuraIcon.RemeasureBorders() end)

-- The engine owns the glow pieces' colour and shown state, like the
-- border's; only types with a dispel colour light up. Geometry and opacity
-- changes keep the registration; colours, style and toggles renew it.
-- Holders are created on first use, below the cover, so the border and texts
-- stay on top of the glow. The FramesUI style's halo has no holder: it is
-- the compact border's glow pieces, and its reach is the art's, not size.
local dispelGlows = setmetatable({}, { __mode = "k" })
local glowHolders = setmetatable({}, { __mode = "k" })

-- A button's glow holder for `style` ("halo" or "proc"), if created.
function AuraIcon.GetGlowHolder(button, style)
	local holders = glowHolders[button]
	return holders and holders[style]
end

local function GlowHolder(button, style)
	local holders = glowHolders[button] or {}
	glowHolders[button] = holders
	if not holders[style] then
		holders[style] = style == "proc" and Glow.CreateProc(button.ufIconFrame) or Glow.Create(button.ufIconFrame)
	end
	return holders[style]
end

-- The shown glow of a button, if any: its holder, or in the FramesUI style
-- its compact border's glow pieces ({ textures = pieces }).
local compactGlows = setmetatable({}, { __mode = "k" })
function AuraIcon.GetGlow(button)
	local state = dispelGlows[button]
	if state and state.active then return state.active end
	local border = dispelBorders[button] and dispelBorders[button].halo
	if not border then return nil end
	if not compactGlows[border] then compactGlows[border] = { textures = select(2, border:GetTextures()) } end
	return compactGlows[border]
end

function AuraIcon.ApplyDispelGlow(button, cfg, width, height, dispelColors)
	local glow = cfg.dispelGlow
	local enabled = glow and glow.enabled and button.ufHarmful or false
	local style = enabled and (glow.style == "proc" and "proc" or "halo") or nil
	-- The FramesUI halo is part of the compact border (ApplyDispelBorder).
	if CompactHalo(button, cfg) then style = nil end
	local active = style and GlowHolder(button, style) or nil
	for _, holder in pairs(glowHolders[button] or {}) do holder:SetShown(holder == active) end
	if style == "proc" then
		Glow.ApplyProc(active, glow, width, height)
	elseif active then
		-- From the artwork's edge: border art draws its line anywhere within
		-- the edge, so the halo starts under the border to leave no gap.
		-- The halo is FramesUI compact glow art in the legacy styles too.
		local pad = ArtPadding(cfg, width, height)
		active:ClearAllPoints()
		active:SetPoint("TOPLEFT", button.ufIconFrame, "TOPLEFT", pad, -pad)
		active:SetPoint("BOTTOMRIGHT", button.ufIconFrame, "BOTTOMRIGHT", -pad, pad)
		local cell = Glow.Metrics(button.ufMetricsRegion or button.ufIconFrame)
		Glow.Compact(active, width - 2 * pad, height - 2 * pad, cell, glow.opacity)
	end
	local state = dispelGlows[button]
	if not (state or active) then return end
	local textures = active and active.textures or nil
	if state and state.active == active and state.colors == dispelColors and state.textures == textures then return end
	dispelGlows[button] = { active = active, colors = dispelColors, textures = textures }
	-- Pieces a new halo size replaced leave the engine before they hide.
	local replaced = state and state.active == active and state.textures ~= textures and state.textures or nil
	if not button.ufPreview and state and state.textures then
		for _, texture in ipairs(state.textures) do button:RemoveDispelTypeTexture(texture) end
	end
	for _, texture in ipairs(replaced or {}) do texture:Hide() end
	if button.ufPreview or not active then return end
	for _, texture in ipairs(active.textures) do
		button:AddDispelTypeTexture(texture, {
			style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
			showWhenHarmful = true, showWhenHelpful = false, showWithoutDispelType = false,
			customDispelColorCurve = AuraIcon.DispelCurve(dispelColors),
		})
		ns.Perf:Count("auraDispelRegister")
		ns.Perf:Count("auraGlowRegister")
	end
end

function AuraIcon.DrawSample(button, aura, dispelColors)
	button.ufIcon:SetTexture(aura.icon)
	button.ufCount:SetText((aura.applications or 1) > 1 and aura.applications or "")
	local duration = aura.duration or 0
	local remaining = aura.remaining or duration
	button.ufTime:SetText(duration > 0 and DurationFormatter():Format(remaining) or "")
	if duration > 0 then
		button.ufCooldown:SetCooldown(GetTime() - (duration - remaining), duration)
		button.ufCooldown:Pause()
		button.ufCooldown:Show()
	else
		button.ufCooldown:Hide()
	end
	if button.ufHarmful then
		local color = dispelColors[aura.dispelName or "None"] or AuraUtil.GetAuraBorderColor(aura.dispelName)
		for _, texture in ipairs(button.ufDispelTextures) do texture:SetVertexColor(color:GetRGBA()) end
		local glow = AuraIcon.GetGlow(button)
		local typed = aura.dispelName ~= nil and aura.dispelName ~= "None"
		-- The FramesUI halo's opacity rides in its colour (one alpha per
		-- texture); a legacy halo's holder carries it.
		local r, g, b, a = color:GetRGBA()
		local alpha = (a or 1) * (button.ufGlowAlpha or 1)
		for _, texture in ipairs(glow and glow.textures or {}) do
			texture:SetVertexColor(r, g, b, alpha)
			texture:SetShown(typed)
		end
	end
end
