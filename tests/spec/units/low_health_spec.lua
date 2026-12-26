local Helpers = require("helpers")
local Mock = Helpers.Mock

-- Mock-only engine oracle: production Lua must never read a secret alpha.
local function Opacity(warning)
	local alpha = warning.frame.__state.alpha
	if Mock.IsSecret(alpha) then return alpha.secretValue end
	return alpha
end

-- The unit's health as a share of its maximum. The client evaluates the
-- curve on the real percentage and returns a secret.
local function InstallHealth(health)
	_G.UnitHealthPercent = function(unit, _, curve) return Mock.Secret(curve:Evaluate(health[unit] or 1)) end
end

describe("Low health curve #lowhealth", function()
	it("is lit below the limit only, and never at no health", function()
		local ns = Helpers.LoadAddon(true)
		local curve = ns.Colors.LowHealthCurve(35)
		assert.equals(curve, ns.Colors.LowHealthCurve(35), "one curve per limit")
		assert.equals(Enum.LuaCurveType.Step, curve:GetType())
		for _, case in ipairs({ { 0, 0 }, { 0.001, 1 }, { 0.349, 1 }, { 0.35, 0 }, { 0.8, 0 }, { 1, 0 } }) do
			assert.equals(case[2], curve:Evaluate(case[1]), tostring(case[1]))
		end
	end)
end)

describe("Low health warning on the player frame #lowhealth", function()
	local ns, element, frame, uf, warning, health

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		element = ns.oUF.elements.UF_LowHealth
		frame = ns.Units.frames.player
		uf = frame.uf
		warning = uf:GetPart("lowHealth")
		health = { player = 1 }
		InstallHealth(health)
		frame:Show()
	end)

	local function Set(key, value) ns.Config:SetUnitValue("player", "lowHealth." .. key, value) end
	local function Update(event) element.update(frame, event or "UNIT_HEALTH", "player") end

	it("is on by default for the player and offered on no other unit frame", function()
		assert.is_true(uf.resolved.lowHealth.enabled)
		assert.equals(35, uf.resolved.lowHealth.threshold)
		assert.is_false(uf.resolved.lowHealth.screen)
		assert.is_true(frame:IsElementEnabled("UF_LowHealth"))
		for _, unit in ipairs(ns.Units.order) do
			if unit ~= "player" then
				assert.is_nil(ns.Units.frames[unit].uf:GetPart("lowHealth"), unit)
				assert.is_nil(ns.Schema.Find(ns.Units.frames[unit].uf:GetSchema(), "lowHealth"), unit)
			end
		end
	end)

	it("passes the secret curve result to its alpha, below and above the limit, in combat too", function()
		Mock.inCombat = true
		Update()
		assert.is_true(Mock.IsSecret(warning.frame.__state.alpha), "health is never read")
		assert.equals(0, Opacity(warning))
		health.player = 0.2
		Update()
		assert.equals(1, Opacity(warning))
		assert.is_true(warning.pulse:IsVisible())
		health.player = 0.6
		Update()
		assert.equals(0, Opacity(warning), "healed up again")
		Mock.inCombat = false
	end)

	it("follows the chosen limit", function()
		health.player = 0.5
		Update()
		assert.equals(0, Opacity(warning))
		Set("threshold", 60)
		Update()
		assert.equals(1, Opacity(warning))
	end)

	it("never shows for a dead, ghost, offline or absent unit", function()
		health.player = 0.1
		Update()
		assert.is_true(warning.pulse:IsShown())
		for _, state in ipairs({ "dead", "ghosts" }) do
			Mock[state].player = true
			Update("UNIT_FLAGS")
			assert.is_false(warning.pulse:IsShown(), state)
			Mock[state].player = nil
			Update()
			assert.is_true(warning.pulse:IsShown(), "alive again after " .. state)
		end
		local connected, exists = UnitIsConnected, UnitExists
		_G.UnitIsConnected = function() return false end
		Update("UNIT_CONNECTION")
		assert.is_false(warning.pulse:IsShown(), "offline")
		_G.UnitIsConnected = connected
		_G.UnitExists = function() return false end
		Update()
		assert.is_false(warning.pulse:IsShown(), "absent")
		_G.UnitExists = exists
	end)

	it("ignores other units' events", function()
		Update()
		health.player = 0.1
		element.update(frame, "UNIT_HEALTH", "party1")
		assert.equals(0, Opacity(warning))
	end)

	it("pulses with a native animation and runs no OnUpdate", function()
		health.player = 0.1
		Update()
		assert.equals("BOUNCE", warning.animation:GetLooping())
		assert.is_true(warning.animation:IsPlaying())
		for _, region in ipairs({ warning.frame, warning.pulse, warning.glow }) do
			assert.is_nil(region:GetScript("OnUpdate"))
		end
		Set("pulse", false)
		assert.is_false(warning.animation:IsPlaying())
		Set("pulse", true)
		assert.is_true(warning.animation:IsPlaying())
		Mock.dead.player = true
		Update()
		assert.is_false(warning.animation:IsPlaying(), "nothing to warn about: no animation")
	end)

	it("glows under the frame and tints it in the chosen colour", function()
		Set("color", { 0.9, 0.2, 0.4, 1 })
		Set("opacity", 0.5)
		assert.equals(warning.pulse, warning.glow:GetParent())
		assert.equals(frame:GetFrameLevel() - 1, warning.glow:GetFrameLevel())
		for _, piece in pairs(warning.glow.box.glows) do
			assert.same({ 0.9, 0.2, 0.4, 0.5 }, piece.__state.vertexColor)
		end
		local box = warning.glow.box
		Set("tint", 0)
		assert.equals(box, warning.glow.box, "a restyle keeps the glow")
	end)

	it("draws the red screen edge only on the live frame, once switched on", function()
		element.enable(frame, "player")
		assert.is_nil(warning.screen, "off by default: no art")
		Set("screen", true)
		Set("screenOpacity", 0.6)
		assert.is_true(warning.screen:IsShown())
		assert.equals(ns.Components.LowHealth.SCREEN_TEXTURE, warning.screenTexture:GetTexture())
		assert.equals(0.6, warning.screenTexture:GetAlpha())
		assert.equals(UIParent, select(2, warning.screen:GetPoint()))
		assert.is_false(warning.screen:IsMouseEnabled())
		-- It is the warning's child: the same limit, dead check and pulse.
		assert.equals(warning.pulse, warning.screen:GetParent())
		frame:Hide()
		assert.is_false(warning.screen:IsVisible())
		frame:Show()

		local preview = ns.Units:CreateFrame("player", UIParent)
		ns.Units:ShowSample(preview, ns.Util.Merge(ns.Units:GetSample("player"), { health = 1000 }))
		assert.is_true(preview:GetPart("lowHealth").pulse:IsShown())
		assert.is_nil(preview:GetPart("lowHealth").screen, "a preview stays inside its frame")
		preview:Release()

		Set("screen", false)
		assert.is_false(warning.screen:IsShown())
	end)

	it("unbinds and hides when switched off, and stops on release", function()
		element.enable(frame, "player")
		health.player = 0.1
		Update()
		element.disable(frame)
		assert.is_false(warning.pulse:IsShown())
		Set("enabled", false)
		assert.is_nil(frame.UF_LowHealth)
		assert.is_false(frame:IsElementEnabled("UF_LowHealth"))
		assert.is_false(warning.frame:IsShown())
		Set("enabled", true)
		assert.equals(warning, frame.UF_LowHealth)

		local preview = ns.Units:CreateFrame("player", UIParent)
		local part = preview:GetPart("lowHealth")
		part:SetWarning(1)
		assert.is_true(part.animation:IsPlaying())
		preview:Release()
		assert.is_false(part.animation:IsPlaying())
	end)

	it("shows samples below the limit, and none for dead or offline samples", function()
		local function Sample(values)
			ns.Units:ShowSample(uf, ns.Util.Merge(ns.Units:GetSample("player"), values))
			return warning.pulse:IsShown()
		end
		assert.is_false(Sample({}), "the default sample is above the limit")
		assert.is_true(Sample({ health = 4800 }))
		assert.is_false(Sample({ health = 4800, status = "dead" }))
		assert.is_false(Sample({ health = 4800, status = "offline" }))
	end)
end)

describe("Low health warning on group cells #lowhealth", function()
	local UF, CG, member, warning, element, health

	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		member = CG.headers.party:GetAttribute("child1").Member
		member.__unit = "player"
		warning = member.uf:GetPart("lowHealth")
		element = UF.oUF.elements.UF_LowHealth
		health = { player = 0.2 }
		InstallHealth(health)
	end)

	it("is on by default, steady and without a screen edge", function()
		local cfg = member.uf.resolved.lowHealth
		assert.is_true(cfg.enabled)
		assert.is_false(cfg.pulse)
		assert.equals("sharp", cfg.corners)
		assert.is_nil(cfg.screen)
		assert.is_true(member:IsElementEnabled("UF_LowHealth"))
		for _, kind in ipairs({ "target", "pet" }) do
			assert.is_nil(UF.Schema.Find(CG:StyleSchema(kind), "lowHealth"), kind)
		end
	end)

	it("lights below the limit, rests above it and hides for the dead", function()
		element.enable(member)
		element.update(member, "UNIT_HEALTH", "player")
		assert.equals(1, Opacity(warning))
		assert.is_true(warning.pulse:IsShown())
		assert.is_false(warning.animation:IsPlaying(), "a cell runs no animation by default")
		assert.is_nil(warning.screen)
		health.player = 0.9
		element.update(member, "UNIT_HEALTH", "player")
		assert.equals(0, Opacity(warning))
		health.player, Mock.dead.player = 0.2, true
		element.update(member, "UNIT_HEALTH", "player")
		assert.is_false(warning.pulse:IsShown())
	end)

	it("previews low members on request, without the dead ones", function()
		local preview = CG.Preview:New(UIParent)
		preview:ShowData({ source = "static", count = 5 })
		for i, cell in ipairs(preview.cells) do
			assert.is_false(cell.member:GetPart("lowHealth").pulse:IsShown(), "cell " .. i)
		end
		preview:ShowData({ source = "static", count = 5, lowHealth = true })
		-- Members 3 and 5 are the dead and ghost samples.
		for i, lit in ipairs({ false, true, false, true, false }) do
			assert.equals(lit, preview.cells[i].member:GetPart("lowHealth").pulse:IsShown(), "cell " .. i)
		end
		preview:Release()
	end)
end)

describe("Low health warning settings #lowhealth", function()
	it("have a section of their own on the player and group pages", function()
		local _, _, wb = Helpers.LoadClickGrid(true)
		for id, target in pairs({ ["unit.player"] = "style", ["clickgrid.panel"] = "member" }) do
			local found
			for _, record in ipairs(wb:GetCatalogue().models[id].records) do
				if record.targetId == target and record.path == "lowHealth.threshold" then found = record end
			end
			assert.is_not_nil(found, id)
			assert.equals("@states", found.pageId)
		end
	end)
end)
