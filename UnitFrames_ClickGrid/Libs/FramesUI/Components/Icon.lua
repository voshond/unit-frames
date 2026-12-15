local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
An icon in a border: items, spells, currencies.

	local icon = UI:Icon(parent, { texture = 134400, size = 36, count = 20 })
	icon:SetBorderColor({ 0.64, 0.21, 0.93, 1 })   -- e.g. an item quality colour

corners: "sharp" (default) or "chamfer"; border = false draws the icon
alone.

symbol shows a baked symbol of Art/Symbols.tga instead of a texture, in
finish "gold" (default) or "plain"; color tints it with a theme token (for
"plain"). The symbol's cell has a margin for its shadow, so its glyph is
about 0.8 of the size.

	local gear = UI:Icon(parent, { symbol = "settings", size = 20, border = false }) The border's lines go over the icon's edge, as on item buttons.
highlight = true lightens it under the mouse; icon:SetGlow(true, token)
marks it (a proc, a new item).
]]
local Icon = FUI.Widget:Extend("Icon")

local CROP = 0.07

function Icon:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	self.texture = frame:CreateTexture(nil, "BACKGROUND")
	self.texture:SetDrawLayer("BACKGROUND", 0)
	if opts.symbol then
		self:SetSymbol(opts.symbol, opts.finish)
	else
		self:SetTexture(opts.texture)
	end
	if opts.border ~= false then
		self.box = self.context:Box(frame, {
			corners = opts.corners or "sharp",
			fill = false,
			shadow = opts.shadow or false,
			border = opts.borderColor or "border",
		})
	end
	if opts.highlight and self.box then
		self.wash = FUI.Highlight.Wash(self.box)
		self.wash:SetDrawLayer("ARTWORK", 7)
		frame:EnableMouse(true)
		FUI.State.Track(self, frame)
	end
	self.count = frame:CreateFontString(nil, "OVERLAY")
	self.count:SetPoint("BOTTOMRIGHT", -4, 4)
	self.count:SetFont(self.context:Font("label"))
	self:SetCount(opts.count)
end

function Icon:OnApply(theme)
	local size = self.opts.size or 36
	self.frame:SetSize(size, size)
	local inset = self.box and self.box:GetInset() or 0
	self.texture:ClearAllPoints()
	self.texture:SetPoint("TOPLEFT", inset, -inset)
	self.texture:SetPoint("BOTTOMRIGHT", -inset, inset)
	if self.wash then FUI.Highlight.PlaceWash(self.wash, self.box) end
	local file, _, flags = self.context:Font("label")
	self.count:SetFont(file, math.max(10, math.floor(size / 3)), flags == "" and "OUTLINE" or flags)
	self.count:SetTextColor(self.context:ColorRGBA("heading"))
	if self.opts.color then self.texture:SetVertexColor(self.context:ColorRGBA(self.opts.color)) end
end

function Icon:ApplyState()
	self.texture:SetDesaturated(self.state.disabled == true)
	self.texture:SetAlpha(self.state.disabled and 0.5 or 1)
	if self.wash then FUI.Highlight.SetWash(self.context, self.wash, self.state.hover and not self.state.disabled) end
end

function Icon:SetTexture(texture)
	self.texture:SetTexture(texture or 134400)
	self.texture:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
end

function Icon:SetSymbol(name, finish)
	FUI.Pieces.SetSymbol(self.texture, name, finish)
end

-- A count in the corner; nil or 1 shows none.
function Icon:SetCount(count)
	self.count:SetText((count and count ~= 1) and tostring(count) or "")
end

function Icon:SetBorderColor(token)
	if self.box then self.box:SetColors(nil, token) end
end

function Icon:OnRelease()
	if self.box then self.box:Release() end
end
