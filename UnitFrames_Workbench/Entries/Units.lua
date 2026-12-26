local _, wb = ...
local UF = UnitFrames
local Workbench = wb.Workbench

--[[
Unit frames: a preview of the frame filled with sample values. The Style tab
edits the real, saved settings of that unit frame, so every change shows on
the preview and on the live frame at the same time.
]]

local function UnitHandle(stage, unit)
	return Workbench.ComponentHandle("uf", UF.Units:CreateFrame(unit, stage), function()
		return UF.Config:GetUnitConfig(unit)
	end)
end

local function UnitSchema(unit)
	local schema = {}
	if unit ~= "player" then
		schema[#schema + 1] = { key = "copyPlayerSettings", type = "action", label = "Copy player style",
			hint = "Replaces this frame's style once. Position, player-only XP and combo points are excluded." }
	end
	for _, opt in ipairs(UF.Units:GetSchema(unit)) do schema[#schema + 1] = opt end
	return schema
end

local function UnitStyleTarget(unit)
	return function(handle)
		-- Writes also refresh the live frame (UnitConfigChanged).
		local target = UF.Config:UnitStore(unit):Target(nil, function() return handle:Resolved() end)
		target.schema = UnitSchema(unit)
		local invoke = target.invoke
		target.invoke = function(path)
			if path == "copyPlayerSettings" then UF.Units:CopyPlayerSettings(unit) else invoke(path) end
		end
		return target
	end
end

local function Range(key, label, default)
	return { key = key, type = "range", label = label, min = 0, max = 100, step = 1, default = default }
end

-- Sample DoTs sharing `total` (the party member's comes on top); animated, they tick down over 12 seconds and start again.
local SAMPLE_DOTS = {
	{ name = "Corruption", school = 32, share = 0.4 },
	{ name = "Immolate", school = 4, share = 0.35 },
	{ name = "Bane of Agony", school = 32, share = 0.25 },
	-- A party member's, shown while the frame shares DoTs with the party.
	{ name = "Shadow Word: Pain", school = 32, share = 0.25, remote = true, sender = "Party member" },
}

local function PendingDamage(total, time)
	local left = time and 1 - time % 12 / 12 or 1
	local entries = {}
	for i, dot in ipairs(SAMPLE_DOTS) do
		entries[i] = { name = dot.name, school = dot.school, damage = total * dot.share * left, remote = dot.remote,
			sender = dot.sender }
	end
	return entries
end

-- Two sample heals over time sharing `total`; animated, they lose a tick every three seconds and start again.
local HOT_SHARES, HOT_TICKS, HOT_INTERVAL = { 0.65, 0.35 }, 5, 3

local function PendingHealing(total, time)
	local left = time and 1 - math.floor(time / HOT_INTERVAL) % HOT_TICKS / HOT_TICKS or 1
	local amounts = {}
	for i, share in ipairs(HOT_SHARES) do amounts[i] = total * share * left end
	return amounts
end

-- Sample values from the Data tab percentages.
local CATEGORY_SAMPLE_LABELS = {
	crowdControl = "Crowd control", bigDefensive = "Big defensive",
	externalDefensive = "External defensive", important = "Important buff",
}

local function CategorySampleChoices()
	local choices = { { "off", "None" } }
	for _, category in ipairs(UF.Components.CategoryAuras.SupportedCategories()) do
		choices[#choices + 1] = { category.key, CATEGORY_SAMPLE_LABELS[category.key] }
	end
	choices[#choices + 1] = { "all", "All (highest on top)" }
	choices[#choices + 1] = { "cycle", "Cycle" }
	return choices
end

local function Values(unit, d, healthPct, time)
	local v = UF.Units:GetSample(unit)
	v.class = d.class
	v.isPlayer = not d.npc
	v.className = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[d.class]) or d.class
	v.reaction = d.reaction
	v.creatureType = d.creatureType
	v.classification = d.npc and d.classification or "normal"
	v.powerType = d.powerType
	v.health = v.healthMax * healthPct / 100
	v.absorb = v.healthMax * d.absorb / 100
	v.power = v.powerMax * d.power / 100
	v.pendingDamage = PendingDamage(v.healthMax * d.dots / 100, time)
	v.pendingHealing = PendingHealing(v.healthMax * d.hots / 100, time)
	if d.execute then v.executeHit = v.healthMax * d.execute / 100 end
	if d.xp then v.xp = v.xpMax * d.xp / 100 end
	-- Animated: each mood for two seconds, unhappy first.
	if d.happiness then
		v.happiness = d.happiness ~= "off" and (time and math.floor(time / 2) % 3 + 1 or d.happiness) or nil
	end
	-- Animated: a mana spell every seven seconds, so the spark also rests.
	if d.fiveSecondRule then
		v.fiveSecondRule = d.fiveSecondRule / 100
		if time then
			local progress = time % 7 / UF.FiveSecondRule.SECONDS
			v.fiveSecondRule = progress <= 1 and progress or nil
		end
	end
	-- Animated: one more point per second, then empty again.
	if d.comboPoints then
		v.comboPoints = time and math.floor(time) % (v.comboPointsMax + 1) or d.comboPoints
	end
	-- The first totems stand; animated, they run out and start again.
	for index = #v.totems, 1, -1 do
		local totem = v.totems[index]
		if index > (d.totems or 0) then
			v.totems[index] = nil
		elseif time then
			totem.remaining = (totem.remaining - time - 1) % totem.duration + 1
		end
	end
	v.showCast = d.showCast
	v.status = d.status ~= "none" and d.status or nil
	v.raidTarget = d.raidTarget
	v.pvp = d.pvp
	v.outOfRange = d.outOfRange
	v.resting = unit == "player" and d.resting
	v.restingAnimated = time ~= nil
	-- Animated: threat climbs to aggro over ten seconds, then starts again.
	if d.threatStatus then
		v.threat = time and math.min(100, time * 11 % 110) or d.threat
		v.threatStatus = time and (v.threat >= 100 and 3 or v.threat >= 80 and 1 or 0) or d.threatStatus
		if not time and d.threatStatus == "off" then v.threat, v.threatStatus = nil, nil end
	end
	v.readyCheck = d.readyCheck ~= "off" and d.readyCheck or nil
	v.readyCheckTime = time
	v.animateAuras = time ~= nil
	v.castProgress = d.castProgress / 100
	-- Animated: one global cooldown every 1.5 seconds.
	if time then v.gcdProgress = time % 1.5 / 1.5 end
	-- Animated cycling: each category for two seconds, then none.
	local categories = UF.Components.CategoryAuras.SupportedCategories()
	local cycled = time and categories[math.floor(time / 2) % (#categories + 1) + 1]
	v.categoryAuras = {}
	for key, aura in pairs(UF.Units.CATEGORY_SAMPLES) do
		local cycle = d.categoryAuras == "cycle" and (not time or cycled and cycled.key == key)
		if cycle or d.categoryAuras == "all" or d.categoryAuras == key then
			aura = UF.Util.Copy(aura)
			if time then aura.remaining = (aura.remaining - time - 1) % aura.duration + 1 end
			v.categoryAuras[key] = aura
		end
	end
	for _, kind in ipairs({ "buffs", "debuffs" }) do
		local samples = v[kind]
		v[kind] = {}
		for i = 1, d[kind .. "Count"] do
			local aura = UF.Util.Copy(samples[(i - 1) % #samples + 1])
			if time and aura.duration > 0 then
				aura.remaining = (aura.remaining - time - 1) % aura.duration + 1
			end
			v[kind][i] = aura
		end
	end
	return v
end

local function RegisterUnit(unit)
	local def, sample = UF.Units:GetDefinition(unit), UF.Units:GetSample(unit)
	-- Animated health waves; static uses the Data tab's health.
	local function ShowSample(handle, d, es)
		local animated = d.source == "animated"
		UF.Units:ShowSample(handle.parts.uf, Values(unit, d,
			animated and 10 + 85 * wb.Data.Wave(es.time, 0.7) or d.health, animated and es.time or nil))
	end
	local schema = {
		{ key = "source", type = "select", label = "Source", default = "static", values = {
			{ "static", "Static (sliders)" }, { "animated", "Animated" },
		} },
		Range("health", "Health %", 65),
		Range("absorb", "Absorb shields %", 15),
		{ key = "dots", type = "range", label = "Pending DoT damage %", min = 0, max = 100, step = 1, default = 30,
			tooltip = "Sample damage your DoTs will still deal, as a share of maximum health, for the health bar's DoT damage. At or above the health share the kill icon shows. Animated ticks it down." },
		{ key = "hots", type = "range", label = "Heals over time %", min = 0, max = 100, step = 1, default = 12,
			tooltip = "Sample healing your heals over time have left, as a share of maximum health, for the health bar's Heals over time. Animated ticks it down." },
		Range("power", "Power %", 70),
		{ key = "outOfRange", type = "toggle", label = "Out of range", default = false,
			tooltip = "Preview the saved out-of-range opacity. Enable it in the frame's Out-of-range opacity style section first." },
		{ key = "powerType", type = "select", label = "Power type", values = wb.Data.POWER_TYPES, default = sample.powerType },
		{ key = "class", type = "select", label = "Class", values = wb.Data.Classes, default = sample.class,
			hidden = function(d) return d.npc end },
		{ key = "showCast", type = "toggle", label = "Show a cast", default = true,
			tooltip = "Sample cast on the castbar. Turn off to see the health bar under a castbar placed over it." },
		Range("castProgress", "Cast progress %", 60),
		{ key = "raidTarget", type = "select", label = "Raid target marker", default = 8,
			values = UF.Components.RaidTarget.MARKERS },
		{ key = "readyCheck", type = "select", label = "Ready check", default = "off", values = {
			{ "off", "None" }, { "waiting", "Waiting" }, { "ready", "Ready" }, { "notready", "Not ready" },
		}, tooltip = "Preview the saved ready check tints and icon. Static holds the answer; Animated loops a whole check: waiting, the answer, then the hold and fade after it ends." },
		{ key = "status", type = "select", label = "Offline / dead", default = "none",
			values = { { "none", "Neither" }, { "offline", "Offline" }, { "dead", "Dead" } },
			tooltip = "Sample state for the Offline / dead text source. Also previews the frame's Dead & ghost or Offline look and the Dead / Offline text in place of values; the bars otherwise show the sample values." },
		{ key = "pvp", type = "select", label = "PvP flag", default = "off", values = UF.Formats.PVP_FLAGS,
			tooltip = "Sample flag for the PvP flag icon and beside Level + class or Level + class or creature type text." },
		{ key = "buffsCount", type = "range", label = "Sample buffs", min = 0, max = 40, step = 1, default = 8,
			tooltip = "The Buffs style's filter and Maximum shown still apply." },
		{ key = "debuffsCount", type = "range", label = "Sample debuffs", min = 0, max = 40, step = 1, default = 5,
			tooltip = "The Debuffs style's filter and Maximum shown still apply." },
		{ key = "categoryAuras", type = "select", label = "Crowd control & defensives", default = "off", values = CategorySampleChoices,
			tooltip = "Sample auras for the Crowd control & defensives icons. All stacks every sample; the highest enabled category covers the others. Cycle shows each category in turn in Animated previews, then none; Static shows them all." },
	}
	if unit == "player" then
		schema[#schema + 1] = { key = "resting", type = "toggle", label = "Resting", default = false,
			tooltip = "Preview the resting border, resting icon and Resting (zZz) text. Static holds the resting colour; Animated pulses it." }
		schema[#schema + 1] = { key = "fiveSecondRule", type = "range", label = "Five-second rule %", min = 0, max = 100, step = 1, default = 60,
			tooltip = "How far the five-second rule spark has crossed the mana bar. Enable it in the frame's Power style first. Animated casts a mana spell every seven seconds." }
		schema[#schema + 1] = Range("xp", "XP %", 42)
	else
		schema[#schema + 1] = { key = "npc", type = "toggle", label = "NPC", default = sample.isPlayer == false }
		schema[#schema + 1] = { key = "reaction", type = "select", label = "NPC reaction", default = sample.reaction or "hostile",
			values = { { "hostile", "Hostile" }, { "neutral", "Neutral" }, { "friendly", "Friendly" }, { "tapped", "Tapped by others" } },
			hidden = function(d) return not d.npc end }
		schema[#schema + 1] = { key = "creatureType", type = "text", label = "Creature type", default = sample.creatureType or "Humanoid",
			hidden = function(d) return not d.npc end }
		schema[#schema + 1] = { key = "classification", type = "select", label = "Classification", default = sample.classification or "normal",
			values = { { "normal", "Normal" }, { "elite", "Elite" }, { "rare", "Rare" }, { "rareelite", "Rare elite" }, { "worldboss", "Boss" } },
			hidden = function(d) return not d.npc end,
			tooltip = "Sample NPC classification for the elite / rare icon and the level marker texts." }
	end
	if def.threat then
		schema[#schema + 1] = { key = "threatStatus", type = "select", label = "Threat status",
			default = sample.threatStatus or "off", values = {
				{ "off", "Not on the threat list" }, { 0, "Below the tank" }, { 1, "About to pull aggro" },
				{ 2, "Tanking, insecure" }, { 3, "Tanking" },
			}, tooltip = "Preview the saved threat glow and threat text colour with this status and Threat %. Animated climbs from no threat to aggro and starts again." }
		schema[#schema + 1] = Range("threat", "Threat %", sample.threat or 0)
	end
	if def.executeIcon then
		schema[#schema + 1] = { key = "execute", type = "range", label = "Execute hit %", min = 0, max = 100, step = 1, default = 70,
			tooltip = "Sample hit of your execute ability, as a share of maximum health. At or above the health share the execute icon shows. Enable it in the frame's Execute icon style section first." }
	end
	if def.happiness then
		schema[#schema + 1] = { key = "happiness", type = "select", label = "Pet mood", default = sample.happiness,
			values = { { 3, "Happy" }, { 2, "Content" }, { 1, "Unhappy" }, { "off", "No mood" } },
			tooltip = "Static holds this mood; Animated cycles through all three. No mood previews a pet that has none, such as a warlock's demon." }
	end
	if def.comboPoints then
		schema[#schema + 1] = { key = "comboPoints", type = "range", label = "Combo points", min = 0,
			max = sample.comboPointsMax, step = 1, default = sample.comboPoints,
			hidden = function() return not UF.Units.PlayerHasComboPoints() end,
			tooltip = "Static holds this count; Animated counts up and empties again. Shown for rogues and druids, while the frame's Combo points row is enabled." }
	end
	if def.totems then
		schema[#schema + 1] = { key = "totems", type = "range", label = "Totems", min = 0, max = #sample.totems, step = 1,
			default = #sample.totems, hidden = function() return not UF.Units.PlayerHasTotems() end,
			tooltip = "Sample totems that stand, in the order shown. Animated runs their time down and starts again. Shown for shamans, while the frame's Totems are enabled." }
	end
	Workbench:Register({
		id = "unit." .. unit,
		refreshOn = { { "UnitConfigChanged", unit } },
		category = "Unit frames",
		name = def.label,
		scope = def.label,
		settingsTargets = function() return { { id = "style", schema = UnitSchema(unit), scope = def.label } } end,
		destinations = { { label = "Move " .. def.label:lower() .. " frame", aliases = "position positioning edit mode",
			pageId = "@layout", hint = "Open the game's Edit Mode to position this frame. Positions belong to the active Edit Mode layout." } },
		autoSize = true,
		size = { def.width, 60 },
		create = function(stage)
			return UnitHandle(stage, unit)
		end,
		styleTarget = UnitStyleTarget(unit),
		reset = function() UF.Config:UnitStore(unit):Reset() end,
		data = {
			schema = schema,
			update = ShowSample,
			tick = function(handle, d, es)
				if d.source == "animated" then ShowSample(handle, d, es) end
			end,
		},
	})
end

for _, unit in ipairs(UF.Units.order) do RegisterUnit(unit) end
