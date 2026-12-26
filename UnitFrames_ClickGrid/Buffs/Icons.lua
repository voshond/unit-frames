local _, CG = ...
local UF = CG.UF
local MissingBuffs = CG.MissingBuffs

-- The row of missing buff icons on a member cell. Plain addon textures on a
-- click-through frame; a cell gets its row with its first missing buff.
local Icons = UF.Component:Extend("MissingBuffIcons")
CG.MissingBuffIcons = Icons
Icons.schema = MissingBuffs.schema

local GAP, INSET, LINE = 1, 1, 1
-- Above the status indicators (Status:LayoutIcons).
local LEVEL = 21

function Icons:OnCreate(parent)
	self.parent = parent
	self.frame = CreateFrame("Frame", nil, parent)
	self.frame:EnableMouse(false)
	self.icons = {}
end

function Icons:CreateIcon()
	local icon = { back = self.frame:CreateTexture(nil, "BACKGROUND"), art = self.frame:CreateTexture(nil, "ARTWORK") }
	icon.back:SetColorTexture(0, 0, 0, 1)
	icon.art:SetPoint("TOPLEFT", icon.back, "TOPLEFT", LINE, -LINE)
	icon.art:SetPoint("BOTTOMRIGHT", icon.back, "BOTTOMRIGHT", -LINE, LINE)
	icon.art:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	self.icons[#self.icons + 1] = icon
	return icon
end

function Icons:OnApply(cfg)
	local point = cfg.anchor
	local x = point:find("LEFT") and INSET or point:find("RIGHT") and -INSET or 0
	local y = point:find("BOTTOM") and INSET or point:find("TOP") and -INSET or 0
	self.frame:ClearAllPoints()
	self.frame:SetPoint(point, self.parent, point, x + cfg.offsetX, y + cfg.offsetY)
	self:Draw()
end

-- buffs: a list of MissingBuffs.LIST entries, or nil for none.
function Icons:ShowBuffs(buffs)
	local same = #(buffs or {}) == #(self.buffs or {})
	for index, buff in ipairs(buffs or {}) do same = same and self.buffs[index] == buff end
	self.buffs = buffs
	if not same then self:Draw() end
end

function Icons:Draw()
	local cfg, buffs = self.resolved, self.buffs or {}
	local count = cfg.enabled and math.min(#buffs, cfg.max) or 0
	self.frame:SetFrameLevel(self.parent:GetFrameLevel() + LEVEL)
	self.frame:SetSize(math.max(1, count * (cfg.size + GAP) - GAP), cfg.size)
	for index = 1, math.max(count, #self.icons) do
		local icon = self.icons[index] or self:CreateIcon()
		local shown = index <= count
		if shown then
			icon.back:ClearAllPoints()
			icon.back:SetPoint("LEFT", self.frame, "LEFT", (index - 1) * (cfg.size + GAP), 0)
			icon.back:SetSize(cfg.size, cfg.size)
			icon.art:SetTexture(MissingBuffs.Icon(buffs[index]))
		end
		icon.back:SetShown(shown)
		icon.art:SetShown(shown)
	end
end

function Icons:OnRelease()
	self.buffs = nil
end
