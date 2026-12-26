local _, ns = ...

--[[
The live health update of oUF frames, through two hooks of oUF's Health
element (bound in Units/Drivers.lua):

  Override     writes the bar and its segments from one heal prediction
  UpdateColor  colours the bar

oUF calls both for every event. The value events below come in bursts, so
they only queue the frame: it updates once per rendered frame. Everything
else (a new unit, OnShow, PLAYER_ENTERING_WORLD, UNIT_CONNECTION, a refresh)
updates at once.

Class, reaction, tapped and connection have events of their own, so value
events leave the colour alone, except in "gradient" mode, where health is
the colour. Values may be secret: they go straight into widgets.
]]
local HealthUpdate = {}
ns.HealthUpdate = HealthUpdate

local VALUE_EVENTS = {
	UNIT_HEALTH = true,
	UNIT_MAXHEALTH = true,
	UNIT_HEAL_PREDICTION = true,
	UNIT_ABSORB_AMOUNT_CHANGED = true,
	UNIT_HEAL_ABSORB_AMOUNT_CHANGED = true,
}

local function WriteSegment(bar, max, amount)
	bar:SetMinMaxValues(0, max)
	bar:SetValue(amount)
end

local function WriteValues(frame, unit)
	local started = ns.Perf:Start()
	ns.Perf:Count("healthUpdate")
	local element = frame.Health
	local values = element.values
	UnitGetDetailedHealPrediction(unit, "player", values)
	local max, current = values:GetMaximumHealth(), values:GetCurrentHealth()
	element:SetMinMaxValues(0, max)
	-- An offline unit has no health to read: its bar is full.
	if UnitIsConnected(unit) then
		element:SetValue(current, element.smoothing)
	else
		element:SetValue(max, element.smoothing)
	end
	if element.HealingAll then WriteSegment(element.HealingAll, max, (values:GetIncomingHeals())) end
	if element.DamageAbsorb then WriteSegment(element.DamageAbsorb, max, (values:GetDamageAbsorbs())) end
	if element.HealAbsorb then WriteSegment(element.HealAbsorb, max, (values:GetHealAbsorbs())) end
	if element.PostUpdate then element:PostUpdate(unit, current, max) end
	ns.Perf:Stop("health", started)
end

local function ColorMode(frame)
	return frame.uf:GetRowConfig("health").colorMode
end

local function WriteColor(frame, unit)
	ns.UnitRows.LiveHealthColor(frame.uf:GetRow("health"), ColorMode(frame), unit)
end

local queue = ns.FrameQueue:New(function(frame)
	local unit = frame.__unit
	-- The row can be switched off between the event and the update.
	if not unit or not frame.Health then return end
	WriteValues(frame, unit)
	if ColorMode(frame) == "gradient" then WriteColor(frame, unit) end
end)

-- Same unit guard as oUF's own elements.
function HealthUpdate.Override(frame, event, unit)
	if not unit or frame.__unit ~= unit then return end
	if VALUE_EVENTS[event] then
		ns.Perf:Count("healthEvent")
		queue:Add(frame)
		return
	end
	queue:Remove(frame)
	WriteValues(frame, unit)
end

function HealthUpdate.UpdateColor(frame, event, unit)
	if not unit or frame.__unit ~= unit or VALUE_EVENTS[event] then return end
	WriteColor(frame, unit)
end
