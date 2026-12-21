local Helpers = require("helpers")

-- These specs style live buttons the mock has no auras for (UNIT-84).
before_each(function() Helpers.UseEagerAuras(true) end)
after_each(function() Helpers.UseEagerAuras(false) end)

local MAGIC = { 0.21, 0.32, 0.43, 0.54 }

local function Halo(button) return _G.UnitFrames.AuraIcon.GetGlowHolder(button, "halo") end
local function Proc(button) return _G.UnitFrames.AuraIcon.GetGlowHolder(button, "proc") end

-- Registered options of the holder's textures (default: the halo), and the count of others.
local function Registered(button, holder)
	holder = holder or Halo(button)
	local glow, other = {}, 0
	local textures = {}
	for _, texture in ipairs(holder and holder.textures or {}) do textures[texture] = true end
	for texture, options in pairs(button.__state.dispelTextures) do
		if textures[texture] then glow[#glow + 1] = options else other = other + 1 end
	end
	return glow, other
end

local function AddCalls(button)
	local count = 0
	local add = button.AddDispelTypeTexture
	button.AddDispelTypeTexture = function(...)
		count = count + 1
		return add(...)
	end
	return function() return count end
end

describe("Native debuff glow #glow", function()
	local ns, auras, container

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		ns.Config:SetUnitValue("player", "auras", {
			dispelBorder = true,
			dispelColors = { Magic = MAGIC },
			border = { enabled = true, border = "UnitFrames Pixel" },
		})
		auras = ns.Units.frames.player.uf:GetPart("auras")
		container = auras:GetContainer("debuffs")
	end)

	local function Button(index)
		return container:GetAuraGroupFrame("debuffs", index or 1)
	end

	it("stays off by default and registers nothing", function()
		local button = Button()
		local glow, other = Registered(button)
		assert.equals(0, #glow)
		assert.equals(8, other)
		assert.is_nil(Halo(button), "no glow art is allocated until enabled")
		assert.is_nil(Proc(button))
	end)

	it("registers FramesUI glow pieces with the shared dispel curve, typed debuffs only", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		local button = Button()
		local glow = Registered(button)
		assert.is_true(#glow >= 4, "a compact glow's corners, and edges past two cells")
		assert.equals(#Halo(button).textures, #glow)
		local curve = ns.AuraIcon.DispelCurve(auras.dispelColors)
		for _, options in ipairs(glow) do
			assert.equals(Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset, options.style)
			assert.is_true(options.showWhenHarmful)
			assert.is_false(options.showWhenHelpful)
			assert.is_false(options.showWithoutDispelType)
			assert.equals(curve, options.customDispelColorCurve)
		end
		-- FramesUI's glow art in the legacy border style; the compact border's lines stay hidden.
		for _, texture in ipairs(Halo(button).textures) do
			assert.is_not_nil(tostring(texture:GetTexture()):find("FramesUI", 1, true))
			assert.equals("ADD", texture.__state.blendMode)
		end
		for _, line in ipairs((Halo(button).compact:GetTextures())) do assert.is_false(line:IsShown()) end
		assert.is_true(Halo(button):IsShown())
		assert.is_nil(Halo(auras:GetContainer("buffs"):GetAuraGroupFrame("buffs", 1)))

		button:MockUpdateDispelTextures("Magic")
		for _, texture in ipairs(Halo(button).textures) do
			assert.is_true(texture:IsShown())
			assert.same(MAGIC, texture.__state.vertexColor)
		end
		button:MockUpdateDispelTextures("None")
		for _, texture in ipairs(Halo(button).textures) do assert.is_false(texture:IsShown()) end
		for _, texture in ipairs(button.ufDispelTextures) do assert.is_true(texture:IsShown()) end
	end)

	it("clears and retints the same native slot in mock combat without restyling", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		local button = Button()
		local halo = Halo(button).textures[1]
		local adds = AddCalls(button)
		Helpers.Mock.inCombat = true
		button:MockUpdateDispelTextures("Poison")
		assert.is_true(halo:IsShown())
		assert.same({ auras.dispelColors.Poison:GetRGBA() }, halo.__state.vertexColor)
		button:MockUpdateDispelTextures("None")
		assert.is_false(halo:IsShown())
		button:MockUpdateDispelTextures("Magic")
		assert.is_true(halo:IsShown())
		assert.same(MAGIC, halo.__state.vertexColor)
		assert.equals(0, adds())
		Helpers.Mock.inCombat = false
	end)

	it("keeps the legacy halo at opacity 0.3 through the engine's tint (one alpha per texture)", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow", { enabled = true, opacity = 0.3 })
		local button = Button()
		local textures = Halo(button).textures
		Helpers.OneAlpha(textures)
		button:MockUpdateDispelTextures("Magic")
		for _, texture in ipairs(textures) do
			assert.is_true(math.abs(Helpers.DrawnAlpha(texture) - 0.3 * MAGIC[4]) < 1e-6)
		end
	end)

	it("keeps registrations through geometry restyles and renews them for colours and toggles", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		local button = Button()
		local adds = AddCalls(button)
		ns.Config:SetUnitValue("player", "auras.dispelGlow.opacity", 0.5)
		assert.equals(0, adds())
		for _, texture in ipairs(Halo(button).textures) do assert.equals(0.5, Helpers.DrawnAlpha(texture)) end
		local count = #Halo(button).textures

		ns.Config:SetUnitValue("player", "auras.dispelColors.Magic", { 1, 0, 1, 1 })
		assert.equals(count, #Registered(button))
		assert.is_true(adds() >= 1)

		-- Any toggle order, including with the border off.
		for _, path in ipairs({ "auras.dispelBorder", "auras.border.enabled" }) do
			ns.Config:SetUnitValue("player", path, false)
			assert.equals(count, #Registered(button), path)
		end
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", false)
		assert.same({}, button.__state.dispelTextures)
		assert.is_false(Halo(button):IsShown())
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		assert.equals(count, #Registered(button))
		assert.is_true(Halo(button):IsShown())
	end)

	it("sizes the compact glow to the icon artwork and swaps its registration on a new size", function()
		ns.Config:SetUnitValue("player", "auras.debuffs.size", 20)
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		local button = Button()
		local holder = Halo(button)
		local pad = select(4, holder:GetPoint(1))
		assert.equals(20 - 2 * pad, holder.compact.opts.width)
		assert.equals(20 - 2 * pad, holder.compact.opts.height)
		local old = holder.textures
		ns.Config:SetUnitValue("player", "auras.debuffs.size", 30)
		assert.is_true(holder.textures ~= old)
		assert.equals(#holder.textures, #Registered(button))
		for _, texture in ipairs(old) do
			assert.is_nil(button.__state.dispelTextures[texture])
			assert.is_false(texture:IsShown())
		end
	end)

	it("uses the compact border's glow pieces in the FramesUI border style", function()
		ns.Config:SetUnitValue("player", "auras.border.border", ns.UI.BORDER)
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		local button = Button()
		local glow = ns.AuraIcon.GetGlow(button)
		assert.is_true(#glow.textures >= 4)
		assert.is_true(Halo(button) == nil or not Halo(button):IsShown())
		for _, texture in ipairs(glow.textures) do
			assert.is_not_nil(tostring(texture:GetTexture()):find("FramesUI", 1, true))
			assert.is_not_nil(button.__state.dispelTextures[texture])
		end
	end)

	it("starts the halo at the icon artwork's edge, under the border, in any border order", function()
		ns.Config:SetUnitValue("player", "auras.debuffs.size", 20)
		ns.Config:SetUnitValue("player", "auras.border.padding", 3)
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		local button = Button()
		local holder = Halo(button)
		assert.same({ "TOPLEFT", button.ufIconFrame, "TOPLEFT", 3, -3 }, { holder:GetPoint(1) })
		assert.same({ "BOTTOMRIGHT", button.ufIconFrame, "BOTTOMRIGHT", -3, 3 }, { holder:GetPoint(2) })
		assert.same({ button.ufIcon:GetPoint(1) }, { holder:GetPoint(1) }, "the same edge as the artwork")
		ns.Config:SetUnitValue("player", "auras.border.enabled", false)
		assert.same({ "TOPLEFT", button.ufIconFrame, "TOPLEFT", 0, 0 }, { holder:GetPoint(1) })
		ns.Config:SetUnitValue("player", "auras.border.enabled", true)
		assert.same({ "TOPLEFT", button.ufIconFrame, "TOPLEFT", 3, -3 }, { holder:GetPoint(1) })
	end)

	it("matches sample glow to the live type colour and leaves untyped samples unlit", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", true)
		auras:ShowSample({ debuffs = { { icon = "sample", dispelName = "Magic" }, { icon = "sample" } } })
		local typed, untyped = auras.previewContainers.debuffs.ufElements[1], auras.previewContainers.debuffs.ufElements[2]
		assert.is_true(Halo(typed):IsShown())
		for index, texture in ipairs(Halo(typed).textures) do
			assert.is_true(texture:IsShown())
			assert.same(MAGIC, texture.__state.vertexColor)
			assert.equals(Halo(Button()).textures[index]:GetTexture(), texture:GetTexture())
		end
		for _, texture in ipairs(Halo(untyped).textures) do assert.is_false(texture:IsShown()) end
		ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", false)
		assert.is_false(Halo(typed):IsShown())
	end)

	it("draws Blizzard's desaturated proc flipbooks for the proc style and moves the registration", function()
		ns.Config:SetUnitValue("player", "auras.debuffs.size", 30)
		ns.Config:SetUnitValue("player", "auras.dispelGlow", { enabled = true, style = "proc", opacity = 0.8 })
		local button = Button()
		local proc = Proc(button)
		assert.is_nil(Halo(button))
		assert.is_true(proc:IsShown())
		assert.equals("UI-HUD-ActionBar-Proc-Start-Flipbook", proc.Start.__state.atlas)
		assert.equals("UI-HUD-ActionBar-Proc-Loop-Flipbook", proc.Loop.__state.atlas)
		assert.equals(42, proc:GetWidth())
		assert.equals(100, proc.Start:GetWidth())
		assert.equals(0.8, proc:GetAlpha())
		for _, texture in ipairs(proc.textures) do assert.is_true(texture.__state.desaturated) end
		local glow, other = Registered(button, proc)
		assert.equals(2, #glow)
		assert.equals(8, other)
		for _, options in ipairs(glow) do
			assert.equals(Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset, options.style)
			assert.is_false(options.showWithoutDispelType)
		end
		button:MockUpdateDispelTextures("Magic")
		for _, texture in ipairs(proc.textures) do assert.same(MAGIC, texture.__state.vertexColor) end

		ns.Config:SetUnitValue("player", "auras.dispelGlow.style", "halo")
		assert.is_false(proc:IsShown())
		assert.equals(0, #Registered(button, proc))
		assert.equals(#Halo(button).textures, #Registered(button))
		ns.Config:SetUnitValue("player", "auras.dispelGlow.style", "proc")
		assert.equals(proc, Proc(button))
		assert.equals(2, #Registered(button, proc))
		assert.equals(0, #Registered(button))
	end)

	it("plays the proc burst on show, then loops, and stops when hidden", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow", { enabled = true, style = "proc" })
		local proc = Proc(Button())
		proc:RunScript("OnShow")
		assert.is_true(proc.StartAnim:IsPlaying())
		assert.is_false(proc.LoopAnim:IsPlaying())
		assert.equals(1, proc.Start:GetAlpha())
		assert.equals(0, proc.Loop:GetAlpha())
		proc.StartAnim:RunScript("OnFinished")
		assert.equals(0, proc.Start:GetAlpha())
		assert.equals(1, proc.Loop:GetAlpha())
		assert.is_true(proc.LoopAnim:IsPlaying())
		proc:RunScript("OnHide")
		assert.is_false(proc.StartAnim:IsPlaying())
		assert.is_false(proc.LoopAnim:IsPlaying())
	end)

	it("hides the glow size, which no aura glow style takes", function()
		local schema = ns.Schema.Find(ns.AuraIcon.schema, "dispelGlow").schema
		assert.is_nil(ns.Schema.Find(schema, "additive"), "the black-backed art only works additively")
		local option = ns.Schema.Find(schema, "size")
		assert.is_true(option.hidden({ style = "proc" }))
		assert.is_true(option.hidden({ style = "halo" }), "the halo's reach is the FramesUI art's")
		assert.is_nil(ns.Schema.Find(schema, "offset"), "the halo always stays outside the icon")
		assert.is_nil(ns.Schema.Find(ns.Glow.schema, "size").hidden, "the shared halo schema stays unchanged")
		assert.is_nil(ns.Schema.Find(schema, "corners"), "only glows under a frame have corner shapes")
	end)

	it("matches proc samples to the live type colour", function()
		ns.Config:SetUnitValue("player", "auras.dispelGlow", { enabled = true, style = "proc" })
		auras:ShowSample({ debuffs = { { icon = "sample", dispelName = "Magic" }, { icon = "sample" } } })
		local typed, untyped = auras.previewContainers.debuffs.ufElements[1], auras.previewContainers.debuffs.ufElements[2]
		assert.is_true(Proc(typed):IsShown())
		for _, texture in ipairs(Proc(typed).textures) do
			assert.is_true(texture:IsShown())
			assert.same(MAGIC, texture.__state.vertexColor)
		end
		for _, texture in ipairs(Proc(untyped).textures) do assert.is_false(texture:IsShown()) end
	end)

	-- FUM-41: in the FramesUI style the halo is the compact border's glow pieces.
	describe("in the FramesUI style", function()
		local function Glows(button) return ns.AuraIcon.GetGlow(button).textures end

		local function Options(button, textures)
			local list = {}
			for _, texture in ipairs(textures) do list[#list + 1] = button.__state.dispelTextures[texture] end
			return list
		end

		before_each(function()
			ns.Config:SetUnitValue("player", "auras.border.border", "FramesUI")
			ns.Config:SetUnitValue("player", "auras.dispelGlow", { enabled = true, style = "halo", opacity = 0.6 })
		end)

		it("registers the compact glow pieces for typed debuffs only, with no holder frame", function()
			local button = Button()
			assert.is_nil(Halo(button))
			local glows = Glows(button)
			assert.equals(#button.ufDispelTextures, #glows)
			assert.same(glows, button.ufGlowTextures)
			for _, options in ipairs(Options(button, glows)) do
				assert.equals(Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset, options.style)
				assert.is_false(options.showWithoutDispelType)
			end
			for _, options in ipairs(Options(button, button.ufDispelTextures)) do assert.is_true(options.showWithoutDispelType) end
			for _, texture in ipairs(glows) do
				assert.equals(button.ufCover, texture:GetParent())
				assert.equals("ADD", texture:GetBlendMode())
				-- No holder: the opacity rides in the registered curve's alpha.
				assert.equals(1, texture:GetAlpha())
			end
			for _, options in ipairs(Options(button, glows)) do
				assert.equals(ns.AuraIcon.DispelCurve(auras.dispelColors, 0.6), options.customDispelColorCurve)
			end
		end)

		it("keeps opacity 0.3 through the engine's tint (one alpha per texture)", function()
			ns.Config:SetUnitValue("player", "auras.dispelGlow.opacity", 0.3)
			local button = Button()
			local glows = Glows(button)
			Helpers.OneAlpha(glows)
			button:MockUpdateDispelTextures("Magic")
			for _, texture in ipairs(glows) do
				assert.is_true(math.abs(Helpers.DrawnAlpha(texture) - 0.3 * MAGIC[4]) < 1e-6)
			end
		end)

		it("renews the glow registration for an opacity change and drops it when turned off", function()
			local button = Button()
			local glows, calls = Glows(button), AddCalls(button)
			ns.Config:SetUnitValue("player", "auras.dispelGlow.opacity", 0.9)
			assert.equals(#glows, calls())
			for _, options in ipairs(Options(button, glows)) do
				assert.equals(ns.AuraIcon.DispelCurve(auras.dispelColors, 0.9), options.customDispelColorCurve)
			end
			ns.Config:SetUnitValue("player", "auras.dispelGlow.enabled", false)
			assert.is_nil(ns.AuraIcon.GetGlow(button))
			assert.is_nil(button.ufGlowTextures)
			for _, texture in ipairs(glows) do
				assert.is_nil(button.__state.dispelTextures[texture])
				assert.is_false(texture:IsShown())
			end
		end)

		it("leaves untyped samples unlit", function()
			auras:ShowSample({ debuffs = { { icon = "sample", dispelName = "Magic" }, { icon = "sample" } } })
			local typed, untyped = auras.previewContainers.debuffs.ufElements[1], auras.previewContainers.debuffs.ufElements[2]
			assert.is_nil(Halo(typed))
			for _, texture in ipairs(Glows(typed)) do
				assert.is_true(texture:IsShown())
				-- The sample carries the halo's opacity (0.6) in its colour, as the curve does.
				local color = texture.__state.vertexColor
				assert.same({ MAGIC[1], MAGIC[2], MAGIC[3] }, { color[1], color[2], color[3] })
				assert.is_true(math.abs(color[4] - MAGIC[4] * 0.6) < 1e-6)
			end
			for _, texture in ipairs(Glows(untyped)) do assert.is_false(texture:IsShown()) end
		end)

		it("keeps the proc style on its holder", function()
			ns.Config:SetUnitValue("player", "auras.dispelGlow.style", "proc")
			local button = Button()
			local proc = Proc(button)
			assert.is_true(proc:IsShown())
			assert.equals(2, #Registered(button, proc))
			assert.is_nil(button.ufGlowTextures)
			assert.equals(proc, ns.AuraIcon.GetGlow(button))
		end)
	end)
end)
