local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A checkbox with a label; the whole row is clickable.

	UI:Checkbox(parent, {
		label = "Show minimap button",
		checked = true,
		onChange = function(checkbox, checked) end,
	})

The box lights up on hover and darkens while pressed (theme.checkbox). The
tick is Blizzard's own, the addon list's checkmark-minimal. With width, the
label wraps beside the box and the row grows to fit it (check Lists).
]]
local State = FUI.State

local Checkbox = FUI.Widget:Extend("Checkbox")

local LABEL_GAP = 8
-- Lists line their numbers and bullets up with a check list's labels.
Checkbox.LABEL_GAP = LABEL_GAP
-- checkmark-minimal's tick sits right of and above its cell's centre, by a
-- tenth of the cell each way (measured from the client's art).
local TICK_OFFSET_X, TICK_OFFSET_Y = -0.1, -0.1

function Checkbox:OnCreate(parent, opts)
	local frame = CreateFrame("Button", nil, parent)
	self.frame = frame
	frame:RegisterForClicks("LeftButtonUp")
	self.state.checked = opts.checked == true
	self.boxFrame = CreateFrame("Frame", nil, frame)
	self.box = self.context:Box(self.boxFrame, {
		corners = opts.corners, fill = "surface", shadow = false, shine = opts.shine, halo = opts.halo or "outer",
		inset = true,
	})
	self.wash = FUI.Highlight.Wash(self.box)
	self.check = self.boxFrame:CreateTexture(nil, "OVERLAY")
	self.check:SetAtlas("checkmark-minimal")
	if opts.label then
		self.label = self.context:Text(frame, {
			text = opts.label, style = "label", wrap = opts.width ~= nil, justifyV = opts.width and "TOP" or nil,
		})
	end
	State.Track(self, frame)
	frame:SetScript("OnClick", function()
		if not self.state.disabled then self:SetChecked(not self.state.checked) end
	end)
	FUI.Widget.AttachTooltip(frame, opts.tooltip, opts.tooltipText)
	if opts.disabled then frame:Disable() end
end

-- The box's side: the theme's check size, and never under two border sizes.
function Checkbox.BoxSize(context, region)
	return math.max(context.theme.controls.check, 2 * (FUI.Pieces.Metrics(region, context.theme.border.size)))
end

function Checkbox:OnApply(theme)
	local size = Checkbox.BoxSize(self.context, self.boxFrame)
	self.boxFrame:SetSize(size, size)
	self.boxFrame:ClearAllPoints()
	local point = self.opts.width and "TOPLEFT" or "LEFT"
	self.boxFrame:SetPoint(point, self.frame, point)
	-- Inside the line, with a little room to the walls.
	local tick = size - 2 * (self.box:GetInset() + 1)
	self.check:SetSize(tick, tick)
	self.check:ClearAllPoints()
	self.check:SetPoint("CENTER", self.boxFrame, "CENTER", TICK_OFFSET_X * tick, TICK_OFFSET_Y * tick)
	FUI.Highlight.PlaceWash(self.wash, self.box)
	local width, height = size, size
	if self.label and self.opts.width then
		-- The first line centred on the box, the others below it.
		local _, fontSize = self.context:Font("label")
		local top = (size - fontSize) / 2
		self.label:SetWidth(self.opts.width - size - LABEL_GAP)
		self.label:ClearAllPoints()
		self.label:SetPoint("TOPLEFT", self.boxFrame, "TOPRIGHT", LABEL_GAP, -top)
		width = self.opts.width
		height = math.max(size, top + FUI.Widget.TextHeight(self.label:GetFrame()))
	elseif self.label then
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", self.boxFrame, "RIGHT", LABEL_GAP, 0)
		width = width + LABEL_GAP + self.label:GetStringWidth()
	end
	self.frame:SetSize(width, height)
end

function Checkbox:ApplyState()
	local styles = self.context.theme.checkbox
	local style = styles[self:GetStateName(styles)] or styles.normal
	self.box:SetColors(style.fill, style.border)
	FUI.Highlight.SetWash(self.context, self.wash, self.state.hover and not self.state.pressed and not self.state.disabled)
	self.check:SetShown(self.state.checked == true)
	self.check:SetAtlas(self.state.disabled and "checkmark-minimal-disabled" or "checkmark-minimal")
	if self.label then self.label:SetState("disabled", self.state.disabled) end
end

-- silent skips onChange (for setting the value from saved settings).
function Checkbox:SetChecked(checked, silent)
	checked = checked == true
	if self.state.checked == checked then return end
	self:SetState("checked", checked)
	if not silent and self.opts.onChange then self.opts.onChange(self, checked) end
end

function Checkbox:GetChecked()
	return self.state.checked == true
end

function Checkbox:OnRelease()
	self.box:Release()
	if self.label then self.label:Release() end
	self.opts.onChange = nil
end
