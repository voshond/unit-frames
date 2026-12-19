local Helpers = require("helpers")

-- FUM-27: the developer switch that dresses live aura buttons with FramesUI
-- rail pieces and registers them for the engine's dispel tint.
describe("Dispel tint spike #spike", function()
	local ns, container

	local function Button(index)
		return container:GetAuraGroupFrame("debuffs", index or 1)
	end

	local function Registered(button)
		local list = {}
		for texture, options in pairs(button.__state.dispelTextures) do list[#list + 1] = { texture, options } end
		return list
	end

	local function Dress(pieces)
		ns.Config.db.global.dispelSpike = { pieces = pieces }
		ns.Config:SetUnitValue("player", "auras", {
			dispelBorder = true,
			border = { enabled = true, border = "UnitFrames Pixel", size = 10 },
		})
	end

	before_each(function()
		ns = Helpers.LoadWorkbench()
		container = ns.Units.frames.player.uf:GetPart("auras"):GetContainer("debuffs")
	end)

	it("stays off by default", function()
		assert.is_false(ns.DispelSpike:Enabled())
		Dress(4)
		ns.Config.db.global.dispelSpike = nil
		ns = Helpers.LoadWorkbench()
		container = ns.Units.frames.player.uf:GetPart("auras"):GetContainer("debuffs")
		ns.Config:SetUnitValue("player", "auras.border.size", 12)
		assert.is_nil(ns.DispelSpike.buttons[Button()])
	end)

	for _, pieces in ipairs({ 4, 8 }) do
		it("registers " .. pieces .. " rail pieces and 4 glow pieces in place of the backdrop", function()
			Dress(pieces)
			local button = Button()
			local state = ns.DispelSpike.buttons[button]
			assert.equals("table", type(state))
			local registered = Registered(button)
			assert.equals(pieces + 4, #registered)
			local mine = {}
			for _, texture in ipairs(state.registered) do mine[texture] = true end
			local typedOnly = 0
			for _, entry in ipairs(registered) do
				assert.is_true(mine[entry[1]], "only spike pieces are registered")
				assert.equals(Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset, entry[2].style)
				if not entry[2].showWithoutDispelType then typedOnly = typedOnly + 1 end
			end
			assert.equals(4, typedOnly, "the glow lights typed debuffs only")
			assert.equals(button.ufIconFrame, state.corners[1]:GetParent())
			assert.is_true(tostring(state.corners[1]:GetTexture()):find("FramesUI\\Art\\Rails", 1, true) ~= nil)
		end)
	end

	it("keeps its registration when nothing changed", function()
		Dress(4)
		local button = Button()
		local first = ns.DispelSpike.buttons[button].registered
		ns.Config:SetUnitValue("player", "auras.showCount", false)
		assert.equals(first, ns.DispelSpike.buttons[button].registered)
	end)

	it("reports its answers as text", function()
		Dress(8)
		ns.DispelSpike:Command("hide")
		ns.DispelSpike:Command("report")
		local text = ns.Config.db.global.perfText["dispel tint spike"]
		assert.equals("table", type(text))
		local joined = table.concat(text.lines, "\n")
		for _, question in ipairs({ "Q1", "Q2", "Q3", "Q4", "Q5", "Q6" }) do
			assert.is_true(joined:find(question, 1, true) ~= nil, question)
		end
		assert.is_true(joined:find("bench 8 pieces", 1, true) ~= nil, joined)
		assert.equals(12, #Registered(Button()), "the bench registers the live pieces again")
	end)

	-- In the client, tainted code may not call methods on aura buttons in combat.
	it("reports forbidden aura buttons instead of failing", function()
		Dress(4)
		for button in pairs(ns.DispelSpike.buttons) do
			button.IsVisible = function() error("Attempt to access forbidden object from code tainted by an AddOn") end
		end
		ns.DispelSpike:SampleCombat()
		ns.DispelSpike:Command("report")
		local joined = table.concat(ns.Config.db.global.perfText["dispel tint spike"].lines, "\n")
		assert.is_true(joined:find("IsVisible outcomes: forbidden=", 1, true) ~= nil, joined)
		assert.is_true(joined:find("Q6", 1, true) ~= nil, joined)
	end)
end)
