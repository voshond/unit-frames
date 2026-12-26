local _, ns = ...
local Util = ns.Util

--[[
The five-second rule on a mana bar: mana from spirit starts to come back five
seconds after the last spell that cost mana. A spark crosses the bar in that
time and reaches its end as the mana starts to rise.

The spark sits at the fill end of an invisible StatusBar that the client runs
from a duration object. A C_Timer hides it at the end. So nothing here needs an
OnUpdate, and no power value enters Lua.

The clock also runs while the bar shows another resource: a druid who leaves
cat form in time sees the spark where it belongs.

Bar owns the instance (Bar spec.fiveSecondRule) and calls Apply. The
UF_FiveSecondRule element calls Start and SetManaShown; previews call
ShowSample.

FiveSecondRule:New(bar)
]]
local FiveSecondRule = ns.Object:Extend("FiveSecondRule")
ns.FiveSecondRule = FiveSecondRule

FiveSecondRule.SECONDS = 5

local FILL_TEXTURE = [[Interface\Buttons\WHITE8X8]]

FiveSecondRule.schema = {
	{ key = "enabled", type = "toggle", label = "Show five-second rule", default = false,
		tooltip = "After each spell that costs mana, a spark crosses the power bar in five seconds. When it reaches the end, mana from spirit starts to come back. Another mana spell starts it again. Hidden while the bar does not show mana." },
	{ key = "color", type = "color", label = "Five-second rule colour", hasAlpha = true, default = { 1, 1, 1, 1 },
		hidden = function(cfg) return not cfg.enabled end },
}

function FiveSecondRule:Init(bar)
	self.bar = bar
	self.enabled, self.running, self.manaShown = false, false, true
	-- Like Overheal, not in the clipping frame: the spark reaches past the bar's edges.
	self.holder = CreateFrame("Frame", nil, bar.overlay)
	self.holder:SetAllPoints(bar.bar)
	self.holder:Hide()
end

-- Created when first shown: most players never enable this.
function FiveSecondRule:EnsureClock()
	if self.clock then return end
	local clock = CreateFrame("StatusBar", nil, self.holder)
	clock:SetAllPoints(self.holder)
	clock:SetStatusBarTexture(FILL_TEXTURE)
	clock:SetStatusBarColor(0, 0, 0, 0)
	clock:SetMinMaxValues(0, 1)
	clock:SetValue(0)
	self.clock = clock
	self.spark = clock:CreateTexture(nil, "OVERLAY")
	self.spark:SetTexture(ns.Components.Bar.SPARK_TEXTURE)
	self.spark:SetBlendMode("ADD")
end

-- A running spark keeps its clock through a restyle.
function FiveSecondRule:Apply(cfg, orientation, reverseFill)
	self.enabled = cfg.enabled
	if not cfg.enabled then
		self:Stop()
		return
	end
	self:EnsureClock()
	self.clock:SetOrientation(orientation)
	self.clock:SetReverseFill(reverseFill)
	ns.Components.Bar.AnchorSpark(self.spark, self.clock:GetStatusBarTexture(), orientation, reverseFill)
	self.spark:SetVertexColor(Util.UnpackColor(cfg.color))
	self:UpdateShown()
end

function FiveSecondRule:UpdateShown()
	self.holder:SetShown(self.enabled and self.running and self.manaShown)
end

-- Whether the bar shows mana now. The clock runs on while it does not.
function FiveSecondRule:SetManaShown(shown)
	self.manaShown = shown
	self:UpdateShown()
end

function FiveSecondRule:CancelTimer()
	if self.timer then self.timer:Cancel() end
	self.timer = nil
end

-- A spell just cost mana: the spark starts from the beginning.
function FiveSecondRule:Start()
	if not self.enabled or not ns.Caps.durations or not ns.Caps.timerBars then return end
	self:CancelTimer()
	self.duration = self.duration or C_DurationUtil.CreateDuration()
	self.duration:SetTimeFromStart(GetTime(), FiveSecondRule.SECONDS)
	self.clock:SetTimerDuration(self.duration, Enum.StatusBarInterpolation.Immediate, Enum.StatusBarTimerDirection.ElapsedTime)
	self.timer = C_Timer.NewTimer(FiveSecondRule.SECONDS, function() self:Stop() end)
	self.running = true
	self:UpdateShown()
end

function FiveSecondRule:Stop()
	self:CancelTimer()
	self.running = false
	self:UpdateShown()
end

-- Samples: progress is a plain 0..1 share of the five seconds, nil for none.
function FiveSecondRule:ShowSample(progress, manaShown)
	self:CancelTimer()
	self.running = progress ~= nil
	if self.enabled and progress then
		self.clock:SetMinMaxValues(0, 1)
		self.clock:SetValue(progress)
	end
	self:SetManaShown(manaShown)
end

function FiveSecondRule:Release()
	self:Stop()
end
