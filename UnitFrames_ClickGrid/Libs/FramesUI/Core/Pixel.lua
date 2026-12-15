local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

-- Screen pixels in a region's units, for sizes that should land on whole
-- pixels (control widths from text, grid steps).
local Pixel = {}
FUI.Pixel = Pixel

-- One physical pixel in the region's coordinates.
function Pixel.Unit(region)
	local factor
	if PixelUtil and PixelUtil.GetPixelToUIUnitFactor then
		factor = PixelUtil.GetPixelToUIUnitFactor()
	else
		local _, height = GetPhysicalScreenSize()
		factor = 768 / height
	end
	return factor / region:GetEffectiveScale()
end

-- value rounded to whole physical pixels of the region.
function Pixel.Snap(region, value)
	local unit = Pixel.Unit(region)
	return math.floor(value / unit + 0.5) * unit
end
