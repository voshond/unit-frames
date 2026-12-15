local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A switch: a small track with a knob that slides to its on or off end.

	local glow = UI:Toggle(parent, {
		label = "Show glow",
		description = "A soft light around the frame.",   -- muted, under the label
		value = true,
		tooltip = "Glow",
		onChange = function(toggle, value) end,
	})
	glow:SetValue(false); glow:GetValue(); glow:SetEnabled(false)

The track is green while on and red while off; the knob slides on the
theme's spring (theme.motion.slide), and the track's colour fades. A click
anywhere on the row flips it. onChange fires for the user's clicks only,
never from SetValue. Colours: theme.toggle.
]]
local Motion = FUI.Motion
local Pixel = FUI.Pixel
local State = FUI.State

local Toggle = FUI.Widget:Extend("Toggle")

local LABEL_GAP = 8
-- The knob sits above the track's border overlay (10 levels up).
local KNOB_LEVELS = 12

function Toggle:OnCreate(parent, opts)
	local frame = CreateFrame("Button", nil, parent)
	self.frame = frame
	frame:RegisterForClicks("LeftButtonUp")
	self.value = opts.value == true
	self.track = CreateFrame("Frame", nil, frame)
	self.box = self.context:Box(self.track, {
		corners = opts.corners, fill = "toggleOff", shadow = false, halo = "outer", inset = true,
	})
	self.knob = CreateFrame("Frame", nil, self.track)
	self.knobBox = self.context:Box(self.knob, {
		corners = opts.corners, fill = "surface", shadow = false, halo = "outer", shine = true,
	})
	self.slide = function(v) self:PlaceKnob(v.left) end
	self:CreateFormText(frame, true)
	State.Track(self, frame)
	frame:SetScript("OnClick", function()
		if not self.state.disabled then self:Flip() end
	end)
	FUI.Widget.AttachTooltip(frame, opts.tooltip, opts.tooltipText)
	if opts.disabled then frame:Disable() end
end

function Toggle:OnApply(theme)
	local inset = self.box:GetInset()
	-- The knob is as small as a box gets; the track holds it inside its inset.
	local knob = 2 * (self.knobBox:GetMetrics())
	local height = knob + 2 * inset
	local width = Pixel.Snap(self.track, 2 * knob + 2 * inset)
	self.track:SetSize(width, height)
	self.knob:SetSize(knob, knob)
	self.knob:SetFrameLevel(self.track:GetFrameLevel() + KNOB_LEVELS)
	self.inset, self.travel = inset, width - 2 * inset - knob
	self:LayoutRow(self.track, LABEL_GAP)
	self:MoveKnob(true)
end

function Toggle:ApplyState()
	local styles = self.context.theme.toggle
	local disabled = self.state.disabled
	local active = self.state.hover or self.state.pressed
	local track = disabled and styles.disabled or (self.value and styles.on or styles.off)[active and "hover" or "normal"]
	self.box:SetColors(track.fill, self:ErrorBorder(track.border))
	local knob = styles.knob[(disabled and "disabled") or (active and "hover") or "normal"]
	self.knobBox:SetColors(knob.fill, knob.border)
	self:ApplyFormState()
end

-- Sends the knob to its end: on the spring, or at once.
function Toggle:MoveKnob(instant)
	Motion.Values(self.context, self.knob, "slide", { left = self.value and self.travel or 0 }, self.slide, {
		spring = self.context.theme.motion.slide, instant = instant,
	})
end

-- Draws the knob `left` from the track's start, kept inside the track.
function Toggle:PlaceKnob(left)
	left = Pixel.Snap(self.track, math.max(0, math.min(self.travel, left)))
	self.knob:ClearAllPoints()
	self.knob:SetPoint("LEFT", self.track, "LEFT", self.inset + left, 0)
end

function Toggle:Flip()
	self.value = not self.value
	self:MoveKnob()
	self:ApplyState()
	if self.opts.onChange then self.opts.onChange(self, self.value) end
end

-- Sets the value without calling onChange; the knob still slides.
function Toggle:SetValue(value)
	value = value == true
	if value == self.value then return end
	self.value = value
	self:MoveKnob()
	self:ApplyState()
end

function Toggle:GetValue()
	return self.value
end

function Toggle:OnRelease()
	self.box:Release()
	self.knobBox:Release()
	self:ReleaseFormText()
	self.opts.onChange = nil
end
