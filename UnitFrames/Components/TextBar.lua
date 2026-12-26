local _, ns = ...
local Bar, Text = ns.Components.Bar, ns.Components.Text

--[[
A Bar with text slots spanning the bar: left, centre, right, plus a smaller
text below the left and below the right one. Each slot can be turned on/off,
aligned and given a format (what it shows). When a "below" text is on, the
text above it moves to the top half (unless its position is set by hand).
The centred text layout instead keeps both lines together as one block
around the bar's middle, so a taller bar adds space around the block.

spec: everything Bar takes (segments, colorInherit), plus
  formats       format ids the texts may show (Core/Formats.lua)
  textContext   what the host provides to its texts (see Text); the bar adds
                its own `valueKind` ("health", "power", "xp") as `bar`
  textDefaults  default format per slot, e.g. { left = "name", right = "health:value" };
                { format = ..., enabled = false } offers a format but starts switched off
  nativeLayout  the bar can follow native geometry (see Bar); ExtendBar moves
                its top or bottom edge. The row frame stays an ordinary frame
                at the configured height (a covering castbar uses it). Texts
                live on the bar and follow it, so frames anchored to them
                (icons before the name) need the forbidden layout aspect too.
  lazyTexts     create a text the first time it is switched on; until then
                GetText returns nil for it and `texts` leaves it out
]]
local TextBar = ns.Component:Extend("TextBar")

TextBar.SLOTS = {
	{ key = "left", label = "Left text", justifyH = "LEFT" },
	{ key = "center", label = "Centre text", justifyH = "CENTER" },
	{ key = "right", label = "Right text", justifyH = "RIGHT" },
	{ key = "belowLeft", label = "Small text below left", justifyH = "LEFT", below = "left", size = 9 },
	{ key = "belowRight", label = "Small text below right", justifyH = "RIGHT", below = "right", size = 9 },
}

TextBar.TEXT_LAYOUTS = {
	{ "edges", "Top and bottom" },
	{ "centred", "Centred block" },
}

local function TextContext(spec)
	return ns.Util.Merge(ns.Util.Copy(spec.textContext or {}), { bar = spec.valueKind })
end

function TextBar:OnCreate(parent, spec)
	if spec.nativeLayout then
		self.frame = CreateFrame("Frame", nil, parent)
		self.bar = self:NewChild("bar", Bar.New, Bar, self.frame, self:ChildConfig("bar"), spec)
		self.bar:GetFrame():SetAllPoints(self.frame)
	else
		self.bar = self:NewChild("bar", Bar.New, Bar, parent, self:ChildConfig("bar"), spec)
		self.frame = self.bar:GetFrame()
	end
	self.texts = {}
	if spec.lazyTexts then return end
	for _, slot in ipairs(TextBar.SLOTS) do self:CreateText(slot, self.NewChild) end
end

-- newChild: NewChild during construction, NewLateChild while applying.
function TextBar:CreateText(slot, newChild)
	local spec, host = self.spec, self.bar:GetTextParent()
	local text = newChild(self, slot.key, Text.New, Text, host, self:ChildConfig(slot.key),
		{ host = host, formats = spec.formats, context = TextContext(spec), schemaOwner = spec.schemaOwner })
	self.texts[slot.key] = text
	if self.textWidth then text:SetHostSize(self.textWidth, self.textHeight) end
	return text
end

-- Text slot schemas and defaults, shared by every row with the same formats
-- and text context: frames then resolve a slot without config once
-- (Schema.Resolve). Contexts holding tables are not shared.
local textSchemas = setmetatable({}, { __mode = "k" })
local slotDefaults = {}
local NO_FORMATS = {}

local function ContextKey(context)
	local keys = {}
	for key, value in pairs(context) do
		if type(value) == "table" then return nil end
		keys[#keys + 1] = key .. "=" .. tostring(value)
	end
	table.sort(keys)
	return table.concat(keys, ";")
end

local function TextSchema(formats, context)
	local key = ContextKey(context)
	if not key then return Text.BuildSchema({ host = true, formats = formats, context = context }) end
	local byContext = textSchemas[formats or NO_FORMATS]
	if not byContext then byContext = {}; textSchemas[formats or NO_FORMATS] = byContext end
	if not byContext[key] then byContext[key] = Text.BuildSchema({ host = true, formats = formats, context = context }) end
	return byContext[key]
end

local function SlotDefaults(slot, format, enabled)
	local key = slot.key .. "\0" .. tostring(format) .. "\0" .. tostring(enabled)
	if not slotDefaults[key] then
		slotDefaults[key] = { justifyH = slot.justifyH, format = format, enabled = enabled, size = slot.size }
	end
	return slotDefaults[key]
end

function TextBar.BuildSchema(spec)
	spec = spec or {}
	local textDefaults = spec.textDefaults or {}
	local context = TextContext(spec)
	local schema = {
		{ key = "enabled", type = "toggle", label = "Enabled", default = true },
		{ key = "bar", type = "group", label = "Bar", schema = Bar.BuildSchema(spec), defaults = ns.Util.Copy(spec.barDefaults) },
		{ key = "textLayout", type = "select", label = "Text layout", values = TextBar.TEXT_LAYOUTS, default = "edges",
			tooltip = "Centred block: a text and the small text below it form one block in the middle of the bar. A taller bar adds space around the block instead of between its lines." },
		{ key = "lineGap", type = "range", label = "Line spacing", min = 0, max = 20, step = 1, default = 1,
			tooltip = "Space between the two lines of a centred block.",
			hidden = function(cfg) return cfg.textLayout ~= "centred" end },
	}
	for _, slot in ipairs(TextBar.SLOTS) do
		local default = textDefaults[slot.key]
		local format, enabled = default, default ~= nil -- slots without a default start switched off
		if type(default) == "table" then
			format, enabled = default.format, default.enabled ~= false
		end
		schema[#schema + 1] = {
			key = slot.key, type = "group", label = slot.label, textSlot = context,
			schema = TextSchema(spec.formats, context),
			defaults = SlotDefaults(slot, format or "none", enabled),
		}
	end
	return schema
end

function TextBar:OnApply(cfg)
	self:ApplyChild(self.bar, "bar", cfg)
	local centred = cfg.textLayout == "centred"
	for _, slot in ipairs(TextBar.SLOTS) do
		local text = self.texts[slot.key]
		if not text and cfg.enabled and cfg[slot.key].enabled then text = self:CreateText(slot, self.NewLateChild) end
		if text then self:ApplyText(text, slot, cfg, centred) end
	end
	for _, line in ipairs(TextBar.LINES) do
		local text = self.texts[line[1]]
		if text then text:SetTrailingSpace(self:SharedLineSpace(cfg, line[1], line[2])) end
	end
	self:LayoutTextBounds()
end

function TextBar:ApplyText(text, slot, cfg, centred)
	local above, below = slot.below, self:BelowSlot(slot.key)
	if centred then
		-- A block's lines sit around the middle by their font sizes and
		-- the gap: plain settings, never the (possibly secret) geometry.
		local gap = cfg.lineGap
		if above and cfg[above].enabled and cfg[slot.key].enabled then
			text:SetAutoVertical("middle", -(cfg[above].size + gap) / 2)
		elseif below and cfg[below].enabled and cfg[slot.key].enabled then
			text:SetAutoVertical("middle", (cfg[below].size + gap) / 2)
		else
			text:SetAutoVertical("middle")
		end
	elseif above then
		text:SetAutoVertical("bottom")
	else
		text:SetAutoVertical(below and cfg[below].enabled and "top" or "middle")
	end
	self:ApplyChild(text, slot.key, cfg)
end

-- Slots on one line: the first gives way to the second at its right end.
TextBar.LINES = { { "left", "right" }, { "belowLeft", "belowRight" } }

-- Average glyph width per point of font size, and the gap between two texts.
local GLYPH_WIDTH, LINE_GAP = 0.56, 4

--[[
Room the left text of a line leaves for the right one, so a long name never
runs under the value: the right text's format shown with the plain sample
values (never live, possibly secret ones), one character wider for 100%,
at its font size. Nothing when the two don't share a line.
]]
function TextBar:SharedLineSpace(cfg, leftKey, rightKey)
	local left, right = cfg[leftKey], cfg[rightKey]
	local sample = ns.Units and ns.Units.SAMPLE
	local rightText = self.texts[rightKey]
	if not (sample and rightText and left.enabled and right.enabled and right.format ~= "none") then return 0 end
	if left.justifyH ~= "LEFT" or right.justifyH ~= "RIGHT" or left.rotation ~= 0 or right.rotation ~= 0 then return 0 end
	local shown = rightText:GetTemplate().sample(sample):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	if shown == "" then return 0 end
	return math.ceil((#shown + 1) * right.size * GLYPH_WIDTH) + LINE_GAP
end

-- The key of the small slot below `key`, if any.
function TextBar:BelowSlot(key)
	for _, slot in ipairs(TextBar.SLOTS) do
		if slot.below == key then
			return slot.key
		end
	end
end

function TextBar:GetBar()
	return self.bar
end

-- Native-layout rows: the bar's far edge follows `region`, which must carry
-- the forbidden layout aspect itself ("BOTTOM": the bar's bottom meets the
-- region's top; "TOP": its top meets the region's bottom). The other edges
-- stay on the row; x shifts the followed side. No edge: back on the row.
function TextBar:ExtendBar(edge, region, x)
	local root = self.bar:GetFrame()
	root:ClearAllPoints()
	if edge == "BOTTOM" then
		root:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, 0)
		root:SetPoint("BOTTOMRIGHT", region, "TOPRIGHT", x, 0)
	elseif edge == "TOP" then
		root:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, 0)
		root:SetPoint("TOPLEFT", region, "BOTTOMLEFT", x, 0)
	else
		root:SetAllPoints(self.frame)
	end
end

function TextBar:SetKnownSize(width, height)
	self.bar:SetKnownSize(width, height)
	self:LayoutTextBounds()
end

function TextBar:LayoutTextBounds()
	if not self.bar.knownWidth then return end
	local width, height = self.bar:GetKnownInnerSize()
	if self.textWidth == width and self.textHeight == height then return end
	self.textWidth, self.textHeight = width, height
	for _, text in pairs(self.texts) do text:SetHostSize(width, height) end
end

-- Nil for a lazy text that was never switched on.
function TextBar:GetText(key)
	return self.texts[key]
end

-- Iterates enabled texts: for key, text in row:EnabledTexts() do ... end
function TextBar:EnabledTexts()
	local i = 0
	return function()
		while true do
			i = i + 1
			local slot = TextBar.SLOTS[i]
			if not slot then
				return nil
			end
			local text = self.texts[slot.key]
			if text and text:IsEnabled() then
				return slot.key, text
			end
		end
	end
end

-- Fills every enabled text from its format (see Text:ShowSample/ShowLive).
function TextBar:ShowSample(values)
	for _, text in self:EnabledTexts() do
		text:ShowSample(values)
	end
end

function TextBar:ShowLive(unit)
	for _, text in self:EnabledTexts() do
		text:ShowLive(unit)
	end
end

-- Passthroughs to the bar for convenience.
function TextBar:SetRange(min, max) self.bar:SetRange(min, max) end
function TextBar:SetValue(value) self.bar:SetValue(value) end
function TextBar:SetSegmentValue(key, value) self.bar:SetSegmentValue(key, value) end
function TextBar:SetColor(r, g, b, a) self.bar:SetColor(r, g, b, a) end
function TextBar:ClearColor() self.bar:ClearColor() end
function TextBar:SetTint(r, g, b, amount) self.bar:SetTint(r, g, b, amount) end
