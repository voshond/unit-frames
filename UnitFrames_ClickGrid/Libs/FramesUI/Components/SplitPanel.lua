local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Panes side by side in a bordered box, split by rails the user drags.

	local split = UI:SplitPanel(parent, {
		orientation = "horizontal",            -- or "vertical": panes from top to bottom
		width = 600, height = 300,
		panes = {
			{ key = "nav", size = 180, min = 120, max = 300 },
			{ key = "main", min = 240 },       -- no size: takes the space left over
			{ key = "info", size = 220, min = 160 },
		},
		padding = "md",                        -- inside each pane (spacing token or number)
		border = true,                         -- false: no box of its own (see below)
		onResize = function(split, sizes) end, -- { nav = 180, info = 220 } after a drag
	})
	local nav = split:GetPane("nav")           -- a frame inside the pane's padding
	local side = split:Split("info", { orientation = "vertical", panes = { ... } })
	split:SetSizes(saved)                      -- sizes from onResize, for SavedVariables
	split:Bound(window:GetFrame())             -- the window can't shrink below the panes' mins

Each rail meets the box's walls in T junctions. It lights up under the
mouse and takes the accent colour while dragged, and a short bar on its
middle marks the grip. A drag moves the two panes beside the rail, each
within its min and max: a width in a horizontal split, a height in a
vertical one (40 by default). The pane without a size takes what the others
leave (the last pane when all have one), so resizing the box only resizes
it. A double click on a rail puts the default sizes back, on the slide
spring. Colours: theme.split.

With border = false the split draws no box, and its rails tee into lines
that are already there: anchor it where a box's lines would be. Over a
Panel, that is the panel's frame below its header (TOPLEFT at 0,
-header): the rails meet the header rail and the walls. Split(key, opts)
splits a pane that way, its rails meeting the outer split's.
]]
local Motion = FUI.Motion
local Pixel = FUI.Pixel

local SplitPanel = FUI.Widget:Extend("SplitPanel")

local MIN_PANE, HIT, GRIP_LENGTH, GRIP_TEXELS = 40, 8, 24, 3
-- Over the panes' own content and the rails' overlay (10 levels up).
local HIT_LEVELS = 20

function SplitPanel:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	self.horizontal = opts.orientation ~= "vertical"
	self.box = self.context:Box(frame, { fill = opts.fill or false, shadow = false })
	self.box:SetShown(opts.border ~= false)
	self.panes = {}
	self.defaults, self.sizes = {}, {}
	for index, spec in ipairs(opts.panes or {}) do
		local pane = CreateFrame("Frame", nil, frame)
		pane.content = CreateFrame("Frame", nil, pane)
		pane.spec = spec
		pane.key = spec.key or index
		self.panes[index] = pane
		if not spec.size and not self.flex then self.flex = index end
		-- A second pane without a size starts at its min.
		local size = spec.size or spec.min or MIN_PANE
		self.defaults["p" .. index], self.sizes[index] = size, size
	end
	self.flex = self.flex or #self.panes
	self.defaults["p" .. self.flex], self.sizes[self.flex] = nil, nil
	self.dividers = {}
	for index = 1, #self.panes - 1 do self.dividers[index] = self:CreateDivider(index) end
	self.write = function(values)
		for key, size in pairs(values) do self.sizes[tonumber(key:sub(2))] = size end
		self:Layout()
	end
	frame:HookScript("OnSizeChanged", function() self:Layout() end)
end

-- The rail between pane `index` and the next, and the button that drags it.
function SplitPanel:CreateDivider(index)
	local frame = self.frame
	local divider = CreateFrame("Button", nil, frame)
	divider.anchor = { frame, "TOPLEFT", 0, 0 }
	divider.rail = self.context:Rail(frame, {
		axis = self.horizontal and "v" or "h",
		from = divider.anchor,
		to = self.horizontal and { frame, "BOTTOMLEFT", 0, 0 } or { frame, "TOPRIGHT", 0, 0 },
		ends = "tee", bases = { 3, 12 },
	})
	divider.grip = divider:CreateTexture(nil, "ARTWORK")
	divider.grip:SetColorTexture(1, 1, 1, 1)
	divider:RegisterForClicks("LeftButtonUp")
	divider:SetScript("OnEnter", function() divider.hover = true; self:ApplyState() end)
	divider:SetScript("OnLeave", function() divider.hover = false; self:ApplyState() end)
	divider:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then self:StartDrag(index) end
	end)
	divider:SetScript("OnMouseUp", function() self:StopDrag() end)
	divider:SetScript("OnDoubleClick", function() self:Reset() end)
	return divider
end

function SplitPanel:OnApply(theme)
	if self.opts.width and self.opts.height then self.frame:SetSize(self.opts.width, self.opts.height) end
	self:Layout()
end

function SplitPanel:ApplyState()
	local styles = self.context.theme.split
	for index, divider in ipairs(self.dividers) do
		local token = (self.dragging == index and styles.dragging) or (divider.hover and styles.hover) or styles.normal
		divider.rail:SetColor(token)
		local grip = divider.grip
		Motion.Color(self.context, grip, "grip", self.context:Color(token), function(r, g, b, a)
			grip:SetVertexColor(r, g, b, a)
		end)
	end
end

--[[
From the box's outer edges to inside its lines: the top and left lines are
a cell's fourth texel, the bottom and right ones its thirteenth (bases 3
and 12), so the lead is four texels and the trail two.
]]
function SplitPanel:Edges()
	local _, texel = self.box:GetMetrics()
	return 4 * texel, 2 * texel
end

-- The panes' room along the split: inside the walls, less the rails' lines.
function SplitPanel:Room()
	local _, texel = self.box:GetMetrics()
	local lead, trail = self:Edges()
	local frame = self.frame
	local length = (self.horizontal and frame:GetWidth() or frame:GetHeight()) or 0
	return length - lead - trail - (#self.panes - 1) * texel
end

-- A pane's min and max along the split. A pane split again is at least
-- as long as its inner split's min.
function SplitPanel:Bounds(index)
	local pane = self.panes[index]
	local low = pane.spec.min or MIN_PANE
	if pane.split then
		local lead, trail = self:Edges()
		local width, height = pane.split:GetMinSize()
		low = math.max(low, (self.horizontal and width or height) - lead - trail)
	end
	return low, pane.spec.max or math.huge
end

-- The smallest width and height the split takes: every pane at its min,
-- with the walls and the rails' lines.
function SplitPanel:GetMinSize()
	local _, texel = self.box:GetMetrics()
	local lead, trail = self:Edges()
	local along, across = (#self.panes - 1) * texel, 0
	for index, pane in ipairs(self.panes) do
		along = along + (self:Bounds(index))
		if pane.split then
			local width, height = pane.split:GetMinSize()
			across = math.max(across, (self.horizontal and height or width) - lead - trail)
		end
	end
	along, across = along + lead + trail, across + lead + trail
	if self.horizontal then return along, across end
	return across, along
end

--[[
Keeps `target`, the resizable frame around the split (a Panel's frame),
from being sized smaller than the split's min plus what the target has
around the split. Bounds already larger, and max bounds, stay.
]]
function SplitPanel:Bound(target)
	local width, height = self:GetMinSize()
	local frame = self.frame
	width = width + (target:GetWidth() or 0) - (frame:GetWidth() or 0)
	height = height + (target:GetHeight() or 0) - (frame:GetHeight() or 0)
	local minWidth, minHeight, maxWidth, maxHeight = target:GetResizeBounds()
	target:SetResizeBounds(math.max(minWidth or 0, width), math.max(minHeight or 0, height), maxWidth, maxHeight)
end

-- Every pane's length: the fixed ones as set, the flex pane the rest. When
-- the rest is under the flex pane's min, fixed panes give way, the nearest
-- first.
function SplitPanel:Lengths()
	local room, lengths, used = self:Room(), {}, 0
	for index in ipairs(self.panes) do
		if index ~= self.flex then
			lengths[index] = self.sizes[index]
			used = used + lengths[index]
		end
	end
	local flexMin = self:Bounds(self.flex)
	local short = flexMin - (room - used)
	for distance = 1, #self.panes do
		for _, index in ipairs({ self.flex - distance, self.flex + distance }) do
			if short > 0 and lengths[index] then
				local give = math.min(short, lengths[index] - (self:Bounds(index)))
				if give > 0 then
					lengths[index] = lengths[index] - give
					used, short = used - give, short - give
				end
			end
		end
	end
	lengths[self.flex] = math.max(0, room - used)
	return lengths
end

function SplitPanel:Layout()
	if self.released or #self.panes == 0 then return end
	local frame = self.frame
	local size, texel = self.box:GetMetrics()
	local lead, trail = self:Edges()
	local across = ((self.horizontal and frame:GetHeight() or frame:GetWidth()) or 0) - lead - trail
	local padding = self.context:Spacing(self.opts.padding or "md")
	local lengths = self:Lengths()
	local at = lead
	for index, pane in ipairs(self.panes) do
		local length = lengths[index]
		pane:ClearAllPoints()
		if self.horizontal then
			pane:SetPoint("TOPLEFT", frame, "TOPLEFT", Pixel.Snap(frame, at), -lead)
			pane:SetSize(Pixel.Snap(frame, length), across)
		else
			pane:SetPoint("TOPLEFT", frame, "TOPLEFT", lead, -Pixel.Snap(frame, at))
			pane:SetSize(across, Pixel.Snap(frame, length))
		end
		if pane.split then
			-- Out to the lines around the pane, where its own box's lines would be.
			pane.split:SetSize(pane:GetWidth() + lead + trail, pane:GetHeight() + lead + trail)
		end
		pane.content:ClearAllPoints()
		pane.content:SetPoint("TOPLEFT", pane, "TOPLEFT", padding, -padding)
		pane.content:SetSize(math.max(0, pane:GetWidth() - 2 * padding), math.max(0, pane:GetHeight() - 2 * padding))
		at = at + length
		local divider = self.dividers[index]
		if divider then
			-- The rail's line is its cell's fourth texel: it lands right after the pane.
			local line = Pixel.Snap(frame, at)
			self:PlaceDivider(divider, line - 3 * texel, line + texel / 2, size)
			at = at + texel
		end
	end
end

-- Puts a divider's rail cell at `cell`, its button and grip centred on `middle`.
function SplitPanel:PlaceDivider(divider, cell, middle, size)
	local frame = self.frame
	local _, texel = self.box:GetMetrics()
	local lead, trail = self:Edges()
	local grip = Pixel.Snap(frame, GRIP_TEXELS * texel)
	divider:ClearAllPoints()
	divider:SetFrameLevel(frame:GetFrameLevel() + HIT_LEVELS)
	divider.grip:ClearAllPoints()
	divider.grip:SetPoint("CENTER", divider, "CENTER", 0, 0)
	if self.horizontal then
		divider.anchor[3], divider.anchor[4] = cell, 0
		divider.rail.opts.to[3] = cell
		divider:SetPoint("TOPLEFT", frame, "TOPLEFT", middle - HIT / 2, -lead)
		divider:SetSize(HIT, ((frame:GetHeight()) or 0) - lead - trail)
		divider.grip:SetSize(grip, GRIP_LENGTH)
	else
		divider.anchor[3], divider.anchor[4] = 0, -cell
		divider.rail.opts.to[4] = -cell
		divider:SetPoint("TOPLEFT", frame, "TOPLEFT", lead, -(middle - HIT / 2))
		divider:SetSize(((frame:GetWidth()) or 0) - lead - trail, HIT)
		divider.grip:SetSize(GRIP_LENGTH, grip)
	end
	divider.rail:Apply()
end

-- Dragging rail `index`: the panes on both sides follow the cursor.
function SplitPanel:StartDrag(index)
	local lengths = self:Lengths()
	local a, b = lengths[index], lengths[index + 1]
	local minA, maxA = self:Bounds(index)
	local minB, maxB = self:Bounds(index + 1)
	local total = a + b
	local low, high = math.max(minA, total - maxB), math.min(maxA, total - minB)
	local scale = self.frame:GetEffectiveScale()
	local startX, startY = GetCursorPosition()
	self.dragging = index
	self.before = self:GetSizes()
	self:ApplyState()
	self.dividers[index]:SetScript("OnUpdate", function()
		local x, y = GetCursorPosition()
		local delta = (self.horizontal and x - startX or startY - y) / scale
		local first = math.max(low, math.min(high, a + delta))
		local sizes = {}
		if index ~= self.flex then sizes[index] = first end
		if index + 1 ~= self.flex then sizes[index + 1] = total - first end
		self:Resize(sizes, true)
	end)
end

function SplitPanel:StopDrag()
	local index = self.dragging
	if not index then return end
	self.dragging = nil
	self.dividers[index]:SetScript("OnUpdate", nil)
	local sizes = {}
	for key, size in pairs(self.sizes) do sizes[key] = Pixel.Snap(self.frame, size) end
	self:Resize(sizes, true)
	self:ApplyState()
	for key, size in pairs(self:GetSizes()) do
		if self.before[key] ~= size then return self:Changed() end
	end
end

-- Sets fixed panes' sizes ({ [index] = size }), on the slide spring unless instant.
function SplitPanel:Resize(sizes, instant)
	local values = {}
	for index, size in pairs(self.sizes) do values["p" .. index] = sizes[index] or size end
	Motion.Values(self.context, self.frame, "split", values, self.write, {
		spring = self.context.theme.motion.slide, instant = instant,
	})
end

function SplitPanel:Changed()
	if self.opts.onResize then self.opts.onResize(self, self:GetSizes()) end
end

-- The fixed panes' sizes by key.
function SplitPanel:GetSizes()
	local sizes = {}
	for index, size in pairs(self.sizes) do sizes[self.panes[index].key] = size end
	return sizes
end

-- Sizes by key, as GetSizes and onResize give them; without onResize.
function SplitPanel:SetSizes(sizes, animate)
	local byIndex = {}
	for index, pane in ipairs(self.panes) do
		local size = sizes and sizes[pane.key]
		if size and self.sizes[index] then
			local low, high = self:Bounds(index)
			byIndex[index] = math.max(low, math.min(high, size))
		end
	end
	self:Resize(byIndex, not animate)
end

-- The default sizes, on the spring.
function SplitPanel:Reset()
	local sizes = {}
	for key, size in pairs(self.defaults) do sizes[tonumber(key:sub(2))] = size end
	self:Resize(sizes)
	self:Changed()
end

function SplitPanel:FindPane(key)
	for index, pane in ipairs(self.panes) do
		if pane.key == key or index == key then return pane end
	end
end

function SplitPanel:GetPane(key)
	local pane = self:FindPane(key)
	return pane and pane.content
end

-- Splits pane `key` again: a SplitPanel without a box of its own (opts as
-- for UI:SplitPanel), whose rails meet the lines around the pane.
function SplitPanel:Split(key, opts)
	local pane = assert(self:FindPane(key), "FramesUI: no pane " .. tostring(key))
	opts.border = false
	local split = self.context:SplitPanel(pane, opts)
	local lead = self:Edges()
	split:SetPoint("TOPLEFT", pane, "TOPLEFT", -lead, lead)
	pane.content:Hide()
	pane.split = split
	self:Layout()
	return split
end

function SplitPanel:OnRelease()
	self:StopDrag()
	self.box:Release()
	for _, divider in ipairs(self.dividers) do divider.rail:Release() end
	for _, pane in ipairs(self.panes) do
		if pane.split then pane.split:Release() end
	end
	self.opts.onResize = nil
end
