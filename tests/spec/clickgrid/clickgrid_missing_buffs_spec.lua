local Helpers = require("helpers")
local State = require("wowmock.state")
local Mock = Helpers.Mock

local FORTITUDE, FORTITUDE_2, PRAYER, SPIRIT, PRAYER_SPIRIT = 1243, 1244, 21562, 14752, 27681
local MIGHT, WISDOM, KINGS, GREATER_MIGHT = 19740, 19742, 20217, 25782
local INTELLECT, SHOUT = 1459, 6673

-- The mock names every spell after its ID.
local function Name(id) return "Spell " .. id end

describe("ClickGrid missing raid buffs #buffs", function()
	local CG, api

	local function Load(class, known, members)
		local _
		_, CG = Helpers.LoadClickGrid()
		api = Helpers.InstallRaidBuffs(CG, class, known, members)
	end

	local function Enable(settings)
		for key, value in pairs(settings or {}) do assert.is_true(CG.Config:Set("missingBuffs." .. key, value)) end
		assert.is_true(CG.Config:Set("missingBuffs.enabled", true))
	end

	local function Give(unit, id, duration)
		return State.AddAura(unit, { name = Name(id), spellId = id, duration = duration or 3600 })
	end

	-- Past the shared update after an aura change and one slow tick.
	local function Settle() Mock.Advance(0.7) end

	local function Cell(index)
		return CG.headers.party:GetAttribute("child" .. index).Member
	end

	-- The keys of the buffs whose icons a member's cell shows.
	local function Shown(index)
		local keys = {}
		for _, child in ipairs(Cell(index).uf.children) do
			if child.className == "MissingBuffIcons" then
				for i, icon in ipairs(child.icons) do
					assert.equals(icon.back:IsShown(), icon.art:IsShown())
					if icon.back:IsShown() then keys[#keys + 1] = child.buffs[i].key end
				end
			end
		end
		return keys
	end

	local function Armed()
		local button = CG.BuffButton:GetFrame()
		if button:GetAttribute("type") == nil then
			assert.is_nil(button:GetAttribute("spell"))
			assert.is_nil(button:GetAttribute("unit"))
			return nil
		end
		assert.equals("spell", button:GetAttribute("type"))
		return { button:GetAttribute("spell"), button:GetAttribute("unit") }
	end

	it("is off by default and then builds no button and no icons", function()
		Load("PRIEST", { FORTITUDE }, { "MAGE" })
		CG:Refresh()
		assert.is_nil(CG.BuffButton:GetFrame())
		assert.same({}, Shown(1))
		assert.is_false(CG.Config:Resolved().missingBuffs.enabled)
	end)

	it("builds nothing for a class without raid buffs", function()
		Load("ROGUE", { FORTITUDE, MIGHT }, { "MAGE" })
		Enable()
		assert.is_nil(CG.BuffButton:GetFrame())
		assert.same({}, Shown(1))
	end)

	it("shows an icon for each buff that the player can cast and a member misses", function()
		Load("PRIEST", { FORTITUDE, SPIRIT }, { "MAGE", "DRUID" })
		Give("player", FORTITUDE)
		Give("player", SPIRIT)
		Give("party1", FORTITUDE)
		Enable()
		assert.same({}, Shown(1))
		assert.same({ "spirit" }, Shown(2))
		assert.same({ "fortitude", "spirit" }, Shown(3))
	end)

	it("counts any rank and the group version as the buff", function()
		Load("PRIEST", { FORTITUDE, SPIRIT }, { "MAGE" })
		Give("player", FORTITUDE_2)
		Give("player", PRAYER_SPIRIT)
		Give("party1", PRAYER)
		Give("party1", SPIRIT)
		Enable()
		assert.same({}, Shown(1))
		assert.same({}, Shown(2))
		assert.is_nil(Armed())
	end)

	it("skips spells the player has not learned and follows the spellbook", function()
		Load("PRIEST", { FORTITUDE }, {})
		Enable()
		assert.same({ "fortitude" }, Shown(1))
		api.known[SPIRIT] = true
		Mock.FireEvent("SPELLS_CHANGED")
		assert.same({ "fortitude", "spirit" }, Shown(1))
	end)

	it("casts the next missing buff on the next member, one after the other", function()
		Load("PRIEST", { FORTITUDE, SPIRIT }, { "MAGE" })
		Enable()
		assert.same({ Name(FORTITUDE), "player" }, Armed())
		Give("player", FORTITUDE)
		Settle()
		assert.same({ Name(FORTITUDE), "party1" }, Armed())
		Give("party1", FORTITUDE)
		Settle()
		assert.same({ Name(SPIRIT), "player" }, Armed())
		Give("player", SPIRIT)
		Give("party1", SPIRIT)
		Settle()
		assert.is_nil(Armed())
		assert.is_false(CG.BuffButton:GetFrame():IsShown())
	end)

	it("passes over a member out of range, whose icon stays", function()
		Load("PRIEST", { FORTITUDE }, { "MAGE", "DRUID" })
		Give("player", FORTITUDE)
		api.range.party1 = false
		Enable()
		assert.same({ "fortitude" }, Shown(2))
		assert.same({ Name(FORTITUDE), "party2" }, Armed())
		Give("party2", FORTITUDE)
		Settle()
		assert.is_nil(Armed())
		api.range.party1 = true
		Settle()
		assert.same({ Name(FORTITUDE), "party1" }, Armed())
	end)

	it("ignores dead and offline members", function()
		Load("PRIEST", { FORTITUDE }, { "MAGE", "DRUID" })
		Give("player", FORTITUDE)
		State.SetUnit("party1", { dead = true })
		State.SetUnit("party2", { connected = false })
		Enable()
		assert.same({}, Shown(2))
		assert.same({}, Shown(3))
		assert.is_nil(Armed())
	end)

	it("moves on for a while when a member is out of line of sight", function()
		Load("PRIEST", { FORTITUDE }, { "MAGE", "DRUID" })
		Give("player", FORTITUDE)
		Enable()
		assert.same({ Name(FORTITUDE), "party1" }, Armed())
		Mock.FireEvent("UI_ERROR_MESSAGE", 50, SPELL_FAILED_LINE_OF_SIGHT)
		Settle()
		assert.same({ Name(FORTITUDE), "party2" }, Armed())
		Mock.Advance(6)
		assert.same({ Name(FORTITUDE), "party1" }, Armed())
	end)

	describe("group versions", function()
		it("need the spell, its reagent and enough members in range", function()
			Load("PRIEST", { FORTITUDE }, { "MAGE", "DRUID" })
			Enable()
			assert.same({ Name(FORTITUDE), "player" }, Armed())
			api.known[PRAYER], api.reagents[Name(PRAYER)] = true, 0
			Mock.FireEvent("SPELLS_CHANGED")
			assert.same({ Name(FORTITUDE), "player" }, Armed())
			api.reagents[Name(PRAYER)] = 3
			Settle()
			assert.same({ Name(PRAYER), "player" }, Armed())
			api.range.party2 = false
			Settle()
			assert.same({ Name(FORTITUDE), "player" }, Armed())
			CG.Config:Set("missingBuffs.groupMin", 2)
			assert.same({ Name(PRAYER), "player" }, Armed())
			CG.Config:Set("missingBuffs.groupVersion", false)
			assert.same({ Name(FORTITUDE), "player" }, Armed())
		end)

		it("find Prayer of Spirit, which shares its catalogue family with Divine Spirit", function()
			Load("PRIEST", { PRAYER_SPIRIT }, { "MAGE", "DRUID" })
			Enable()
			-- The group version alone is no single buff.
			assert.is_nil(CG.BuffButton:GetFrame())
			api.known[SPIRIT] = true
			Mock.FireEvent("SPELLS_CHANGED")
			assert.same({ Name(PRAYER_SPIRIT), "player" }, Armed())
		end)

		it("leave the members they missed to single casts", function()
			Load("PRIEST", { FORTITUDE, PRAYER }, { "MAGE", "DRUID" })
			Enable()
			assert.same({ Name(PRAYER), "player" }, Armed())
			Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", PRAYER)
			Settle()
			assert.same({ Name(FORTITUDE), "player" }, Armed())
			Mock.Advance(61, 1)
			assert.same({ Name(PRAYER), "player" }, Armed())
		end)

		it("count the members of one class for a greater blessing", function()
			Load("PALADIN", { MIGHT, WISDOM, GREATER_MIGHT }, { "WARRIOR", "MAGE", "WARRIOR" })
			Give("player", WISDOM)
			Enable({ groupMin = 2 })
			assert.same({ Name(GREATER_MIGHT), "party3" }, Armed())
			CG.Config:Set("missingBuffs.groupMin", 3)
			assert.same({ Name(MIGHT), "party1" }, Armed())
		end)
	end)

	describe("settings", function()
		it("watch only the picked buffs", function()
			Load("PRIEST", { FORTITUDE, SPIRIT }, {})
			Enable()
			CG.Config:Set("missingBuffs.watch.fortitude", false)
			assert.same({ "spirit" }, Shown(1))
			assert.same({ Name(SPIRIT), "player" }, Armed())
		end)

		it("give each class the blessing the paladin picked", function()
			Load("PALADIN", { MIGHT, WISDOM, KINGS }, { "WARRIOR", "MAGE", "ROGUE" })
			Enable()
			assert.same({ "wisdom" }, Shown(1))
			assert.same({ "might" }, Shown(2))
			CG.Config:Set("missingBuffs.blessings.WARRIOR", "kings")
			CG.Config:Set("missingBuffs.blessings.ROGUE", "none")
			assert.same({ "kings" }, Shown(2))
			assert.same({ "wisdom" }, Shown(3))
			assert.same({}, Shown(4))
			Give("party1", MIGHT)
			Settle()
			assert.same({ "kings" }, Shown(2))
		end)

		it("skip mana buffs for classes without mana unless told otherwise", function()
			Load("MAGE", { INTELLECT }, { "WARRIOR" })
			Enable()
			assert.same({ "intellect" }, Shown(1))
			assert.same({}, Shown(2))
			CG.Config:Set("missingBuffs.manaOnly", false)
			assert.same({ "intellect" }, Shown(2))
		end)

		it("count buffs that end soon, also as time passes", function()
			Load("PRIEST", { FORTITUDE }, {})
			Give("player", FORTITUDE, 125)
			Enable({ expiringMinutes = 2 })
			assert.same({}, Shown(1))
			CG.Config:Set("missingBuffs.expiring", true)
			assert.same({}, Shown(1))
			Mock.Advance(6)
			assert.same({ "fortitude" }, Shown(1))
			assert.same({ Name(FORTITUDE), "player" }, Armed())
		end)

		it("cast a buff without a target around the player", function()
			Load("WARRIOR", { SHOUT }, { "MAGE" })
			Enable({ ["watch.shout"] = true })
			-- The catalogue's root of Battle Shout names it.
			assert.same({ Name(5242), "player" }, Armed())
			Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 5242)
			Settle()
			assert.is_nil(Armed())
		end)

		it("hide the button but keep the key working", function()
			Load("PRIEST", { FORTITUDE }, {})
			Enable({ button = false })
			assert.is_false(CG.BuffButton:GetFrame():IsShown())
			assert.same({ Name(FORTITUDE), "player" }, Armed())
		end)

		it("clear everything when switched off", function()
			Load("PRIEST", { FORTITUDE }, {})
			Enable()
			CG.Config:Set("missingBuffs.enabled", false)
			assert.same({}, Shown(1))
			assert.is_nil(Armed())
			Mock.Advance(2)
			assert.is_nil(Armed())
		end)
	end)

	describe("in combat", function()
		-- Protected calls from addon code in combat raise in the mock; attribute
		-- writes only count here.
		local function CountWrites(button)
			local writes, set = 0, button.SetAttribute
			button.SetAttribute = function(...)
				if InCombatLockdown() then writes = writes + 1 end
				return set(...)
			end
			return function() return writes end
		end

		it("hides icons and button, touches nothing protected and returns afterwards", function()
			Load("PRIEST", { FORTITUDE }, { "MAGE" })
			Enable()
			local button = CG.BuffButton:GetFrame()
			assert.equals("[combat] hide; show", button.__state.drivers["state-visibility"])
			local writes = CountWrites(button)
			State.SetCombat(true)
			assert.same({}, Shown(1))
			assert.same({}, Shown(2))
			assert.is_nil(Armed())
			assert.is_false(button:IsShown())
			Give("party1", SPIRIT)
			Mock.FireEvent("SPELLS_CHANGED")
			Mock.FireEvent("GROUP_ROSTER_UPDATE")
			Mock.FireEvent("UPDATE_BINDINGS")
			CG.Config:Set("missingBuffs.size", 20)
			Mock.Advance(3)
			assert.equals(0, writes())
			assert.same({}, Shown(1))
			State.SetCombat(false)
			assert.same({ "fortitude" }, Shown(1))
			assert.same({ Name(FORTITUDE), "player" }, Armed())
		end)

		it("drops a key press even if the button is still armed", function()
			Load("PRIEST", { FORTITUDE }, {})
			Enable()
			local button = CG.BuffButton:GetFrame()
			local wrapper = button.__state.secureWrappers.OnClick
			assert.is_nil(Mock.RunRestrictedSnippet(wrapper.header, wrapper.body, button))
			Mock.inCombat = true
			assert.is_false(Mock.RunRestrictedSnippet(wrapper.header, wrapper.body, button))
			Mock.inCombat = false
		end)

		it("acts on release whatever ActionButtonUseKeyDown says", function()
			Load("PRIEST", { FORTITUDE }, {})
			Enable()
			assert.is_false(CG.BuffButton:GetFrame():GetAttribute("useOnKeyDown"))
		end)

		it("shows nothing while the game keeps auras secret outside combat", function()
			Load("PRIEST", { FORTITUDE }, {})
			Enable()
			-- Secret fields alone make a member unknown, never "missing".
			Mock.aurasSecret = true
			Give("player", SPIRIT)
			Settle()
			assert.same({}, Shown(1))
			assert.is_nil(Armed())
			Mock.aurasSecret = false
			Settle()
			assert.same({ "fortitude" }, Shown(1))
			local secret = true
			_G.C_Secrets = { ShouldAurasBeSecret = function() return secret end }
			Settle()
			assert.same({}, Shown(1))
			assert.is_nil(Armed())
			secret = false
			Settle()
			assert.same({ Name(FORTITUDE), "player" }, Armed())
			_G.C_Secrets = nil
		end)
	end)

	it("declares a key binding for the button's own name", function()
		Load("PRIEST", { FORTITUDE }, {})
		Enable()
		local file = assert(io.open("UnitFrames_ClickGrid/Bindings.xml"))
		local xml = file:read("*a")
		file:close()
		local action = xml:match('name="([^"]+)"')
		assert.equals("CLICK " .. CG.BuffButton:GetFrame():GetName() .. ":LeftButton", action)
		assert.equals("Cast next missing buff", _G["BINDING_NAME_" .. action])
		assert.equals("string", type(_G[xml:match('category="([^"]+)"')]))
	end)

	it("shows samples in the Workbench preview and lists its settings there", function()
		local _, wb
		_, CG, wb = Helpers.LoadClickGrid(true)
		_G.UnitClass = function() return "Priest", "PRIEST" end
		-- The first sample is a warrior, who does not miss Divine Spirit.
		CG.Config:Set("missingBuffs.watch.shadow", true)
		CG.Config:Set("missingBuffs.enabled", true)
		wb:Open("clickgrid.panel")
		local cells = wb.handle.cells
		assert.equals(2, #cells[1].missingBuffs.buffs)
		assert.equals(1, #cells[2].missingBuffs.buffs)
		assert.equals(0, #cells[4].missingBuffs.buffs)
		CG.Config:Set("missingBuffs.size", 20)
		assert.equals(20, cells[1].missingBuffs.icons[1].back:GetWidth())
		assert.is_true(wb:ValidateCatalogue())
		local record = wb:GetCatalogue().models["clickgrid.panel"].owners["style|missingBuffs.enabled"]
		assert.equals("@auras", record.pageId)
	end)
end)
