local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Base class of the components. Lifecycle, as in unit-frames' widgets:

	New(context, parent, opts) -> OnCreate(parent, opts) builds the frames once
	Apply()                    -> OnApply(theme) sizes and fonts, then ApplyState()
	ApplyState()               -> colours for the current state
	Release()                  -> OnRelease(), hides and detaches

Apply is idempotent; the context calls it on every widget when its theme
changes. A widget's frame is self.frame. A field with a label or a
description (see "Form text" below) wraps its control in a frame of its
own: self.control is then the control, and self.frame holds both.
]]
local State = FUI.State

local Widget = FUI.Class:Extend("Widget")
FUI.Widget = Widget

function Widget:Extend(className)
	local class = FUI.Class.Extend(self, className)
	FUI.Widgets[className] = class
	return class
end

function Widget:New(context, parent, opts)
	local widget = setmetatable({ context = context, opts = opts or {}, state = {} }, self)
	widget.state.disabled = widget.opts.disabled == true
	widget.state.selected = widget.opts.selected == true
	widget:OnCreate(parent, widget.opts)
	context:Register(widget)
	widget:Apply()
	-- The borders of boxes around it stay above it.
	FUI.Pieces.RaiseAbove(widget.frame)
	return widget
end

function Widget:OnCreate(parent, opts) end
function Widget:OnApply(theme) end
function Widget:ApplyState() end
function Widget:OnRelease() end

function Widget:Apply()
	if self.released then return end
	self:OnApply(self.context.theme)
	self:ApplyState()
end

-- Sets one state flag and restyles when it changed.
function Widget:SetState(key, value)
	value = value == true
	if self.state[key] == value then return end
	self.state[key] = value
	if not self.released then self:ApplyState() end
end

-- The state name the theme's colours follow; styles: the widget's theme table.
function Widget:GetStateName(styles)
	return State.Name(self.state, styles)
end

function Widget:SetEnabled(enabled)
	local control = self.control or self.frame
	if control.SetEnabled then control:SetEnabled(enabled) end
	if not enabled then self.state.pressed = false end
	self:SetState("disabled", not enabled)
end

function Widget:IsEnabled()
	return not self.state.disabled
end

function Widget:SetSelected(selected)
	self:SetState("selected", selected)
end

function Widget:IsSelected()
	return self.state.selected == true
end

-- A glow around the widget's border, in a colour token (the theme's accent
-- by default). Selected buttons show it themselves. Widgets without a border
-- have none.
function Widget:SetGlow(shown, token)
	if self.box then self.box:SetGlow(shown, token) end
end

function Widget:Release()
	if self.released then return end
	self.released = true
	self:OnRelease()
	self.context:Unregister(self)
	for _, frame in ipairs({ self.control or self.frame, self.frame }) do
		if frame.SetScript and frame:HasScript("OnClick") then frame:SetScript("OnClick", nil) end
	end
	local frame = self.frame
	frame:Hide()
	frame:ClearAllPoints()
	self.opts = {}
end

function Widget:GetFrame() return self.frame end
function Widget:SetPoint(...) self.frame:SetPoint(...) end
function Widget:SetAllPoints(...) self.frame:SetAllPoints(...) end
function Widget:ClearAllPoints() self.frame:ClearAllPoints() end
function Widget:SetSize(width, height) self.frame:SetSize(width, height) end
function Widget:SetWidth(width) self.frame:SetWidth(width) end
function Widget:SetHeight(height) self.frame:SetHeight(height) end
function Widget:GetWidth() return self.frame:GetWidth() end
function Widget:GetHeight() return self.frame:GetHeight() end
function Widget:Show() self.frame:Show() end
function Widget:Hide() self.frame:Hide() end
function Widget:SetShown(shown) self.frame:SetShown(shown) end
function Widget:IsShown() return self.frame:IsShown() end

-- A font string's width on one line. GetStringWidth can be stale right after
-- SetFont; the unbounded width is measured from the text itself.
function Widget.TextWidth(fontString)
	local width = fontString.GetUnboundedStringWidth and fontString:GetUnboundedStringWidth()
	if type(width) ~= "number" or width <= 0 then width = fontString:GetStringWidth() end
	return width
end

-- A font string's height, or its font's size while the client has not laid
-- it out yet.
function Widget.TextHeight(fontString)
	local height = fontString:GetStringHeight()
	if type(height) ~= "number" or height <= 0 then
		local _, size = fontString:GetFont()
		height = size or 0
	end
	return height
end

-- Dragging `handle` with the left button moves `target`, kept on screen.
-- widget: the handle's widget; while it is disabled the drag does nothing.
function Widget.DragMoves(handle, target, widget)
	target:SetMovable(true)
	target:SetClampedToScreen(true)
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function()
		if not (widget and widget.state.disabled) then target:StartMoving() end
	end)
	handle:SetScript("OnDragStop", function() target:StopMovingOrSizing() end)
end

-- A GameTooltip on hover: title and an optional wrapped line.
function Widget.AttachTooltip(frame, title, text)
	if not title then return end
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1)
		if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

--[[
Form text, as shadcn's FormLabel, FormDescription and FormMessage. A
control is a stack of three parts:

1. The label (opts.label): small, medium weight, muted (text style
   formLabel). Fields put it above the control; row controls (Checkbox,
   Toggle, ColorSwatch) keep their own label beside it.
2. The control.
3. The subtext: the description (opts.description; text style description,
   smaller and muted, wrapped at the control's width) or, while there is
   one, the error in the danger colour. Fields put it under the control,
   the Slider under its track, row controls under their label, lined up
   with it.

SetError(text) (or opts.error) turns the control's border to the danger
colour and shows the text in place of the description; SetError(nil) puts
the description back. Disabled, the label and the subtext stay readable,
dimmed. The widget is as tall as what it shows.

Fields (Input, SearchBox, TextBox, Select) are wrapped: self.frame holds the
label, the control (self.control) and the subtext. form = false leaves a
field bare, for one inside another widget (a Slider's value field).
]]
local LABEL_GAP, DESCRIPTION_GAP = 4, 4
-- How visible a disabled control's label and subtext stay.
local DISABLED_TEXT_ALPHA = 0.55

-- The label (with label = true, in labelStyle) and the subtext on `parent`.
function Widget:CreateFormText(parent, label, labelStyle)
	self.formParent = parent
	if label and self.opts.label then
		self.label = self.context:Text(parent, { text = self.opts.label, style = labelStyle or "label" })
	end
	self.errorText = self.opts.error
	self:UpdateSubtext()
end

-- The error while there is one, else the description.
function Widget:SubtextText()
	return self.errorText or self.opts.description
end

-- Shows the subtext, made the first time there is one to show.
function Widget:UpdateSubtext()
	local text = self:SubtextText()
	if text and not self.description and self.formParent then
		self.description = self.context:Text(self.formParent, { style = "description", wrap = true, justifyV = "TOP" })
	end
	if not self.description then return end
	self.description:SetText(text or "")
	self.description:SetShown(text ~= nil)
	self.description:SetColor(self.errorText and "danger" or nil)
end

-- The frame a field's widget is: a frame holding the control with its
-- label and subtext, or with form = false the control itself.
function Widget:WrapField(control)
	self.control = control
	if self.opts.form == false then return control end
	local frame = CreateFrame("Frame", nil, control:GetParent())
	control:SetParent(frame)
	self:CreateFormText(frame, true, "formLabel")
	return frame
end

-- Stacks a wrapped field: label, control, subtext; sizes the frame.
function Widget:LayoutField()
	local control, frame = self.control, self.frame
	if not control or control == frame then return end
	local width, y = control:GetWidth() or 0, 0
	if self.label then
		self.label:ClearAllPoints()
		self.label:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
		y = Widget.TextHeight(self.label:GetFrame()) + LABEL_GAP
	end
	control:ClearAllPoints()
	control:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
	y = y + (control:GetHeight() or 0)
	y = y + self:LayoutDescription(frame, 0, y, width)
	frame:SetSize(width, y)
end

--[[
Puts the subtext `top` units under the top of `frame`, `left` in, and
`width` wide. Returns the height it adds under `top` (none without one).
]]
function Widget:LayoutDescription(frame, left, top, width)
	if not self:SubtextText() then return 0 end
	local text = self.description:GetFrame()
	self.description:SetWidth(width)
	self.description:ClearAllPoints()
	self.description:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -(top + DESCRIPTION_GAP))
	return DESCRIPTION_GAP + Widget.TextHeight(text)
end

-- Shows `text` as the control's error (nil: none, the description again).
function Widget:SetError(text)
	if text == "" then text = nil end
	self.errorText = text
	self:UpdateSubtext()
	self:Apply()
end

function Widget:GetError()
	return self.errorText
end

-- A border colour token, or the danger colour while there is an error.
function Widget:ErrorBorder(token)
	return self.errorText and "danger" or token
end

-- How wide a row control's text column wraps without a width of its own.
Widget.ROW_WIDTH = 240

--[[
Lays out a row control: `control` (its box, track or swatch) on the left,
the label `gap` beside it, and the description under the label. Plain, the
label is centred on the control. With opts.width (the label wraps) or a
description, the label's first line is centred on the control and the
rest stacks under it, in a column opts.width (or ROW_WIDTH) wide less the
control. Sizes the widget's frame to all of it.
]]
function Widget:LayoutRow(control, gap)
	local frame = self.frame
	local width, height = control:GetWidth() or 0, control:GetHeight() or 0
	local subtext = self:SubtextText() ~= nil
	local stacked = self.opts.width ~= nil or subtext
	local point = stacked and "TOPLEFT" or "LEFT"
	control:ClearAllPoints()
	control:SetPoint(point, frame, point, 0, 0)
	local column = (self.opts.width or Widget.ROW_WIDTH) - width - gap
	local frameWidth, frameHeight = width, height
	if self.label and not stacked then
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", control, "RIGHT", gap, 0)
		frameWidth = width + gap + Widget.TextWidth(self.label:GetFrame())
	elseif stacked then
		local bottom = -DESCRIPTION_GAP
		local textWidth = 0
		if self.label then
			local _, size = self.context:Font("label")
			local top = (height - size) / 2
			self.label:ClearAllPoints()
			self.label:SetPoint("TOPLEFT", control, "TOPRIGHT", gap, -top)
			if self.opts.width then self.label:SetWidth(column) end
			bottom = top + Widget.TextHeight(self.label:GetFrame())
			textWidth = Widget.TextWidth(self.label:GetFrame())
		end
		bottom = bottom + self:LayoutDescription(frame, width + gap, bottom, column)
		if subtext then textWidth = column end
		frameWidth = self.opts.width or (width + gap + math.min(column, textWidth))
		frameHeight = math.max(height, bottom)
	end
	frame:SetSize(frameWidth, frameHeight)
end

-- Dims the label and the subtext with the widget; they stay readable.
function Widget:ApplyFormState()
	local alpha = self.state.disabled and DISABLED_TEXT_ALPHA or 1
	if self.label then self.label:GetFrame():SetAlpha(alpha) end
	if self.description then self.description:GetFrame():SetAlpha(alpha) end
end

function Widget:ReleaseFormText()
	if self.label then self.label:Release() end
	if self.description then self.description:Release() end
end
