local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A single-line text field.

	local input = UI:Input(parent, {
		width = 200,
		label = "Name", description = "As it shows in chat.",   -- above and under the field
		text = "",
		placeholder = "Character name",
		onChange = function(input, text, userInput) end,   -- every edit
		onSubmit = function(input, text) end,              -- Enter
		maxLetters = 40, numeric = false,
		-- Keys for the host (a list of results under the field):
		onArrow = function(input, key) end,                -- "UP", "DOWN", "LEFT", "RIGHT"
		onEnter = function(input, text) end,               -- return false: the field keeps focus
		onEscape = function(input) end,                    -- return false: no clearing or leaving
	})
	input:SetText("Thrall"); input:GetText(); input:SetFocus()

The border takes the accent colour and a glow while the field has focus
(theme.input). Enter and Escape leave the field, unless onEnter or onEscape
returns false. With a label or a description the
widget's frame holds them around the field (self.control), as tall as all
three (see Widget's form text).
]]
local Motion = FUI.Motion
local State = FUI.State

local Input = FUI.Widget:Extend("Input")

local PADDING = 6

function Input:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = self:WrapField(frame)
	frame:EnableMouse(true)
	self.box = self.context:Box(frame, {
		corners = opts.corners, fill = "background", shadow = false, halo = "outer", inset = true,
	})
	local edit = self:CreateEditBox(frame)
	self.edit = edit
	edit:SetAutoFocus(false)
	edit:SetFont(self.context:Font("body"))
	if opts.maxLetters then edit:SetMaxLetters(opts.maxLetters) end
	if opts.numeric then edit:SetNumeric(true) end
	self.placeholder = frame:CreateFontString(nil, "ARTWORK")
	self.placeholder:SetFont(self.context:Font("body"))
	self.placeholder:SetJustifyH("LEFT")
	self.placeholder:SetWordWrap(false)
	self.placeholder:SetText(opts.placeholder or "")
	edit:SetText(opts.text or "")

	State.Track(self, frame)
	frame:SetScript("OnMouseDown", function() self:SetFocus() end)
	edit:SetScript("OnEnter", function() self:SetState("hover", true) end)
	edit:SetScript("OnLeave", function() self:SetState("hover", false) end)
	edit:SetScript("OnEditFocusGained", function() self:SetState("focused", true) end)
	edit:SetScript("OnEditFocusLost", function() self:SetState("focused", false) end)
	edit:SetScript("OnEscapePressed", function()
		if self.opts.onEscape and self.opts.onEscape(self) == false then return end
		self:OnEscape()
	end)
	edit:SetScript("OnEnterPressed", function()
		local text = edit:GetText()
		if self.opts.onSubmit then self.opts.onSubmit(self, text) end
		if self.opts.onEnter and self.opts.onEnter(self, text) == false then return end
		edit:ClearFocus()
	end)
	edit:SetScript("OnArrowPressed", function(_, key)
		if self.opts.onArrow then self.opts.onArrow(self, key) end
	end)
	edit:SetScript("OnTextChanged", function(_, userInput)
		self:OnTextChanged(edit:GetText(), userInput)
	end)
	if opts.disabled then edit:Disable() end
end

-- The EditBox, on the frame or in a scroll frame (TextBox).
function Input:CreateEditBox(frame)
	return CreateFrame("EditBox", nil, frame)
end

function Input:OnEscape()
	self.edit:ClearFocus()
end

function Input:OnTextChanged(text, userInput)
	self.placeholder:SetShown(text == "")
	if self.opts.onChange then self.opts.onChange(self, text, userInput) end
end

-- Space kept free inside the field's left and right ends (icons, buttons).
function Input:Insets()
	return 0, 0
end

function Input:OnApply(theme)
	local frame = self.control
	local border = self.box:GetMetrics()
	local height = math.max(self.opts.height or theme.controls[self.opts.size or "md"], 2 * border)
	frame:SetSize(self.opts.width or 180, height)
	local pad = self.box:GetInset() + PADDING
	local left, right = self:Insets()
	self.edit:SetFont(self.context:Font("body"))
	self.edit:ClearAllPoints()
	self.edit:SetPoint("TOPLEFT", frame, "TOPLEFT", pad + left, 0)
	self.edit:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(pad + right), 0)
	self.placeholder:SetFont(self.context:Font("body"))
	self.placeholder:ClearAllPoints()
	self.placeholder:SetPoint("LEFT", self.edit, "LEFT", 0, 0)
	self.placeholder:SetPoint("RIGHT", self.edit, "RIGHT", 0, 0)
	self.placeholder:SetShown(self.edit:GetText() == "")
	self:LayoutField()
end

function Input:ApplyState()
	local styles = self.context.theme.input
	local style = styles[self:GetStateName(styles)] or styles.normal
	self.box:SetColors(style.fill, self:ErrorBorder(style.border))
	self.box:SetGlow(style.glow ~= nil, style.glow and self:ErrorBorder(style.glow))
	self.placeholder:SetTextColor(self.context:ColorRGBA(self.state.disabled and "textDisabled" or "textMuted"))
	Motion.Color(self.context, self.edit, "text", self.context:Color(style.text), function(r, g, b, a)
		self.edit:SetTextColor(r, g, b, a)
	end)
	self:ApplyFormState()
end

function Input:SetEnabled(enabled)
	self.edit:SetEnabled(enabled)
	if not enabled then self.edit:ClearFocus() end
	self:SetState("disabled", not enabled)
end

function Input:SetText(text)
	self.edit:SetText(text or "")
end

function Input:GetText()
	return self.edit:GetText()
end

function Input:SetFocus()
	if not self.state.disabled then self.edit:SetFocus() end
end

function Input:ClearFocus()
	self.edit:ClearFocus()
end

function Input:HasFocus()
	return self.state.focused == true
end

function Input:OnRelease()
	self.edit:ClearFocus()
	self.box:Release()
	self:ReleaseFormText()
	self.opts.onChange, self.opts.onSubmit = nil, nil
	self.opts.onArrow, self.opts.onEnter, self.opts.onEscape = nil, nil, nil
end

--[[
A search field: a magnifier, the text, and a button that clears it; with
scopes, a picker for what to search in its right end.

	local search = UI:SearchBox(parent, {
		width = 260, placeholder = "Search",
		scopes = { { value = "all", label = "All" }, { value = "names", label = "Names" } },
		scope = "all",
		onChange = function(box, text) end,
		onScopeChange = function(box, scope) end,
		onArrow = function(box, key) end, onEnter = function(box, text) end, onEscape = function(box) end,
	})
	search:GetText(); search:SetText("ore"); search:SetScope("names"); search:GetScope()

placeholder defaults to "Search". Escape clears the text first, then
leaves the field (onEscape returning false skips both). The scope picker is
part of the field: a compact Select trigger behind a divider, with no
border of its own, and its list (the same as a Select's) hangs under the
whole field. SetScope calls nothing; onScopeChange fires for the user's
picks.
]]
local SearchBox = Input:Extend("SearchBox")

function SearchBox:OnCreate(parent, opts)
	if opts.placeholder == nil then opts.placeholder = "Search" end
	Input.OnCreate(self, parent, opts)
	self.glass = self.control:CreateTexture(nil, "ARTWORK")
	FUI.Pieces.SetIcon(self.glass, "search")
	self.clear = CreateFrame("Button", nil, self.control)
	self.clear.icon = self.clear:CreateTexture(nil, "ARTWORK")
	self.clear.icon:SetAllPoints()
	FUI.Pieces.SetIcon(self.clear.icon, "close")
	self.clear:SetScript("OnClick", function()
		self:SetText("")
		self:SetFocus()
	end)
	self.clear:SetScript("OnEnter", function() self.clearHover = true; self:ApplyState() end)
	self.clear:SetScript("OnLeave", function() self.clearHover = false; self:ApplyState() end)
	self.clear:SetShown((opts.text or "") ~= "")
	if opts.scopes then self:CreateScope(opts) end
end

-- The scope picker in the field's right end, behind a divider.
function SearchBox:CreateScope(opts)
	local control = self.control
	self.scope = self.context:Select(control, {
		bare = true, form = false, anchor = control, options = opts.scopes,
		value = opts.scope == nil and opts.scopes[1] and opts.scopes[1].value or opts.scope,
		onChange = function(_, scope)
			if self.opts.onScopeChange then self.opts.onScopeChange(self, scope) end
		end,
	})
	local trigger = self.scope.control
	self.dividerFrom, self.dividerTo = { trigger, "TOPLEFT", 0, 0 }, { trigger, "BOTTOMLEFT", 0, 0 }
	self.divider = self.context:Rail(control, { axis = "v", from = self.dividerFrom, to = self.dividerTo, ends = "none" })
end

function SearchBox:IconSize()
	return self.control:GetHeight() - 2 * (self.box:GetInset() + 3)
end

-- The scope trigger's width: its widest label, the chevron and the padding
-- a Select keeps around them.
function SearchBox:ScopeWidth()
	local scope = self.scope
	local widest = 0
	for _, option in ipairs(scope.options) do
		scope.text:SetText(option.label or tostring(option.value))
		widest = math.max(widest, FUI.Widget.TextWidth(scope.text))
	end
	scope:UpdateText()
	local inset = scope.box:GetInset()
	local chevron = self.control:GetHeight() - 2 * (inset + 3)
	return math.ceil(widest + chevron + 2 * (inset + 6))
end

function SearchBox:Insets()
	local size = self:IconSize()
	if not self.scope then return size + 2, size + 2 end
	self.scopeWidth = self:ScopeWidth()
	return size + 2, self.scopeWidth + size + 6
end

function SearchBox:OnApply(theme)
	Input.OnApply(self, theme)
	local size, pad = self:IconSize(), self.box:GetInset() + 4
	self.glass:SetSize(size, size)
	self.glass:ClearAllPoints()
	self.glass:SetPoint("LEFT", self.control, "LEFT", pad, 0)
	self.clear:SetSize(size, size)
	self.clear:ClearAllPoints()
	if not self.scope then
		self.clear:SetPoint("RIGHT", self.control, "RIGHT", -pad, 0)
		return
	end
	local scope, control = self.scope, self.control
	scope.opts.width, scope.opts.height = self.scopeWidth, control:GetHeight()
	scope:Apply()
	scope:ClearAllPoints()
	scope:SetPoint("RIGHT", control, "RIGHT", 0, 0)
	-- The divider's line (its cell's fourth texel) on the trigger's left edge.
	local _, texel = self.divider:GetMetrics()
	local inset = self.box:GetInset()
	self.dividerFrom[3], self.dividerFrom[4] = -3.5 * texel, -inset
	self.dividerTo[3], self.dividerTo[4] = -3.5 * texel, inset
	self.divider:Apply()
	self.clear:SetPoint("RIGHT", scope:GetFrame(), "LEFT", -4, 0)
end

-- Sets the scope without calling onScopeChange.
function SearchBox:SetScope(scope)
	if self.scope then self.scope:SetValue(scope) end
end

function SearchBox:GetScope()
	return self.scope and self.scope:GetValue()
end

function SearchBox:ApplyState()
	Input.ApplyState(self)
	local muted = self.state.disabled and "textDisabled" or "textMuted"
	self.glass:SetVertexColor(self.context:ColorRGBA(self.state.focused and "text" or muted))
	self.clear.icon:SetVertexColor(self.context:ColorRGBA(self.clearHover and "heading" or muted))
end

function SearchBox:OnTextChanged(text, userInput)
	self.clear:SetShown(text ~= "")
	Input.OnTextChanged(self, text, userInput)
end

function SearchBox:SetEnabled(enabled)
	Input.SetEnabled(self, enabled)
	if self.scope then self.scope:SetEnabled(enabled) end
end

function SearchBox:OnRelease()
	Input.OnRelease(self)
	if self.scope then
		self.scope:Release()
		self.divider:Release()
	end
	self.opts.onScopeChange = nil
end

function SearchBox:OnEscape()
	if self.edit:GetText() ~= "" then
		self:SetText("")
	else
		self.edit:ClearFocus()
	end
end

--[[
A text field of several lines that scrolls.

	UI:TextBox(parent, {
		width = 280, height = 120,
		text = "", placeholder = "Notes",
		maxLetters = 500,
		onChange = function(box, text, userInput) end,
	})

Enter starts a new line and Escape leaves the field. The text scrolls in a
ScrollArea: the mouse wheel moves it, a bar shows while it is longer than
the field, and typing scrolls to keep the cursor in view. States and
colours are the Input's (theme.input).
]]
local TextBox = Input:Extend("TextBox")

function TextBox:OnCreate(parent, opts)
	Input.OnCreate(self, parent, opts)
	-- A multi-line EditBox inserts the new line itself.
	self.edit:SetScript("OnEnterPressed", nil)
	self.placeholder:SetWordWrap(true)
	self.placeholder:SetJustifyV("TOP")
end

function TextBox:CreateEditBox(frame)
	local edit = CreateFrame("EditBox", nil, frame)
	edit:SetMultiLine(true)
	self.area = self.context:ScrollArea(frame, { content = edit })
	self.scroll = self.area.scroll
	edit:SetScript("OnCursorChanged", function(_, _, y, _, height) self:ScrollToCursor(-y, height) end)
	return edit
end

function TextBox:OnApply(theme)
	local frame = self.control
	frame:SetSize(self.opts.width or 240, self.opts.height or 96)
	local pad = self.box:GetInset() + PADDING
	self.area:ClearAllPoints()
	self.area:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad)
	self.area:SetSize(frame:GetWidth() - 2 * pad, frame:GetHeight() - 2 * pad)
	self.edit:SetFont(self.context:Font("body"))
	self.placeholder:SetFont(self.context:Font("body"))
	self.placeholder:ClearAllPoints()
	self.placeholder:SetPoint("TOPLEFT", self.scroll, "TOPLEFT")
	self.placeholder:SetPoint("TOPRIGHT", self.scroll, "TOPRIGHT")
	self.placeholder:SetShown(self.edit:GetText() == "")
	self:LayoutField()
end

-- Scrolls to `offset` from the top, within the text's height.
function TextBox:ScrollTo(offset)
	self.area:ScrollTo(offset, true)
end

-- Scrolls just enough to show the cursor's line: top and height from the
-- text's top.
function TextBox:ScrollToCursor(top, height)
	self.area:ScrollIntoView(top, height, true)
end

function TextBox:OnRelease()
	Input.OnRelease(self)
	self.area:Release()
end
