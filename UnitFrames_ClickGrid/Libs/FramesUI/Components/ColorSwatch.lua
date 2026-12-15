local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A colour swatch with a label; a click opens Blizzard's colour picker.

	local color = UI:ColorSwatch(parent, {
		label = "Border colour",
		color = { 1, 0.82, 0, 1 },                -- r, g, b, a
		hasAlpha = true,                          -- the picker's opacity slider (default true)
		tooltip = "Border colour",
		onChange = function(swatch, color) end,   -- a copy of { r, g, b, a }
	})
	color:SetColor({ 0, 0.6, 1, 0.5 }); color:GetColor(); color:SetEnabled(false)

The swatch draws the colour over two-tone checks, so its alpha shows. The
picker's changes call onChange while it is open, and its Cancel puts the
colour from before back (calling onChange again). One swatch owns the
picker at a time: opening it for another keeps the first one's colour.
While its picker is open the swatch's border takes the accent and a glow.
SetColor never calls onChange. Colours: theme.swatch.
]]
local State = FUI.State

local ColorSwatch = FUI.Widget:Extend("ColorSwatch")

local SWATCH_WIDTH, SWATCH_HEIGHT, LABEL_GAP = 28, 14, 8
-- How much of the colour a disabled swatch shows.
local DISABLED_ALPHA = 0.35
-- The swatch the picker edits.
local owner
local hooked

-- A colour as { r, g, b, a }, from { r, g, b, a } or { r =, g =, b =, a = }.
local function Copy(color)
	color = color or {}
	return { color[1] or color.r or 1, color[2] or color.g or 1, color[3] or color.b or 1, color[4] or color.a or 1 }
end

local function Same(a, b)
	for index = 1, 4 do
		if a[index] ~= b[index] then return false end
	end
	return true
end

-- The picker's Okay, Cancel and Escape hide it: its swatch lets go of the
-- accent then, but stays the owner, as Cancel calls cancelFunc after hiding.
local function HookPicker()
	if hooked then return end
	hooked = true
	ColorPickerFrame:HookScript("OnHide", function()
		if owner then owner:SetState("focused", false) end
	end)
end

function ColorSwatch:OnCreate(parent, opts)
	local frame = CreateFrame("Button", nil, parent)
	self.frame = frame
	frame:RegisterForClicks("LeftButtonUp")
	self.color = Copy(opts.color)
	self.swatch = CreateFrame("Frame", nil, frame)
	self.box = self.context:Box(self.swatch, {
		corners = opts.corners, fill = "background", shadow = false, halo = "outer", inset = true,
	})
	self.checks = {}
	-- Over the checks by layer, which are made later.
	self.fill = self.swatch:CreateTexture(nil, "ARTWORK")
	self.fill:SetAllPoints(self.box.fill)
	if opts.label then self.label = self.context:Text(frame, { text = opts.label, style = "label" }) end
	State.Track(self, frame)
	frame:SetScript("OnClick", function()
		if not self.state.disabled then self:Open() end
	end)
	FUI.Widget.AttachTooltip(frame, opts.tooltip, opts.tooltipText)
	if opts.disabled then frame:Disable() end
end

-- One check of the backing, made on first use.
function ColorSwatch:Check(index)
	local check = self.checks[index]
	if not check then
		check = self.swatch:CreateTexture(nil, "BORDER")
		check:SetColorTexture(1, 1, 1, 1)
		self.checks[index] = check
	end
	return check
end

function ColorSwatch:OnApply(theme)
	local border = self.box:GetMetrics()
	local height = math.max(SWATCH_HEIGHT, 2 * border)
	local width = FUI.Pixel.Snap(self.swatch, math.max(SWATCH_WIDTH, 1.5 * height))
	self.swatch:SetSize(width, height)
	self.swatch:ClearAllPoints()
	self.swatch:SetPoint("LEFT", self.frame, "LEFT", 0, 0)
	-- Two rows of square checks across the fill.
	local inset = self.box:GetInset()
	local innerWidth, innerHeight = width - 2 * inset, height - 2 * inset
	local cell = innerHeight / 2
	local columns = math.ceil(innerWidth / cell)
	local count = 0
	for row = 0, 1 do
		for column = 0, columns - 1 do
			count = count + 1
			local check = self:Check(count)
			check.tone = (row + column) % 2 + 1
			check:ClearAllPoints()
			check:SetPoint("TOPLEFT", self.box.fill, "TOPLEFT", column * cell, -row * cell)
			check:SetSize(math.min(cell, innerWidth - column * cell), cell)
			check:Show()
		end
	end
	for index = count + 1, #self.checks do self.checks[index]:Hide() end
	local frameWidth, frameHeight = width, height
	if self.label then
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", self.swatch, "RIGHT", LABEL_GAP, 0)
		frameWidth = width + LABEL_GAP + FUI.Widget.TextWidth(self.label:GetFrame())
		frameHeight = math.max(height, FUI.Widget.TextHeight(self.label:GetFrame()))
	end
	self.frame:SetSize(frameWidth, frameHeight)
	self:ShowColor()
end

function ColorSwatch:ApplyState()
	local styles = self.context.theme.swatch
	local style = styles[self:GetStateName(styles)] or styles.normal
	self.box:SetColors(false, style.border)
	self.box:SetGlow(style.glow ~= nil, style.glow)
	for _, check in ipairs(self.checks) do
		check:SetVertexColor(self.context:ColorRGBA(styles.backing[check.tone or 1]))
	end
	self.fill:SetAlpha(self.state.disabled and DISABLED_ALPHA or 1)
	if self.label then self.label:SetState("disabled", self.state.disabled) end
end

function ColorSwatch:ShowColor()
	local color = self.color
	self.fill:SetColorTexture(color[1], color[2], color[3], color[4])
end

-- Opens the picker on this swatch's colour.
function ColorSwatch:Open()
	if self.state.disabled or self.released then return end
	local picker = ColorPickerFrame
	if owner == self and picker:IsShown() then return end
	HookPicker()
	if owner and owner ~= self then owner:SetState("focused", false) end
	owner = self
	-- Only the picker's OnShow sets its opacity slider: open for another
	-- swatch, it shows again.
	if picker:IsShown() then picker:Hide() end
	self.before = Copy(self.color)
	local color = self.color
	-- Setting up runs swatchFunc while the opacity slider still holds the
	-- last swatch's alpha, then opacityFunc; neither is a change.
	self.opening = true
	picker:SetupColorPickerAndShow({
		r = color[1], g = color[2], b = color[3], opacity = color[4],
		hasOpacity = self.opts.hasAlpha ~= false,
		swatchFunc = function() self:Picked() end,
		opacityFunc = function() self:Picked() end,
		cancelFunc = function() self:Cancelled() end,
	})
	self.opening = false
	self:SetState("focused", true)
end

-- The picker's colour or opacity moved.
function ColorSwatch:Picked()
	if owner ~= self or self.opening or self.released then return end
	local r, g, b = ColorPickerFrame:GetColorRGB()
	local a = self.opts.hasAlpha ~= false and ColorPickerFrame:GetColorAlpha() or self.color[4]
	self:Change({ r, g, b, a })
end

function ColorSwatch:Cancelled()
	if owner ~= self or self.released or not self.before then return end
	self:Change(self.before)
end

-- A colour from the picker: onChange fires when it changed.
function ColorSwatch:Change(color)
	color = Copy(color)
	if Same(color, self.color) then return end
	self.color = color
	self:ShowColor()
	if self.opts.onChange then self.opts.onChange(self, Copy(color)) end
end

-- Sets the colour without calling onChange.
function ColorSwatch:SetColor(color)
	self.color = Copy(color)
	self:ShowColor()
end

function ColorSwatch:GetColor()
	return Copy(self.color)
end

function ColorSwatch:OnRelease()
	if owner == self then
		owner = nil
		if ColorPickerFrame:IsShown() then ColorPickerFrame:Hide() end
	end
	self.box:Release()
	if self.label then self.label:Release() end
	self.opts.onChange = nil
end
