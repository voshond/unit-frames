local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A frame whose content scrolls. The mouse wheel moves it, and a thin bar on
the right shows where it is while the content is taller than the area.

	local area = UI:ScrollArea(parent, { width = 260, height = 180 })
	local list = UI:List(area:GetContent(), { items = items, width = 240 })
	area:Fit(list)                        -- the content is as tall as the list
	area:SetContentHeight(420)            -- or a height of your own
	area:ScrollTo(0); area:ScrollIntoView(top, height)

opts: width, height, step (how far one wheel notch goes; three lines of
body text), bar (false: no bar), content (a frame of your own to scroll,
such as an EditBox; it gets the area's width and keeps its own height).

The content is as wide as the area, less the bar while it shows. Wheel
steps and clicks on the bar's track ease where motion is on; dragging the
thumb follows the cursor. The area draws no border: a scroll frame clips
what it holds, a border's overlay with it, so put a Box on a frame around
the area instead. Colours: theme.scroll.
]]
local Motion = FUI.Motion

local ScrollArea = FUI.Widget:Extend("ScrollArea")

local BAR_WIDTH, BAR_GAP, MIN_THUMB, WHEEL_LINES = 4, 4, 16, 3
-- The bar sits over the content, so it takes the mouse first.
local BAR_LEVELS = 5

function ScrollArea:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	local scroll = CreateFrame("ScrollFrame", nil, frame)
	self.scroll = scroll
	-- A scroll frame clips already; said outright, the proofs clip it too.
	scroll:SetClipsChildren(true)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta) self:Wheel(delta) end)
	self.content = opts.content or CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(self.content)
	self.content:HookScript("OnSizeChanged", function() self:Layout() end)
	frame:HookScript("OnSizeChanged", function() self:Layout() end)
	self.offset = 0
	self.write = function(v) self:WriteOffset(v.offset) end
	self:CreateBar()
end

-- The bar: a track that pages on a click, and a thumb that drags.
function ScrollArea:CreateBar()
	local bar = CreateFrame("Button", nil, self.frame)
	self.bar = bar
	bar:RegisterForClicks("LeftButtonUp")
	bar:EnableMouseWheel(true)
	bar:SetScript("OnMouseWheel", function(_, delta) self:Wheel(delta) end)
	bar:SetScript("OnClick", function() self:Page() end)
	local thumb = CreateFrame("Frame", nil, bar)
	self.thumb = thumb
	thumb:EnableMouse(true)
	thumb.fill = thumb:CreateTexture(nil, "ARTWORK")
	thumb.fill:SetAllPoints()
	thumb.fill:SetColorTexture(1, 1, 1, 1)
	thumb:SetScript("OnEnter", function() self:SetState("hover", true) end)
	thumb:SetScript("OnLeave", function() self:SetState("hover", false) end)
	thumb:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then self:StartDrag() end
	end)
	thumb:SetScript("OnMouseUp", function() self:StopDrag() end)
	bar:Hide()
end

function ScrollArea:OnApply(theme)
	if self.opts.width and self.opts.height then self.frame:SetSize(self.opts.width, self.opts.height) end
	self:Layout()
end

function ScrollArea:ApplyState()
	local styles = self.context.theme.scroll
	local active = self.state.hover or self.state.pressed
	self.thumb.fill:SetVertexColor(self.context:ColorRGBA(active and styles.thumbHover or styles.thumb))
end

-- Sizes the scroll frame and the content to the area, and the bar to the
-- content. Runs again when either changes size.
function ScrollArea:Layout()
	if self.released or self.laying then return end
	self.laying = true
	local frame = self.frame
	local width, height = frame:GetWidth() or 0, frame:GetHeight() or 0
	local scrolls = self.opts.bar ~= false and self:GetContentHeight() > height
	local view = math.max(0, width - (scrolls and BAR_WIDTH + BAR_GAP or 0))
	self.scroll:ClearAllPoints()
	self.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	self.scroll:SetSize(view, height)
	self.content:SetWidth(view)
	local bar = self.bar
	bar:ClearAllPoints()
	bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	bar:SetSize(BAR_WIDTH + BAR_GAP, height)
	bar:SetFrameLevel(frame:GetFrameLevel() + BAR_LEVELS)
	bar:SetShown(scrolls)
	self.laying = false
	-- The content may have shrunk under the offset.
	self:ScrollTo(self.offset, true)
end

function ScrollArea:GetContent()
	return self.content
end

function ScrollArea:GetContentHeight()
	return self.content:GetHeight() or 0
end

function ScrollArea:SetContentHeight(height)
	self.content:SetHeight(height)
	self:Layout()
end

-- Makes the content as tall as `widget`, at its top left, now and whenever
-- the widget's height changes.
function ScrollArea:Fit(widget)
	local frame = widget:GetFrame()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, 0)
	frame:HookScript("OnSizeChanged", function(_, _, height)
		if not self.released then self:SetContentHeight(height) end
	end)
	self:SetContentHeight(frame:GetHeight() or 0)
end

-- How far the content scrolls: 0 when it fits.
function ScrollArea:GetRange()
	return math.max(0, self:GetContentHeight() - (self.scroll:GetHeight() or 0))
end

function ScrollArea:GetScroll()
	return self.offset
end

function ScrollArea:Go(offset, instant)
	self.offset = math.max(0, offset)
	Motion.Values(self.context, self.scroll, "scroll", { offset = self.offset }, self.write, { instant = instant })
end

-- Scrolls to `offset` from the top, within the range. instant: no easing.
function ScrollArea:ScrollTo(offset, instant)
	self:Go(math.min(offset, self:GetRange()), instant)
end

--[[
Scrolls just enough to show `height` units from `top` of the content. Not
clamped to the range: an EditBox grows a frame after its new line, and the
area clamps once it has.
]]
function ScrollArea:ScrollIntoView(top, height, instant)
	local view = self.scroll:GetHeight() or 0
	if top < self.offset then
		self:Go(top, instant)
	elseif top + height > self.offset + view then
		self:Go(top + height - view, instant)
	end
end

function ScrollArea:Step()
	if self.opts.step then return self.opts.step end
	local _, size = self.context:Font("body")
	return WHEEL_LINES * size
end

function ScrollArea:Wheel(delta)
	self:ScrollTo(self.offset - delta * self:Step())
end

-- A click on the track: a page towards the cursor.
function ScrollArea:Page()
	local _, y = GetCursorPosition()
	y = y / self.bar:GetEffectiveScale()
	local view = self.scroll:GetHeight() or 0
	local top = self.thumb:GetTop()
	self:ScrollTo(self.offset + (top and y > top and -view or view))
end

function ScrollArea:WriteOffset(offset)
	offset = math.max(0, offset)
	self.scroll:SetVerticalScroll(offset)
	self:PlaceThumb(offset)
end

-- The thumb: as tall as the view's share of the content, as far down as
-- the offset is through the range.
function ScrollArea:PlaceThumb(offset)
	local track = self.bar:GetHeight() or 0
	local content = self:GetContentHeight()
	if content <= 0 then return end
	local thumbHeight = math.min(track, math.max(MIN_THUMB, track * (self.scroll:GetHeight() or 0) / content))
	local range = self:GetRange()
	local ratio = range > 0 and math.min(1, offset / range) or 0
	self.thumbTravel = track - thumbHeight
	self.thumb:ClearAllPoints()
	self.thumb:SetPoint("TOPRIGHT", self.bar, "TOPRIGHT", 0, -self.thumbTravel * ratio)
	self.thumb:SetSize(BAR_WIDTH, thumbHeight)
end

-- Dragging the thumb: the content follows the cursor, at once.
function ScrollArea:StartDrag()
	local scale = self.bar:GetEffectiveScale()
	local _, startY = GetCursorPosition()
	local startOffset = self.offset
	self:SetState("pressed", true)
	self.thumb:SetScript("OnUpdate", function()
		local _, y = GetCursorPosition()
		local travel = self.thumbTravel or 0
		if travel <= 0 then return end
		self:ScrollTo(startOffset + (startY - y) / scale * self:GetRange() / travel, true)
	end)
end

function ScrollArea:StopDrag()
	self.thumb:SetScript("OnUpdate", nil)
	self:SetState("pressed", false)
end

function ScrollArea:OnRelease()
	self:StopDrag()
end
