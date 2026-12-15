local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Base class of the components. Lifecycle, as in unit-frames' widgets:

	New(context, parent, opts) -> OnCreate(parent, opts) builds the frames once
	Apply()                    -> OnApply(theme) sizes and fonts, then ApplyState()
	ApplyState()               -> colours for the current state
	Release()                  -> OnRelease(), hides and detaches

Apply is idempotent; the context calls it on every widget when its theme
changes. A widget's frame is self.frame.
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
	if self.frame.SetEnabled then self.frame:SetEnabled(enabled) end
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
	local frame = self.frame
	if frame.SetScript and frame:HasScript("OnClick") then frame:SetScript("OnClick", nil) end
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
