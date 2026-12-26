local _, ns = ...
local Units = ns.Units

--[[
Keeps the target of target and focus target frames on their unit. Their
tokens get no unit events, so oUF polls them. Two things make them current:

  UNIT_TARGET of the target or focus, and a new target or focus, update the
  frame at once.
  Between those events health, power and texts are read every LIVE_SECONDS,
  and oUF updates everything else at its own pace (0.5 seconds). A full
  update also rebuilds the aura icons, so it does not run at the live pace.

The game's unit watch shows and hides these frames, but it ignores
UNIT_TARGET and looks only every 0.2 seconds. Outside combat the event shows
or hides the frame itself. In combat it cannot: a frame whose unit is gone
turns transparent until the watch hides it, and a new unit waits for the watch.
]]
local TargetFollow = { LIVE_SECONDS = 0.1, pulses = {} }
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

local LIVE_ELEMENTS = { "Health", "Power" }

local function UpdateLive(frame)
	for _, name in ipairs(LIVE_ELEMENTS) do
		if frame:IsElementEnabled(name) then frame[name]:ForceUpdate() end
	end
	frame:UpdateTags()
end

-- A child of the frame, so it only runs while the frame shows.
local function AttachPulse(frame, unit)
	local elapsed = 0
	local pulse = CreateFrame("Frame", nil, frame)
	pulse:SetScript("OnUpdate", function(_, sinceLast)
		elapsed = elapsed + sinceLast
		if elapsed < TargetFollow.LIVE_SECONDS then return end
		elapsed = 0
		if UnitExists(unit) then UpdateLive(frame) end
	end)
	return pulse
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
	self.pulses[unit] = AttachPulse(frame, unit)
	events:RegisterUnitEvent("UNIT_TARGET", "target", "focus")
	for event in pairs(UNIT_CHANGED) do events:RegisterEvent(event) end
end
