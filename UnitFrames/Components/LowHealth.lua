local _, ns = ...
local Glow, Schema = ns.Glow, ns.Schema

--[[
The low health warning: a glow around the frame and a wash over it while the
unit's health is below a percentage. Health is secret, so Lua never learns
whether it shows. The owner passes the result of a step curve
(Colors.LowHealthCurve), which becomes this frame's alpha: 1 below the
limit, 0 above it.

  frame   carries the curve's result as its alpha
  pulse   its child: hidden while there is nothing to warn about, and pulsed by
          a native looping animation, so no OnUpdate runs
  glow    a Glow holder under the unit frame; wash: a texture over its bars
  screen  the edge around the whole screen, a child of pulse as well, so it
          follows the unit frame's visibility, the limit and the pulse

spec: { screen = offer the screen edge (the player frame) }

Live frames drive it with the UF_LowHealth element (Units/Elements.lua),
which also allows the screen edge: previews never draw outside themselves.
]]
local LowHealth = ns.Component:Extend("LowHealth")

-- Blizzard's own low health art (LowHealthFrame.xml).
LowHealth.SCREEN_TEXTURE = [[Interface\FullScreenTextures\LowHealth]]
-- The pulse fades between full opacity and this.
LowHealth.PULSE_LOW = 0.35

local function ScreenOff(cfg) return not cfg.screen end

function LowHealth.BuildSchema(spec)
	local options = {
		{ key = "enabled", type = "toggle", label = "Enabled", default = true,
			tooltip = "Glows and tints the frame while the unit's health is below the limit. Works in combat. Never shows for dead or offline units." },
		{ key = "threshold", type = "range", label = "Show below (% health)", min = 5, max = 95, step = 1, default = 35 },
		{ key = "color", type = "color", label = "Warning colour", default = { 1, 0.1, 0.1, 1 } },
		{ key = "tint", type = "range", label = "Tint strength", min = 0, max = 0.8, step = 0.05, default = 0.3,
			tooltip = "How strongly the colour covers the frame itself. 0 leaves only the glow." },
		{ key = "pulse", type = "toggle", label = "Pulse", default = true,
			tooltip = "Fades the warning in and out. Off: a steady warning." },
		{ key = "period", type = "range", label = "Pulse duration (seconds)", min = 0.4, max = 4, step = 0.1, default = 1,
			hidden = function(cfg) return not cfg.pulse end },
	}
	if spec.screen then
		options[#options + 1] = { key = "screen", type = "toggle", label = "Red screen edge", default = false,
			tooltip = "Also draws a red edge around the whole screen while your health is below the limit. Needs this frame to be shown. Previews leave it out." }
		options[#options + 1] = { key = "screenOpacity", type = "range", label = "Screen edge opacity", min = 0.1, max = 1, step = 0.05,
			default = 0.8, hidden = ScreenOff }
	end
	return Schema.Concat(options, Glow.UNDER_SCHEMA)
end

function LowHealth:OnCreate(parent)
	self.parent = parent
	self.frame = CreateFrame("Frame", nil, parent)
	self.frame:SetAllPoints(parent)
	self.pulse = CreateFrame("Frame", nil, self.frame)
	self.pulse:SetAllPoints(self.frame)
	self.pulse:Hide()
	self.animation = self.pulse:CreateAnimationGroup()
	self.animation:SetLooping("BOUNCE")
	self.fade = self.animation:CreateAnimation("Alpha")
	self.fade:SetFromAlpha(1)
	self.fade:SetToAlpha(LowHealth.PULSE_LOW)
	self.pulse:SetScript("OnShow", function() self:UpdatePulse() end)
	self.pulse:SetScript("OnHide", function() self.animation:Stop() end)
end

function LowHealth:OnApply(cfg)
	-- One bounce is a fade out and back.
	self.animation:Stop()
	self.fade:SetDuration(cfg.period / 2)
	self:UpdatePulse()
	self:UpdateScreen()
end

function LowHealth:UpdatePulse()
	if self.resolved.pulse and self.pulse:IsVisible() then
		self.animation:Play()
	else
		self.animation:Stop()
	end
end

--[[
Places the art on the unit frame, made once the warning is on.
  width, height  the unit frame's known size
  border         its resolved border settings (the glow's metrics)
  washArea       the region the wash covers (inside the border)
]]
function LowHealth:Layout(width, height, border, washArea)
	local cfg = self.resolved
	if not cfg.enabled then return end
	if not self.glow then
		self.glow = Glow.Create(self.pulse, self.parent)
		self.glow:Show()
		self.wash = self.pulse:CreateTexture(nil, "ARTWORK")
	end
	-- Just below the mouseover highlight.
	self.pulse:SetFrameLevel(washArea:GetFrameLevel() - 1)
	Glow.SyncLevel(self.glow)
	local r, g, b = ns.Util.UnpackColor(cfg.color)
	Glow.SetColor(self.glow, r, g, b, 1)
	local size, texel = Glow.Metrics(self.parent, border)
	Glow.Apply(self.glow, cfg, width, height, size, texel)
	self.wash:SetAllPoints(washArea)
	self.wash:SetColorTexture(r, g, b, cfg.tint)
end

-- alpha: Colors.LowHealthCurve's result for the unit's health, possibly
-- secret; nil for units that have nothing to warn about (dead, offline, absent).
function LowHealth:SetWarning(alpha)
	local shown = type(alpha) ~= "nil"
	if shown then
		self.frame:SetAlpha(alpha)
		-- A plain "above the limit" also rests the pulse.
		if not issecretvalue(alpha) then shown = alpha > 0 end
	end
	self.pulse:SetShown(shown)
end

-- Whether the screen edge may draw: live frames only.
function LowHealth:SetOnScreen(allowed)
	self.onScreen = allowed == true
	self:UpdateScreen()
end

function LowHealth:UpdateScreen()
	local cfg = self.resolved
	local shown = self.onScreen == true and cfg.screen == true
	if not self.screen then
		if not shown then return end
		self.screen = CreateFrame("Frame", nil, self.pulse)
		-- Behind the interface, whatever strata the unit frame has.
		self.screen:SetFrameStrata("BACKGROUND")
		self.screen:SetFixedFrameStrata(true)
		self.screen:SetAllPoints(UIParent)
		self.screenTexture = self.screen:CreateTexture(nil, "BACKGROUND")
		self.screenTexture:SetAllPoints()
		self.screenTexture:SetTexture(LowHealth.SCREEN_TEXTURE)
		self.screenTexture:SetBlendMode("ADD")
	end
	self.screenTexture:SetAlpha(cfg.screenOpacity or 1)
	self.screen:SetShown(shown)
end

function LowHealth:OnRelease()
	self.pulse:SetScript("OnShow", nil)
	self.pulse:Hide()
	if self.glow then Glow.Release(self.glow) end
end
