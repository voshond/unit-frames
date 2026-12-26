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

return ThreatScenarios({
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
	{ name = "target", build = UnitFrame("target") },
	{ name = "target-35pct", build = UnitFrame("target", { health = 8400, showCast = false }) },
	{ name = "target-aura-border", build = UnitFrame("target", { showCast = false }, ThickAuraBorder) },
	{ name = "target-aura-text-anchors", build = UnitFrame("target", { showCast = false }, AuraTextAnchors) },
	{ name = "target-global-aura-icons", build = UnitFrame("target", { health = 8400, showCast = false }, GlobalAuraIcons) },
	{ name = "target-aura-wide", build = UnitFrame("target", { showCast = false }, WideAuras) },
	{ name = "targettarget", build = UnitFrame("targettarget") },
	{ name = "focus", build = UnitFrame("focus") },
	{ name = "focus-portrait", build = UnitFrame("focus", { showCast = false }, Enable("focus", { "portrait" })) },
	{ name = "focustarget", build = UnitFrame("focustarget") },
	{ name = "pet", build = UnitFrame("pet") },
	{ name = "pet-portrait", build = UnitFrame("pet", nil, Enable("pet", { "health", "power", "portrait" })) },
})
