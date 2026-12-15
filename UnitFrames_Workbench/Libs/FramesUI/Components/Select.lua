local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A dropdown button with a list that pops out below it: pick one option, or
several with multiple = true.

	local quality = UI:Select(parent, {
		width = 160,
		options = { { value = "uncommon", label = "Uncommon" }, { value = "rare", label = "Rare" } },
		value = "rare",
		placeholder = "Quality",
		onChange = function(select, value) end,
	})

	local slots = UI:Select(parent, {
		multiple = true,
		options = slotOptions,
		values = { head = true, chest = true },
		onChange = function(select, values) end,   -- { [value] = true }
	})

A single choice closes the list; with multiple the list stays open and each
row toggles. A click anywhere else closes it. An option can carry an icon
(texture path or file ID) and disabled = true. The list shows up to
maxRows rows (8) and scrolls past that; it opens with the first chosen row
in view.
]]
local Motion = FUI.Motion
local Pieces = FUI.Pieces
local State = FUI.State

local Select = FUI.Widget:Extend("Select")

local PADDING, ROW_HEIGHT, GAP, MAX_ROWS = 6, 22, 2, 8

function Select:OnCreate(parent, opts)
	local frame = CreateFrame("Button", nil, parent)
	self.frame = frame
	frame:RegisterForClicks("LeftButtonUp")
	self.box = self.context:Box(frame, {
		corners = opts.corners, fill = "background", shadow = false, halo = "outer", inset = true, shine = true,
	})
	self.wash = FUI.Highlight.Wash(self.box)
	self.text = frame:CreateFontString(nil, "OVERLAY")
	self.text:SetFont(self.context:Font("body"))
	self.text:SetJustifyH("LEFT")
	self.text:SetWordWrap(false)
	self.chevron = frame:CreateTexture(nil, "ARTWORK")
	Pieces.SetIcon(self.chevron, "chevron")
	self.options = opts.options or {}
	self.values = {}
	if opts.multiple then
		for value, on in pairs(opts.values or {}) do self.values[value] = on and true or nil end
	elseif opts.value ~= nil then
		self.values[opts.value] = true
	end
	self.rows = {}
	State.Track(self, frame)
	frame:SetScript("OnClick", function()
		if not self.state.disabled then self:Toggle() end
	end)
	frame:HookScript("OnHide", function() self:Close() end)
	FUI.Widget.AttachTooltip(frame, opts.tooltip, opts.tooltipText)
	if opts.disabled then frame:Disable() end
end

function Select:OnApply(theme)
	local frame = self.frame
	local border = self.box:GetMetrics()
	local height = math.max(self.opts.height or theme.controls[self.opts.size or "md"], 2 * border)
	frame:SetSize(self.opts.width or 160, height)
	FUI.Highlight.PlaceWash(self.wash, self.box)
	local pad = self.box:GetInset() + PADDING
	local chevron = height - 2 * (self.box:GetInset() + 3)
	self.chevron:SetSize(chevron, chevron)
	self.chevron:ClearAllPoints()
	self.chevron:SetPoint("RIGHT", frame, "RIGHT", -(pad - 2), 0)
	self.text:SetFont(self.context:Font("body"))
	self.text:ClearAllPoints()
	self.text:SetPoint("LEFT", frame, "LEFT", pad, 0)
	self.text:SetPoint("RIGHT", self.chevron, "LEFT", -2, 0)
	self:UpdateText()
	if self.popup then self:LayoutPopup() end
end

function Select:ApplyState()
	local styles = self.context.theme.input
	local style = styles[self:GetStateName(styles)] or styles.normal
	self.box:SetColors(style.fill, style.border)
	self.box:SetGlow(style.glow ~= nil, style.glow)
	local state = self.state
	FUI.Highlight.SetWash(self.context, self.wash, state.hover and not state.focused and not state.disabled)
	local empty = next(self.values) == nil
	local token = state.disabled and "textDisabled" or (empty and "textMuted" or style.text)
	self.text:SetTextColor(self.context:ColorRGBA(token))
	self.chevron:SetVertexColor(self.context:ColorRGBA(state.disabled and "textDisabled" or "textMuted"))
	if self.popup then self:StyleRows() end
end

-- The button's text: the chosen labels, a count past two, or the placeholder.
function Select:UpdateText()
	local labels = {}
	for _, option in ipairs(self.options) do
		if self.values[option.value] then labels[#labels + 1] = option.label or tostring(option.value) end
	end
	local text
	if #labels == 0 then
		text = self.opts.placeholder or "Select"
	elseif #labels > 2 then
		text = #labels .. " selected"
	else
		text = table.concat(labels, ", ")
	end
	self.text:SetText(text)
end

-- The popout: a panel above everything, and a catcher under it that closes
-- it on a click anywhere else.
function Select:BuildPopup()
	local catcher = CreateFrame("Button", nil, UIParent)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("FULLSCREEN_DIALOG")
	catcher:RegisterForClicks("AnyUp")
	catcher:SetScript("OnClick", function() self:Close() end)
	catcher:Hide()
	local popup = CreateFrame("Frame", nil, catcher)
	popup:SetFrameLevel(catcher:GetFrameLevel() + 10)
	popup:EnableMouse(true)
	self.catcher, self.popup = catcher, popup
	self.popupBox = self.context:Box(popup, { fill = "panel", shadow = "outer", shine = true })
	self.area = self.context:ScrollArea(popup, { step = ROW_HEIGHT })
end

function Select:Row(index)
	local row = self.rows[index]
	if row then return row end
	row = CreateFrame("Button", nil, self.area:GetContent())
	row:RegisterForClicks("LeftButtonUp")
	row.fill = row:CreateTexture(nil, "BACKGROUND")
	row.fill:SetAllPoints()
	row.fill:SetColorTexture(1, 1, 1, 1)
	row.check = row:CreateTexture(nil, "ARTWORK")
	Pieces.SetIcon(row.check, "check")
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.text = row:CreateFontString(nil, "OVERLAY")
	row.text:SetFont(self.context:Font("body"))
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row:SetScript("OnEnter", function() row.hover = true; self:StyleRows() end)
	row:SetScript("OnLeave", function() row.hover = false; self:StyleRows() end)
	row:SetScript("OnClick", function()
		if not row.option.disabled then self:Pick(row.option.value) end
	end)
	self.rows[index] = row
	return row
end

function Select:LayoutPopup()
	local popup, frame = self.popup, self.frame
	local inset = self.popupBox:GetInset() + 2
	local shown = math.min(#self.options, self.opts.maxRows or MAX_ROWS)
	popup:ClearAllPoints()
	popup:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -GAP)
	popup:SetSize(frame:GetWidth(), shown * ROW_HEIGHT + 2 * inset)
	local area, content = self.area, self.area:GetContent()
	area:ClearAllPoints()
	area:SetPoint("TOPLEFT", popup, "TOPLEFT", inset, -inset)
	area:SetSize(frame:GetWidth() - 2 * inset, shown * ROW_HEIGHT)
	area:SetContentHeight(#self.options * ROW_HEIGHT)
	local mark = ROW_HEIGHT - 6
	for index, option in ipairs(self.options) do
		local row = self:Row(index)
		row.option = option
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
		row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)
		row:SetHeight(ROW_HEIGHT)
		row.check:SetSize(mark, mark)
		row.check:ClearAllPoints()
		row.check:SetPoint("LEFT", row, "LEFT", 2, 0)
		row.icon:SetShown(option.icon ~= nil)
		row.text:SetFont(self.context:Font("body"))
		row.text:ClearAllPoints()
		if option.icon then
			row.icon:SetTexture(option.icon)
			row.icon:SetSize(mark, mark)
			row.icon:ClearAllPoints()
			row.icon:SetPoint("LEFT", row.check, "RIGHT", 4, 0)
			row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		else
			row.text:SetPoint("LEFT", row.check, "RIGHT", 4, 0)
		end
		row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row.text:SetText(option.label or tostring(option.value))
		row:Show()
	end
	for index = #self.options + 1, #self.rows do self.rows[index]:Hide() end
	self:StyleRows()
end

function Select:StyleRows()
	local styles = self.context.theme.option
	for index, option in ipairs(self.options) do
		local row = self.rows[index]
		if not row then break end
		local chosen = self.values[option.value] == true
		local style = (row.hover and not option.disabled and styles.hover) or (chosen and styles.selected) or styles.normal
		row.fill:SetVertexColor(self.context:ColorRGBA(style.fill))
		row.text:SetTextColor(self.context:ColorRGBA(option.disabled and "textDisabled" or style.text))
		row.check:SetShown(chosen)
		row.check:SetVertexColor(self.context:ColorRGBA("accent"))
		row.icon:SetDesaturated(option.disabled == true)
	end
end

-- A row was clicked.
function Select:Pick(value)
	if self.opts.multiple then
		self.values[value] = not self.values[value] or nil
		self:Changed()
	else
		local changed = not self.values[value]
		self.values = { [value] = true }
		self:Close()
		if changed then self:Changed() else self:UpdateText() end
	end
end

function Select:Changed()
	self:UpdateText()
	self:ApplyState()
	if self.opts.onChange then self.opts.onChange(self, self:GetValue()) end
end

function Select:Open()
	if self.open or self.state.disabled or self.released then return end
	if not self.popup then self:BuildPopup() end
	self.open = true
	self:LayoutPopup()
	self:ScrollToChosen()
	self.catcher:Show()
	Motion.Show(self.popup)
	self:SetState("focused", true)
end

-- Puts the first chosen row in view, at once.
function Select:ScrollToChosen()
	self.area:ScrollTo(0, true)
	for index, option in ipairs(self.options) do
		if self.values[option.value] then
			self.area:ScrollIntoView((index - 1) * ROW_HEIGHT, ROW_HEIGHT, true)
			return
		end
	end
end

function Select:Close()
	if not self.open then return end
	self.open = false
	self.catcher:Hide()
	self:SetState("focused", false)
end

function Select:Toggle()
	if self.open then self:Close() else self:Open() end
end

function Select:IsOpen()
	return self.open == true
end

-- The chosen value, or with multiple a copy of { [value] = true }.
function Select:GetValue()
	if not self.opts.multiple then return (next(self.values)) end
	local values = {}
	for value in pairs(self.values) do values[value] = true end
	return values
end

-- Sets the choice without calling onChange: a value, or with multiple a
-- { [value] = true } table.
function Select:SetValue(value)
	self.values = {}
	if self.opts.multiple then
		for key, on in pairs(value or {}) do self.values[key] = on and true or nil end
	elseif value ~= nil then
		self.values[value] = true
	end
	self:UpdateText()
	self:ApplyState()
end

function Select:SetOptions(options)
	self.options = options or {}
	self:UpdateText()
	if self.open then self:LayoutPopup() end
end

function Select:SetEnabled(enabled)
	if not enabled then self:Close() end
	FUI.Widget.SetEnabled(self, enabled)
end

function Select:OnRelease()
	self:Close()
	self.box:Release()
	if self.popupBox then
		self.popupBox:Release()
		self.area:Release()
	end
	self.opts.onChange = nil
end
