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
		onToggle = function(nav, id, collapsed) end,
	})
	nav:SetItems(items); nav:Select("castbar"); nav:GetValue()
	nav:SetCollapsed("player", true); nav:IsCollapsed("player")

Headers start sections: they stand on a rail with a soft halo above it,
and can't be chosen (no hover, no click). While a section's own header has
scrolled away, a copy of it stays pinned to the top, and the next header
pushes it out. depth indents an item by a fixed step.

An item with deeper items under it (up to the next item of its depth or
less) has a chevron on the right of its row: a click on it collapses or
expands them, and calls onToggle; a click on the row still chooses it.
collapsed = true on an item is its start state; SetCollapsed calls
nothing. Select expands the parents of an item they hide. The chosen row has
the selected fill and an accent bar; the row under the mouse shows the
wash. A list taller than the frame scrolls in a ScrollArea with its bar.
Only the rows in view exist and they are reused as the list scrolls, so a
long list costs what a short one does. onSelect fires on a click on
another row; Select calls nothing and scrolls the row into view.

Colours: theme.nav. The pinned header draws on theme.nav.header.backing
(the background colour, opaque), as rows scroll beneath it: put the list on
a box of that fill.
]]
local NavList = FUI.Widget:Extend("NavList")

local WIDTH, HEIGHT, ROW_HEIGHT, PADDING, INDENT, MARKER, WHEEL_ROWS, CHEVRON = 180, 300, 20, 8, 12, 2, 3, 14
-- The pinned header sits above the rows and their rails' overlays.
local PIN_LEVELS = 20

function NavList:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	frame:SetSize(opts.width or WIDTH, opts.height or HEIGHT)
	self.collapsed = {}
	self:SetItemsRaw(opts.items)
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

-- Takes items; an item's collapsed counts the first time its id shows up.
function NavList:SetItemsRaw(items)
	self.items = items or {}
	for _, item in ipairs(self.items) do
		if self.collapsed[item.id] == nil then self.collapsed[item.id] = item.collapsed == true end
	end
end

-- The items that show (none under a collapsed item), and the items with
-- deeper items under them.
function NavList:Collect()
	self.shown, self.parents = {}, {}
	local items, hideBelow = self.items, nil
	for index, item in ipairs(items) do
		local depth, following = item.depth or 0, items[index + 1]
		if not item.header and following and not following.header and (following.depth or 0) > depth then
			self.parents[item] = true
		end
		if item.header or (hideBelow and depth <= hideBelow) then hideBelow = nil end
		if not hideBelow then
			self.shown[#self.shown + 1] = item
			if self.parents[item] and self.collapsed[item.id] then hideBelow = depth end
		end
	end
end

-- The area as big as the frame, the content as tall as the rows that show,
-- and for each the header of its section.
function NavList:Layout()
	local frame = self.frame
	self:Collect()
	self.area:SetSize(frame:GetWidth() or 0, frame:GetHeight() or 0)
	self.area:SetContentHeight(#self.shown * self:RowHeight())
	self.sections, self.nextHeader = {}, {}
	local header
	for index, item in ipairs(self.shown) do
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
	row.rail = self.context:Rail(row, {
		axis = "h", from = row.railFrom, to = row.railTo, ends = "none",
		shadow = "glow", shadowColor = self.context.theme.nav.header.halo,
	})
	row.rail:SetShown(false)
	-- The chevron of an item with deeper items: it takes its clicks first.
	local toggle = CreateFrame("Button", nil, row)
	row.toggle = toggle
	toggle:RegisterForClicks("LeftButtonUp")
	toggle:SetSize(CHEVRON, CHEVRON)
	toggle:SetPoint("RIGHT", row, "RIGHT", -PADDING / 2, 0)
	toggle.icon = toggle:CreateTexture(nil, "ARTWORK")
	toggle.icon:SetAllPoints()
	toggle:SetScript("OnEnter", function() row.hover, toggle.hover = true, true; self:StyleRow(row) end)
	toggle:SetScript("OnLeave", function() row.hover, toggle.hover = false, false; self:StyleRow(row) end)
	toggle:SetScript("OnClick", function()
		if row.item then self:Toggle(row.item.id) end
	end)
	toggle:Hide()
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

-- Shows `item` on `row`: its text, font and indent, a header's rail, and
-- a parent's chevron.
function NavList:Bind(row, item)
	local changed = row.item ~= item
	local parent = self.parents[item] == true
	row.item = item
	row:SetHeight(self:RowHeight())
	if changed or row.parent ~= parent then
		row.parent = parent
		row.text:SetFont(self.context:Font(item.header and "h3" or "body"))
		row.text:SetText(item.text or tostring(item.id))
		row.text:ClearAllPoints()
		row.text:SetPoint("LEFT", row, "LEFT", PADDING + (item.depth or 0) * INDENT, 0)
		if parent then
			row.text:SetPoint("RIGHT", row.toggle, "LEFT", -2, 0)
		else
			row.text:SetPoint("RIGHT", row, "RIGHT", -PADDING, 0)
		end
		row.rail:SetShown(item.header == true)
		row.toggle:SetShown(parent)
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
	for index = first, math.min(#self.shown, first + math.ceil(view / height)) do
		used = used + 1
		local row = self:Row(used)
		local top = -(index - 1) * height
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, top)
		row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, top)
		self:Bind(row, self.shown[index])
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
	local header = self.sections[math.min(first, #self.shown)]
	if not header or (header - 1) * height >= offset then
		sticky:Hide()
		return
	end
	local width = self.area:GetContent():GetWidth() or 0
	self.pin:SetSize(width, height)
	local level = self.area:GetFrame():GetFrameLevel() + PIN_LEVELS
	if self.pin:GetFrameLevel() ~= level then
		self.pin:SetFrameLevel(level)
		-- The lines of boxes around the list stay above the pinned header.
		FUI.Pieces.RaiseAbove(self.pin)
	end
	local nextHeader = self.nextHeader[header]
	local push = nextHeader and math.max(0, offset + height - (nextHeader - 1) * height) or 0
	sticky:ClearAllPoints()
	sticky:SetPoint("TOPLEFT", self.pin, "TOPLEFT", 0, push)
	sticky:SetWidth(width)
	self:Bind(sticky, self.shown[header])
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
	if row.backing then
		-- Opaque, or the rows show through a translucent background colour.
		local r, g, b = context:ColorRGBA(styles.header.backing)
		row.backing:SetVertexColor(r, g, b, 1)
	end
	FUI.Highlight.SetWash(context, row.wash, row.hover and not item.header and not self.state.disabled)
	if row.parent then
		local collapsed = self.collapsed[item.id]
		FUI.Pieces.SetSymbol(row.toggle.icon, collapsed and "keyboard_arrow_down" or "keyboard_arrow_up", "plain")
		row.toggle.icon:SetVertexColor(context:ColorRGBA(row.toggle.hover and styles.toggle.hover or styles.toggle.normal))
	end
end

function NavList:StyleRows()
	for _, row in ipairs(self:AllRows()) do self:StyleRow(row) end
end

-- The row an item shows on, or nil while a collapsed item hides it.
function NavList:IndexOf(id)
	for index, item in ipairs(self.shown) do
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

-- Chooses an item without calling onSelect, expands the items that hide
-- it, and scrolls it into view.
function NavList:Select(id)
	self.value = id
	if self:Expand(id) then self:Layout() end
	self:StyleRows()
	self:ScrollToValue()
end

-- Expands every item above `id` that hides it; true when one was collapsed.
function NavList:Expand(id)
	local index
	for position, item in ipairs(self.items) do
		if item.id == id and not item.header then index = position; break end
	end
	if not index then return false end
	local expanded, depth = false, self.items[index].depth or 0
	for position = index - 1, 1, -1 do
		local item = self.items[position]
		if item.header or depth <= 0 then break end
		if (item.depth or 0) < depth then
			depth = item.depth or 0
			if self.collapsed[item.id] then
				self.collapsed[item.id] = false
				expanded = true
			end
		end
	end
	return expanded
end

-- A click on a chevron.
function NavList:Toggle(id)
	local collapsed = not self.collapsed[id]
	self:SetCollapsed(id, collapsed)
	if self.opts.onToggle then self.opts.onToggle(self, id, collapsed) end
end

-- Collapses or expands the items under `id`, without calling onToggle.
function NavList:SetCollapsed(id, collapsed)
	self.collapsed[id] = collapsed == true
	self:Layout()
end

function NavList:IsCollapsed(id)
	return self.collapsed[id] == true
end

function NavList:GetValue()
	return self.value
end

-- New items; the chosen id stays chosen when it is still there.
function NavList:SetItems(items)
	self:SetItemsRaw(items)
	self:Layout()
end

function NavList:OnRelease()
	for _, row in ipairs(self:AllRows()) do row.rail:Release() end
	self.area:Release()
	self.opts.onSelect, self.opts.onToggle = nil, nil
end
