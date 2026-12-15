local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A slider: a label and a value field above a track with a thumb.

	local scale = UI:Slider(parent, {
		label = "Scale",
		description = "The frame's size.",       -- muted, under the track
		min = 0.5, max = 2, step = 0.05, value = 1,
		width = 220,
		format = "%.2f",                          -- or function(value) return text end
		tooltip = "Scale", tooltipText = "The frame's size.",
		onChange = function(slider, value) end,
	})
	scale:SetValue(1.25); scale:GetValue(); scale:SetRange(0.5, 3); scale:SetEnabled(false)

The track takes drags and clicks, and the mouse wheel moves the value one
step. The field takes a typed value: Enter commits it, and Escape or a
click elsewhere puts the current value back. Every value is rounded to step
and kept inside the range. onChange fires on the user's changes only, never
from SetValue or SetRange. The format defaults to step's decimal places.

The track is a segment rail with the accent fill up to the thumb's middle.
Colours: theme.slider; the field is an Input (theme.input).
]]
local Pixel = FUI.Pixel

local Slider = FUI.Widget:Extend("Slider")

local WIDTH, FIELD_WIDTH, FIELD_HEIGHT, GAP = 200, 48, 16, 4
-- The thumb sits above the track's border overlay (10 levels up).
local THUMB_LEVELS = 12

-- Decimal places of a number (0.05 -> 2, 1 -> 0).
local function Decimals(number)
	local digits = string.format("%.10f", number):gsub("0+$", ""):match("%.(%d*)$")
	return digits and #digits or 0
end

-- The first number in a typed text ("75%" -> 75), or nil.
local function Parse(text)
	return tonumber((text or ""):match("[-+]?%d*%.?%d+"))
end

function Slider:OnCreate(parent, opts)
	local frame = CreateFrame("Frame", nil, parent)
	self.frame = frame
	-- Over the label too, for the tooltip.
	frame:EnableMouse(true)
	self.step = opts.step or 1
	self:SetBounds(opts.min or 0, opts.max or 1)
	self.value = self:Normalize(opts.value or self.min)
	self:CreateFormText(frame, true, "formLabel")
	self.field = self.context:Input(frame, {
		width = FIELD_WIDTH, height = FIELD_HEIGHT, corners = opts.corners, disabled = opts.disabled, form = false,
		onSubmit = function(_, text) self:Submit(text) end,
	})
	local edit = self.field.edit
	edit:SetJustifyH("CENTER")
	edit:HookScript("OnEditFocusLost", function() self:ShowValue() end)

	local track = CreateFrame("Frame", nil, frame)
	self.track = track
	track:EnableMouse(true)
	track:EnableMouseWheel(true)
	self.box = self.context:Box(track, {
		corners = opts.corners, fill = "background", shadow = false, halo = "outer", inset = true,
	})
	self.bar = track:CreateTexture(nil, "ARTWORK")
	self.bar:SetColorTexture(1, 1, 1, 1)
	self.thumb = CreateFrame("Frame", nil, track)
	self.thumbBox = self.context:Box(self.thumb, {
		corners = opts.corners, fill = "surface", shadow = false, halo = "outer", shine = true,
	})
	track:SetScript("OnEnter", function() self:SetState("hover", true) end)
	track:SetScript("OnLeave", function() self:SetState("hover", false) end)
	track:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then self:StartDrag() end
	end)
	track:SetScript("OnMouseUp", function() self:StopDrag() end)
	track:SetScript("OnMouseWheel", function(_, delta) self:Wheel(delta) end)
	FUI.Widget.AttachTooltip(frame, opts.tooltip, opts.tooltipText)
	FUI.Widget.AttachTooltip(track, opts.tooltip, opts.tooltipText)
end

function Slider:OnApply(theme)
	local frame = self.frame
	local fieldHeight = self.field:GetHeight()
	-- As thin as a box gets: two border sizes; the thumb is as tall.
	local trackHeight = 2 * (self.box:GetMetrics())
	local width = self.opts.width or WIDTH
	local height = fieldHeight + GAP + trackHeight
	frame:SetSize(width, height + self:LayoutDescription(frame, 0, height, width))
	self.field:ClearAllPoints()
	self.field:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	if self.label then
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", frame, "TOPLEFT", 0, -fieldHeight / 2)
		self.label:SetPoint("RIGHT", self.field:GetFrame(), "LEFT", -GAP, 0)
	end
	local track = self.track
	track:ClearAllPoints()
	track:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(fieldHeight + GAP))
	track:SetSize(width, trackHeight)
	self.thumb:SetSize(trackHeight, trackHeight)
	self.thumb:SetFrameLevel(track:GetFrameLevel() + THUMB_LEVELS)
	self.bar:ClearAllPoints()
	self.bar:SetPoint("TOPLEFT", self.box.fill, "TOPLEFT", 0, 0)
	self.bar:SetPoint("BOTTOMLEFT", self.box.fill, "BOTTOMLEFT", 0, 0)
	self:Place()
	if not self.field:HasFocus() then self:ShowValue() end
end

function Slider:ApplyState()
	local styles = self.context.theme.slider
	local disabled = self.state.disabled
	self.box:SetColors(styles.track.fill, self:ErrorBorder(styles.track.border))
	self.bar:SetVertexColor(self.context:ColorRGBA(disabled and styles.fill.disabled or styles.fill.normal))
	local style = styles[self:GetStateName(styles)] or styles.normal
	self.thumbBox:SetColors(style.fill, style.border)
	self.thumbBox:SetGlow(style.glow ~= nil, style.glow)
	self:ApplyFormState()
end

function Slider:SetBounds(min, max)
	self.min, self.max = math.min(min, max), math.max(min, max)
	self.decimals = math.max(Decimals(self.step), Decimals(self.min))
end

-- value rounded to a step from min, kept inside the range.
function Slider:Normalize(value)
	local min, max, step = self.min, self.max, self.step
	if step > 0 then value = min + math.floor((value - min) / step + 0.5) * step end
	value = math.max(min, math.min(max, value))
	-- Without float noise: 0.1 + 0.2 shows as 0.3.
	local factor = 10 ^ self.decimals
	return math.floor(value * factor + 0.5) / factor
end

function Slider:Format(value)
	local format = self.opts.format
	if type(format) == "function" then return format(value) end
	return string.format(format or ("%." .. self.decimals .. "f"), value)
end

function Slider:ShowValue()
	self.field:SetText(self:Format(self.value))
end

-- The thumb's place on the track, and the fill up to its middle.
function Slider:Place()
	local track, size = self.track, self.thumb:GetWidth()
	local range = self.max - self.min
	local ratio = range > 0 and (self.value - self.min) / range or 0
	local left = Pixel.Snap(track, (track:GetWidth() - size) * ratio)
	self.thumb:ClearAllPoints()
	self.thumb:SetPoint("TOPLEFT", track, "TOPLEFT", left, 0)
	self.bar:SetWidth(math.max(0, left + size / 2 - self.box:GetInset()))
end

-- A value from the user: onChange fires when it changed.
function Slider:Change(value)
	value = self:Normalize(value)
	if value == self.value then return end
	self.value = value
	self:Place()
	if not self.field:HasFocus() then self:ShowValue() end
	if self.opts.onChange then self.opts.onChange(self, value) end
end

-- Enter in the field; text that holds no number changes nothing.
function Slider:Submit(text)
	local value = Parse(text)
	if value and not self.state.disabled then self:Change(value) end
	self:ShowValue()
end

-- The value under the cursor: the thumb's middle follows it.
function Slider:ValueAtCursor()
	local track, size = self.track, self.thumb:GetWidth()
	local left = track:GetLeft()
	local travel = track:GetWidth() - size
	if not left or travel <= 0 then return self.value end
	local x = GetCursorPosition() / track:GetEffectiveScale()
	local ratio = math.max(0, math.min(1, (x - left - size / 2) / travel))
	return self.min + ratio * (self.max - self.min)
end

-- A click on the track moves the thumb there, and holding drags it.
function Slider:StartDrag()
	if self.state.disabled then return end
	self.field:ClearFocus()
	self:SetState("pressed", true)
	self:Change(self:ValueAtCursor())
	self.track:SetScript("OnUpdate", function() self:Change(self:ValueAtCursor()) end)
end

function Slider:StopDrag()
	self.track:SetScript("OnUpdate", nil)
	self:SetState("pressed", false)
end

function Slider:Wheel(delta)
	if not self.state.disabled then self:Change(self.value + delta * self.step) end
end

-- Sets the value without calling onChange.
function Slider:SetValue(value)
	self.value = self:Normalize(value)
	self:Place()
	self:ShowValue()
end

function Slider:GetValue()
	return self.value
end

-- A new range; the value moves inside it without calling onChange.
function Slider:SetRange(min, max)
	self:SetBounds(min, max)
	self:SetValue(self.value)
end

function Slider:SetEnabled(enabled)
	if not enabled then self:StopDrag() end
	self.field:SetEnabled(enabled)
	FUI.Widget.SetEnabled(self, enabled)
end

function Slider:OnRelease()
	self:StopDrag()
	self.field:Release()
	self.box:Release()
	self.thumbBox:Release()
	self:ReleaseFormText()
	self.opts.onChange = nil
end
