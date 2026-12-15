local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A bordered surface: a box with a fill and an outer shadow, an optional
header above a rail that meets the walls in T junctions, and a content
frame inside the padding.

	local panel = UI:Panel(UIParent, { width = 400, height = 300, title = "Auctions" })
	panel:SetPoint("CENTER")
	UI:Button(panel:GetHeader(), { text = "Close" }):SetPoint("RIGHT", -8, 0)
	local content = panel:GetContent()

opts: title, header (header height; 32 with a title), fill (token,
"panel"), shadow ("outer"), corners ("chamfer"), edgeStart (see Box: where
a wall starts, under a side tab), railEnds (the header rail's ends, "tee";
see Rail: { "tee", "cap" } stops it short of a wall a side tab took), padding (spacing token
or number, "lg"), shine (the shiny top on the box; false turns it off.
The header rail inside is a regular line), closable (a close button: in the header, or cut into
the top-right corner without one (CornerClose); onClose replaces hiding the
panel), movable (dragging the header moves the panel, or the whole panel
without a header; it stays on screen), resizable (a ResizeGrip in the
bottom-right corner; minWidth, minHeight, maxWidth and maxHeight bound the
size), onResize (function(panel, width, height), on every size change).
]]
local Panel = FUI.Widget:Extend("Panel")

local DEFAULT_HEADER = 32
-- How far above the panel the resize grip sits: over the content, under the
-- border's overlay (10 levels up).
local GRIP_LEVELS = 8

function Panel:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", opts.name, parent)
	self.frame = frame
	if opts.width and opts.height then frame:SetSize(opts.width, opts.height) end
	self.box = self.context:Box(frame, {
		corners = opts.corners,
		edgeStart = opts.edgeStart,
		fill = opts.fill == nil and "panel" or opts.fill,
		shadow = opts.shadow == nil and "outer" or opts.shadow,
		shine = opts.shine ~= false,
		border = opts.border,
	})
	self.headerHeight = opts.header or (opts.title and DEFAULT_HEADER) or nil
	if self.headerHeight then
		self.header = CreateFrame("Frame", nil, frame)
		self.rail = self.context:Rail(frame, {
			axis = "h",
			from = { frame, "TOPLEFT", 0, -self.headerHeight },
			to = { frame, "TOPRIGHT", 0, -self.headerHeight },
			ends = opts.railEnds or "tee",
			shadow = "inner",
			border = opts.border,
		})
		if opts.title then
			self.title = self.context:Heading(self.header, { text = opts.title, level = 2 })
		end
	end
	self.content = CreateFrame("Frame", nil, frame)
	if opts.closable then
		local close = { target = frame, onClick = opts.onClose }
		if self.header then
			self.close = self.context:CloseButton(self.header, close)
		else
			self.close = self.context:CornerClose(frame, close)
		end
	end
	if opts.movable then FUI.Widget.DragMoves(self.header or frame, frame) end
	if opts.resizable then
		self.grip = self.context:ResizeGrip(frame, {
			target = frame, minWidth = opts.minWidth, minHeight = opts.minHeight,
			maxWidth = opts.maxWidth, maxHeight = opts.maxHeight,
		})
	end
	frame:HookScript("OnSizeChanged", function(_, width, height)
		if self.opts.onResize then self.opts.onResize(self, width, height) end
	end)
end

function Panel:OnApply(theme)
	local padding = self.context:Spacing(self.opts.padding or "lg")
	local frame = self.frame
	local size, texel = self.box:GetMetrics()
	local top = 0
	if self.header then
		-- Between the lines: under the box's top line (a cell's fourth texel)
		-- and over the header rail's, so what centres in it looks centred.
		self.header:ClearAllPoints()
		self.header:SetPoint("TOPLEFT", frame, "TOPLEFT", size, -4 * texel)
		self.header:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -size, -(self.headerHeight + 3 * texel))
		if self.title then
			self.title:ClearAllPoints()
			self.title:SetPoint("LEFT", self.header, "LEFT", padding - size, 0)
		end
		top = self.headerHeight + size
	end
	if self.close then
		if self.header then
			self.close:ClearAllPoints()
			-- As far from the right wall as from the header's top and rail.
			local margin = (self.headerHeight - self.close:GetHeight()) / 2
			self.close:SetPoint("RIGHT", self.header, "RIGHT", size - margin, 0)
		end
	end
	if self.grip then
		-- Inside the fill, under the border's overlay and above the content.
		local inset = self.box:GetInset()
		self.grip:ClearAllPoints()
		self.grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
		self.grip:GetFrame():SetFrameLevel(frame:GetFrameLevel() + GRIP_LEVELS)
	end
	self.content:ClearAllPoints()
	self.content:SetPoint("TOPLEFT", frame, "TOPLEFT", padding, -(top + (top > 0 and 0 or padding)))
	self.content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -padding, padding)
end

function Panel:GetContent() return self.content end
function Panel:GetHeader() return self.header end

function Panel:SetTitle(text)
	if self.title then self.title:SetText(text) end
end

function Panel:OnRelease()
	self.box:Release()
	if self.rail then self.rail:Release() end
	if self.title then self.title:Release() end
	if self.close then self.close:Release() end
	if self.grip then self.grip:Release() end
	self.opts.onResize = nil
end
