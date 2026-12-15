local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A sidebar list to pick a page from, as in Blizzard's settings: gold
category headers with their entries under them.

	local nav = UI:NavList(parent, {
		width = 180, height = 320,
		items = {
			{ id = "frames", text = "Frames", header = true },
			{ id = "player", text = "Player" },
			{ id = "castbar", text = "Cast bar", depth = 1 },
		},
		value = "player",
		rowHeight = 20,
		onSelect = function(nav, id, item) end,
	})
	nav:SetItems(items); nav:Select("castbar"); nav:GetValue()

Headers start sections: they sit on a darker band with a rail under it,
and can't be chosen (no hover, no click). While a section's own header has
scrolled away, a copy of it stays pinned to the top, and the next header
pushes it out. depth indents an item by a fixed step. The chosen row has
the selected fill and an accent bar; the row under the mouse shows the
wash. A list taller than the frame scrolls in a ScrollArea with its bar.
Only the rows in view exist and they are reused as the list scrolls, so a
long list costs what a short one does. onSelect fires on a click on
another row; Select calls nothing and scrolls the row into view.

Colours: theme.nav. The pinned header draws on theme.nav.header.backing
(the background colour) under its band, as rows scroll beneath it: put the
list on a box of that fill.
]]
local NavList = FUI.Widget:Extend("NavList")

local WIDTH, HEIGHT, ROW_HEIGHT, PADDING, INDENT, MARKER, WHEEL_ROWS = 180, 300, 20, 8, 12, 2, 3
-- The pinned header sits above the rows and their rails' overlays.
local PIN_LEVELS = 20

function NavList:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	frame:SetSize(opts.width or WIDTH, opts.height or HEIGHT)
	self.items = opts.items or {}
	self.value = opts.value
	self.rows = {}
	self.area = self.context:ScrollArea(frame, {
		step = WHEEL_ROWS * self:RowHeight(),
		onScroll = function() self:Refresh() end,
	})
	self.area:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	-- The pinned header, clipped so the next one can push it out the top.
	self.pin = CreateFrame("Frame", nil, frame)
	self.pin:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	self.pin:SetClipsChildren(true)
	self.sticky = self:NewRow(self.pin)
	self.sticky.backing = self.sticky:CreateTexture(nil, "BACKGROUND", nil, -1)
	self.sticky.backing:SetAllPoints()
	self.sticky.backing:SetColorTexture(1, 1, 1, 1)
	self.sticky:Hide()
	frame:HookScript("OnSizeChanged", function()
		if not self.released then self:Layout() end
	end)
end

function NavList:RowHeight()
	return self.opts.rowHeight or ROW_HEIGHT
end

function NavList:OnApply(theme)
	local size, texel = FUI.Pieces.Metrics(self.frame, theme.border.size)
	-- A header's rail: its line (the cell's fourth texel) on the row's last texel.
	self.railOffset = 4 * texel
	-- Rows bind their item again: fonts and rails follow the theme.
	for _, row in ipairs(self:AllRows()) do
		self:PlaceRail(row)
		row.item = nil
	end
	self:Layout()
	-- The first time, the chosen row starts in view.
	if not self.placed then
		self.placed = true
		self:ScrollToValue(true)
	end
end

function NavList:ApplyState()
	self:StyleRows()
end

-- The pooled rows and the pinned header.
function NavList:AllRows()
	local rows = { self.sticky }
	for _, row in ipairs(self.rows) do rows[#rows + 1] = row end
	return rows
end

-- The area as big as the frame, the content as tall as every row, and for
-- each item the header of its section.
function NavList:Layout()
	local frame = self.frame
	self.area:SetSize(frame:GetWidth() or 0, frame:GetHeight() or 0)
	self.area:SetContentHeight(#self.items * self:RowHeight())
	self.sections, self.nextHeader = {}, {}
	local header
	for index, item in ipairs(self.items) do
		if item.header then
			if header then self.nextHeader[header] = index end
			header = index
		end
		self.sections[index] = header
	end
	self:Refresh()
end

function NavList:NewRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:RegisterForClicks("LeftButtonUp")
	row.fill = row:CreateTexture(nil, "BACKGROUND")
	row.fill:SetAllPoints()
	row.fill:SetColorTexture(1, 1, 1, 1)
	row.wash = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.wash:SetAllPoints()
	row.wash:SetColorTexture(1, 1, 1, 1)
	row.wash:SetVertexColor(1, 1, 1, 0)
	row.marker = row:CreateTexture(nil, "ARTWORK")
	row.marker:SetColorTexture(1, 1, 1, 1)
	row.marker:SetPoint("TOPLEFT")
	row.marker:SetPoint("BOTTOMLEFT")
	row.marker:SetWidth(MARKER)
	row.text = row:CreateFontString(nil, "OVERLAY")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.railFrom, row.railTo = { row, "BOTTOMLEFT", 0, 0 }, { row, "BOTTOMRIGHT", 0, 0 }
	row.rail = self.context:Rail(row, { axis = "h", from = row.railFrom, to = row.railTo, ends = "fade", shadow = "inner" })
	row.rail:SetShown(false)
	row:SetScript("OnEnter", function() row.hover = true; self:StyleRow(row) end)
	row:SetScript("OnLeave", function() row.hover = false; self:StyleRow(row) end)
	row:SetScript("OnClick", function() self:Pick(row.item) end)
	return row
end

-- A row frame of the pool, made the first time the view needs that many.
function NavList:Row(slot)
	local row = self.rows[slot]
	if not row then
		row = self:NewRow(self.area:GetContent())
		self:PlaceRail(row)
		self.rows[slot] = row
	end
	return row
end

function NavList:PlaceRail(row)
	if self.railOffset then row.railFrom[4], row.railTo[4] = self.railOffset, self.railOffset end
end

-- Shows `item` on `row`: its text, font and indent, and a header's rail.
function NavList:Bind(row, item)
	local changed = row.item ~= item
	row.item = item
	row:SetHeight(self:RowHeight())
	if changed then
		row.text:SetFont(self.context:Font(item.header and "h3" or "body"))
		row.text:SetText(item.text or tostring(item.id))
		row.text:ClearAllPoints()
		row.text:SetPoint("LEFT", row, "LEFT", PADDING + (item.depth or 0) * INDENT, 0)
		row.text:SetPoint("RIGHT", row, "RIGHT", -PADDING, 0)
		row.rail:SetShown(item.header == true)
	end
	row:Show()
end

-- Puts the items in view on the rows, from the scroll frame's offset (it
-- moves on every step of an eased scroll), and pins the section's header.
function NavList:Refresh()
	-- The area scrolls once while it is made, before it is ours.
	if self.released or not self.area or not self.sections then return end
	local height = self:RowHeight()
	local offset = self.area.scroll:GetVerticalScroll() or 0
	local view = self.area.scroll:GetHeight() or 0
	local first = math.floor(offset / height) + 1
	local content = self.area:GetContent()
	local used = 0
	for index = first, math.min(#self.items, first + math.ceil(view / height)) do
		used = used + 1
		local row = self:Row(used)
		local top = -(index - 1) * height
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, top)
		row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, top)
		self:Bind(row, self.items[index])
	end
	for slot = used + 1, #self.rows do
		local row = self.rows[slot]
		row.item = nil
		row.rail:SetShown(false)
		row:Hide()
	end
	self:Pin(offset, first)
	self:StyleRows()
end

--[[
The header of the section at the top, pinned there while its own row has
scrolled (partly) away. The next header's row pushes it up and out.
]]
function NavList:Pin(offset, first)
	local sticky, height = self.sticky, self:RowHeight()
	local header = self.sections[math.min(first, #self.items)]
	if not header or (header - 1) * height >= offset then
		sticky:Hide()
		return
	end
	local width = self.area:GetContent():GetWidth() or 0
	self.pin:SetSize(width, height)
	self.pin:SetFrameLevel(self.area:GetFrame():GetFrameLevel() + PIN_LEVELS)
	local nextHeader = self.nextHeader[header]
	local push = nextHeader and math.max(0, offset + height - (nextHeader - 1) * height) or 0
	sticky:ClearAllPoints()
	sticky:SetPoint("TOPLEFT", self.pin, "TOPLEFT", 0, push)
	sticky:SetWidth(width)
	self:Bind(sticky, self.items[header])
end

function NavList:StyleRow(row)
	local item = row.item
	if not item then return end
	local context, styles = self.context, self.context.theme.nav
	local selected = not item.header and item.id == self.value
	local style = (item.header and styles.header)
		or (selected and styles.selected)
		or (self.state.disabled and styles.disabled)
		or (row.hover and styles.hover)
		or styles.normal
	row.fill:SetVertexColor(context:ColorRGBA(style.fill))
	row.text:SetTextColor(context:ColorRGBA(style.text))
	row.marker:SetShown(selected)
	row.marker:SetVertexColor(context:ColorRGBA(styles.selected.marker))
	if item.header then row.rail:SetColor(styles.header.rail) end
	if row.backing then row.backing:SetVertexColor(context:ColorRGBA(styles.header.backing)) end
	FUI.Highlight.SetWash(context, row.wash, row.hover and not item.header and not self.state.disabled)
end

function NavList:StyleRows()
	for _, row in ipairs(self:AllRows()) do self:StyleRow(row) end
end

function NavList:IndexOf(id)
	for index, item in ipairs(self.items) do
		if not item.header and item.id == id then return index end
	end
end

-- Scrolls just enough to show the chosen row. Scrolling up, the row
-- above comes too, so the pinned header doesn't cover the row.
function NavList:ScrollToValue(instant)
	local index = self:IndexOf(self.value)
	if not index then return end
	local height = self:RowHeight()
	local top, span = (index - 1) * height, height
	local header = self.sections and self.sections[index]
	if header and top - height < self.area:GetScroll() then top, span = top - height, 2 * height end
	self.area:ScrollIntoView(top, span, instant)
end

-- A row was clicked.
function NavList:Pick(item)
	if not item or item.header or self.state.disabled then return end
	local changed = item.id ~= self.value
	self.value = item.id
	self:StyleRows()
	if changed and self.opts.onSelect then self.opts.onSelect(self, item.id, item) end
end

-- Chooses an item without calling onSelect, and scrolls it into view.
function NavList:Select(id)
	self.value = id
	self:StyleRows()
	self:ScrollToValue()
end

function NavList:GetValue()
	return self.value
end

-- New items; the chosen id stays chosen when it is still there.
function NavList:SetItems(items)
	self.items = items or {}
	self:Layout()
end

function NavList:OnRelease()
	for _, row in ipairs(self:AllRows()) do row.rail:Release() end
	self.area:Release()
	self.opts.onSelect = nil
end
