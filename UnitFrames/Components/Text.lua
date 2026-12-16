local _, ns = ...
local Media, Util = ns.Media, ns.Util

--[[
A single line of text. Accepts secret strings and numbers: they render
normally, they just can't be read back (GetText returns a secret).

spec (optional):
  host     frame the text spans (left edge to right edge, minus `inset`), so
           the alignment option actually moves the text. Without a host the
           owner anchors the text itself.
  formats  list of format ids (Core/Formats.lua): makes the text a slot that
           shows a preset or custom pieces of text sources. The owner decides
           when to fill it (ShowSample/ShowLive, or an oUF tag).
  context  what the slot's host provides ({ player = true } on the player
           frame); decides which sources and presets it offers and shows.

A slot's `format` is a preset id or "custom". Custom slots show up to
Text.PIECES pieces (piece1, ...: source, before, after) and choose what
happens while casting. The first switch to Custom copies the selected
preset into the pieces; later switches keep the custom edits, and "Edit as
custom text" replaces them with a fresh copy of the selected preset.
]]
local Text = ns.Component:Extend("Text")

-- Cold Forever starts can leave custom-font text blank despite SetFont
-- succeeding. The verified repair is a built-in/configured font round trip
-- on populated text. Wait for a visible update and one rendered frame;
-- creation-time font seeding alone does not repair it.
local fontWaiting, fontPending = {}, {}
local fontDriver, nativeSetText, nativeSetFormattedText

local function StopFontDriver()
	if fontDriver and not next(fontPending) then
		fontDriver:SetScript("OnUpdate", nil)
		fontDriver:Hide()
	end
end

local function ResetPendingFonts()
	for text, rendered in pairs(fontPending) do
		if rendered then
			fontPending[text] = nil
			local cfg, fs = text.resolved, text.frame
			fs:SetFont(GameFontNormal:GetFont())
			Media:ApplyFont(fs, cfg.font, cfg.size, cfg.outline)
		else
			fontPending[text] = true
		end
	end
	StopFontDriver()
end

local function QueueFontReset(fs)
	local visible = fs:IsVisible()
	if issecretvalue(visible) or not visible then return end
	fontPending[fontWaiting[fs]] = false
	fontWaiting[fs] = nil
	-- Return to native setters: no wrapper cost on subsequent data updates.
	fs.SetText, fs.SetFormattedText = nil, nil
	if not fontDriver then fontDriver = CreateFrame("Frame") end
	fontDriver:SetScript("OnUpdate", ResetPendingFonts)
	fontDriver:Show()
end

local function FirstText(fs, value)
	nativeSetText(fs, value)
	if issecretvalue(value) or (value ~= nil and value ~= "") then QueueFontReset(fs) end
end

local function FirstFormattedText(fs, ...)
	nativeSetFormattedText(fs, ...)
	QueueFontReset(fs)
end

Text.JUSTIFY = {
	{ "LEFT", "Left" },
	{ "CENTER", "Centre" },
	{ "RIGHT", "Right" },
}

Text.schema = {
	{ key = "enabled", type = "toggle", label = "Enabled", default = true },
	{ key = "font", type = "font", label = "Font", inherit = "font" },
	{ key = "size", type = "range", label = "Size", min = 6, max = 40, step = 1, inherit = "fontSize" },
	{ key = "outline", type = "select", label = "Outline", values = ns.Theme.OUTLINES, inherit = "fontOutline" },
	{ key = "shadow", type = "toggle", label = "Shadow", default = true },
	{ key = "color", type = "color", label = "Colour", default = { 1, 1, 1, 1 } },
	{ key = "justifyH", type = "select", label = "Alignment", values = Text.JUSTIFY, default = "CENTER" },
	{ key = "rotation", type = "select", label = "Rotation", default = 0,
		values = { { 0, "Horizontal" }, { -90, "Clockwise 90°" }, { 90, "Counterclockwise 90°" } } },
}

Text.VERTICAL = {
	{ "auto", "Automatic" },
	{ "middle", "Middle" },
	{ "top", "Top" },
	{ "bottom", "Bottom" },
}

local HOST_OPTIONS = {
	{ key = "vertical", type = "select", label = "Vertical position", values = Text.VERTICAL, default = "auto",
		tooltip = "Automatic: middle, or decided by the owner (e.g. moves up to make room for a text below)." },
	{ key = "inset", type = "range", label = "Edge inset", min = 0, max = 30, step = 1, default = 4,
		tooltip = "Distance from the left and right edge." },
	{ key = "offsetX", type = "range", label = "Offset X", min = -100, max = 100, step = 1, default = 0 },
	{ key = "offsetY", type = "range", label = "Offset Y", min = -50, max = 50, step = 1, default = 0 },
}

-- Slots ---------------------------------------------------------------------

Text.PIECES = 4
Text.CUSTOM = "custom"

Text.WHILE_CASTING = {
	{ "keep", "Keep this text" },
	{ "spell", "Show the spell name" },
}

Text.WHILE_STATUS = {
	{ "status", "Show Dead / Offline" },
	{ "keep", "Keep the values" },
}

local function PieceKey(i)
	return "piece" .. i
end

-- Source choices a host can show, labelled by group ("Health: Max").
local function SourceValues(context)
	return function()
		local values = { { "none", "None" } }
		for _, source in ipairs(ns.TextSources.list) do
			if ns.TextTemplate.Available(source, context) then
				values[#values + 1] = { source.id, source.group .. ": " .. source.label }
			end
		end
		return values
	end
end

-- Whether `pieces` show a source marked `flag` (a level, threat), which
-- the slot can tint (TextSources.TINTS).
local function Shows(pieces, flag)
	for _, piece in ipairs(pieces) do
		local source = piece.source and ns.TextSources.Get(piece.source)
		if source and source[flag] then return true end
	end
	return false
end

local function CustomPieces(cfg)
	local pieces = {}
	for i = 1, Text.PIECES do pieces[i] = cfg[PieceKey(i)] end
	return pieces
end

local function SlotShows(cfg, flag)
	if cfg.format == Text.CUSTOM then return Shows(CustomPieces(cfg), flag) end
	return Shows(ns.Formats.Get(cfg.format).pieces, flag)
end

-- Writes `presetId` (on a host with `context`) into a slot's override
-- group as its custom pieces and selects Custom: all pieces, casting
-- behaviour and the initialised flag at once, as independent tables.
function Text.WriteCustom(group, presetId, context)
	local pieces, whileCasting = ns.Formats.Pieces(presetId, context)
	for i = 1, Text.PIECES do
		group[PieceKey(i)] = pieces[i] or { source = "none", before = "", after = "" }
	end
	group.whileCasting = whileCasting
	group.whileStatus = "status"
	group.customInitialized = true
	group.format = Text.CUSTOM
end

--[[
Makes a copied slot override group (`group`, a copy of `source`'s effective
values) valid on a host with `context`: pieces the host can't show become
"none" in place, also retained custom pieces behind a preset. A selected
preset the host can't show at all becomes "none"; one it can partly show
becomes custom pieces with the rest switched off.
]]
function Text.AdaptCopy(group, source, context)
	for i = 1, Text.PIECES do
		local key = PieceKey(i)
		local id = source[key] and source[key].source
		local available = ns.TextSources.Get(id or "none")
		if id and id ~= "none" and not (available and ns.TextTemplate.Available(available, context)) then
			group[key] = ns.Util.Merge(ns.Util.Copy(group[key] or {}), { source = "none" })
		end
	end
	local format = source.format
	if format ~= Text.CUSTOM then
		local availability = ns.Formats.Availability(format, context)
		if availability == "none" then
			group.format = "none"
		elseif availability == "some" then
			Text.WriteCustom(group, format, context)
		end
	end
	return group
end

-- A source option (TextSources.OPTIONS), shown for sources that use it.
local function PieceOption(key)
	for _, opt in ipairs(ns.TextSources.OPTIONS) do
		if opt.key == key then
			return { key = key, type = "select", label = opt.label, values = opt.values, default = opt.default,
				hidden = function(cfg)
					local source = ns.TextSources.Get(cfg.source)
					return not (source and source.options and source.options[key])
				end }
		end
	end
end

local function SlotSchema(spec)
	local context = spec.context
	local function NotCustom(cfg) return cfg.format ~= Text.CUSTOM end
	local schema = {
		{ key = "format", type = "select", label = "Shows", default = "none",
			searchValues = ns.Formats.SearchValues(spec.formats, context),
			values = ns.Formats.Values(spec.formats, context, { { Text.CUSTOM, "Custom" } }),
			onSet = function(group, value, before)
				if value == Text.CUSTOM and not before.customInitialized and before.format ~= Text.CUSTOM then
					Text.WriteCustom(group, before.format, context)
				end
			end },
		{ key = "customize", type = "action", label = "Edit as custom text",
			tooltip = "Copy this preset into custom pieces and show them. Replaces earlier custom edits. Custom pieces hide their own spaces and separators when they're empty, so missing data no longer leaves a gap.",
			hidden = function(cfg) return cfg.format == Text.CUSTOM or cfg.format == "none" end,
			invoke = function(store, path)
				store:Edit(path:match("^(.*)%.[^%.]+$"), function(group, resolved)
					Text.WriteCustom(group, resolved.format, context)
				end)
			end },
		{ key = "whileCasting", type = "select", label = "While casting", values = Text.WHILE_CASTING,
			default = "keep", hidden = NotCustom },
		{ key = "whileStatus", type = "select", label = "While dead or offline", values = Text.WHILE_STATUS,
			default = "status", hidden = NotCustom,
			tooltip = "Health and power values make way for Dead or Offline: the first health value shows the word, other values and their separators disappear. Texts showing the Offline / dead source keep their values." },
		{ key = "levelColor", type = "toggle", label = "Colour level by difficulty", default = false,
			hidden = function(cfg) return not SlotShows(cfg, "difficulty") end,
			tooltip = "Colours only the level, in the game's difficulty colours, for units you can attack. Other units and the rest of the text keep the text colour." },
		{ key = "threatColor", type = "toggle", label = "Colour threat by stage", default = false,
			hidden = function(cfg) return not SlotShows(cfg, "threatStage") end,
			tooltip = "Colours only the threat %, in the theme's threat colours: low below 50%, medium from 50%, high from 80% and aggro at 100%. The rest of the text keeps the text colour. Works in combat." },
		-- Distinguishes retained custom edits (even an empty slot) from none yet.
		{ key = "customInitialized", type = "toggle", label = "Custom text set up", default = false,
			internal = "Records whether the slot has retained custom text pieces",
			hidden = function() return true end },
	}
	for i = 1, Text.PIECES do
		schema[#schema + 1] = { key = PieceKey(i), type = "group", label = "Piece " .. i, inline = true,
			hidden = NotCustom, schema = {
				{ key = "source", type = "select", label = "Source", values = SourceValues(context), default = "none",
					tooltip = "Values that are often missing should carry the separator next to them, so it disappears with them." },
				PieceOption("number"),
				PieceOption("decimals"),
				{ key = "before", type = "text", label = "Text before", default = "",
					hidden = function(cfg) return cfg.source == "none" end,
					tooltip = "Shown only when this piece has text, e.g. \" / \" before Health: Max." },
				{ key = "after", type = "text", label = "Text after", default = "",
					hidden = function(cfg) return cfg.source == "none" end,
					tooltip = "Shown only when this piece has text." },
			} }
	end
	return schema
end

function Text.BuildSchema(spec)
	spec = spec or {}
	local slot = spec.formats and SlotSchema(spec) or {}
	return ns.Schema.Concat(slot, Text.schema, spec.host and HOST_OPTIONS or {})
end

function Text:OnCreate(parent)
	self.frame = parent:CreateFontString(nil, "OVERLAY")
	nativeSetText = nativeSetText or self.frame.SetText
	nativeSetFormattedText = nativeSetFormattedText or self.frame.SetFormattedText
	fontWaiting[self.frame] = self
	self.frame.SetText, self.frame.SetFormattedText = FirstText, FirstFormattedText
end

function Text:OnApply(cfg)
	local fs = self.frame
	Media:ApplyFont(fs, cfg.font, cfg.size, cfg.outline)
	if cfg.shadow then
		fs:SetShadowColor(0, 0, 0, 1)
		fs:SetShadowOffset(1, -1)
	else
		fs:SetShadowOffset(0, 0)
	end
	self:ApplyColor()
	fs:SetJustifyH(cfg.justifyH)
	fs:SetJustifyV("MIDDLE")
	fs:SetWordWrap(false)
	if (self.appliedRotation or 0) ~= cfg.rotation then fs:SetRotation(math.rad(cfg.rotation)) end
	self.appliedRotation = cfg.rotation
	self:Layout()
	self.template = self:CompileTemplate(cfg)
end

-- The slot's template: a fully available preset shares the preset's own
-- (also behind its [uf:<id>] tag); the rest compile for this host.
function Text:CompileTemplate(cfg)
	local Formats = ns.Formats
	local format = self.spec.formats and cfg.format or "none"
	if format == Text.CUSTOM then
		return ns.TextTemplate.Get({ pieces = CustomPieces(cfg), whileCasting = cfg.whileCasting,
			whileStatus = cfg.whileStatus, levelColor = cfg.levelColor, threatColor = cfg.threatColor }, self.spec.context)
	end
	local preset = Formats.Get(format)
	local levelColor = cfg.levelColor and Shows(preset.pieces, "difficulty")
	local threatColor = cfg.threatColor and Shows(preset.pieces, "threatStage")
	if not levelColor and not threatColor and not preset.relative
		and Formats.Availability(preset.id, self.spec.context) == "all" then
		return preset.template
	end
	return ns.TextTemplate.Get({ pieces = preset.pieces, whileCasting = preset.whileCasting, levelColor = levelColor,
		threatColor = threatColor }, self.spec.context)
end

function Text:GetTemplate()
	return self.template
end

-- The preset id whose shared [uf:<id>] tag shows this slot, if any.
function Text:GetPresetTag()
	local format = self:GetFormat()
	if format ~= Text.CUSTOM and format ~= "none" and self.template == ns.Formats.Get(format).template then
		return format
	end
end

-- Whether the text starts with the unit's name (optionally after its level).
function Text:LeadsWithName()
	local sources = self.template.sources
	return sources[1] == "name" or (sources[1] == "level" and sources[2] == "name")
end

function Text:OnRelease()
	fontWaiting[self.frame], fontPending[self] = nil, nil
	self.frame.SetText, self.frame.SetFormattedText = nil, nil
	StopFontDriver()
	self.template = nil
end

-- Transient room for an adjacent indicator, not a saved text-style override.
function Text:SetLeadingSpace(space)
	self.leadingSpace = space
	self:Layout()
end

-- Transient room kept free at the right end, for a text sharing the line.
function Text:SetTrailingSpace(space)
	if self.trailingSpace == space then return end
	self.trailingSpace = space
	self:Layout()
end

function Text:Layout()
	local cfg, fs = self.resolved, self.frame
	if not cfg then return end
	local host = self.spec.host
	if host then
		if cfg.rotation ~= 0 then
			local width = math.max(1, (self.hostHeight or cfg.size) - cfg.inset * 2 - (self.leadingSpace or 0))
			local height = self.hostWidth or cfg.size
			local textHeight = (cfg.size + 2) * (self.lineCount or 1)
			local vertical = cfg.vertical == "auto" and (self.autoVertical or "middle") or cfg.vertical
			local offset = cfg.vertical == "auto" and (self.autoOffset or 0) or 0
			if vertical == "top" then offset = (height - textHeight) / 2
			elseif vertical == "bottom" then offset = -(height - textHeight) / 2 end
			local direction = cfg.rotation == 90 and 1 or -1
			local pivot = cfg.justifyH == "LEFT" and width / 2 or cfg.justifyH == "RIGHT" and -width / 2 or 0
			local x = cfg.offsetX - direction * offset + pivot
			local y = cfg.offsetY - direction * pivot
			local layout = self.textLayout
			if layout and layout.rotation == cfg.rotation and layout.width == width and layout.height == height
				and layout.x == x and layout.y == y and layout.textHeight == textHeight and layout.justifyH == cfg.justifyH then return end
			fs:ClearAllPoints()
			fs:SetPoint("CENTER", host, "CENTER", x, y)
			fs:SetSize(width, textHeight)
			self.textLayout = { rotation = cfg.rotation, width = width, height = height,
				x = x, y = y, textHeight = textHeight, justifyH = cfg.justifyH }
			ns.Perf:Count("textLayoutWrite")
			return
		end
		local vertical = cfg.vertical
		if vertical == "auto" then
			vertical = self.autoVertical or "middle"
		end
		-- top/bottom sit 1px inside the edge; middle is centred.
		local edge, y = "", cfg.offsetY
		if cfg.vertical == "auto" then
			y = y + (self.autoOffset or 0)
		end
		if vertical == "top" then
			edge, y = "TOP", y - 1
		elseif vertical == "bottom" then
			edge, y = "BOTTOM", y + 1
		end
		local left = cfg.inset + cfg.offsetX + (self.leadingSpace or 0)
		local right = -cfg.inset + cfg.offsetX - (self.trailingSpace or 0)
		local layout = self.textLayout
		if layout and layout.edge == edge and layout.left == left and layout.right == right and layout.y == y then return end
		fs:ClearAllPoints()
		fs:SetSize(0, 0)
		fs:SetPoint(edge .. "LEFT", host, edge .. "LEFT", left, y)
		fs:SetPoint(edge .. "RIGHT", host, edge .. "RIGHT", right, y)
		self.textLayout = { edge = edge, left = left, right = right, y = y }
		ns.Perf:Count("textLayoutWrite")
	end
end

function Text:SetHostSize(width, height)
	if self.hostWidth == width and self.hostHeight == height then return end
	self.hostWidth, self.hostHeight = width, height
	self:Layout()
end

function Text:SetLineCount(count)
	if self.lineCount == count then return end
	self.lineCount = count
	self:Layout()
end

-- Where "auto" vertical position goes ("middle", "top", "bottom"), plus a
-- plain y offset (e.g. a line of a centred block); set by the owner before
-- applying. No offset clears it.
function Text:SetAutoVertical(vertical, offset)
	self.autoVertical, self.autoOffset = vertical, offset
end

function Text:GetFormat()
	return self.resolved.format or "none"
end

-- Data API ------------------------------------------------------------------

-- Transient status colour; the condition may be secret. Keep the configured
-- colour as the native false branch, including after a style reapplication.
function Text:SetColorCondition(condition, color)
	if color then
		self.conditionStorage = self.conditionStorage or {}
		self.conditionStorage.condition, self.conditionStorage.color = condition, color
		self.colorCondition = self.conditionStorage
	else
		self.colorCondition = nil
		if self.conditionStorage then
			self.conditionStorage.condition, self.conditionStorage.color = nil, nil
		end
	end
	self:ApplyColor()
end

-- Plain colour blended over the configured one at `amount` (0..1, default 1)
-- (a dead unit); nil removes it. A colour condition still draws on top.
function Text:SetTint(r, g, b, amount)
	if r == nil then
		self.tint = nil
	else
		self.tintStorage = self.tintStorage or {}
		self.tint = self.tintStorage
		self.tint[1], self.tint[2], self.tint[3], self.tint[4] = r, g, b, math.min(amount or 1, 1)
	end
	self:ApplyColor()
end

-- The configured colour with the tint blended in.
function Text:BaseColor()
	local r, g, b, a = Util.UnpackColor(self.resolved.color)
	local tint = self.tint
	if not tint then return r, g, b, a end
	local t = tint[4]
	return r + (tint[1] - r) * t, g + (tint[2] - g) * t, b + (tint[3] - b) * t, a
end

function Text:ApplyColor()
	-- Reused: CreateColor copies every ColorMixin method into a new table.
	if self.baseColor then
		self.baseColor:SetRGBA(self:BaseColor())
	else
		self.baseColor = CreateColor(self:BaseColor())
	end
	local override = self.colorCondition
	if override and ns.Caps.curves then
		local color = C_CurveUtil.EvaluateColorFromBoolean(override.condition,
			override.color, self.baseColor)
		self.frame:SetTextColor(color:GetRGBA())
	else
		self.frame:SetTextColor(self.baseColor:GetRGBA())
	end
end

function Text:SetText(text)
	self.frame:SetText(text)
end

function Text:SetFormattedText(fmt, ...)
	self.frame:SetFormattedText(fmt, ...)
end

function Text:SetTextColor(r, g, b, a)
	self.frame:SetTextColor(r, g, b, a or 1)
end

-- Fills the text from its template with plain sample values.
function Text:ShowSample(values)
	self.frame:SetText(self.template.sample(values))
end

-- Fills the text from its template with the live (possibly secret) unit data.
function Text:ShowLive(unit)
	self.frame:SetText(self.template.live(unit))
end
