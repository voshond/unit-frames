local _, CG = ...
local UF = CG.UF

--[[
The current target's mark on a member or pet bar: a halo inside the cell edge
(UF.Glow.Inside), above the bars and the other cell halos, below the icons.

config: the status indicators (CG.TargetMarkSchema is part of them).
spec: { unitFrame = the bar's UnitFrame, live = bind the oUF element on the unit button }
]]
local TargetMark = UF.Component:Extend("ClickGridTargetMark")
CG.TargetMark = TargetMark
TargetMark.schema = CG.TargetMarkSchema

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
	self.frame = CG.CreateHalo("target", button, button)
end

function TargetMark:OnApply(cfg)
	if cfg.target then
		UF.Glow.SyncLevel(self.frame)
		UF.Glow.Inside(self.frame, 1, CG.CellMetrics(self.button, self.unitFrame))
		UF.Glow.SetColor(self.frame, UF.Util.UnpackColor(cfg.targetColor))
	else
		self.frame:Hide()
	end
	if self.live then UF.Units.SetElement(self.button, "UFCG_TargetMark", cfg.target and self or nil) end
end

function TargetMark:OnRelease()
	UF.Glow.Release(self.frame)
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
