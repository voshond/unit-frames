local Helpers = require("helpers")
local Mock = Helpers.Mock

-- UNIT-63: the unit-frame border colour paths in the FramesUI style (the
-- default since FUM-44) colour the frame's Box through Border.SetColor, not
-- a Backdrop. The threat glow's Box path is in threat_spec.
describe("Unit-frame border colours in the FramesUI style #framesui", function()
	local ns

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
	end)

	local function Box(uf)
		return ns.Components.Border.BoxOf(uf.border)
	end

	-- The colour the Box's border lines last took (Box:SetBorderColorRGBA).
	local function BoxColor(uf)
		local color = Box(uf).rawColors.border
		return { color[1], color[2], color[3], color[4] }
	end

	local function Near(expected, actual, label)
		for i = 1, 4 do
			assert.is_true(math.abs((expected[i] or 1) - actual[i]) < 1e-6, label)
		end
	end

	local function Blend(base, target, t)
		return { base[1] + (target[1] - base[1]) * t, base[2] + (target[2] - base[2]) * t,
			base[3] + (target[3] - base[3]) * t, base[4] or 1 }
	end

	it("draws every unit frame with a border as a Box, with no Backdrop edge", function()
		local boxes = 0
		for _, unit in ipairs(ns.Units.order) do
			local uf = ns.Units.frames[unit].uf
			assert.equals("FramesUI", uf.resolved.border.border, unit)
			-- A frame with its border off (the pet by default) draws none.
			if uf.resolved.border.enabled then
				boxes = boxes + 1
				assert.is_not_nil(Box(uf), unit)
				assert.is_nil(uf.border.backdropInfo, unit)
			end
		end
		assert.is_true(boxes > 0)
	end)

	it("colours the Box gold for elites, silver for rares and plain otherwise", function()
		local uf = ns.Units.frames.target.uf
		local cfg = uf.resolved.eliteBorder
		for classification, color in pairs({ elite = cfg.elite, rare = cfg.rare, normal = uf.resolved.border.color }) do
			uf:SetClassification(classification)
			Near(color, BoxColor(uf), classification)
		end
	end)

	it("blends the dead and offline tints over the Box colour and restores it", function()
		local uf = ns.Units.frames.target.uf
		local plain = uf.resolved.border.color
		uf:SetClassification("elite")
		uf:SetUnitState("dead")
		local dead = uf.resolved.dead
		Near(Blend(uf.resolved.eliteBorder.elite, dead.color, dead.strength), BoxColor(uf), "dead over elite")
		uf:SetClassification("normal")
		uf:SetUnitState("offline")
		local offline = uf.resolved.offline
		Near(Blend(plain, offline.color, offline.strength), BoxColor(uf), "offline")
		uf:SetUnitState(nil)
		Near(plain, BoxColor(uf), "alive")
	end)

	it("pulses the player's Box to the resting colour and back", function()
		local frame = ns.Units.frames.player
		local uf = frame.uf
		Mock.resting = true
		ns.oUF.elements.UF_Resting.update(frame)
		local original = ns.Util.Copy(uf.resolved.border.color)
		Near(original, BoxColor(uf), "start")
		uf.border:RunScript("OnUpdate", 2)
		Near(uf.resolved.resting.color, BoxColor(uf), "peak")
		uf.border:RunScript("OnUpdate", 2)
		Near(original, BoxColor(uf), "back")
		Mock.resting = false
		ns.oUF.elements.UF_Resting.update(frame)
		assert.is_nil(uf.border:GetScript("OnUpdate"))
		Near(original, BoxColor(uf), "off")
		assert.is_nil(uf.border.backdropInfo)
	end)
end)
