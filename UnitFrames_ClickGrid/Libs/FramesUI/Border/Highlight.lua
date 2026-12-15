local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Highlights from unit-frames:

- The wash (unit-frames' mouseover highlight): a light colour over a box's
  fill, inside the border's inset. The chamfers are partly transparent, so a
  wash reaching further would show past the corners.
- The glow (unit-frames' frame glow, drawn under the frame): Box:SetGlow,
  in the border's own shape.

The wash fades in and out through Motion.
]]
local Pieces = FUI.Pieces
local Motion = FUI.Motion

local Highlight = {}
FUI.Highlight = Highlight

function Highlight.Wash(box)
	local wash = Pieces.Texture(box.host, "wash")
	wash:SetColorTexture(1, 1, 1, 1)
	wash:SetVertexColor(1, 1, 1, 0)
	Highlight.PlaceWash(wash, box)
	return wash
end

-- Call again after the box's border size changes (from OnApply).
function Highlight.PlaceWash(wash, box)
	local inset = box:GetInset()
	wash:ClearAllPoints()
	wash:SetPoint("TOPLEFT", box.host, "TOPLEFT", inset, -inset)
	wash:SetPoint("BOTTOMRIGHT", box.host, "BOTTOMRIGHT", -inset, inset)
end

-- token: a colour token or table, the theme's "hover" by default.
function Highlight.SetWash(context, wash, shown, token)
	local color = context:Color(token or "hover")
	local target = { color[1], color[2], color[3], shown and (color[4] or 1) or 0 }
	Motion.Color(context, wash, "wash", target, function(r, g, b, a) wash:SetVertexColor(r, g, b, a) end)
end
