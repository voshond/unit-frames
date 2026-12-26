local _, ns = ...
local AuraIcon, Auras, Backdrop = ns.AuraIcon, ns.Components.Auras, ns.Components.Backdrop

--[[
The player's totems: one icon per totem slot with its cooldown swipe and time
left, in a row or column on one side of the frame.

Each slot keeps its place, so an empty slot leaves a gap. Whether a totem
stands can be secret, and the dismiss buttons cannot move in combat.

  totems:SetTotem(slot, active, icon, duration)  live data. `active` and `icon`
                                 may be secret; `duration` is a duration object
  totems:ShowSample(samples)     plain { icon, duration, remaining } entries, in
                                 the order shown
  totems:SetInteractive(on)      live frames only: right-click dismisses

A right-click goes to a secure button over the icon. Only these buttons are
protected: they are made, placed and shown outside combat. The icons are never
an anchor or a parent of one, so they stay free to change in combat.

spec.available = false: the player's class has no totems, so its UnitFrame
leaves the part out.
]]
local Totems = ns.Component:Extend("Totems")

-- Totem slots from left to right: earth, fire, water, air, as Blizzard's
-- TotemFrame orders them for shamans (SHAMAN_TOTEM_PRIORITIES).
Totems.ORDER = { 2, 1, 3, 4 }

-- A totem has no stacks and no dispel type.
local art = ns.Schema.Without(ns.Util.Copy(AuraIcon.schema), { showCount = true, countPosition = true, countSize = true,
	dispelBorder = true, dispelColors = true, dispelGlow = true })

Totems.schema = ns.Schema.Concat({
	{ key = "enabled", type = "toggle", label = "Enabled", default = true,
		tooltip = "Shamans. Each active totem with its time left. Right-click an icon to dismiss its totem, also in combat. Changes made in combat reach the click areas when combat ends." },
	{ key = "size", type = "range", label = "Icon size", min = 10, max = 64, step = 1, default = 24 },
	{ key = "spacing", type = "range", label = "Spacing", min = 0, max = 20, step = 1, default = 2 },
	{ key = "position", type = "select", label = "Side", values = Auras.POSITIONS, default = "bottom",
		tooltip = "Buffs and debuffs below the frame start under the totems. Use the offsets to keep other sides apart." },
	{ key = "alignment", type = "select", label = "Alignment", values = Auras.ALIGNMENTS, default = "start",
		tooltip = "Aligns the four totem places along the selected side. Each totem keeps its place: earth, fire, water, air." },
	{ key = "gap", type = "range", label = "Gap to the frame", min = 0, max = 30, step = 1, default = 2 },
	{ key = "offsetX", type = "range", label = "Offset X", min = -200, max = 200, step = 1, default = 0 },
	{ key = "offsetY", type = "range", label = "Offset Y", min = -200, max = 200, step = 1, default = 0 },
	{ key = "swipe", type = "select", label = "Cooldown swipe", default = "normal", values = {
		{ "normal", "Progressing" }, { "reverse", "Decreasing" }, { "none", "None" },
	} },
	{ key = "showSwipeEdge", type = "toggle", label = "Show swipe edge", default = true },
}, art)

function Totems:OnCreate(parent)
	self.root = parent
	self.frame = CreateFrame("Frame", nil, parent)
	self.frame:SetAllPoints(parent)
	self.icons = {}
	for _, slot in ipairs(Totems.ORDER) do
		-- "preview": plain artwork, without the native aura button's calls.
		local icon = CreateFrame("Frame", nil, self.frame)
		AuraIcon.Create(icon, "totems", true, { metricsRegion = parent })
		icon:SetAlpha(0)
		self.icons[slot] = icon
	end
end

function Totems:OnApply(cfg)
	self.art = ns.Util.Merge({ showCount = false, countPosition = "BOTTOMRIGHT", countSize = cfg.durationSize }, cfg)
	self.frame:SetFrameLevel(self.root:GetFrameLevel() + Backdrop.LEVELS.decorations)
	for _, icon in pairs(self.icons) do
		AuraIcon.Apply(icon, self.art, cfg.size, cfg.size, nil, cfg.swipe, cfg.showSwipeEdge)
	end
	self:Place()
end

-- An icon with the time text below it, in plain configured sizes.
function Totems:CellSize()
	return self.resolved.size, self.resolved.size + AuraIcon.TextRoom(self.resolved)
end

-- Anchors `region` to the frame at the place of the index-th totem.
function Totems:PlaceCell(region, index)
	local cfg = self.resolved
	local side, align = cfg.position, cfg.alignment
	local width, height = self:CellSize()
	-- Cells from the block's start, middle or end, whichever is aligned.
	local steps = index - 1
	if align == "center" then steps = steps - (#Totems.ORDER - 1) / 2
	elseif align == "end" then steps = steps - (#Totems.ORDER - 1) end
	local x, y = cfg.offsetX, cfg.offsetY
	local point, framePoint
	if side == "left" or side == "right" then
		local edge = align == "center" and "" or align == "end" and "BOTTOM" or "TOP"
		point = edge .. (side == "left" and "RIGHT" or "LEFT")
		framePoint = edge .. side:upper()
		x = x + (side == "left" and -cfg.gap or cfg.gap)
		y = y - steps * (height + cfg.spacing)
	else
		local edge = align == "center" and "" or align == "end" and "RIGHT" or "LEFT"
		point = (side == "top" and "BOTTOM" or "TOP") .. edge
		framePoint = side:upper() .. edge
		x = x + steps * (width + cfg.spacing)
		y = y + (side == "top" and cfg.gap or -cfg.gap - (self.bottomClearance or 0))
	end
	region:ClearAllPoints()
	region:SetPoint(point, self.root, framePoint, x, y)
end

function Totems:Place()
	for index, slot in ipairs(Totems.ORDER) do self:PlaceCell(self.icons[slot], index) end
	self:UpdateButtons()
end

-- Room the host keeps under its bottom edge (a castbar below the frame).
function Totems:SetBottomClearance(clearance)
	if self.bottomClearance == clearance then return end
	self.bottomClearance = clearance
	self:Place()
end

-- Room the totems take under the frame's bottom edge and its clearance.
function Totems:BottomRoom()
	local cfg = self.resolved
	if not (self.enabled and cfg.position == "bottom") then return 0 end
	local _, height = self:CellSize()
	return math.max(0, cfg.gap - cfg.offsetY + height)
end

function Totems:SetEnabled(enabled)
	ns.Component.SetEnabled(self, enabled)
	self:UpdateButtons()
end

-- Dismiss buttons ---------------------------------------------------------------

local function UpdateTooltip(button)
	GameTooltip:SetTotem(button.ufSlot)
end

local function OnEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_BOTTOMRIGHT")
	UpdateTooltip(button)
end

local function OnLeave()
	GameTooltip:Hide()
end

local function CreateButton(root, slot)
	local button = CreateFrame("Button", nil, root, "SecureActionButtonTemplate")
	button:RegisterForClicks("RightButtonUp")
	-- With the ActionButtonUseKeyDown CVar on (the default), a secure action
	-- button only acts on the down half of a click otherwise.
	button:SetAttribute("useOnKeyDown", false)
	button:SetAttribute("type", "destroytotem")
	button:SetAttribute("totem-slot", slot)
	button:SetPassThroughButtons("LeftButton", "MiddleButton")
	button.ufSlot = slot
	-- GameTooltip calls this on its owner while it is shown.
	button.UpdateTooltip = UpdateTooltip
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", OnLeave)
	return button
end

function Totems:SetInteractive(interactive)
	self.interactive = interactive == true
	self:UpdateButtons()
end

-- The buttons are protected children of the unit button: all changes wait
-- until combat ends.
function Totems:UpdateButtons()
	local shown = self.interactive and self.enabled or false
	if not (shown or self.buttons) then return end
	if InCombatLockdown() then
		ns.AfterCombat:Queue("layout", self, Totems.UpdateButtons)
		return
	end
	ns.AfterCombat:Cancel(self, "layout")
	if not self.buttons then
		self.buttons = {}
		for _, slot in ipairs(Totems.ORDER) do self.buttons[slot] = CreateButton(self.root, slot) end
	end
	local width, height = self:CellSize()
	for index, slot in ipairs(Totems.ORDER) do
		local button = self.buttons[slot]
		button:SetFrameLevel(self.frame:GetFrameLevel() + 1)
		button:SetSize(width, height)
		self:PlaceCell(button, index)
		button:SetShown(shown)
	end
end

-- Data --------------------------------------------------------------------------

-- The client counts the time text down itself, so Lua never reads it.
local function TimeBinding(icon)
	if not icon.ufTimeBinding then
		local binding = C_DurationUtil.CreateDurationTextBinding()
		binding:SetFormatter(AuraIcon.DurationFormatter())
		binding:SetFontString(icon.ufTime)
		binding:SetExpiredText("")
		binding:SetZeroDurationText("")
		icon.ufTimeBinding = binding
	end
	return icon.ufTimeBinding
end

local function ClearTime(icon)
	if icon.ufTimeBinding then icon.ufTimeBinding:SetEnabled(false) end
	icon.ufTime:SetText("")
	icon.ufCooldown:Clear()
end

function Totems:SetTotem(slot, active, texture, duration)
	local icon = self.icons[slot]
	icon.ufIcon:SetTexture(texture)
	icon:SetAlphaFromBoolean(active, 1, 0)
	if not duration then
		ClearTime(icon)
		return
	end
	-- A slot can count as filled with no time on it: Blizzard's TotemFrame
	-- hides it then. Both answers may be secret, so the alphas are chained.
	icon:SetAlphaFromBoolean(duration:IsZero(), 0, icon:GetAlpha())
	-- A sample leaves its swipe paused.
	icon.ufCooldown:Resume()
	icon.ufCooldown:Show()
	icon.ufCooldown:SetCooldownFromDurationObject(duration, true)
	local binding = TimeBinding(icon)
	binding:SetDuration(duration)
	binding:SetEnabled(true)
end

function Totems:ClearTotems()
	for _, icon in pairs(self.icons) do
		icon:SetAlpha(0)
		ClearTime(icon)
	end
end

function Totems:ShowSample(samples)
	self:ClearTotems()
	for index, slot in ipairs(Totems.ORDER) do
		local sample = samples and samples[index]
		if sample then
			AuraIcon.DrawSample(self.icons[slot], sample)
			self.icons[slot]:SetAlpha(1)
		end
	end
end

function Totems:OnRelease()
	self:ClearTotems()
	self:SetInteractive(false)
end
