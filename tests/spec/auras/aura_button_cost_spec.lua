local Helpers = require("helpers")

-- UNIT-62: per-button aura cost on every unit.
describe("Aura button cost #perf", function()
	local ns, auras

	local function Button(kind, index)
		return auras:GetContainer(kind):GetAuraGroupFrame(kind, index or 1)
	end

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		auras = ns.Units.frames.player.uf:GetPart("auras")
	end)

	-- Frames AuraIcon makes for one live button and its first style.
	local function FramesPerButton(border, harmful)
		local count, create = 0, CreateFrame
		_G.CreateFrame = function(...)
			count = count + 1
			return create(...)
		end
		local ok, err = pcall(function()
			local button = CreateFrame("Button", nil, UIParent, "CustomAuraButtonTemplate")
			count = 0
			ns.AuraIcon.Create(button, harmful and "debuffs" or "buffs", false, { harmful = harmful, metricsRegion = auras.frame })
			local cfg = ns.Schema.Resolve(ns.AuraIcon.schema, { border = { border = border } }, ns.Config:GetTheme())
			ns.AuraIcon.Apply(button, cfg, 24, 24, ns.AuraIcon.DispelColors(cfg))
		end)
		_G.CreateFrame = create
		assert(ok, err)
		return count
	end

	-- Before UNIT-62 every button made 5 frames (icon frame, cooldown, cover,
	-- count holder, dispel border), plus the edge overlay for legacy edges.
	it("makes fewer frames per aura button", function()
		assert.equals(3, FramesPerButton("FramesUI", true))
		assert.equals(3, FramesPerButton("FramesUI", false))
		assert.equals(4, FramesPerButton("UnitFrames Pixel", false))
		assert.equals(5, FramesPerButton("UnitFrames Pixel", true))
	end)

	it("toggles the stack count on its font string", function()
		local button = Button("debuffs")
		assert.equals(button.ufCover, button.ufCount:GetParent())
		ns.Config:SetUnitValue("player", "auras.showCount", false)
		assert.is_false(button.ufCount:IsShown())
		ns.Config:SetUnitValue("player", "auras.showCount", true)
		assert.is_true(button.ufCount:IsShown())
	end)

	it("turns off mouse input without tooltips and keeps player buff cancelling", function()
		local buff, debuff = Button("buffs"), Button("debuffs")
		assert.is_true(debuff:IsMouseMotionEnabled())
		ns.Config:SetUnitValue("player", "auras.tooltips", false)
		assert.is_false(debuff:IsMouseEnabled())
		assert.is_false(buff:IsMouseMotionEnabled())
		assert.is_true(buff:IsMouseClickEnabled())
		assert.equals("RightButtonDown", buff.__state.cancelAuraButtons)
		ns.Config:SetUnitValue("player", "auras.tooltips", true)
		assert.is_true(debuff:IsMouseMotionEnabled())
		assert.is_true(debuff:IsMouseClickEnabled())
		assert.is_true(buff:IsMouseMotionEnabled())
	end)

	it("keeps click-through frames click-through when tooltips come back", function()
		local target = ns.Units.frames.target and ns.Units.frames.target.uf:GetPart("auras")
		if not (target and target.spec.clickThrough) then return end
		ns.Config:SetUnitValue("target", "auras.tooltips", false)
		ns.Config:SetUnitValue("target", "auras.tooltips", true)
		local button = target:GetContainer("debuffs"):GetAuraGroupFrame("debuffs", 1)
		assert.is_false(button:IsMouseClickEnabled())
	end)

	it("is a per-frame option, not inherited from the theme", function()
		assert.is_not_nil(ns.Schema.Find(ns.Components.Auras.schema, "tooltips"))
		assert.is_nil(ns.Schema.Find(ns.Schema.Find(ns.Theme.schema, "auras").schema, "tooltips"))
		assert.is_nil(ns.Schema.Find(ns.Components.AuraBar.schema, "tooltips"))
	end)

	for _, border in ipairs({ "UnitFrames Pixel", "FramesUI" }) do
		it("registers no glow pieces while the debuff glow is off (" .. border .. ")", function()
			ns.Config:SetUnitValue("player", "auras", { dispelBorder = true, border = { enabled = true, border = border } })
			local button = Button("debuffs")
			local registered = 0
			for _ in pairs(button.__state.dispelTextures) do registered = registered + 1 end
			assert.equals(#button.ufDispelTextures, registered)
			assert.is_nil(button.ufGlowTextures)
			assert.is_nil(ns.AuraIcon.GetGlow(button))
		end)
	end
end)
