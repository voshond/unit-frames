local _, ns = ...
local oUF, Units = ns.oUF, ns.Units

--[[
Keeps the target of target and focus target frames on their unit. Their
tokens get no unit events, so oUF polls them. Two things make them current:

  UNIT_TARGET of the target or focus, and a new target or focus, update the
  frame at once.
  Between those events oUF polls every LIVE_SECONDS for health and power.

The game's unit watch shows and hides these frames, but it ignores
UNIT_TARGET and looks only every 0.2 seconds. Outside combat the event shows
or hides the frame itself. In combat it cannot: a frame whose unit is gone
turns transparent until the watch hides it, and a new unit waits for the watch.
]]
local TargetFollow = { LIVE_SECONDS = 0.1 }
ns.TargetFollow = TargetFollow

-- The frame that shows the target of each unit.
local FOLLOWERS = { target = "targettarget", focus = "focustarget" }
local UNIT_CHANGED = { PLAYER_TARGET_CHANGED = "target", PLAYER_FOCUS_CHANGED = "focus" }

local events = CreateFrame("Frame")
TargetFollow.events = events

-- oUF runs this ahead of every full update, which needs an existing unit.
local function PreUpdate(frame)
	frame.uf:SetUnitAbsent(false)
end

local function Follow(unit, event)
	local frame = Units.frames[unit]
	-- A frame switched off in the settings has no unit watch.
	if not frame or not frame:IsEnabled() then return end
	local started = ns.Perf:Start()
	-- The same check as the game's unit watch.
	local exists = UnitExists(unit) or UnitIsVisible(unit)
	local wasVisible = frame:IsVisible()
	frame.uf:SetUnitAbsent(not exists)
	if not InCombatLockdown() then frame:SetShown(exists) end
	-- oUF updates a frame that has just been shown.
	if exists and wasVisible then frame:UpdateAllElements(event) end
	ns.Perf:Stop("targetFollow", started)
end

events:SetScript("OnEvent", function(_, event, unit)
	local follower = FOLLOWERS[UNIT_CHANGED[event] or unit]
	if follower then Follow(follower, event) end
end)

-- Call after oUF has spawned the frame.
function TargetFollow:Attach(frame, unit)
	if unit ~= FOLLOWERS.target and unit ~= FOLLOWERS.focus then return end
	frame.PreUpdate = PreUpdate
	frame.onUpdateFrequency = self.LIVE_SECONDS
	oUF:HandleEventlessUnit(frame)
	events:RegisterUnitEvent("UNIT_TARGET", "target", "focus")
	for event in pairs(UNIT_CHANGED) do events:RegisterEvent(event) end
end
