local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A free-standing line between content, with soft ends and a shadow on both
sides. Its frame is one border size thick; anchor its sides.

	local divider = UI:Divider(parent, { ends = "fade" })   -- "fade", "cap" or "none"
	divider:SetPoint("TOPLEFT", 12, -60)
	divider:SetPoint("TOPRIGHT", -12, -60)

orientation = "vertical" draws it top to bottom; anchor its top and bottom.
shadow = false leaves the shadow out.
]]
local Divider = FUI.Widget:Extend("Divider")

function Divider:OnCreate(parent, opts)
	self.frame = CreateFrame("Frame", nil, parent)
	local vertical = opts.orientation == "vertical"
	local frame = self.frame
	self.rail = self.context:Rail(frame, {
		axis = vertical and "v" or "h",
		from = { frame, "TOPLEFT" },
		to = vertical and { frame, "BOTTOMLEFT" } or { frame, "TOPRIGHT" },
		ends = opts.ends or "fade",
		shadow = opts.shadow == nil and "inner" or opts.shadow,
		border = opts.border,
		size = opts.size,
	})
end

function Divider:OnApply(theme)
	local size = self.rail:GetMetrics()
	if self.opts.orientation == "vertical" then
		self.frame:SetWidth(size)
	else
		self.frame:SetHeight(size)
	end
end

function Divider:SetColor(token)
	self.rail:SetColor(token)
end

function Divider:OnRelease()
	self.rail:Release()
end
