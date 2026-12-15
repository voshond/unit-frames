local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Text in a theme style. Its frame is the font string itself.

	UI:Text(parent, { text = "Name", style = "label" })
	UI:Heading(parent, { text = "Settings", level = 1 })   -- level 1 to 3, or style = "title"
	UI:Paragraph(parent, { text = long, width = 280 })      -- wraps, muted by default

Styles are the theme's text table: title, h1, h2, h3, body, muted, label,
small. color overrides the style's colour token.
]]
local Text = FUI.Widget:Extend("Text")

function Text:OnCreate(parent, opts)
	self.frame = parent:CreateFontString(nil, "OVERLAY")
	self.frame:SetFont(self.context:Font(self:GetStyle()))
	self.frame:SetJustifyH(opts.justify or "LEFT")
	self.frame:SetJustifyV(opts.justifyV or "MIDDLE")
	self.frame:SetWordWrap(opts.wrap == true)
	if opts.lines then self.frame:SetMaxLines(opts.lines) end
	if opts.width then self.frame:SetWidth(opts.width) end
	self.frame:SetText(opts.text or "")
end

function Text:GetStyle()
	return self.opts.style or "body"
end

function Text:OnApply(theme)
	local style = self:GetStyle()
	self.frame:SetFont(self.context:Font(style))
	if self.opts.spacing then self.frame:SetSpacing(self.opts.spacing) end
end

function Text:ApplyState()
	local style = self.context.theme.text[self:GetStyle()]
	local token = self.state.disabled and "textDisabled" or self.opts.color or (style and style.color) or "text"
	self.frame:SetTextColor(self.context:ColorRGBA(token))
end

function Text:SetText(text)
	self.frame:SetText(text or "")
end

function Text:GetText()
	return self.frame:GetText()
end

function Text:SetStyle(style)
	self.opts.style = style
	self:Apply()
end

function Text:SetColor(token)
	self.opts.color = token
	self:ApplyState()
end

function Text:GetStringWidth()
	return self.frame:GetStringWidth()
end

function Text:GetStringHeight()
	return self.frame:GetStringHeight()
end

local Heading = Text:Extend("Heading")

function Heading:GetStyle()
	return self.opts.style or ("h" .. (self.opts.level or 1))
end

local Paragraph = Text:Extend("Paragraph")

function Paragraph:OnCreate(parent, opts)
	if opts.wrap == nil then opts.wrap = true end
	if opts.spacing == nil then opts.spacing = 2 end
	opts.justifyV = opts.justifyV or "TOP"
	Text.OnCreate(self, parent, opts)
end

function Paragraph:GetStyle()
	return self.opts.style or "muted"
end
