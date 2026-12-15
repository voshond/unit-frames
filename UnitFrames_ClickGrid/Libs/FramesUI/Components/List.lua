local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A list of items: numbered, with bullets, or with a checkbox each.

	local list = UI:List(parent, {
		style = "number",                              -- "number", "bullet" or "check"
		items = { "Buy herbs", { text = "Craft potions", checked = true } },
		width = 260,
		spacing = "sm",                                -- the gap between items
		onChange = function(list, index, checked) end, -- check lists
	})
	list:SetItems(items); list:IsChecked(2)

An item is its text, or { text, checked } (checked only counts in a check
list). Items wrap at the width, and a wrapped line starts under the item's
text, not under its number or bullet. Every style starts its text where a
check list's labels start: numbers line up on the right of a column as
wide as a checkbox, and bullets sit in its middle. The
list is as tall as its items. Check rows are Checkboxes; numbers and
bullets take theme.list.marker.
]]
local List = FUI.Widget:Extend("List")

local Checkbox = FUI.Widgets.Checkbox

local WIDTH = 260

function List:OnCreate(parent, opts)
	self.frame = CreateFrame("Frame", nil, parent)
	self.rows = {}
	self:Build(opts.items or {})
	-- A font loaded for the first time measures its text a frame late.
	self.frame:HookScript("OnShow", function()
		if not self.released then self:Apply() end
	end)
end

function List:GetStyle()
	return self.opts.style or "bullet"
end

function List:GetListWidth()
	return self.opts.width or WIDTH
end

function List:Build(items)
	local style = self:GetStyle()
	for index, item in ipairs(items) do
		local text = type(item) == "table" and item.text or item
		local row = {}
		if style == "check" then
			row.check = self.context:Checkbox(self.frame, {
				label = text, checked = type(item) == "table" and item.checked, width = self:GetListWidth(),
				onChange = function(_, checked)
					if self.opts.onChange then self.opts.onChange(self, index, checked) end
				end,
			})
		else
			row.text = self.context:Text(self.frame, { text = text, wrap = true, justifyV = "TOP" })
			if style == "number" then
				row.number = self.frame:CreateFontString(nil, "OVERLAY")
				row.number:SetFont(self.context:Font("body"))
				row.number:SetJustifyH("RIGHT")
				row.number:SetText(index .. ".")
			elseif style == "bullet" then
				row.bullet = self.frame:CreateTexture(nil, "ARTWORK")
				FUI.Pieces.SetIcon(row.bullet, "bullet")
			else
				error("FramesUI: unknown list style " .. tostring(style))
			end
		end
		self.rows[index] = row
	end
end

-- The column left of the items' text: a checkbox wide, or the widest
-- number where that is wider.
function List:MarkerWidth()
	local width = Checkbox.BoxSize(self.context, self.frame)
	for _, row in ipairs(self.rows) do
		if row.number then width = math.max(width, math.ceil(FUI.Widget.TextWidth(row.number))) end
	end
	return width
end

function List:OnApply(theme)
	local width = self:GetListWidth()
	local gap = self.context:Spacing(self.opts.spacing or "sm")
	local font, fontSize, flags = self.context:Font("body")
	for _, row in ipairs(self.rows) do
		if row.number then row.number:SetFont(font, fontSize, flags) end
	end
	local column = self:MarkerWidth()
	local indent = column + Checkbox.LABEL_GAP
	-- Rows from SetItems register after the list, so a theme change reaches
	-- the list first: each row restyles here before it is measured.
	local y = 0
	for _, row in ipairs(self.rows) do
		local height
		if row.check then
			row.check:Apply()
			row.check:ClearAllPoints()
			row.check:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -y)
			height = row.check:GetHeight()
		else
			row.text:Apply()
			row.text:SetWidth(width - indent)
			row.text:ClearAllPoints()
			row.text:SetPoint("TOPLEFT", self.frame, "TOPLEFT", indent, -y)
			if row.number then
				row.number:ClearAllPoints()
				row.number:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -y)
				row.number:SetWidth(column)
			else
				row.bullet:ClearAllPoints()
				row.bullet:SetPoint("TOPLEFT", self.frame, "TOPLEFT", (column - fontSize) / 2, -y)
				row.bullet:SetSize(fontSize, fontSize)
			end
			height = FUI.Widget.TextHeight(row.text:GetFrame())
		end
		y = y + height + gap
	end
	self.frame:SetSize(width, math.max(0, y - gap))
end

function List:ApplyState()
	local r, g, b, a = self.context:ColorRGBA(self.context.theme.list.marker)
	for _, row in ipairs(self.rows) do
		if row.number then row.number:SetTextColor(r, g, b, a) end
		if row.bullet then row.bullet:SetVertexColor(r, g, b, a) end
	end
end

function List:SetItems(items)
	self:ReleaseRows()
	self:Build(items or {})
	self:Apply()
end

function List:IsChecked(index)
	local row = self.rows[index]
	return row ~= nil and row.check ~= nil and row.check:GetChecked()
end

function List:ReleaseRows()
	for _, row in ipairs(self.rows) do
		if row.check then row.check:Release() end
		if row.text then row.text:Release() end
		local marker = row.number or row.bullet
		if marker then marker:Hide() end
	end
	self.rows = {}
end

function List:OnRelease()
	self:ReleaseRows()
	self.opts.onChange = nil
end
