local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A drag handle: two columns of dots that move a window when dragged.

	local handle = UI:DragHandle(card, { target = card })
	handle:SetPoint("TOPLEFT", 6, -6)

target is the frame it moves (the parent by default); it becomes movable
and stays on screen. size sets the square's side (the theme's xs control
size). The glyph's colour follows theme.handle.
]]
local Motion = FUI.Motion
local Pixel = FUI.Pixel
local State = FUI.State

local DragHandle = FUI.Widget:Extend("DragHandle")

DragHandle.glyph = "grip"

function DragHandle:OnCreate(parent, opts)
	local frame = CreateFrame("Button", nil, parent)
	self.frame = frame
	self.icon = frame:CreateTexture(nil, "ARTWORK")
	self.icon:SetAllPoints()
	FUI.Pieces.SetIcon(self.icon, self.glyph)
	self:Wire(opts.target or parent)
	State.Track(self, frame)
	FUI.Widget.AttachTooltip(frame, opts.tooltip, opts.tooltipText)
end

function DragHandle:Wire(target)
	FUI.Widget.DragMoves(self.frame, target, self)
end

function DragHandle:OnApply(theme)
	local size = self.opts.size or theme.controls.xs
	self.frame:SetSize(size, size)
end

function DragHandle:ApplyState()
	local styles = self.context.theme.handle
	local style = styles[self:GetStateName(styles)] or styles.normal
	Motion.Color(self.context, self.icon, "glyph", self.context:Color(style.text), function(r, g, b, a)
		self.icon:SetVertexColor(r, g, b, a)
	end)
end

--[[
A resize grip: diagonal strokes that size a window from its bottom-right
corner while held.

	UI:ResizeGrip(window, { target = window, minWidth = 240, minHeight = 160 })
		:SetPoint("BOTTOMRIGHT", -4, 4)

minWidth and minHeight (240 and 120 by default), maxWidth and maxHeight
bound the size. The size lands on whole pixels when the drag ends. Panels
make one with resizable = true.
]]
local ResizeGrip = DragHandle:Extend("ResizeGrip")

ResizeGrip.glyph = "resize"

local MIN_WIDTH, MIN_HEIGHT = 240, 120

function ResizeGrip:Wire(target)
	local opts = self.opts
	target:SetResizable(true)
	target:SetResizeBounds(opts.minWidth or MIN_WIDTH, opts.minHeight or MIN_HEIGHT, opts.maxWidth, opts.maxHeight)
	local frame = self.frame
	frame:EnableMouse(true)
	frame:HookScript("OnMouseDown", function(_, button)
		if button ~= "LeftButton" or self.state.disabled then return end
		self.sizing = true
		target:StartSizing("BOTTOMRIGHT")
	end)
	frame:HookScript("OnMouseUp", function()
		if not self.sizing then return end
		self.sizing = false
		target:StopMovingOrSizing()
		target:SetSize(Pixel.Snap(target, target:GetWidth()), Pixel.Snap(target, target:GetHeight()))
	end)
end
