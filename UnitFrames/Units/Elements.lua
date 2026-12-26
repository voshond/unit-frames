local _, ns = ...
local oUF, Drivers = ns.oUF, ns.UnitDrivers

-- Text formats as oUF tags: [uf:<format id>], e.g. [uf:health:value].
for _, format in ipairs(ns.Formats.list) do
	local name = "uf:" .. format.id
	oUF.Tags.Methods[name] = function(unit)
		return format.text(unit)
	end
	if format.events then
		ns.TextEvents.Events[name] = format.events
		for event in format.events:gmatch("%S+") do
			if format.sharedEvents and format.sharedEvents[event] then
				oUF.Tags.SharedEvents[event] = true
			end
		end
	end
end

--[[
UF_Experience: player experience on a TextBar (frame.UF_Experience = row).
Fills the bar and its "rested" segment. XP events carry no unit.
]]
local function UpdateExperience(self)
	ns.UnitRows.PlayerExperience(self.UF_Experience)
end

local function EnableExperience(self, unit)
	if self.UF_Experience and unit == "player" then
		self:RegisterEvent("PLAYER_XP_UPDATE", UpdateExperience, true)
		self:RegisterEvent("UPDATE_EXHAUSTION", UpdateExperience, true)
		self:RegisterEvent("PLAYER_LEVEL_UP", UpdateExperience, true)
		return true
	end
end

local function DisableExperience(self)
	self:UnregisterEvent("PLAYER_XP_UPDATE", UpdateExperience)
	self:UnregisterEvent("UPDATE_EXHAUSTION", UpdateExperience)
	self:UnregisterEvent("PLAYER_LEVEL_UP", UpdateExperience)
end

oUF:AddElement("UF_Experience", UpdateExperience, EnableExperience, DisableExperience)

--[[
UF_ComboPoints: the player's combo points on a PointBar (frame.UF_ComboPoints),
on a target frame or a player frame (Drivers.ComboPoints). Forever stores them
on the target, like Blizzard's own ComboFrame: a target change, or points
moving to a new target (COMBO_TARGET_CHANGED, same count), redraws them too.
The power events are the player's, also on a target frame, so they are
registered unit-less and filtered here.
]]
local COMBO_POINT_POWER_EVENTS = { UNIT_POWER_UPDATE = true, UNIT_POWER_FREQUENT = true,
	UNIT_POWER_POINT_CHARGE = true, UNIT_MAXPOWER = true }
local COMBO_POINT_EVENTS = { "UNIT_POWER_UPDATE", "UNIT_POWER_FREQUENT", "UNIT_POWER_POINT_CHARGE", "UNIT_MAXPOWER",
	"PLAYER_TARGET_CHANGED", "COMBO_TARGET_CHANGED", "PLAYER_ENTERING_WORLD" }

local function UpdateComboPoints(self, event, unit, powerType)
	if COMBO_POINT_POWER_EVENTS[event] then
		if unit ~= "player" then return end
		-- Other power types (energy ticks) change no combo points.
		if type(powerType) == "string" and not issecretvalue(powerType) and powerType ~= "COMBO_POINTS" then return end
	end
	local points, max = Drivers.ComboPoints(self.__unit)
	self.UF_ComboPoints:SetMax(max)
	self.UF_ComboPoints:SetValue(points)
end

local function EnableComboPoints(self, unit)
	if not self.UF_ComboPoints or (unit ~= "player" and unit ~= "target") then return end
	for _, event in ipairs(COMBO_POINT_EVENTS) do
		self:RegisterEvent(event, UpdateComboPoints, true)
	end
	return true
end

local function DisableComboPoints(self)
	for _, event in ipairs(COMBO_POINT_EVENTS) do
		self:UnregisterEvent(event, UpdateComboPoints)
	end
	self.UF_ComboPoints:SetValue(0)
end

oUF:AddElement("UF_ComboPoints", UpdateComboPoints, EnableComboPoints, DisableComboPoints)

--[[
UF_Totems: the player's totems (frame.UF_Totems = Totems). Our own element,
not oUF's Totems: that one moves and shows its widgets on enable, which a
secure dismiss button does not allow in combat, and it does not expect a slot
the client returns nothing for. The event names one slot; all four are read
again, which also covers a totem that replaces another.
]]
local TOTEM_EVENTS = { "PLAYER_TOTEM_UPDATE", "PLAYER_ENTERING_WORLD" }

local function UpdateTotems(self)
	Drivers.UpdateTotems(self.UF_Totems)
end

local function EnableTotems(self, unit)
	if not self.UF_Totems or unit ~= "player" then return end
	for _, event in ipairs(TOTEM_EVENTS) do self:RegisterEvent(event, UpdateTotems, true) end
	self.UF_Totems:SetInteractive(true)
	return true
end

local function DisableTotems(self)
	for _, event in ipairs(TOTEM_EVENTS) do self:UnregisterEvent(event, UpdateTotems) end
	self.UF_Totems:SetInteractive(false)
	self.UF_Totems:ClearTotems()
end

oUF:AddElement("UF_Totems", UpdateTotems, EnableTotems, DisableTotems)

--[[
UF_FiveSecondRule: the spark that crosses the player's mana bar in the five
seconds after a spell that cost mana (frame.UF_FiveSecondRule = the power
bar's FiveSecondRule). The client runs the spark; this only starts it and
hides it while the bar shows another resource.
]]
local function UpdateFiveSecondRule(self)
	self.UF_FiveSecondRule:SetManaShown(Drivers.ShowsMana(self.__unit))
end

local function StartFiveSecondRule(self, _, unit, _, spellID)
	if unit == "player" and Drivers.CostsMana(spellID) then self.UF_FiveSecondRule:Start() end
end

local function EnableFiveSecondRule(self, unit)
	if not self.UF_FiveSecondRule or unit ~= "player" then return end
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", StartFiveSecondRule)
	self:RegisterEvent("UNIT_DISPLAYPOWER", UpdateFiveSecondRule)
	UpdateFiveSecondRule(self)
	return true
end

local function DisableFiveSecondRule(self)
	self:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED", StartFiveSecondRule)
	self:UnregisterEvent("UNIT_DISPLAYPOWER", UpdateFiveSecondRule)
	if self.UF_FiveSecondRule then self.UF_FiveSecondRule:Stop() end
end

oUF:AddElement("UF_FiveSecondRule", UpdateFiveSecondRule, EnableFiveSecondRule, DisableFiveSecondRule)

local function UpdateResting(self)
	self.UF_Resting:SetResting(self.__unit == "player" and IsResting())
end

local function EnableResting(self)
	if not self.UF_Resting then return end
	self:RegisterEvent("PLAYER_UPDATE_RESTING", UpdateResting, true)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", UpdateResting, true)
	UpdateResting(self)
	return true
end

local function DisableResting(self)
	self:UnregisterEvent("PLAYER_UPDATE_RESTING", UpdateResting)
	self:UnregisterEvent("PLAYER_ENTERING_WORLD", UpdateResting)
	self.UF_Resting:SetResting(false)
end

oUF:AddElement("UF_Resting", UpdateResting, EnableResting, DisableResting)

--[[
UF_UnitState: the dead/ghost and offline looks (frame.UF_UnitState =
UnitFrame), read by Drivers.UnitState. Releasing changes health before the
ghost state, so the player's death events and unit flags redraw it too.
UNIT_HEALTH comes in bursts: it redraws once per rendered frame.
]]
local UNIT_STATE_UNIT_EVENTS = { "UNIT_FLAGS", "UNIT_CONNECTION" }
local UNIT_STATE_PLAYER_EVENTS = { "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }

local unitStateQueue = ns.FrameQueue:New(function(self)
	if self.UF_UnitState then self.UF_UnitState:SetUnitState(Drivers.UnitState(self.__unit)) end
end)

local function UpdateUnitState(self, _, unit)
	if unit and unit ~= self.__unit then return end
	unitStateQueue:Remove(self)
	self.UF_UnitState:SetUnitState(Drivers.UnitState(self.__unit))
end

local function QueueUnitState(self, _, unit)
	if unit == self.__unit then unitStateQueue:Add(self) end
end

local function EnableUnitState(self)
	if not self.UF_UnitState then return end
	self:RegisterEvent("UNIT_HEALTH", QueueUnitState)
	for _, event in ipairs(UNIT_STATE_UNIT_EVENTS) do
		self:RegisterEvent(event, UpdateUnitState)
	end
	for _, event in ipairs(UNIT_STATE_PLAYER_EVENTS) do
		self:RegisterEvent(event, UpdateUnitState, true)
	end
	return true
end

local function DisableUnitState(self)
	unitStateQueue:Remove(self)
	self:UnregisterEvent("UNIT_HEALTH", QueueUnitState)
	for _, event in ipairs(UNIT_STATE_UNIT_EVENTS) do
		self:UnregisterEvent(event, UpdateUnitState)
	end
	for _, event in ipairs(UNIT_STATE_PLAYER_EVENTS) do
		self:UnregisterEvent(event, UpdateUnitState)
	end
	if self.UF_UnitState then self.UF_UnitState:SetUnitState(nil) end
end

oUF:AddElement("UF_UnitState", UpdateUnitState, EnableUnitState, DisableUnitState)

--[[
UF_HealthColor: recolours a class-coloured health bar when the unit's name
arrives (frame.UF_HealthColor = UnitFrame), which may be when the client
learns its class, as in Blizzard's CompactUnitFrame. The Health element
colours the bar on every other occasion, so a full update does nothing here.
]]
local function UpdateHealthColor(self, event, unit)
	if event == "UNIT_NAME_UPDATE" then ns.HealthUpdate.UpdateColor(self, event, unit) end
end

local function EnableHealthColor(self)
	if not self.UF_HealthColor then return end
	self:RegisterEvent("UNIT_NAME_UPDATE", UpdateHealthColor)
	return true
end

local function DisableHealthColor(self)
	self:UnregisterEvent("UNIT_NAME_UPDATE", UpdateHealthColor)
end

oUF:AddElement("UF_HealthColor", UpdateHealthColor, EnableHealthColor, DisableHealthColor)

--[[
UF_Threat: the threat glow (frame.UF_Threat = UnitFrame), read by
Drivers.Threat. Situation updates name the player, list updates the
mob, so both are registered unit-less; any change re-reads this frame's unit.
]]
local THREAT_EVENTS = { "UNIT_THREAT_SITUATION_UPDATE", "UNIT_THREAT_LIST_UPDATE" }

local function UpdateThreat(self)
	local started = ns.Perf:Start()
	self.UF_Threat:SetThreat(Drivers.Threat(self.__unit))
	ns.Perf:Stop("threat", started)
end

local function EnableThreat(self)
	if not self.UF_Threat then return end
	for _, event in ipairs(THREAT_EVENTS) do
		self:RegisterEvent(event, UpdateThreat, true)
	end
	return true
end

local function DisableThreat(self)
	for _, event in ipairs(THREAT_EVENTS) do
		self:UnregisterEvent(event, UpdateThreat)
	end
	if self.UF_Threat then self.UF_Threat:SetThreat(nil, nil) end
end

oUF:AddElement("UF_Threat", UpdateThreat, EnableThreat, DisableThreat)

-- UF_Classification: the elite/rare/boss icon (frame.UF_Classification =
-- Classification component), read by Drivers.Classification.
local function UpdateClassification(self, _, unit)
	if unit and unit ~= self.__unit then return end
	self.UF_Classification:SetClassification(Drivers.Classification(self.__unit))
end

local function EnableClassification(self)
	if not self.UF_Classification then return end
	self:RegisterEvent("UNIT_CLASSIFICATION_CHANGED", UpdateClassification)
	return true
end

local function DisableClassification(self)
	self:UnregisterEvent("UNIT_CLASSIFICATION_CHANGED", UpdateClassification)
	self.UF_Classification:SetClassification(nil)
end

oUF:AddElement("UF_Classification", UpdateClassification, EnableClassification, DisableClassification)

-- UF_EliteBorder: the gold / silver frame border (frame.UF_EliteBorder =
-- UnitFrame), read by Drivers.Classification.
local function UpdateEliteBorder(self, _, unit)
	if unit and unit ~= self.__unit then return end
	self.UF_EliteBorder:SetClassification(Drivers.Classification(self.__unit))
end

local function EnableEliteBorder(self)
	if not self.UF_EliteBorder then return end
	self:RegisterEvent("UNIT_CLASSIFICATION_CHANGED", UpdateEliteBorder)
	return true
end

local function DisableEliteBorder(self)
	self:UnregisterEvent("UNIT_CLASSIFICATION_CHANGED", UpdateEliteBorder)
	if self.UF_EliteBorder then self.UF_EliteBorder:SetClassification(nil) end
end

oUF:AddElement("UF_EliteBorder", UpdateEliteBorder, EnableEliteBorder, DisableEliteBorder)

--[[
UF_ReadyCheck: bar tints during a ready check (frame.UF_ReadyCheck = the
UnitFrame's ReadyCheck presenter). The events carry no unit of this frame
(confirmations name party/raid tokens), so every frame re-reads its own
unit's status. The
status is plain group state; an opaque one counts as none. After the check
the result fades on its own: only a new check interrupts it.
]]
local READY_CHECK_EVENTS = { "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED" }

local function UpdateReadyCheck(self, event)
	local readyCheck, unit = self.UF_ReadyCheck, self.__unit
	if event == "READY_CHECK_FINISHED" then
		readyCheck:Finish()
		return
	end
	if readyCheck:IsFinishing() and event ~= "READY_CHECK" then return end
	local status
	if unit and UnitExists(unit) then
		status = GetReadyCheckStatus(unit)
		if issecretvalue(status) then status = nil end
	end
	readyCheck:Set(status)
end

local function EnableReadyCheck(self)
	if not self.UF_ReadyCheck then return end
	for _, event in ipairs(READY_CHECK_EVENTS) do
		self:RegisterEvent(event, UpdateReadyCheck, true)
	end
	return true
end

local function DisableReadyCheck(self)
	for _, event in ipairs(READY_CHECK_EVENTS) do
		self:UnregisterEvent(event, UpdateReadyCheck)
	end
	self.UF_ReadyCheck:Set(nil)
end

oUF:AddElement("UF_ReadyCheck", UpdateReadyCheck, EnableReadyCheck, DisableReadyCheck)

--[[
UF_Castbar: drives our Castbar component (frame.UF_Castbar = component) from
the cast events through the shared state machine (Units/Cast.lua).
]]
local Cast = ns.Cast

local castState = setmetatable({}, { __mode = "k" })
local blizzardCastbarMutedBy

local function UpdateCastbar(self, event, unit, ...)
	unit = unit or self.__unit
	if unit ~= self.__unit then
		return
	end
	Cast.Handle(self.UF_Castbar, castState[self], event, unit, ...)
end

local function UpdateGCD(self)
	Cast.UpdateGCD(self.UF_Castbar, castState[self])
end

local function EnableCastbar(self, unit)
	if not self.UF_Castbar then
		return
	end
	castState[self] = castState[self] or {}
	for _, event in ipairs(Cast.EVENTS) do
		self:RegisterEvent(event, UpdateCastbar)
	end
	if self.UF_Castbar:HasGCD() then
		for _, event in ipairs(Cast.GCD_EVENTS) do
			self:RegisterEvent(event, UpdateGCD, true)
		end
	end
	if unit == "player" and not blizzardCastbarMutedBy then
		blizzardCastbarMutedBy = self
	end
	if blizzardCastbarMutedBy == self then ns.PlayerCastbar:SetOwner(self, true) end
	return true
end

local function DisableCastbar(self)
	for _, event in ipairs(Cast.EVENTS) do
		self:UnregisterEvent(event, UpdateCastbar)
	end
	for _, event in ipairs(Cast.GCD_EVENTS) do
		self:UnregisterEvent(event, UpdateGCD)
	end
	if self.UF_Castbar then
		self.UF_Castbar:Hide()
		self.UF_Castbar:StopGCD()
	end
	if blizzardCastbarMutedBy == self then
		blizzardCastbarMutedBy = nil
		ns.PlayerCastbar:SetOwner(self, false)
	end
end

oUF:AddElement("UF_Castbar", UpdateCastbar, EnableCastbar, DisableCastbar)

--[[
UF_Auras: keeps our Auras component (frame.UF_Auras) on the frame's unit.
The AuraContainer handles aura events itself; this only follows unit changes
(new target, ...) and refreshes, like oUF's own Auras element.
]]
local function UpdateAuras(self)
	if self.__unit then self.UF_Auras:SetUnit(self.__unit) end
end

local function EnableAuras(self)
	return self.UF_Auras ~= nil
end

local function DisableAuras() end

oUF:AddElement("UF_Auras", UpdateAuras, EnableAuras, DisableAuras)

-- Independent native containers allow the row and external icons to coexist.
local function UpdateAuraBar(self)
	if self.__unit then self.UF_AuraBar:SetUnit(self.__unit) end
end

local function EnableAuraBar(self)
	return self.UF_AuraBar ~= nil
end

oUF:AddElement("UF_AuraBar", UpdateAuraBar, EnableAuraBar, DisableAuras)

local function UpdateCategoryAuras(self)
	if self.__unit then self.UF_CategoryAuras:SetUnit(self.__unit) end
end

local function EnableCategoryAuras(self)
	return self.UF_CategoryAuras ~= nil
end

oUF:AddElement("UF_CategoryAuras", UpdateCategoryAuras, EnableCategoryAuras, DisableAuras)

-- UF_Range: group checks are event-driven; spell checks also poll because
-- SPELL_RANGE_CHECK_UPDATE only describes the player's current target, not
-- focus/target-of-target. Never inspect a live range boolean in Lua
-- (Drivers.RangeState).
local function UpdateRange(self)
	self.UF_Range:SetRangeState(Drivers.RangeState(self.UF_Range, self.__unit))
end

-- A separate, unprotected driver avoids changing scripts on secure buttons.
-- Only enabled spell-mode frames are tracked; hidden frames aren't polled.
local spellFrames = {}
local rangeDriver = CreateFrame("Frame")
local rangeElapsed = 0
rangeDriver:Hide()
rangeDriver:SetScript("OnUpdate", function(_, elapsed)
	rangeElapsed = rangeElapsed + elapsed
	if rangeElapsed < 0.2 then return end
	rangeElapsed = 0
	for frame in pairs(spellFrames) do
		if frame:IsShown() then UpdateRange(frame) end
	end
end)

local function EnableRange(self)
	if not self.UF_Range then return end
	self:RegisterEvent("UNIT_CONNECTION", UpdateRange)
	self:RegisterEvent("GROUP_ROSTER_UPDATE", UpdateRange, true)
	if self.UF_Range.resolved.range.mode == "spell" then
		spellFrames[self] = true
		rangeDriver:Show()
	else
		self:RegisterEvent("UNIT_IN_RANGE_UPDATE", UpdateRange)
	end
	UpdateRange(self)
	return true
end

local function DisableRange(self)
	self:UnregisterEvent("UNIT_CONNECTION", UpdateRange)
	self:UnregisterEvent("GROUP_ROSTER_UPDATE", UpdateRange)
	self:UnregisterEvent("UNIT_IN_RANGE_UPDATE", UpdateRange)
	spellFrames[self] = nil
	if not next(spellFrames) then
		rangeDriver:Hide()
		rangeElapsed = 0
	end
	self.UF_Range:SetRangeState(true, false)
end

oUF:AddElement("UF_Range", UpdateRange, EnableRange, DisableRange)

--[[
UF_PendingDamage: the player's DoT damage still to come on the unit
(frame.UF_PendingDamage = the health bar's PendingDamage), from ns.DotTracker,
with party members' DoTs (ns.DotParty) while the frame shares them.
The tracker runs while any frame shows it and announces changes per mob;
unit changes come through oUF's own full updates. Only those give the
procs' aura slot its unit: DoT changes come with every tick, and each SetUnit
rebuilds the slot's auras.
]]
local function UpdateDots(self)
	local pending, tracker = self.UF_PendingDamage, ns.DotTracker
	local total, count, entries = tracker:Breakdown(tracker:KeyFor(self.__unit), pending:GetWaitMode(), pending.liveEntries,
		pending:CountsCrits(), pending:SharesWithParty())
	pending.liveEntries = entries
	pending:SetDots(entries, count, total)
end

local function UpdatePendingDamage(self)
	self.UF_PendingDamage:SetUnit(self.__unit)
	UpdateDots(self)
end

local function EnablePendingDamage(self)
	local pending = self.UF_PendingDamage
	if not pending then return end
	ns.DotTracker:Acquire(self)
	if pending:SharesWithParty() then ns.DotParty:Acquire(self) end
	ns.Events.RegisterCallback(self, "DotsChanged", function(_, key)
		if self.UF_PendingDamage and key == ns.DotTracker:KeyFor(self.__unit) then UpdateDots(self) end
	end)
	return true
end

local function DisablePendingDamage(self)
	ns.Events.UnregisterCallback(self, "DotsChanged")
	ns.DotTracker:Release(self)
	ns.DotParty:Release(self)
	if self.UF_PendingDamage then self.UF_PendingDamage:SetDots(nil, 0, 0) end
end

oUF:AddElement("UF_PendingDamage", UpdatePendingDamage, EnablePendingDamage, DisablePendingDamage)

--[[
UF_PendingHealing: the healing the player's heals over time still have to do
on the unit (frame.UF_PendingHealing = the health bar's PendingHealing), from
ns.HotTracker. The tracker runs while any frame shows it; the health update
gives the bar its scale. Only full updates give it the unit: HotsChanged comes
with every tick, and SetUnit rebuilds the native slots' auras.
]]
local function UpdatePendingHealing(self)
	self.UF_PendingHealing:SetUnit(self.__unit)
end

local function EnablePendingHealing(self)
	if not self.UF_PendingHealing then return end
	ns.HotTracker:Acquire(self)
	ns.Events.RegisterCallback(self, "HotsChanged", function(_, key)
		if self.UF_PendingHealing then self.UF_PendingHealing:HealsChanged(key) end
	end)
	return true
end

local function DisablePendingHealing(self)
	ns.Events.UnregisterCallback(self, "HotsChanged")
	ns.HotTracker:Release(self)
	if self.UF_PendingHealing then self.UF_PendingHealing:SetUnit(nil) end
end

oUF:AddElement("UF_PendingHealing", UpdatePendingHealing, EnablePendingHealing, DisablePendingHealing)

--[[
UF_ExecuteIcon: the player's execute ability while its hit would kill the
target (frame.UF_ExecuteIcon = ExecuteIcon), from ns.ExecuteEstimate. The
estimate runs while any frame shows it and announces changes; health and
death redraw the probe.
]]
local EXECUTE_UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_FLAGS" }

local function UpdateExecuteIcon(self, _, unit)
	if unit and unit ~= self.__unit then return end
	self.UF_ExecuteIcon:ShowLive(self.__unit)
end

local function EnableExecuteIcon(self, unit)
	if not self.UF_ExecuteIcon or unit ~= "target" then return end
	ns.ExecuteEstimate:Acquire(self)
	for _, event in ipairs(EXECUTE_UNIT_EVENTS) do
		self:RegisterEvent(event, UpdateExecuteIcon)
	end
	ns.Events.RegisterCallback(self, "ExecuteChanged", function()
		if self.UF_ExecuteIcon then UpdateExecuteIcon(self) end
	end)
	return true
end

local function DisableExecuteIcon(self)
	ns.Events.UnregisterCallback(self, "ExecuteChanged")
	for _, event in ipairs(EXECUTE_UNIT_EVENTS) do
		self:UnregisterEvent(event, UpdateExecuteIcon)
	end
	ns.ExecuteEstimate:Release(self)
	if self.UF_ExecuteIcon then self.UF_ExecuteIcon:SetHit(nil) end
end

oUF:AddElement("UF_ExecuteIcon", UpdateExecuteIcon, EnableExecuteIcon, DisableExecuteIcon)

--[[
UF_Happiness: the mood of the player's pet (frame.UF_Happiness =
HappinessIcon). oUF's own Happiness element only accepts the "pet" unit, but
a group panel's pet can have a raid pet token. The event names the pet by a
token of its own choice, so it is registered unit-less and the mood read again.
]]
local function UpdateHappiness(self)
	self.UF_Happiness:SetMood(Drivers.PetMood(self.__unit))
end

local function EnableHappiness(self)
	if not self.UF_Happiness then return end
	self:RegisterEvent("UNIT_HAPPINESS", UpdateHappiness, true)
	return true
end

local function DisableHappiness(self)
	self:UnregisterEvent("UNIT_HAPPINESS", UpdateHappiness)
	if self.UF_Happiness then self.UF_Happiness:SetMood(nil) end
end

oUF:AddElement("UF_Happiness", UpdateHappiness, EnableHappiness, DisableHappiness)

--[[
UF_LowHealth: the low health warning (frame.UF_LowHealth = LowHealth), read by
Drivers.LowHealth. An element of its own, so the health bar's updates stay
independent of it. Deaths and releases redraw it as in UF_UnitState; health
comes in bursts and redraws it once per rendered frame.
]]
local LOW_HEALTH_VALUE_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH" }
local LOW_HEALTH_UNIT_EVENTS = { "UNIT_FLAGS", "UNIT_CONNECTION" }

local function WriteLowHealth(self)
	local warning = self.UF_LowHealth
	if not warning then return end
	ns.Perf:Count("lowHealthWrite")
	warning:SetWarning(Drivers.LowHealth(self.__unit, warning.resolved.threshold))
end

local lowHealthQueue = ns.FrameQueue:New(WriteLowHealth)

local function UpdateLowHealth(self, _, unit)
	if unit and unit ~= self.__unit then return end
	lowHealthQueue:Remove(self)
	WriteLowHealth(self)
end

local function QueueLowHealth(self, _, unit)
	if unit == self.__unit then lowHealthQueue:Add(self) end
end

local function EnableLowHealth(self)
	if not self.UF_LowHealth then return end
	for _, event in ipairs(LOW_HEALTH_VALUE_EVENTS) do
		self:RegisterEvent(event, QueueLowHealth)
	end
	for _, event in ipairs(LOW_HEALTH_UNIT_EVENTS) do
		self:RegisterEvent(event, UpdateLowHealth)
	end
	for _, event in ipairs(UNIT_STATE_PLAYER_EVENTS) do
		self:RegisterEvent(event, UpdateLowHealth, true)
	end
	self.UF_LowHealth:SetOnScreen(true)
	return true
end

local function DisableLowHealth(self)
	lowHealthQueue:Remove(self)
	for _, event in ipairs(LOW_HEALTH_VALUE_EVENTS) do
		self:UnregisterEvent(event, QueueLowHealth)
	end
	for _, event in ipairs(LOW_HEALTH_UNIT_EVENTS) do
		self:UnregisterEvent(event, UpdateLowHealth)
	end
	for _, event in ipairs(UNIT_STATE_PLAYER_EVENTS) do
		self:UnregisterEvent(event, UpdateLowHealth)
	end
	if self.UF_LowHealth then
		self.UF_LowHealth:SetOnScreen(false)
		self.UF_LowHealth:SetWarning(nil)
	end
end

oUF:AddElement("UF_LowHealth", UpdateLowHealth, EnableLowHealth, DisableLowHealth)
