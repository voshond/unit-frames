local Helpers = require("helpers")
local Mock = Helpers.Mock

-- The core after Initialized, so the FramesUI guard has run.
local function Load(change)
	local ns = Helpers.LoadAddon(false)
	if change then change(LibStub("FramesUI-1.0")) end
	Mock.FireEvent("ADDON_LOADED", "UnitFrames")
	return ns
end

local function Resolve(ns, config)
	return ns.Schema.Resolve(ns.Components.Backdrop.schema, config, ns.Config:GetTheme())
end

local function NewFrame()
	local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	frame:SetSize(200, 40)
	return frame
end

-- Counts the FramesUI boxes the core context makes.
local function CountBoxes(ns)
	local count, Box = { n = 0 }, ns.UI.context.Box
	ns.UI.context.Box = function(...)
		count.n = count.n + 1
		return Box(...)
	end
	return count
end

local function Contains(list, value)
	for _, item in ipairs(list) do if item == value then return true end end
	return false
end

describe("Border facade #framesui", function()
	it("lists FramesUI next to Blizzard Raid, once", function()
		local ns = Load()
		local list = ns.Media:List("border")
		assert.is_true(Contains(list, "FramesUI"))
		assert.is_true(Contains(list, "Blizzard Raid"))
		LibStub("LibSharedMedia-3.0"):Register("border", "FramesUI", "Interface\\FramesUI\\Border")
		local seen = 0
		for _, key in ipairs(ns.Media:List("border")) do if key == "FramesUI" then seen = seen + 1 end end
		assert.equals(1, seen)
	end)

	it("draws a legacy style through Backdrop and makes no FramesUI object", function()
		local ns = Load()
		local Border, count = ns.Components.Border, CountBoxes(ns)
		local frame = NewFrame()
		local info, box = Border.ApplyTo(frame, Resolve(ns, { border = "Blizzard Tooltip" }))
		assert.equals(ns.Media:Fetch("border", "Blizzard Tooltip"), info.edgeFile)
		assert.is_nil(box)
		assert.is_nil(Border.BoxOf(frame))
		assert.equals(0, count.n)
		Border.ApplyTo(frame, Resolve(ns, { border = "Blizzard Raid" }))
		assert.equals(0, count.n)
	end)

	it("draws the FramesUI style with one Box and clears the backdrop", function()
		local ns = Load()
		local Border, count = ns.Components.Border, CountBoxes(ns)
		local frame = NewFrame()
		Border.ApplyTo(frame, Resolve(ns, {}))
		local cfg = Resolve(ns, { border = "FramesUI", color = { 1, 0, 0, 1 } })
		local info, box = Border.ApplyTo(frame, cfg)
		assert.is_nil(info)
		assert.equals(box, Border.BoxOf(frame))
		assert.equals(1, count.n)
		assert.is_nil(frame.backdropInfo)
		local size, texel = Border.Metrics(frame, cfg)
		assert.same({ size, texel }, { box:GetMetrics() })
		assert.equals(Border.FillInset(cfg, texel), box.opts.fillInset)
		assert.same({ 1, 0, 0, 1 }, box.rawColors.border)
		-- Applying again reuses the box.
		Border.ApplyTo(frame, cfg)
		assert.equals(1, count.n)
	end)

	it("converts the background inset to whole texels", function()
		local ns = Load()
		local Border = ns.Components.Border
		assert.equals(3, Border.FillInset({ inset = 3 }, 1))
		assert.equals(4, Border.FillInset({ inset = 3 }, 0.75))
		assert.equals(0, Border.FillInset({ inset = 0 }, 0.75))
	end)

	it("hides the box and restores Backdrop when the style goes back", function()
		local ns = Load()
		local Border = ns.Components.Border
		local frame = NewFrame()
		local _, box = Border.ApplyTo(frame, Resolve(ns, { border = "FramesUI" }))
		local info = Border.ApplyTo(frame, Resolve(ns, { border = "Blizzard Tooltip" }))
		assert.is_false(box.shown)
		assert.equals(info, frame.backdropInfo)
	end)

	it("falls back to the legacy border when the guard refuses FramesUI", function()
		local ns = Load(function(FUI) FUI.MINOR = 1 end)
		local Border = ns.Components.Border
		local cfg = Resolve(ns, { border = "FramesUI" })
		assert.is_false(Border.IsFramesUI(cfg))
		local info, box = Border.ApplyTo(NewFrame(), cfg)
		assert.is_nil(box)
		assert.equals(ns.Media:Fetch("border", "Blizzard Tooltip"), info.edgeFile)
		assert.is_nil(Border.SizeLabel(12, cfg))
	end)

	it("labels the snapped border size only in the FramesUI style", function()
		local ns = Load()
		local Border = ns.Components.Border
		local unit = ns.UI.lib.Pixel.Unit(UIParent)
		local cfg = Resolve(ns, { border = "FramesUI" })
		local pixels = math.max(1, math.floor(12 / 14 / unit + 0.5)) * 14
		assert.equals(("Border size (%d px drawn)"):format(pixels), Border.SizeLabel(12, cfg))
		assert.is_nil(Border.SizeLabel(12, Resolve(ns, { border = "Blizzard Tooltip" })))
		local option = ns.Schema.Find(ns.Components.Backdrop.schema, "size")
		assert.equals(Border.SizeLabel(12, cfg), option.liveLabel(12, cfg))
	end)

	it("shows the snapped size in the inspector's border size label", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		wb:SelectSection("border")
		local function Label()
			for _, row in ipairs(wb.inspector.page.rows) do
				if row.path == "border.size" then return row.control.label.frame:GetText() end
			end
		end
		wb.styleTarget.set("border.border", "Blizzard Tooltip")
		wb.inspector:Refresh()
		assert.equals("Border size", Label())
		wb.styleTarget.set("border.border", "FramesUI")
		wb.inspector:Refresh()
		local cfg = UF.Units.frames.player.uf.resolved.border
		assert.equals(UF.Components.Border.SizeLabel(cfg.size, cfg), Label())
		assert.is_not_nil(Label():find("px drawn", 1, true))
	end)

	it("defaults to the FramesUI border and keeps the padding readers unchanged", function()
		local ns = Load()
		local cfg = Resolve(ns, {})
		assert.equals("FramesUI", cfg.border)
		assert.same({ 3, 3, 3, 3 }, { ns.Components.Backdrop.Padding(Resolve(ns, { border = "FramesUI" })) })
	end)
end)
