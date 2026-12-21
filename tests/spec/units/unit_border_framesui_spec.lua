local Helpers = require("helpers")

-- Shown textures in a frame and its descendants.
local function ShownTextures(frame, count)
	count = count or 0
	for _, region in ipairs({ frame:GetRegions() }) do
		if region:GetObjectType() == "Texture" and region:IsShown() then count = count + 1 end
	end
	for _, child in ipairs({ frame:GetChildren() }) do count = ShownTextures(child, count) end
	return count
end

-- A unit frame (the player's by default), built in the FramesUI style (a frame switched from a
-- legacy style keeps BackdropTemplate's emptied pieces, which draw nothing).
local function Load(unit)
	unit = unit or "player"
	local ns = Helpers.LoadAddon(true)
	ns.Config:SetUnitValue(unit, "border.border", "FramesUI")
	ns.oUF:RunFactories()
	local uf = ns.Units.frames[unit].uf
	return ns, uf, ns.Components.Border.BoxOf(uf.border)
end

local function Near(expected, actual)
	for i = 1, 3 do
		if math.abs(expected[i] - actual[i]) > 1e-6 then return false end
	end
	return true
end

describe("Unit frame border in the FramesUI style #framesui", function()
	it("draws border, fill and hover with one Box within 10 textures", function()
		local _, uf, box = Load()
		assert.is_not_nil(box)
		assert.is_nil(uf.border.backdropInfo)
		uf:SetHovered(true)
		assert.is_true(uf.hover:IsShown())
		local textures = ShownTextures(uf.border) + ShownTextures(uf.hoverHost)
		assert.is_true(textures <= 10, "textures: " .. textures)
		assert.is_true(box.fill:IsShown())
	end)

	it("raises the lines above the content and keeps the fill under it", function()
		local ns, uf, box = Load()
		local level = uf.frame:GetFrameLevel() + ns.Components.Backdrop.LEVELS.frame
		assert.equals(level, box.corners.tl:GetParent():GetFrameLevel())
		assert.equals(uf.border, box.fill:GetParent())
	end)

	it("colours the elite border and the state tint through the raw setter", function()
		local _, uf, box = Load("target")
		uf:SetClassification("elite")
		assert.is_true(Near(uf.resolved.eliteBorder.elite, box.rawColors.border))
		uf:SetUnitState("dead")
		local gold, dead, t = uf.resolved.eliteBorder.elite, uf.resolved.dead.color, uf.resolved.dead.strength
		assert.is_true(Near({ gold[1] + (dead[1] - gold[1]) * t, gold[2] + (dead[2] - gold[2]) * t,
			gold[3] + (dead[3] - gold[3]) * t }, box.rawColors.border))
	end)

	it("pulses the resting border with no allocation per frame", function()
		local ns, uf, box = Load()
		ns.Config:SetUnitValue("player", "resting.enabled", true)
		uf:SetResting(true, true)
		local pulse = uf.border:GetScript("OnUpdate")
		assert.is_not_nil(pulse)
		-- The mock's texture setters keep state tables; the client's do not.
		for _, texture in pairs(box.corners) do texture.SetVertexColor = function() end end
		for _, texture in pairs(box.edges) do texture.SetVertexColor = function() end end
		pulse(uf.border, 0.1)
		local before = { box.rawColors.border[1], box.rawColors.border[2], box.rawColors.border[3] }
		-- The client runs Lua 5.1 without a JIT; LuaJIT's traces are garbage too.
		if jit then jit.off(); jit.flush() end
		collectgarbage("collect")
		collectgarbage("stop")
		local start = collectgarbage("count")
		for _ = 1, 500 do pulse(uf.border, 0.01) end
		local grown = collectgarbage("count") - start
		collectgarbage("restart")
		if jit then jit.on() end
		assert.equals(0, grown)
		assert.is_false(Near(before, box.rawColors.border))
	end)

	it("goes back to Backdrop and hides the box on a legacy style", function()
		local ns, uf, box = Load()
		ns.Config:SetUnitValue("player", "border.border", "Blizzard Tooltip")
		assert.is_false(box.fill:IsShown())
		assert.equals(ns.Media:Fetch("border", "Blizzard Tooltip"), uf.border.backdropInfo.edgeFile)
	end)

	it("takes new metrics when the UI scale changes", function()
		local ns, uf, box = Load()
		local Border = ns.Components.Border
		local size = box:GetMetrics()
		local scale, uiScale = uf.border.GetEffectiveScale, UIParent.GetEffectiveScale
		-- Small enough that a texel snaps up to one whole pixel. The watcher
		-- reads UIParent's pixel unit.
		uf.border.GetEffectiveScale = function() return 0.25 * scale(uf.border) end
		UIParent.GetEffectiveScale = function() return 0.25 * uiScale(UIParent) end
		finally(function() UIParent.GetEffectiveScale = uiScale end)
		Helpers.Mock.FireEvent("UI_SCALE_CHANGED")
		assert.same({ Border.Metrics(uf.border, uf.resolved.border) }, { box:GetMetrics() })
		assert.is_true(box:GetMetrics() ~= size)
	end)

	-- UNIT-86: a scale event that keeps the physical pixel re-measures nothing.
	it("keeps its metrics when a scale event leaves the pixel unit as it was", function()
		local ns, uf = Load()
		local Border = ns.Components.Border
		local applied = 0
		local apply = Border.ApplyTo
		Border.ApplyTo = function(...)
			applied = applied + 1
			return apply(...)
		end
		finally(function() Border.ApplyTo = apply end)
		Helpers.Mock.FireEvent("UI_SCALE_CHANGED")
		Helpers.Mock.FireEvent("DISPLAY_SIZE_CHANGED")
		assert.equals(0, applied)
		assert.is_not_nil(uf)
	end)

	it("releases its box with the frame", function()
		local ns, uf, box = Load()
		uf:Release()
		assert.is_true(box.released)
		assert.is_nil(ns.Components.Border.BoxOf(uf.border))
	end)
end)
