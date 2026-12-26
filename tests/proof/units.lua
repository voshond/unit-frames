local Helpers = require("helpers")
local Mock = Helpers.Mock

local function UnitFrame(unit, overrides, configure)
	return function()
		local ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		if configure then configure(ns) end
		local frame = ns.Units.frames[unit]
		frame:Show()
		local values = ns.Units:GetSample(unit)
		for key, value in pairs(overrides or {}) do values[key] = value end
		ns.Units:ShowSample(frame.uf, values)
		return frame
	end
end

-- The player frame of a shaman: the class is read when the frame spawns.
-- `count` sample totems stand.
local function TotemFrame(count, configure)
	return function()
		local ns = Helpers.LoadAddon(true, true, nil, nil, nil, function()
			UnitClass = function() return "Shaman", "SHAMAN", 7 end
		end)
		Mock.InstallUI()
		if configure then configure(ns) end
		local frame = ns.Units.frames.player
		frame:Show()
		local values = ns.Units:GetSample("player")
		values.class, values.className, values.showCast = "SHAMAN", "Shaman", false
		for index = #values.totems, count + 1, -1 do values.totems[index] = nil end
		ns.Units:ShowSample(frame.uf, values)
		return frame
	end
end

-- Totems beside the frame, larger and with the time below the icon.
local function TotemsRight(ns)
	ns.Config:SetUnitValue("player", "totems.position", "right")
	ns.Config:SetUnitValue("player", "totems.size", 30)
	ns.Config:SetUnitValue("player", "totems.durationPosition", "below")
end

-- Buffs below the frame start under the totems.
local function AurasBottom(ns)
	for _, kind in ipairs({ "buffs", "debuffs" }) do
		ns.Config:SetUnitValue("player", "auras." .. kind .. ".position", "bottom")
	end
end

local function EnableOverheal(ns)
	ns.Config:SetUnitValue("player", "health.bar.overheal.enabled", true)
end

-- Plain values: the renderer cannot draw the mock's secret ones.
local function PlainCalculator(v)
	local calculator = { maximumMode = Enum.UnitMaximumHealthMode.Default, overflow = 1 }
	calculator.clampMode = Enum.UnitIncomingHealClampMode.MissingHealth
	function calculator:SetMaximumHealthMode(mode) self.maximumMode = mode end
	function calculator:GetMaximumHealthMode() return self.maximumMode end
	function calculator:SetIncomingHealClampMode(mode) self.clampMode = mode end
	function calculator:GetIncomingHealClampMode() return self.clampMode end
	function calculator:SetIncomingHealOverflowPercent(percent) self.overflow = percent end
	function calculator:GetIncomingHealOverflowPercent() return self.overflow end
	function calculator:SetDamageAbsorbClampMode() end
	function calculator:ResetPredictedValues() end
	function calculator:GetMaximumHealth()
		return v.healthMax + (self.maximumMode == Enum.UnitMaximumHealthMode.WithAbsorbs and v.absorb or 0)
	end
	function calculator:GetCurrentHealth() return v.health end
	function calculator:GetIncomingHeals()
		local room = v.healthMax
		if self.clampMode == Enum.UnitIncomingHealClampMode.MissingHealth then
			room = math.max(0, v.healthMax * self.overflow - v.health)
		end
		local amount = math.min(v.heal, room)
		return amount, 0, amount, v.heal > room
	end
	function calculator:GetDamageAbsorbs() return v.absorb, false end
	function calculator:GetHealAbsorbs() return v.healAbsorb, false end
	return calculator
end

-- The player frame after a live oUF health update (not the sample writers),
-- so a change of the live path shows here.
local function LiveHealth(overrides, settings)
	return function()
		local ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		for path, value in pairs(settings or {}) do ns.Config:SetUnitValue("player", path, value) end
		local frame = ns.Units.frames.player
		frame:Show()
		local values = ns.Units:GetSample("player")
		values.showCast, values.heal, values.absorb, values.healAbsorb = false, 0, 0, 0
		for key, value in pairs(overrides) do values[key] = value end
		ns.Units:ShowSample(frame.uf, values)
		_G.CreateUnitHealPredictionCalculator = function() return PlainCalculator(values) end
		_G.UnitGetDetailedHealPrediction = function() end
		_G.UnitHealthPercent = function(_, _, curve) return curve:Evaluate(values.health / values.healthMax) end
		_G.UnitIsConnected = function() return values.status ~= "offline" end
		_G.UnitClassBase = function() return values.class end
		ns.oUF.Private = { GameVersion = { Forever = true } }
		assert(loadfile("UnitFrames/Libs/oUF/elements/health.lua"))("UnitFrames", ns)
		local element = ns.oUF.elements.Health
		function frame:RegisterEvent() end -- one update by hand, no events
		element.enable(frame, "player")
		element.update(frame, "ForceUpdate", "player")
		return frame
	end
end

-- The player's five-second rule spark, run on the mock clock: a mana spell
-- at each start, `waits[i]` seconds after the spell before it.
local function FiveSecondRule(waits, configure)
	return function()
		local frame = UnitFrame("player", { showCast = false }, function(ns)
			ns.Config:SetUnitValue("player", "power.bar.fiveSecondRule.enabled", true)
			if configure then configure(ns) end
		end)()
		local rule = frame.uf:GetRow("power"):GetBar():GetFiveSecondRule()
		for _, seconds in ipairs(waits) do
			rule:Start()
			Mock.Advance(seconds)
		end
		return frame
	end
end

local function LiveHealthScenarios(list)
	local function Add(name, overrides, settings)
		list[#list + 1] = { name = "health-live-" .. name, build = LiveHealth(overrides, settings) }
	end
	for _, mode in ipairs({ "class", "gradient", "theme" }) do
		Add(mode, { health = 8400 }, { ["health.colorMode"] = mode })
		Add(mode .. "-dead", { health = 0, status = "dead" }, { ["health.colorMode"] = mode })
		Add(mode .. "-offline", { health = 0, status = "offline" }, { ["health.colorMode"] = mode })
	end
	-- 24000 maximum health: past full, past 25% and past 50%.
	for level, heal in ipairs({ 4000, 9000, 15000 }) do
		Add("overheal-" .. level, { health = 22000, healthMax = 24000, heal = heal })
	end
	for _, placement in ipairs({ "overlay", "append" }) do
		Add("absorb-" .. placement, { health = 24000, healthMax = 24000, absorb = 5000 },
			{ ["health.bar.segments.absorb.placement"] = placement })
	end
	Add("heal-absorb", { health = 16000, healthMax = 24000, healAbsorb = 5000 })
	return list
end

local function RuleColor(ns)
	ns.Config:SetUnitValue("player", "power.bar.fiveSecondRule.color", { 1, 0.8, 0.2, 1 })
end

local function EnableHots(ns)
	ns.Config:SetUnitValue("player", "health.bar.pendingHealing.enabled", true)
end

local function TooltipBorder(ns)
	ns.Config:SetUnitValue("player", "border.enabled", true)
	ns.Config:SetUnitValue("player", "border.border", "Blizzard Tooltip")
end

local function FramesUIBorder(unit)
	return function(ns)
		ns.Config:SetUnitValue(unit, "border.border", "FramesUI")
	end
end

-- Borders on every part that has one: portrait, health bar, castbar and
-- combo points, in one border style.
local function PartBorders(border)
	return function(ns)
		for _, key in ipairs({ "border", "portrait.border", "health.bar.border", "castbar.border" }) do
			ns.Config:SetUnitValue("target", key .. ".enabled", true)
			ns.Config:SetUnitValue("target", key .. ".border", border)
		end
		ns.Config:SetUnitValue("target", "comboPoints.border.enabled", true)
		ns.Config:SetUnitValue("target", "comboPoints.border.border", border)
		ns.Config:SetUnitValue("target", "comboPoints.border.size", border == "FramesUI" and 12 or 1)
	end
end

local function CastbarBorder(border)
	return function(ns)
		ns.Config:SetUnitValue("player", "castbar.enabled", true)
		ns.Config:SetUnitValue("player", "castbar.border.enabled", true)
		ns.Config:SetUnitValue("player", "castbar.border.border", border)
	end
end

-- The target's threat glow at aggro, in one border style and corner shape.
local function ThreatGlow(border, corners)
	return function(ns)
		ns.Config:SetUnitValue("target", "border.border", border)
		ns.Config:SetUnitValue("target", "threat.corners", corners)
		ns.Config:SetUnitValue("target", "threat.size", 16)
	end
end

local function ThreatScenarios(list)
	for _, border in ipairs({ "FramesUI", "Blizzard Tooltip" }) do
		for _, corners in ipairs({ "sharp", "soft", "round" }) do
			local style = border == "FramesUI" and "framesui" or "legacy"
			list[#list + 1] = { name = "target-threat-" .. style .. "-" .. corners,
				build = UnitFrame("target", { showCast = false, threatStatus = 3, threat = 100 },
					ThreatGlow(border, corners)) }
		end
	end
	return list
end

-- The low health warning at rest in the renderer: steady, full opacity.
local function LowHealth(ns)
	ns.Config:SetUnitValue("player", "lowHealth.pulse", false)
end

-- The whole screen with the red edge, which only live frames draw.
local function LowHealthScreen()
	local ns = Helpers.LoadAddon(true, true)
	Mock.InstallUI()
	LowHealth(ns)
	ns.Config:SetUnitValue("player", "lowHealth.screen", true)
	local frame = ns.Units.frames.player
	frame:Show()
	local values = ns.Units:GetSample("player")
	values.health, values.showCast = 4800, false
	ns.Units:ShowSample(frame.uf, values)
	frame.uf:GetPart("lowHealth"):SetOnScreen(true)
	return UIParent
end

local function NoBorder(ns)
	ns.Config:SetUnitValue("player", "border.enabled", false)
end

local function Enable(unit, keys)
	return function(ns)
		for _, key in ipairs(keys) do ns.Config:SetUnitValue(unit, key .. ".enabled", true) end
	end
end

local function ThickAuraBorder(ns)
	ns.Config:SetUnitValue("target", "auras.border", { enabled = true, border = "Blizzard Tooltip", size = 10, padding = 2 })
end

local function WideAuras(ns)
	for _, kind in ipairs({ "buffs", "debuffs" }) do
		ns.Config:SetUnitValue("target", "auras." .. kind .. ".size", 32)
		ns.Config:SetUnitValue("target", "auras." .. kind .. ".separateHeight", true)
		ns.Config:SetUnitValue("target", "auras." .. kind .. ".height", 18)
	end
end

local function AuraTextAnchors(ns)
	ns.Config:SetUnitValue("target", "auras.durationPosition", "BOTTOMRIGHT")
	ns.Config:SetUnitValue("target", "auras.countPosition", "TOPLEFT")
	for _, kind in ipairs({ "buffs", "debuffs" }) do ns.Config:SetUnitValue("target", "auras." .. kind .. ".size", 30) end
end

-- One spell list on the target's buffs; an empty list is the plain target.
local function BuffList(key, list)
	return function(ns) ns.Config:SetUnitValue("target", "auras.buffs." .. key, list) end
end

local function GlobalAuraIcons(ns)
	ns.Config:SetThemeValue("auras.countSize", 14)
	ns.Config:SetThemeValue("auras.durationSize", 13)
	ns.Config:SetThemeValue("auras.countPosition", "TOPRIGHT")
	ns.Config:SetThemeValue("auras.border.size", 3)
	ns.Config:SetThemeValue("auras.dispelGlow.enabled", true)
end

-- Keep the real aura artwork and text in both rows. Only the outside
-- glow changes. FramesUI's Icon uses Box, so hide its extra border.
local function DebuffGlows()
	local ns = Helpers.LoadWorkbench()
	local UI = LibStub("FramesUI-1.0"):New("UnitFrames_Workbench", { preset = "bagsmith" })
	local root = CreateFrame("Frame", nil, UIParent)
	root:SetSize(464, 144)
	root:SetPoint("CENTER")
	local auras = ns.Units.frames.player.uf:GetPart("auras")
	for row, label in ipairs({ "Soft halo", "FramesUI" }) do
		local y = -14 - (row - 1) * 70
		local title = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("LEFT", root, "TOPLEFT", 8, y - 22)
		title:SetText(label)
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", row == 1)
		local cfg, colors = auras:GetArtworkConfig(), auras.dispelColors
		for column, size in ipairs({ 18, 44 }) do
			for i, aura in ipairs(ns.Units.SAMPLE.debuffs) do
				local button = CreateFrame("Button", nil, root)
				button:SetPoint("TOPLEFT", (column == 1 and 86 or 212) + (i - 1) * (size + 2), y)
				ns.AuraIcon.Create(button, "debuffs", true, { harmful = true })
				ns.AuraIcon.Apply(button, cfg, size, size, colors, true)
				ns.AuraIcon.DrawSample(button, aura, colors)
				if row == 2 and aura.dispelName then
					local box = UI:Box(button.ufIconFrame, {
						corners = "sharp", fill = false, shadow = false, instant = true,
						border = { 0, 0, 0, 0 },
					})
					box:SetGlow(true, { colors[aura.dispelName]:GetRGBA() })
				end
			end
		end
	end
	return root
end

local function ThreatPair()
	local ns = Helpers.LoadAddon(true, true)
	Mock.InstallUI()
	ns.Config:SetUnitValue("target", "health.center.format", "threat")
	ns.Config:SetUnitValue("target", "health.center.enabled", true)
	local target, neighbor = ns.Units.frames.target, ns.Units.frames.targettarget
	local pair = CreateFrame("Frame", nil, UIParent)
	pair:SetSize(target:GetWidth() + 4 + neighbor:GetWidth(), target:GetHeight() + 50)
	pair:SetPoint("CENTER")
	for _, frame in ipairs({ target, neighbor }) do
		frame:SetParent(pair)
		frame:ClearAllPoints()
		frame:Show()
	end
	target:SetPoint("TOPLEFT", pair, "TOPLEFT")
	neighbor:SetPoint("TOPLEFT", target, "TOPRIGHT", 4, 0)
	local values = ns.Units:GetSample("target")
	values.name = "Scarlet Guard"
	ns.Units:ShowSample(target.uf, values)
	ns.Units:ShowSample(neighbor.uf, ns.Units:GetSample("targettarget"))
	return pair
end

-- The player's hunter pet inside its owner's group panel cell, in one mood.
local function GroupPetMood(mood)
	return function()
		local UF, CG = Helpers.LoadClickGrid()
		local cell = CG.headers.party:GetAttribute("child1")
		cell.Member:Show()
		cell.Pet:Show()
		UF.Units:ShowSample(cell.Member.uf, UF.Units:GetSample("player"))
		local values = UF.Units:GetSample("pet")
		values.happiness, values.showCast = mood, false
		UF.Units:ShowSample(cell.Pet.uf, values)
		return cell.Member
	end
end

-- The pet frame and the group panel's pet in every mood; "none" is a pet
-- without one (false: a nil override would keep the sample's mood).
local function MoodScenarios(list)
	for _, mood in ipairs({ { "unhappy", 1 }, { "content", 2 }, { "happy", 3 }, { "none", false } }) do
		list[#list + 1] = { name = "pet-mood-" .. mood[1], build = UnitFrame("pet", { happiness = mood[2] }) }
		list[#list + 1] = { name = "clickgrid-pet-mood-" .. mood[1], build = GroupPetMood(mood[2]) }
	end
	return list
end

return LiveHealthScenarios(MoodScenarios(ThreatScenarios({
	{ name = "debuff-glows", build = DebuffGlows },
	{ name = "threat-pair", build = ThreatPair },
	{ name = "player", build = UnitFrame("player") },
	{ name = "player-idle", build = UnitFrame("player", { showCast = false }) },
	{ name = "player-tooltip-border", build = UnitFrame("player", { showCast = false }, TooltipBorder) },
	{ name = "player-framesui-border", build = UnitFrame("player", { showCast = false }, FramesUIBorder("player")) },
	{ name = "target-framesui-border", build = UnitFrame("target", { showCast = false }, FramesUIBorder("target")) },
	{ name = "target-parts-framesui", build = UnitFrame("target", { comboPoints = 3 }, PartBorders("FramesUI")) },
	{ name = "target-parts-legacy", build = UnitFrame("target", { comboPoints = 3 }, PartBorders("Blizzard Tooltip")) },
	{ name = "player-castbar-framesui", build = UnitFrame("player", nil, CastbarBorder("FramesUI")) },
	{ name = "player-castbar-legacy", build = UnitFrame("player", nil, CastbarBorder("Blizzard Tooltip")) },
	{ name = "player-no-border", build = UnitFrame("player", { showCast = false }, NoBorder) },
	{ name = "player-dead", build = UnitFrame("player", { status = "dead", showCast = false }) },
	{ name = "player-overheal", build = UnitFrame("player", { health = 22000, heal = 7000, showCast = false }, EnableOverheal) },
	{ name = "player-totems-none", build = TotemFrame(0) },
	{ name = "player-totems-one", build = TotemFrame(1) },
	{ name = "player-totems-four", build = TotemFrame(4) },
	{ name = "player-totems-right", build = TotemFrame(4, TotemsRight) },
	{ name = "player-totems-over-auras", build = TotemFrame(4, AurasBottom) },
	{ name = "player-low-health", build = UnitFrame("player", { health = 4800, showCast = false }, LowHealth) },
	{ name = "player-low-health-above", build = UnitFrame("player", { health = 9600, showCast = false }, LowHealth) },
	{ name = "player-low-health-dead", build = UnitFrame("player", { health = 4800, status = "dead", showCast = false }, LowHealth) },
	{ name = "player-low-health-offline", build = UnitFrame("player", { health = 4800, status = "offline", showCast = false }, LowHealth) },
	{ name = "player-low-health-screen", build = LowHealthScreen },
	{ name = "player-five-second-start", build = FiveSecondRule({ 0.5 }) },
	{ name = "player-five-second-middle", build = FiveSecondRule({ 3 }) },
	{ name = "player-five-second-restart", build = FiveSecondRule({ 4, 1 }) },
	{ name = "player-five-second-end", build = FiveSecondRule({ 5.1 }) },
	{ name = "player-five-second-colour", build = FiveSecondRule({ 3 }, RuleColor) },
	{ name = "player-hots-one", build = UnitFrame("player", { pendingHealing = { 2400 }, absorb = 0, showCast = false }, EnableHots) },
	{ name = "player-hots-two", build = UnitFrame("player", { pendingHealing = { 1800, 900 }, absorb = 0, showCast = false }, EnableHots) },
	{ name = "player-hots-full-health", build = UnitFrame("player", { health = 24000, heal = 0, absorb = 0,
		pendingHealing = { 1800, 900 }, showCast = false }, EnableHots) },
	{ name = "target", build = UnitFrame("target") },
	{ name = "target-35pct", build = UnitFrame("target", { health = 8400, showCast = false }) },
	{ name = "target-aura-border", build = UnitFrame("target", { showCast = false }, ThickAuraBorder) },
	{ name = "target-aura-text-anchors", build = UnitFrame("target", { showCast = false }, AuraTextAnchors) },
	{ name = "target-global-aura-icons", build = UnitFrame("target", { health = 8400, showCast = false }, GlobalAuraIcons) },
	{ name = "target-aura-wide", build = UnitFrame("target", { showCast = false }, WideAuras) },
	{ name = "target-aura-lists-empty", build = UnitFrame("target", { showCast = false }, BuffList("hideSpells", "")) },
	{ name = "target-aura-hidden-spell", build = UnitFrame("target", { showCast = false }, BuffList("hideSpells", "139")) },
	{ name = "target-aura-shown-spell", build = UnitFrame("target", { showCast = false }, BuffList("showSpells", "139")) },
	{ name = "targettarget", build = UnitFrame("targettarget") },
	{ name = "focus", build = UnitFrame("focus") },
	{ name = "focus-portrait", build = UnitFrame("focus", { showCast = false }, Enable("focus", { "portrait" })) },
	{ name = "focustarget", build = UnitFrame("focustarget") },
	{ name = "pet", build = UnitFrame("pet") },
	{ name = "pet-portrait", build = UnitFrame("pet", nil, Enable("pet", { "portrait" })) },
})))
