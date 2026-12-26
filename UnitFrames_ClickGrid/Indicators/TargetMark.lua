local _, CG = ...
local UF = CG.UF

--[[
The current target's mark on a member or pet bar: corner brackets or a full
outline inside the cell edge, each line on a dark edge so it reads on every
bar colour. It draws above the bars and the cell border, below the icons.

config: the status indicators (CG.TargetMarkSchema is part of them).
spec: { unitFrame = the bar's UnitFrame, live = bind the oUF element on the unit button }
]]
local TargetMark = UF.Component:Extend("ClickGridTargetMark")
CG.TargetMark = TargetMark
TargetMark.schema = CG.TargetMarkSchema

-- Distance from the cell edge, line width, longest bracket arm and dark edge.
local INSET, THICKNESS, ARM, EDGE = 1, 2, 10, 1

local CORNERS = { { "TOPLEFT", 1, -1 }, { "TOPRIGHT", -1, -1 }, { "BOTTOMLEFT", 1, 1 }, { "BOTTOMRIGHT", -1, 1 } }

--[[
UFCG_TargetMark: whether the frame's unit is the player's target. The result
can be secret, so it only reaches SetAlphaFromBoolean. A roster change can put
another player behind the same unit, so it checks again too.
]]
local function Update(frame)
	local unit = frame.__unit
	if not unit then return end
	UF.Perf:Count("targetMarkCheck")
	local targeted = UnitIsUnit(unit, "target")
	if type(targeted) == "nil" then targeted = false end
	frame.UFCG_TargetMark:SetTargeted(targeted)
end

UF.oUF:AddElement("UFCG_TargetMark", Update, function(frame)
	if not frame.UFCG_TargetMark then return end
	frame:RegisterEvent("PLAYER_TARGET_CHANGED", Update, true)
	frame:RegisterEvent("GROUP_ROSTER_UPDATE", Update, true)
	return true
end, function(frame)
	frame:UnregisterEvent("PLAYER_TARGET_CHANGED", Update)
	frame:UnregisterEvent("GROUP_ROSTER_UPDATE", Update)
	frame.UFCG_TargetMark:GetFrame():Hide()
end)

function TargetMark:OnCreate(button, spec)
	self.button, self.unitFrame, self.live = button, spec.unitFrame, spec.live
	self.lines = {}
	self.frame = CreateFrame("Frame", nil, button)
	self.frame:EnableMouse(false)
	self.frame:SetAllPoints(button)
	self.frame:Hide()
end

-- Line `index` without its old geometry, made on first use.
function TargetMark:Line(index)
	local line = self.lines[index]
	if not line then
		line = self.frame:CreateTexture(nil, "OVERLAY")
		line.edge = self.frame:CreateTexture(nil, "ARTWORK")
		line.edge:SetColorTexture(0, 0, 0, 1)
		line.edge:SetPoint("TOPLEFT", line, "TOPLEFT", -EDGE, EDGE)
		line.edge:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", EDGE, -EDGE)
		self.lines[index] = line
	end
	line:ClearAllPoints()
	return line
end

-- Two arms per corner, at most half a side long. Returns the lines used.
function TargetMark:LayoutCorners()
	local layout = self.unitFrame.layout
	local across = math.max(THICKNESS, math.min(ARM, layout.width / 2 - INSET))
	local down = math.max(THICKNESS + 1, math.min(ARM, layout.height / 2 - INSET))
	for i, corner in ipairs(CORNERS) do
		local point, x, y = corner[1], corner[2], corner[3]
		local horizontal, vertical = self:Line(2 * i - 1), self:Line(2 * i)
		horizontal:SetPoint(point, self.frame, point, x * INSET, y * INSET)
		horizontal:SetSize(across, THICKNESS)
		vertical:SetPoint(point, self.frame, point, x * INSET, y * (INSET + THICKNESS))
		vertical:SetSize(THICKNESS, down - THICKNESS)
	end
	return 2 * #CORNERS
end

function TargetMark:LayoutOutline()
	local frame, below = self.frame, INSET + THICKNESS
	for i, side in ipairs({ "TOP", "BOTTOM" }) do
		local line, y = self:Line(i), side == "TOP" and -INSET or INSET
		line:SetPoint(side .. "LEFT", frame, side .. "LEFT", INSET, y)
		line:SetPoint(side .. "RIGHT", frame, side .. "RIGHT", -INSET, y)
		line:SetHeight(THICKNESS)
	end
	for i, side in ipairs({ "LEFT", "RIGHT" }) do
		local line, x = self:Line(2 + i), side == "LEFT" and INSET or -INSET
		line:SetPoint("TOP" .. side, frame, "TOP" .. side, x, -below)
		line:SetPoint("BOTTOM" .. side, frame, "BOTTOM" .. side, x, below)
		line:SetWidth(THICKNESS)
	end
	return 4
end

function TargetMark:OnApply(cfg)
	if cfg.target then
		self.frame:SetFrameLevel(self.button:GetFrameLevel() + UF.Components.Backdrop.LEVELS.frame + 1)
		local used = cfg.targetStyle == "outline" and self:LayoutOutline() or self:LayoutCorners()
		for index, line in ipairs(self.lines) do
			line:SetColorTexture(UF.Util.UnpackColor(cfg.targetColor))
			line:SetShown(index <= used)
			line.edge:SetShown(index <= used)
		end
	else
		self.frame:Hide()
	end
	if self.live then UF.Units.SetElement(self.button, "UFCG_TargetMark", cfg.target and self or nil) end
end

-- targeted: a boolean, plain or secret.
function TargetMark:SetTargeted(targeted)
	self.frame:SetAlphaFromBoolean(targeted, 1, 0)
	if not self.frame:IsShown() then self.frame:Show() end
end

-- Preview cells: the sample target, or none.
function TargetMark:ShowSample(targeted)
	self.frame:SetShown(targeted and self.resolved.target)
end
