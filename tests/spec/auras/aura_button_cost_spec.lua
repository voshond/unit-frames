local Helpers = require("helpers")

-- UNIT-62: per-button aura cost on every unit.
describe("Aura button cost #perf", function()
	local ns, auras

	local function Button(kind, index)
		return auras:GetContainer(auras:GroupHost(kind)):GetAuraGroupFrame(kind, index or 1)
	end

	-- Groups wait for the unit's first aura (UNIT-84): give the player one
	-- of each kind.
	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Helpers.LoadAuraButtons()
		auras = ns.Units.frames.player.uf:GetPart("auras")
		Helpers.Mock.State.AddAura("player", { name = "Renew", spellId = 139, sourceUnit = "player" })
		Helpers.Mock.State.AddAura("player", { name = "Hex", spellId = 1, isHarmful = true, dispelName = "Curse" })
		auras:SetUnit("player")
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

	-- UNIT-84: groups (ten buttons each, styled and tinted) wait for the
	-- unit's first matching aura.
	describe("lazy groups", function()
		local Mock = Helpers.Mock
		local added

		before_each(function()
			ns = Helpers.LoadAddon(true, true)
			Helpers.LoadAuraButtons()
			auras = ns.Units.frames.player.uf:GetPart("auras")
			added = {}
			local add = ns.Components.Auras.AddGroup
			ns.Components.Auras.AddGroup = function(self, containerKind, kind)
				-- The client locks a button after initializeFrame, wowmock before it
				-- (UNIT-92): open while the group is made, locked again right after.
				local secret = Mock.aurasSecret
				Mock.aurasSecret = false
				local now = add(self, containerKind, kind)
				Mock.aurasSecret = secret
				if now then added[#added + 1] = containerKind .. ":" .. kind end
				return now
			end
			auras:SetUnit("player")
		end)

		local function Registered(button)
			local count = 0
			for _ in pairs(button.__state.dispelTextures) do count = count + 1 end
			return count
		end

		it("makes empty containers and no button for a unit without auras", function()
			assert.is_not_nil(auras:GetContainer("buffs"))
			assert.same({}, auras:ContainerGroups("buffs"))
			ns.Config:SetUnitValue("player", "auras.durationSize", 14)
			assert.same({}, added)
			assert.equals("player", auras.watchedUnit)
		end)

		for _, border in ipairs({ "UnitFrames Pixel", "FramesUI" }) do
			it("adds only the needed group on the first aura, styled and tinted (" .. border .. ")", function()
				ns.Config:SetUnitValue("player", "auras", { dispelBorder = true, border = { enabled = true, border = border } })
				Mock.State.AddAura("player", { name = "Shadow Word: Pain", spellId = 589, isHarmful = true, dispelName = "Magic" })
				assert.same({ "buffs:debuffs" }, added, "debuffs share the buffs' side")
				local container = auras:GetContainer("buffs")
				assert.is_true(container:IsEnabled())
				local button = container:GetAuraGroupFrame("debuffs", 1)
				assert.equals(auras.styleToken, button.ufStyleToken)
				assert.is_true(button:HasAuraInstance())
				assert.is_true(Registered(button) > 0)
				assert.equals("player", auras.watchedUnit, "still waiting for a buff")
				Mock.State.AddAura("player", { name = "Renew", spellId = 139, sourceUnit = "player" })
				assert.same({ "buffs:debuffs", "buffs:buffs" }, added)
				assert.is_nil(auras.watchedUnit)
			end)
		end

		it("styles and tints a debuff that first appears in combat", function()
			Mock.State.SetCombat(true)
			Mock.State.AddAura("player", { name = "Curse of Agony", spellId = 980, isHarmful = true, dispelName = "Curse" })
			local button = auras:GetContainer("buffs"):GetAuraGroupFrame("debuffs", 1)
			assert.equals(auras.styleToken, button.ufStyleToken)
			assert.is_true(Registered(button) > 0)
			-- Styled as made: the restyle queued by the combat apply has nothing to do.
			local restyled = 0
			local style = auras.StyleButton
			auras.StyleButton = function(...)
				restyled = restyled + 1
				return style(...)
			end
			Mock.State.SetCombat(false)
			assert.equals(0, restyled)
		end)

		-- The client raises an error on an aura question while auras are secret.
		it("makes the groups without asking while auras are secret", function()
			Mock.aurasSecret, Mock.inCombat = true, true
			assert.has_no_error(function() auras:SetUnit("player") end)
			assert.same({ "buffs:buffs", "buffs:debuffs" }, added)
			assert.is_nil(auras.watchedUnit)
			Mock.aurasSecret, Mock.inCombat = false, false
		end)

		it("makes them for a unit that alone is closed to addons", function()
			local probe = C_UnitAuras.GetAuraDataByIndex
			C_UnitAuras.GetAuraDataByIndex = function() error("Auras cannot be accessed when secret") end
			assert.has_no_error(function() auras:SetUnit("player") end)
			C_UnitAuras.GetAuraDataByIndex = probe
			assert.same({ "buffs:buffs", "buffs:debuffs" }, added)
		end)

		it("spreads the groups of aura events in a fight over frames", function()
			local Auras = ns.Components.Auras
			local waiting = {}
			for index, unit in ipairs({ "player", "target", "focus" }) do
				ns.Config:SetUnitValue(unit, "auras.enabled", true)
				waiting[index] = ns.Units.frames[unit].uf:GetPart("auras")
				waiting[index]:SetUnit("player")
				assert.equals("player", waiting[index].watchedUnit)
			end
			added = {}
			local function Waiting()
				local count = 0
				for _, part in ipairs(waiting) do if part.watchedUnit then count = count + 1 end end
				return count
			end
			Mock.aurasSecret, Mock.inCombat = true, true
			assert.has_no_error(function() Mock.FireEvent("UNIT_AURA", "player") end)
			assert.equals(3, Waiting(), "nothing in the event itself")
			Auras.grower:RunScript("OnUpdate", 0.016)
			assert.equals(1, Waiting())
			Auras.grower:RunScript("OnUpdate", 0.016)
			assert.equals(0, Waiting())
			assert.is_false(Auras.grower:IsShown())
			assert.equals(6, #added)
			Mock.aurasSecret, Mock.inCombat = false, false
		end)

		it("probes with the group's filter and skips disabled groups", function()
			ns.Config:SetUnitValue("player", "auras.buffs.filter", "HELPFUL|PLAYER")
			ns.Config:SetUnitValue("player", "auras.debuffs.enabled", false)
			Mock.State.AddAura("player", { name = "Fortitude", spellId = 1243, sourceUnit = "party1" })
			Mock.State.AddAura("player", { name = "Hex", spellId = 1, isHarmful = true })
			assert.same({}, added)
			Mock.State.AddAura("player", { name = "Renew", spellId = 139, sourceUnit = "player" })
			assert.same({ "buffs:buffs" }, added)
			assert.is_nil(auras.watchedUnit)
		end)

		it("adds a group to its own container when the sides differ", function()
			ns.Config:SetUnitValue("player", "auras.debuffs.position", "left")
			Mock.State.AddAura("player", { name = "Hex", spellId = 1, isHarmful = true })
			assert.same({ "debuffs:debuffs" }, added)
			assert.same({}, auras:ContainerGroups("buffs"))
		end)

		it("makes the containers of a unit first given in combat once combat ends", function()
			local target = ns.Units.frames.target.uf:GetPart("auras")
			ns.Config:SetUnitValue("target", "auras.enabled", true)
			Mock.State.SetCombat(true)
			target:SetUnit("player")
			local host = target:GroupHost("debuffs")
			assert.is_nil(target:GetContainer(host))
			assert.is_true(ns.AfterCombat:IsQueued(target, "create"))
			Mock.State.AddAura("player", { name = "Hex", spellId = 1, isHarmful = true })
			assert.is_nil(target:GetContainer(host))
			Mock.State.SetCombat(false)
			assert.is_true(target:GetContainer(host):GetAuraGroupFrame("debuffs", 1):HasAuraInstance())
		end)

		it("stops waiting when released", function()
			assert.equals("player", auras.watchedUnit)
			auras:Release()
			assert.is_nil(auras.watchedUnit)
			Mock.State.AddAura("player", { name = "Hex", spellId = 1, isHarmful = true })
			assert.same({}, added)
		end)
	end)

	-- UNIT-84: the startup report's aura counters without auras: solo (the
	-- party header only, UNIT-83) and in a raid with all nine headers built.
	local function AssertNoGroupButtons(UF, CG)
		CG:Refresh()
		for _, unit in ipairs(UF.Units.order) do UF.Units:Refresh(unit) end
		-- Native slots (category auras, indicators) keep their one button each:
		-- no part's group button exists, none is styled, and only the member
		-- cells' dispel glow, on by default, holds a tinted one.
		local groupButtons, styled, tinted = 0, 0, 0
		for _, object in ipairs(Helpers.Mock.objects) do
			local state = rawget(object, "__state")
			if state and state.dispelTextures then
				if object.ufKind == "buffs" or object.ufKind == "debuffs" then groupButtons = groupButtons + 1 end
				if object.ufStyleToken then styled = styled + 1 end
				tinted = tinted + (next(state.dispelTextures) and 1 or 0)
			end
		end
		assert.equals(0, groupButtons)
		assert.equals(0, styled)
		assert.equals(5 * #UF.oUF.headers, tinted)
	end

	it("creates no aura button at a solo startup without auras #clickgrid", function()
		local UF, CG = Helpers.LoadClickGrid()
		assert.equals(1, #UF.oUF.headers)
		AssertNoGroupButtons(UF, CG)
	end)

	it("creates no aura button for raid members without auras #clickgrid", function()
		local UF, CG = Helpers.LoadClickGrid()
		Helpers.JoinRaid({ 1, 1, 2 })
		assert.equals(9, #UF.oUF.headers)
		AssertNoGroupButtons(UF, CG)
	end)

	it("makes no native container for a sample preview", function()
		local preview = ns.Units:CreateFrame("player", CreateFrame("Frame"))
		ns.Units:ShowSample(preview, ns.Units.SAMPLE)
		local sample = preview:GetPart("auras")
		assert.is_true(sample.previewContainers.buffs:IsShown())
		assert.is_nil(sample:GetContainer("buffs"))
		assert.is_nil(sample:GetContainer("debuffs"))
		preview:Release()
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
