local Helpers = require("helpers")

-- These specs style live buttons the mock has no auras for (UNIT-84).
before_each(function() Helpers.UseEagerAuras(true) end)
after_each(function() Helpers.UseEagerAuras(false) end)

-- FUM-40: in the FramesUI border style an aura icon's edge is one FramesUI
-- compact border on ufCover, with no second backdrop.
describe("Aura icon compact border #framesui", function()
	local ns, auras

	local function Button(kind, index)
		return auras:GetContainer(kind):GetAuraGroupFrame(kind, index or 1)
	end

	local function Registered(button)
		local list = {}
		for texture in pairs(button.__state.dispelTextures) do list[#list + 1] = texture end
		return list
	end

	-- Counts engine registrations on every owned debuff button.
	local function CountRegistrations()
		local count = { n = 0 }
		local container = auras:GetContainer("debuffs")
		for index = 1, container:GetAuraGroupFrameCount("debuffs") do
			local button = Button("debuffs", index)
			local add = button.AddDispelTypeTexture
			button.AddDispelTypeTexture = function(...)
				count.n = count.n + 1
				return add(...)
			end
		end
		return count
	end

	local function Cell()
		local cfg = auras:GetArtworkConfig().border
		return (ns.Components.Border.Metrics(auras.frame, cfg))
	end

	local function Style(values)
		ns.Config:SetUnitValue("player", "auras", values)
	end

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		auras = ns.Units.frames.player.uf:GetPart("auras")
		Style({ dispelBorder = true, border = { enabled = true, border = "FramesUI", size = 8, color = { 0.2, 0.4, 0.6, 1 } } })
	end)

	it("draws no second backdrop and no LSM edge", function()
		local button = Button("debuffs")
		assert.is_nil(button.ufBorder)
		local info = button.ufIconFrame.backdropInfo
		assert.is_true(info == nil or info.edgeFile == nil)
		local cfg = auras:GetArtworkConfig().border
		assert.is_nil(ns.Components.Backdrop.Info(cfg))
	end)

	it("never makes the second backdrop for an icon drawn in the FramesUI style", function()
		local sample = CreateFrame("Button")
		ns.AuraIcon.Create(sample, "debuffs", true, { harmful = true, metricsRegion = auras.frame })
		local cfg = ns.Schema.Resolve(ns.AuraIcon.schema, { border = { border = "FramesUI" } }, ns.Config:GetTheme())
		local palette = ns.AuraIcon.DispelColors(cfg)
		ns.AuraIcon.Apply(sample, cfg, 24, 24, palette)
		ns.AuraIcon.DrawSample(sample, { icon = "sample", dispelName = "Magic" }, palette)
		assert.is_nil(sample.ufBorder)
		local magic = { palette.Magic:GetRGBA() }
		assert.is_true(#sample.ufDispelTextures == 4 or #sample.ufDispelTextures == 8)
		for _, texture in ipairs(sample.ufDispelTextures) do assert.same(magic, texture.__state.vertexColor) end
	end)

	it("registers the 4 corner pieces of a small debuff icon on ufCover", function()
		ns.Config:SetUnitValue("player", "auras.debuffs.size", math.floor(2 * Cell()))
		local button = Button("debuffs")
		assert.equals(4, #button.ufDispelTextures)
		assert.equals(4, #Registered(button))
		for _, texture in ipairs(button.ufDispelTextures) do
			assert.equals(button.ufCover, texture:GetParent())
			assert.is_not_nil(tostring(texture:GetTexture()):find("Rails", 1, true))
			local options = button.__state.dispelTextures[texture]
			assert.equals(Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset, options.style)
		end
	end)

	it("adds the four edges above two border cells", function()
		ns.Config:SetUnitValue("player", "auras.debuffs.size", math.ceil(2 * Cell()) + 4)
		local button = Button("debuffs")
		assert.equals(8, #button.ufDispelTextures)
		assert.equals(8, #Registered(button))
	end)

	it("does not register again when an apply changes nothing the border draws from", function()
		local count = CountRegistrations()
		ns.Config:SetUnitValue("player", "auras.durationSize", 14)
		ns.Config:SetUnitValue("player", "auras.border.color", { 1, 0, 0, 1 })
		assert.equals(0, count.n)
		ns.Config:SetUnitValue("player", "auras.debuffs.size", 40)
		assert.is_true(count.n > 0)
	end)

	it("colours buff pieces with the border colour and registers none", function()
		local button = Button("buffs")
		assert.same({}, button.ufDispelTextures)
		assert.same({}, button.__state.dispelTextures)
		local pieces = 0
		for _, region in ipairs({ button.ufCover:GetRegions() }) do
			if region.GetTexture and tostring(region:GetTexture()):find("Rails", 1, true) and region:IsShown() then
				pieces = pieces + 1
				assert.same({ 0.2, 0.4, 0.6, 1 }, region.__state.vertexColor)
			end
		end
		assert.is_true(pieces == 4 or pieces == 8)
	end)

	it("hides the compact pieces and uses the legacy border after a style change", function()
		local button = Button("debuffs")
		local pieces = button.ufDispelTextures
		ns.Config:SetUnitValue("player", "auras.border.border", "UnitFrames Pixel")
		for _, texture in ipairs(pieces) do assert.is_false(texture:IsShown()) end
		assert.is_true(button.ufBorder:IsShown())
		assert.equals(8, #Registered(button))
		ns.Config:SetUnitValue("player", "auras.border.border", "FramesUI")
		assert.is_false(button.ufBorder:IsShown())
		assert.same(pieces, button.ufDispelTextures)
		for _, texture in ipairs(pieces) do assert.is_true(texture:IsShown()) end
	end)

	it("hides every piece when the icon frame is off", function()
		local button = Button("debuffs")
		local pieces = button.ufDispelTextures
		ns.Config:SetUnitValue("player", "auras.border.enabled", false)
		assert.same({}, button.__state.dispelTextures)
		for _, texture in ipairs(pieces) do assert.is_false(texture:IsShown()) end
	end)

	-- UNIT-64: a scale change re-measures the cell without an aura restyle.
	describe("after a UI scale change", function()
		local Mock = Helpers.Mock

		-- 1440 lines snap the 8 unit border to 14 pixels (7.5 units), 1080 to 14 pixels (10 units).
		local function Rescale()
			_G.GetPhysicalScreenSize = function() return 2560, 1440 end
			Mock.FireEvent("UI_SCALE_CHANGED")
		end

		after_each(function()
			_G.GetPhysicalScreenSize = function() return 1920, 1080 end
			Mock.inCombat = false
		end)

		it("re-measures the border without restyling the buttons", function()
			local button = Button("debuffs")
			local before, cell = button.ufDispelTextures, Cell()
			local styled = 0
			local style = auras.StyleButton
			auras.StyleButton = function(...)
				styled = styled + 1
				return style(...)
			end
			Rescale()
			assert.equals(0, styled)
			assert.is_true(Cell() ~= cell)
			assert.is_true(before ~= button.ufDispelTextures)
			assert.equals(#button.ufDispelTextures, #Registered(button))
			for _, texture in ipairs(before) do
				assert.is_nil(button.__state.dispelTextures[texture])
				assert.is_false(texture:IsShown())
			end
		end)

		it("waits for the end of combat", function()
			local button = Button("debuffs")
			local before = button.ufDispelTextures
			Mock.inCombat = true
			Rescale()
			assert.equals(before, button.ufDispelTextures)
			Mock.inCombat = false
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			assert.is_true(before ~= button.ufDispelTextures)
			assert.equals(#button.ufDispelTextures, #Registered(button))
		end)
	end)
end)
