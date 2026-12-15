local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A row of choices on a rail: an indicator sits on the chosen segment and
slides to the next one on a spring.

	local mode = UI:SegmentButton(parent, {
		options = { { value = "buy", label = "Buy" }, { value = "sell", label = "Sell" } },
		value = "buy",
		width = 200,                               -- default: fits the longest label
		size = "md",                               -- theme.controls
		onChange = function(control, value) end,
	})
	mode:SetValue("sell"); mode:GetValue()

Segments share the width equally. An option can carry disabled = true.
A click mid-slide turns the indicator around without a jump, and its
overshoot stays inside the rail. Colours: theme.segment; the spring:
theme.motion.slide.
]]
local Motion = FUI.Motion
local Pixel = FUI.Pixel

local SegmentButton = FUI.Widget:Extend("SegmentButton")

local PADDING, MIN_SEGMENT = 12, 40
-- Above the rail's and the indicator's border overlays (10 levels up).
local SEGMENT_LEVELS = 12

function SegmentButton:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	self.box = self.context:Box(frame, {
		corners = opts.corners, fill = "background", shadow = false, halo = "outer", inset = true,
	})
	self.indicator = CreateFrame("Frame", nil, frame)
	self.indicatorBox = self.context:Box(self.indicator, {
		corners = opts.corners, fill = "selected", border = "accent", shadow = false, halo = "outer", shine = true,
	})
	self.options = opts.options or {}
	self.value = opts.value
	self.segments = {}
	self.slide = function(v) self:PlaceIndicator(v.left, v.width) end
	-- A font loaded for the first time measures its text a frame late.
	frame:HookScript("OnShow", function()
		if not self.released then self:Apply() end
	end)
end

function SegmentButton:Segment(index)
	local segment = self.segments[index]
	if segment then return segment end
	segment = CreateFrame("Button", nil, self.frame)
	segment:RegisterForClicks("LeftButtonUp")
	segment.text = segment:CreateFontString(nil, "OVERLAY")
	segment.text:SetWordWrap(false)
	segment:SetScript("OnEnter", function() segment.hover = true; self:ApplyState() end)
	segment:SetScript("OnLeave", function() segment.hover = false; self:ApplyState() end)
	segment:SetScript("OnClick", function()
		if not (self.state.disabled or segment.option.disabled) then self:Pick(segment.option.value) end
	end)
	self.segments[index] = segment
	return segment
end

function SegmentButton:OnApply(theme)
	local frame = self.frame
	local border = self.box:GetMetrics()
	local inset = self.box:GetInset()
	local indicatorBorder = self.indicatorBox:GetMetrics()
	local height = math.max(self.opts.height or theme.controls[self.opts.size or "md"], 2 * (indicatorBorder + inset), 2 * border)
	local widest = 0
	for index, option in ipairs(self.options) do
		local segment = self:Segment(index)
		segment.option = option
		segment.text:SetFont(self.context:Font("body"))
		segment.text:SetText(option.label or tostring(option.value))
		widest = math.max(widest, FUI.Widget.TextWidth(segment.text))
	end
	local count = #self.options
	local width = self.opts.width or 2 * inset + count * math.max(MIN_SEGMENT, math.ceil(widest) + 2 * PADDING)
	frame:SetSize(Pixel.Snap(frame, width), height)
	width = frame:GetWidth()
	self.inset, self.innerHeight = inset, height - 2 * inset
	local level = frame:GetFrameLevel() + SEGMENT_LEVELS
	for index = 1, count do
		local segment = self.segments[index]
		local left = Pixel.Snap(frame, inset + (width - 2 * inset) * (index - 1) / count)
		local right = Pixel.Snap(frame, inset + (width - 2 * inset) * index / count)
		segment.left, segment.width = left, right - left
		segment:ClearAllPoints()
		segment:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -inset)
		segment:SetSize(right - left, self.innerHeight)
		segment:SetFrameLevel(level)
		segment.text:ClearAllPoints()
		segment.text:SetPoint("CENTER", segment, "CENTER", 0, 0)
		segment:Show()
	end
	for index = count + 1, #self.segments do self.segments[index]:Hide() end
	self:MoveIndicator(true)
end

function SegmentButton:ApplyState()
	local styles = self.context.theme.segment
	local disabled = self.state.disabled
	self.box:SetColors(styles.rail.fill, styles.rail.border)
	local indicator = styles.indicator
	self.indicatorBox:SetColors(indicator.fill, disabled and "borderDisabled" or indicator.border)
	self.indicatorBox:SetGlow(not disabled and indicator.glow ~= nil, indicator.glow)
	for index, option in ipairs(self.options) do
		local segment = self.segments[index]
		if not segment then break end
		local name = ((disabled or option.disabled) and "disabled")
			or (option.value == self.value and "selected")
			or (segment.hover and "hover")
			or "normal"
		local text = segment.text
		Motion.Color(self.context, text, "text", self.context:Color(styles[name].text), function(r, g, b, a)
			text:SetTextColor(r, g, b, a)
		end)
	end
end

function SegmentButton:IndexOf(value)
	for index, option in ipairs(self.options) do
		if option.value == value then return index end
	end
end

-- Sends the indicator to the chosen segment: on the spring, or at once.
function SegmentButton:MoveIndicator(instant)
	local index = self:IndexOf(self.value)
	local segment = index and self.segments[index]
	self.indicator:SetShown(segment ~= nil)
	if not segment then return end
	Motion.Values(self.context, self.indicator, "slide", { left = segment.left, width = segment.width }, self.slide, {
		spring = self.context.theme.motion.slide, instant = instant,
	})
end

-- Draws the indicator from `left`, `width` wide, kept inside the rail.
function SegmentButton:PlaceIndicator(left, width)
	local frame, inset = self.frame, self.inset
	local right = math.min(left + width, frame:GetWidth() - inset)
	left = math.max(left, inset)
	left, right = Pixel.Snap(frame, left), Pixel.Snap(frame, right)
	self.indicator:ClearAllPoints()
	self.indicator:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -inset)
	self.indicator:SetSize(math.max(0, right - left), self.innerHeight)
end

-- A segment was clicked.
function SegmentButton:Pick(value)
	local changed = value ~= self.value
	self.value = value
	self:MoveIndicator()
	self:ApplyState()
	if changed and self.opts.onChange then self.opts.onChange(self, value) end
end

function SegmentButton:GetValue()
	return self.value
end

-- Sets the choice without calling onChange; the indicator still slides.
function SegmentButton:SetValue(value)
	self.value = value
	self:MoveIndicator()
	self:ApplyState()
end

function SegmentButton:SetOptions(options)
	self.options = options or {}
	self:Apply()
end

function SegmentButton:OnRelease()
	self.box:Release()
	self.indicatorBox:Release()
	self.opts.onChange = nil
end
