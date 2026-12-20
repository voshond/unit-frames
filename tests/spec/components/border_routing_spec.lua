local Helpers = require("helpers")
local Mock = Helpers.Mock

local FRAMESUI = { enabled = true, border = "FramesUI" }
local TOOLTIP = { enabled = true, border = "Blizzard Tooltip" }

-- Each component and the frame its border draws on.
local COMPONENTS = {
	{ name = "Bar", frame = function(c) return c.frame end },
	{ name = "Castbar", frame = function(c) return c.frame end },
	{ name = "Portrait", frame = function(c) return c.frame end },
	{ name = "PointBar", frame = function(c) return c.points[1].holder end },
}

describe("Component borders through the facade #framesui", function()
	local UF, Border
	before_each(function()
		UF = Helpers.LoadAddon(true, true)
		Border = UF.Components.Border
	end)

	for _, entry in ipairs(COMPONENTS) do
		it(entry.name .. " draws a Box in the FramesUI style and Backdrop otherwise", function()
			local component = UF.Components[entry.name]:New(UIParent, { border = FRAMESUI })
			local frame = entry.frame(component)
			local box = Border.BoxOf(frame)
			assert.is_not_nil(box)
			assert.is_nil(frame.backdropInfo)
			component:Apply({ border = TOOLTIP })
			assert.is_false(box.shown)
			assert.equals(UF.Media:Fetch("border", "Blizzard Tooltip"), frame.backdropInfo.edgeFile)
			component:Release()
			assert.is_true(box.released)
		end)
	end

	it("AuraBar draws its row background with known sizes and lines on the host", function()
		local bar = UF.Components.AuraBar:New(UIParent, { rowBackdrop = FRAMESUI }, { schemaOwner = {} })
		bar:Layout(180)
		local box = Border.BoxOf(bar.background)
		assert.is_not_nil(box)
		assert.same({ 180, bar.resolved.height }, { box.metrics.width, box.metrics.height })
		assert.is_false(box.opts.overlay)
		bar:Release()
		assert.is_true(box.released)
	end)

	it("never reads the size of a native-layout bar or castbar", function()
		local bar = UF.Components.Bar:New(UIParent, { border = FRAMESUI }, { nativeLayout = true })
		Mock.SetEngineSize(bar.frame, Mock.Secret(120), Mock.Secret(18))
		assert.has_no_error(function() bar:SetKnownSize(120, 18) end)
		local box = Border.BoxOf(bar.frame)
		assert.same({ 120, 18 }, { box.metrics.width, box.metrics.height })
		local castbar = UF.Components.Castbar:New(UIParent, { border = FRAMESUI }, { nativeLayout = true })
		Mock.SetEngineSize(castbar.frame, Mock.Secret(150), Mock.Secret(20))
		assert.has_no_error(function() castbar:SetKnownSize(150, 20, 20) end)
		box = Border.BoxOf(castbar.frame)
		assert.same({ 150, 20 }, { box.metrics.width, box.metrics.height })
	end)

	it("draws a known height under two border cells as a thin box", function()
		local castbar = UF.Components.Castbar:New(UIParent, { border = FRAMESUI }, { nativeLayout = true })
		castbar:SetKnownSize(150, 16, 16)
		local box = Border.BoxOf(castbar.frame)
		assert.is_true(16 < 2 * box:GetMetrics())
		assert.is_true(box.opts.thin)
		castbar:SetKnownSize(150, 40, 40)
		assert.is_nil(box.opts.thin)
	end)

	it("keeps the point bar's own 1px pixel border when the theme uses FramesUI", function()
		UF.Config:SetThemeValue("borderTexture", "FramesUI")
		local points = UF.Components.PointBar:New(UIParent, { border = { enabled = true } })
		assert.equals("UnitFrames Pixel", points.resolved.border.border)
		assert.equals(1, points.resolved.border.size)
		assert.is_nil(Border.BoxOf(points.points[1].holder))
		assert.equals(1, points.points[1].holder.backdropInfo.edgeSize)
	end)
end)
