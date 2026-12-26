local _, ns = ...
local Rows, Colors = ns.UnitRows, ns.Colors

--[[
Data drivers: how a UnitFrame's state, rows and optional parts get their
values, declared once per key for every source.

  element                          the oUF element name
  bind(component)                  live oUF frames: the widget the element
                                   drives, plus an optional signature of what
                                   oUF reads only when enabling the element
                                   (sub-widgets, modes). A changed signature
                                   re-enables it (Units.SetElement).
  sample(component, values, cfg)   plain sample values (Units.SAMPLE)
  live(component, unit, ctx, cfg)  previews outside oUF polling an explicit
                                   unit; ctx is the caller's scratch table for
                                   that preview. Values go straight to widgets.

A source a key does not support is false, with the reason beside it.
Frame drivers receive the UnitFrame and decide for themselves when they are
off. Rows are bound, sampled and polled only while enabled. Parts are bound
while enabled; their sample/live calls follow their own enabled state.
Components stay oUF-free: drivers only call their public methods.
]]
local Drivers = { frame = {}, rows = {}, parts = {} }
ns.UnitDrivers = Drivers

-- Shared readers ---------------------------------------------------------------

-- (inRange, checked) for the UnitFrame's range settings. Either can be secret
-- in combat: they are only passed on, never tested.
function Drivers.RangeState(uf, unit)
	if not unit or not UnitExists(unit) or not UnitIsConnected(unit) then
		return true, false
	end
	local cfg = uf.resolved.range
	if cfg.mode == "spell" then
		local spell = cfg.spell:match("^%s*(.-)%s*$")
		if not ns.Caps.spellRange or spell == "" then
			return true, false
		end
		local inRange = C_Spell.IsSpellInRange(tonumber(spell) or spell, unit)
		if type(inRange) == "nil" then
			return true, false
		end
		return inRange, true
	elseif ns.Caps.groupRange then
		return UnitInRange(unit)
	end
	return true, false
end

-- Whether `unit` is the player's own pet: "pet", or the raid pet token of the
-- player's raid index on group panels.
local function IsPlayerPet(unit)
	if unit == "pet" then return true end
	local index = unit and unit:match("^raidpet(%d+)$")
	if not index then return false end
	local own = UnitInRaid("player")
	return not issecretvalue(own) and own == tonumber(index)
end

-- The mood of the player's pet (HappinessIcon.ATLASES), nil for every other
-- unit and for pets without one. GetPetHappiness is not secret and, like
-- Blizzard's pet frame, only counts for hunter pets.
function Drivers.PetMood(unit)
	if not IsPlayerPet(unit) or not UnitExists("pet") then return nil end
	local _, isHunterPet = HasPetUI()
	if not isHunterPet then return nil end
	return (C_PetInfo.GetPetHappiness())
end

-- UnitClassification is not secret; an opaque result shows nothing rather
-- than be inspected.
function Drivers.Classification(unit)
	if not unit or not UnitExists(unit) then return nil end
	local classification = UnitClassification(unit)
	if issecretvalue(classification) then return nil end
	return classification
end

-- The player's combo points on the frame's unit (a player frame shows those
-- on the target) and their maximum. Forever stores them on the target, like
-- Blizzard's ComboFrame. The count may be secret and only goes to
-- StatusBars; the player's maximum is plain, else the classic five.
function Drivers.ComboPoints(unit)
	local max = UnitPowerMax("player", Enum.PowerType.ComboPoints)
	if issecretvalue(max) then max = 5 end
	return GetComboPoints("player", unit == "player" and "target" or unit), max
end

-- Whether a totem stands in the slot, its icon (both may be secret) and its
-- duration object. The client may return nothing for an empty slot.
function Drivers.Totem(slot)
	local active, _, _, _, icon = GetTotemInfo(slot)
	if type(active) == "nil" then return false end
	return active, icon, GetTotemDuration(slot)
end

function Drivers.UpdateTotems(totems)
	for _, slot in ipairs(totems.ORDER) do totems:SetTotem(slot, Drivers.Totem(slot)) end
end

-- "offline", "dead" (also a ghost) or nil, as the Offline / dead text shows
-- it. These states are plain; an opaque one counts as neither.
function Drivers.UnitState(unit)
	if not unit or not UnitExists(unit) then return nil end
	return ns.TextSources.UnitStatus(unit)
end

-- The player's threat situation (0..3) and scaled threat % on the unit,
-- both nil off its threat list. Either may be secret and is passed on.
function Drivers.Threat(unit)
	if not unit or not UnitExists(unit) then return nil, nil end
	local _, status, percent = UnitDetailedThreatSituation("player", unit)
	return status, percent
end

-- The low health warning's opacity for the unit (Colors.LowHealthCurve),
-- secret and only passed on; nil for dead, offline and absent units.
function Drivers.LowHealth(unit, threshold)
	if not ns.Caps.curves or not unit or not UnitExists(unit) or Drivers.UnitState(unit) then return nil end
	return UnitHealthPercent(unit, true, Colors.LowHealthCurve(threshold))
end

-- The enabled health row's pending DoT damage, else nil.
function Drivers.PendingDamage(uf)
	local row = uf:GetRow("health")
	if row and uf:GetRowConfig("health").enabled then return row:GetBar():GetPendingDamage() end
end

-- The enabled power row's five-second rule spark, else nil.
function Drivers.FiveSecondRule(uf)
	local row = uf:GetRow("power")
	if row and uf:GetRowConfig("power").enabled then return row:GetBar():GetFiveSecondRule() end
end

-- Whether the unit's power bar shows mana. An opaque power type counts as not.
function Drivers.ShowsMana(unit)
	local powerType = UnitPowerType(unit)
	return not issecretvalue(powerType) and powerType == Enum.PowerType.Mana
end

-- Whether a spell the player cast costs mana now. Its ID is secret while
-- spellcasts are restricted: then the cost is unknown and counts as none.
function Drivers.CostsMana(spellID)
	if issecretvalue(spellID) then return false end
	for _, entry in ipairs(C_Spell.GetSpellPowerCost(spellID) or {}) do
		-- Some costs apply only in a form or with an aura.
		if entry.type == Enum.PowerType.Mana and entry.cost > 0
			and (entry.requiredAuraID == 0 or entry.hasRequiredAura) then return true end
	end
	return false
end

-- The enabled health row's heals over time still to come, else nil.
function Drivers.PendingHealing(uf)
	local row = uf:GetRow("health")
	if row and uf:GetRowConfig("health").enabled then return row:GetBar():GetPendingHealing() end
end

-- Whole-frame state ------------------------------------------------------------

Drivers.frame = {
	-- Resting is plain player state (IsResting), never opaque unit data.
	{ key = "resting", element = "UF_Resting",
		bind = function(uf) return uf.spec.resting and uf.resolved.resting.enabled and uf or nil end,
		sample = function(uf, v) uf:SetResting(uf.spec.resting and v.resting == true, v.restingAnimated == true) end,
		live = function(uf, unit) uf:SetResting(uf.spec.resting == true and unit == "player" and IsResting()) end },
	{ key = "eliteBorder", element = "UF_EliteBorder",
		bind = function(uf)
			local cfg = uf.resolved.eliteBorder
			return cfg and cfg.enabled and uf or nil
		end,
		sample = function(uf, v) uf:SetClassification(v.isPlayer == false and v.classification or nil) end,
		live = function(uf, unit) uf:SetClassification(Drivers.Classification(unit)) end },
	{ key = "threat", element = "UF_Threat",
		bind = function(uf) return uf:HasThreatGlow() and uf or nil end,
		sample = function(uf, v) uf:SetThreat(v.threatStatus, v.threat) end,
		live = function(uf, unit) uf:SetThreat(Drivers.Threat(unit)) end },
	{ key = "readyCheck", element = "UF_ReadyCheck",
		bind = function(uf)
			local readyCheck = uf:GetReadyCheck()
			return readyCheck and readyCheck:IsShown() and readyCheck or nil
		end,
		-- values.readyCheck: "waiting", "ready", "notready" or nil; with
		-- readyCheckTime the sample loops through a whole check (tints and icon).
		sample = function(uf, v)
			local readyCheck = uf:GetReadyCheck()
			if readyCheck then readyCheck:Sample(v.readyCheck, v.readyCheckTime, v.readyCheckAnswerAt) end
		end,
		-- A check is event-driven: it starts, collects answers and fades after
		-- it finishes. Only oUF frames follow one.
		live = false },
	{ key = "unitState", element = "UF_UnitState",
		bind = function(uf)
			local cfg = uf.resolved
			return (cfg.dead.enabled or cfg.offline.enabled) and uf or nil
		end,
		sample = function(uf, v) uf:SetUnitState(v.status) end,
		live = function(uf, unit) uf:SetUnitState(Drivers.UnitState(unit)) end },
	-- A member's class can arrive after its first update, without a health event.
	{ key = "healthColor", element = "UF_HealthColor",
		bind = function(uf)
			local cfg = uf:GetRow("health") and uf:GetRowConfig("health")
			return cfg and cfg.enabled and cfg.colorMode == "class" and uf or nil
		end,
		-- The health row's own sample and live feeds set the colour.
		sample = false, live = false },
	-- The health bar's pending DoT damage (ns.DotTracker); health feeds it too.
	{ key = "pendingDamage", element = "UF_PendingDamage",
		-- Sharing with the party is acquired on enable.
		bind = function(uf)
			local pending = Drivers.PendingDamage(uf)
			return pending, pending and { party = pending:SharesWithParty() }
		end,
		sample = function(uf, v)
			local pending = Drivers.PendingDamage(uf)
			if pending then pending:ShowSample(v) end
		end,
		live = function(uf, unit)
			local pending = Drivers.PendingDamage(uf)
			if pending then pending:ShowLive(unit) end
		end },
	{ key = "fiveSecondRule", element = "UF_FiveSecondRule",
		bind = Drivers.FiveSecondRule,
		sample = function(uf, v)
			local rule = Drivers.FiveSecondRule(uf)
			if rule then rule:ShowSample(v.fiveSecondRule, v.powerType == "MANA") end
		end,
		-- It starts on the player's casts. Only oUF frames follow them.
		live = false },
	-- The spell check is read when the element is enabled (events or polling).
	{ key = "range", element = "UF_Range",
		bind = function(uf)
			local range = uf.resolved.range
			if range.enabled and ns.Caps.booleanAlpha then return uf, { range.mode } end
		end,
		sample = function(uf, v) uf:SetRangeState(v.outOfRange ~= true, true) end,
		live = function(uf, unit) uf:SetRangeState(Drivers.RangeState(uf, unit)) end },
	-- The healing the player's heals over time have left (ns.HotTracker).
	{ key = "pendingHealing", element = "UF_PendingHealing",
		bind = function(uf) return Drivers.PendingHealing(uf) end,
		-- The health row's own sample and live feeds draw it (Units/Rows.lua).
		sample = false, live = false },
}
-- Also by key; ipairs still sees only the ordered list.
for _, driver in ipairs(Drivers.frame) do Drivers.frame[driver.key] = driver end

-- Rows ------------------------------------------------------------------------

local function Smoothing(bar)
	if bar.resolved.smooth and ns.Caps.smoothBars then
		return Enum.StatusBarInterpolation.ExponentialEaseOut
	end
	return Enum.StatusBarInterpolation.Immediate
end

-- Events that change only the amount of power. The colour follows the power
-- type, so it stays as it is; oUF's other power events (power type,
-- connection) and every refresh write it.
local POWER_AMOUNT_EVENTS = { UNIT_POWER_UPDATE = true, UNIT_POWER_FREQUENT = true, UNIT_MAXPOWER = true }

-- Colour override (oUF calls it after every update). Values may be secret.
local function UpdatePowerColor(self, event, unit)
	if POWER_AMOUNT_EVENTS[event] then return end
	if not unit or self.__unit ~= unit then -- same guard as oUF's own elements
		return
	end
	local _, token = UnitPowerType(unit)
	self.uf:GetRow("power"):SetColor(Colors.Power(token))
end

-- Runs after every health update (Units/HealthUpdate.lua): the overheal edge
-- reads the same unit, and its prediction when it can share it; pending DoT
-- damage takes the (secret) health scale and current health.
local function PostUpdateHealth(element, unit, cur, max)
	local hooks = element.ufHealthHooks
	if hooks.overheal then hooks.overheal:Update(unit, element.values) end
	if hooks.pending then
		hooks.pending:SetRange(0, max)
		hooks.pending:SetHealth(cur)
	end
	if hooks.healing then hooks.healing:SetRange(0, max) end
end

Drivers.rows.health = {
	element = "Health",
	-- Prediction subscriptions depend on which sub-widgets are enabled.
	bind = function(row)
		local bar = row:GetBar()
		local health = bar:GetStatusBar()
		local healing, absorb, healAbsorb = bar:GetSegmentBar("heal"), bar:GetSegmentBar("absorb"), bar:GetSegmentBar("healAbsorb")
		health.HealingAll, health.DamageAbsorb, health.HealAbsorb = healing, absorb, healAbsorb
		-- Both placements must show shields at full health. Appending reserves
		-- shield space inside the frame by including it in the native bar scale.
		-- Set initial oUF options AND the existing calculator when re-styling.
		health.maximumHealthClampMode = Rows.HealthMaximumMode(bar)
		health.damageAbsorbClampMode = Enum.UnitDamageAbsorbClampMode.MaximumHealth
		if health.values then
			health.values:SetMaximumHealthMode(health.maximumHealthClampMode)
			health.values:SetDamageAbsorbClampMode(health.damageAbsorbClampMode)
		end
		health.smoothing = Smoothing(bar)
		-- Keep reaction/tap colours current even when health hasn't changed.
		health.colorReaction = true
		health.colorTapping = true
		health.Override = ns.HealthUpdate.Override
		health.UpdateColor = ns.HealthUpdate.UpdateColor
		-- Enabling the edge changes the signature, so oUF updates it at once.
		local overheal, pending = bar:GetOverheal(), bar:GetPendingDamage()
		local hots = bar:GetPendingHealing()
		health.ufHealthHooks = { overheal = overheal, pending = pending, healing = hots }
		health.PostUpdate = (overheal or pending or hots) and PostUpdateHealth or nil
		return health, { healing, absorb, healAbsorb, overheal and overheal.holder or false, hots and hots.holder or false }
	end,
	sample = function(row, v, cfg)
		Rows.SampleHealth(row, v)
		if cfg.colorMode == "class" then
			row:SetColor(Colors.Sample(v))
		elseif cfg.colorMode == "gradient" then
			row:SetColor(Colors.HealthCurve():Evaluate(v.health / v.healthMax):GetRGB())
		else
			row:ClearColor()
		end
	end,
	live = function(row, unit, ctx, cfg)
		ctx.calculator = ctx.calculator or CreateUnitHealPredictionCalculator()
		Rows.LiveHealth(row, unit, ctx.calculator, cfg.colorMode)
	end,
}

Drivers.rows.power = {
	element = "Power",
	bind = function(row)
		local bar = row:GetBar()
		local power = bar:GetStatusBar()
		power.CostPrediction = bar:GetSegmentBar("cost")
		power.smoothing = Smoothing(bar)
		-- UNIT_POWER_FREQUENT for a smooth bar, else UNIT_POWER_UPDATE.
		power.frequentUpdates = row.spec.frequentUpdates
		power.UpdateColor = UpdatePowerColor
		return power
	end,
	sample = function(row, v) Rows.SamplePower(row, v) end,
	live = function(row, unit) Rows.LivePower(row, unit) end,
}

-- Experience is player-only.
Drivers.rows.experience = {
	element = "UF_Experience",
	bind = function(row) return row end,
	sample = function(row, v) Rows.Experience(row, v.xp, v.xpMax, v.rested) end,
	live = function(row, unit)
		if unit ~= "player" then return end
		Rows.PlayerExperience(row)
		row:ShowLive(unit)
	end,
}

-- Optional parts (UnitFrame.PARTS) --------------------------------------------

Drivers.parts.portrait = {
	element = "Portrait",
	bind = function(portrait) return portrait:GetWidget() end,
	-- The real character; there's no sample model.
	sample = function(portrait) if portrait:IsEnabled() then portrait:SetUnit("player") end end,
	live = function(portrait, unit) if portrait:IsEnabled() then portrait:SetUnit(unit) end end,
}

Drivers.parts.castbar = {
	element = "UF_Castbar",
	bind = function(castbar) return castbar end,
	-- values.showCast = false hides the sample cast (it can cover the health bar).
	sample = function(castbar, v)
		if not castbar:IsEnabled() then return end
		if v.showCast == false then
			castbar:Hide()
		else
			local progress = v.castProgress
			castbar:Preview({ name = v.spell, icon = v.spellIcon, castTime = v.castTime, latency = v.castLatency },
				progress, string.format("%.1f", v.castTime * (1 - progress)))
		end
		if v.gcdProgress then castbar:PreviewGCD(v.gcdProgress) else castbar:StopGCD() end
	end,
	-- Casts are event-driven (Units/Cast.lua); polling would restart them.
	live = false,
}

-- Target and player frames (Units.definitions).
Drivers.parts.comboPoints = {
	element = "UF_ComboPoints",
	bind = function(points) return points end,
	sample = function(points, v) points:Preview(v.comboPoints, v.comboPointsMax) end,
	live = function(points, unit)
		if unit ~= "player" and unit ~= "target" then return end
		local count, max = Drivers.ComboPoints(unit)
		points:SetMax(max)
		points:SetValue(count)
	end,
}

Drivers.parts.auras = {
	element = "UF_Auras",
	bind = function(auras) return auras end,
	sample = function(auras, v) auras:ShowSample(v) end,
	live = function(auras, unit)
		auras:SetEnabled(auras.resolved.enabled)
		auras:SetUnit(unit)
	end,
}

Drivers.parts.auraBar = {
	element = "UF_AuraBar",
	bind = function(bar) return bar end,
	sample = function(bar, v) bar:ShowSample(v) end,
	live = function(bar, unit)
		bar:SetEnabled(bar.resolved.enabled)
		bar:SetUnit(unit)
	end,
}

-- Player frame of a shaman only (Units.PlayerHasTotems).
Drivers.parts.totems = {
	element = "UF_Totems",
	bind = function(totems) return totems end,
	sample = function(totems, v) totems:ShowSample(v.totems) end,
	live = function(totems, unit)
		if unit == "player" then Drivers.UpdateTotems(totems) end
	end,
}

Drivers.parts.raidTarget = {
	element = "RaidTargetIndicator",
	bind = function(marker) return marker:GetWidget() end,
	sample = function(marker, v) marker:SetIndex(v.raidTarget) end,
	live = function(marker, unit) marker:SetIndex(GetRaidTargetIndex(unit)) end,
}

Drivers.parts.pvp = {
	element = "PvPIndicator",
	-- oUF reads the background circle on enable.
	bind = function(flag) return flag:GetWidget(), { flag:GetBackground() } end,
	sample = function(flag, v) flag:SetSample(v.pvp) end,
	-- oUF's PvPIndicator owns the secret-safe art choice; not repeated here.
	live = false,
}

Drivers.parts.classification = {
	element = "UF_Classification",
	bind = function(icon) return icon end,
	sample = function(icon, v) icon:SetClassification(v.isPlayer == false and v.classification or nil) end,
	live = function(icon, unit) icon:SetClassification(Drivers.Classification(unit)) end,
}

-- The estimate is the target's (ns.ExecuteEstimate); health only reaches the probe.
Drivers.parts.executeIcon = {
	element = "UF_ExecuteIcon",
	bind = function(icon) return icon end,
	sample = function(icon, v) icon:ShowSample(v) end,
	live = function(icon, unit) icon:ShowLive(unit) end,
}

-- Resting is plain player state (IsResting); oUF enables it for the player only.
Drivers.parts.restingIcon = {
	element = "RestingIndicator",
	bind = function(icon) return icon:GetWidget() end,
	sample = function(icon, v) icon:SetResting(v.resting) end,
	live = function(icon, unit) icon:SetResting(unit == "player" and IsResting()) end,
}

Drivers.parts.happiness = {
	element = "UF_Happiness",
	bind = function(icon) return icon end,
	sample = function(icon, v) icon:SetMood(v.happiness) end,
	live = function(icon, unit) icon:SetMood(Drivers.PetMood(unit)) end,
}

Drivers.parts.categoryAuras = {
	element = "UF_CategoryAuras",
	bind = function(icons) return icons end,
	sample = function(icons, v) icons:ShowSample(v) end,
	live = function(icons, unit)
		icons:SetEnabled(icons.resolved.enabled)
		icons:SetUnit(unit)
	end,
}

Drivers.parts.lowHealth = {
	element = "UF_LowHealth",
	bind = function(warning) return warning end,
	sample = function(warning, v, cfg)
		if v.status or not ns.Caps.curves then return warning:SetWarning(nil) end
		warning:SetWarning(Colors.LowHealthCurve(cfg.threshold):Evaluate(v.health / v.healthMax))
	end,
	live = function(warning, unit, _, cfg) warning:SetWarning(Drivers.LowHealth(unit, cfg.threshold)) end,
}

-- The UnitFrame's ReadyCheck presenter drives whichever icon is attached
-- (this part, or a companion's own), live and in samples.
Drivers.parts.readyCheckIcon = { bind = false, sample = false, live = false }

function Drivers.Row(key)
	return assert(Drivers.rows[key], "No data driver for row: " .. tostring(key))
end

function Drivers.Part(key)
	return assert(Drivers.parts[key], "No data driver for part: " .. tostring(key))
end
