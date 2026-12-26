local _, CG = ...
local UF = CG.UF
local MissingBuffs = CG.MissingBuffs

--[[
The secure button that casts the next missing buff, by mouse or through its
key binding (Bindings.xml). Only this file touches it, out of combat only.
In combat three things keep it quiet: it is disarmed when combat starts, its
visibility driver hides it, and its click wrapper drops every click.
]]
local Button = {}
CG.BuffButton = Button

local NAME = "UnitFramesClickGridBuffButton"
local BINDING = "CLICK " .. NAME .. ":LeftButton"
BINDING_HEADER_UNITFRAMES = "UnitFrames"
_G["BINDING_NAME_" .. BINDING] = "Cast next missing buff"

local NO_COMBAT = [[ if PlayerInCombat() then return false end ]]
local FONT_SIZE, LINE = 11, 1
local holder, button, armed, driver

local function Build()
	-- Always shown, so Edit Mode can select it while the button is hidden.
	holder = CreateFrame("Frame", "UnitFramesClickGridBuffHolder", UIParent)
	button = CreateFrame("Button", NAME, holder, "SecureActionButtonTemplate")
	button:SetAllPoints(holder)
	-- Acts on release: ActionButtonUseKeyDown would drop up clicks otherwise.
	button:RegisterForClicks("AnyUp")
	button:SetAttribute("useOnKeyDown", false)
	SecureHandlerWrapScript(button, "OnClick", CG.panel, NO_COMBAT)
	local back = button:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(0, 0, 0, 1)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", LINE, -LINE)
	button.icon:SetPoint("BOTTOMRIGHT", -LINE, LINE)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.key = button:CreateFontString(nil, "OVERLAY")
	button.key:SetPoint("TOPRIGHT", -2, -2)
	button.target = button:CreateFontString(nil, "OVERLAY")
	button.target:SetPoint("TOP", button, "BOTTOM", 0, -2)
	UF.EditMode:Register(holder, "clickgrid.buffs", "UnitFrames: Buff button", { point = "CENTER", x = 0, y = -180 },
		"clickgrid.panel")
end

local function TargetText(action)
	if action.group and not action.buff.perClass then return IsInRaid() and "Raid" or IsInGroup() and "Party" or UnitName("player") end
	return (UnitName(action.unit))
end

function Button:UpdateKey()
	if not button then return end
	local key = GetBindingKey(BINDING)
	button.key:SetText(key and GetBindingText(key, true) or "")
end

function Button:Apply(cfg)
	if InCombatLockdown() then return end
	if not button then Build() end
	self.shown = cfg.button
	holder:SetSize(cfg.buttonSize, cfg.buttonSize)
	local font = UF.Media:GetFontObject(UF.Config:GetTheme().font, FONT_SIZE)
	button.key:SetFontObject(font)
	button.target:SetFontObject(font)
	self:UpdateKey()
end

-- action: Scan:Next's result; nil disarms and hides the button.
function Button:Arm(action)
	if not button or InCombatLockdown() then return end
	local spell, unit = action and action.spell, action and action.unit
	if button:GetAttribute("spell") ~= spell or button:GetAttribute("unit") ~= unit then
		button:SetAttribute("type", action and "spell" or nil)
		button:SetAttribute("spell", spell)
		button:SetAttribute("unit", unit)
	end
	armed = action
	if action then
		button.icon:SetTexture(MissingBuffs.Icon(action.buff))
		button.target:SetText(TargetText(action))
	end
	local wanted = action and self.shown and "[combat] hide; show" or "hide"
	if driver ~= wanted then
		driver = wanted
		RegisterAttributeDriver(button, "state-visibility", wanted)
	end
end

function Button:GetArmed()
	return armed
end

function Button:GetFrame()
	return button
end
