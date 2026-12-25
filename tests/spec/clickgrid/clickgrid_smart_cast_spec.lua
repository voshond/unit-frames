local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid smart casts #bindings", function()
	local UF, CG, B, frame
	local keys, grouped

	-- The restricted environment's own functions, which the mock does not
	-- install: modifier, combat and group state and the help/dead conditionals.
	local function InstallRestricted()
		keys, grouped = {}, { party1 = true, party1target = true }
		_G.IsAltKeyDown = function() return keys.alt == true end
		_G.IsControlKeyDown = function() return keys.ctrl == true end
		_G.IsShiftKeyDown = function() return keys.shift == true end
		_G.PlayerInCombat = function() return Mock.inCombat == true end
		_G.UnitPlayerOrPetInParty = function(unit) return grouped[unit] == true end
		_G.UnitPlayerOrPetInRaid = function() return false end
		_G.SecureCmdOptionParse = function(text)
			local unit, state, result = text:match("^%[@([^,]+),help,(%a+)%] (%a+)$")
			if unit and (state == "dead") == (UnitIsDead(unit) == true) then return result end
		end
	end

	local function Class(file)
		_G.UnitClass = function() return file, file, 1 end
		Mock.FireEvent("SPELLS_CHANGED")
	end

	-- The wrapper as the client runs it: OnClick's pre-body takes button, down.
	local function Click(button, down)
		return Mock.RunRestrictedSnippet(CG.panel, "local button, down = ...\n" .. B.SMART_CLICK, frame, button, down == true)
	end
	local function Press(button) return Click(button, true) end

	local function Resolved(key)
		return UF.Schema.Resolve(B.schema, CG.Config:GetBindings())[key]
	end

	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		B = CG.Bindings
		InstallRestricted()
		local cell = CG.headers.party:GetAttribute("child1")
		cell:SetAttribute("unit", "party1")
		frame = cell.Member
	end)

	it("wraps every grid button once and stays inert for classes without smart spells", function()
		assert.equals(B.SMART_CLICK, frame.__state.secureWrappers.OnClick.body)
		assert.equals(CG.panel, frame.__state.secureWrappers.OnClick.header)
		for _, key in ipairs({ "resurrect", "summon" }) do assert.is_nil(frame:GetAttribute("ufcg-" .. key .. "-button")) end
		assert.is_nil(frame:GetAttribute("*spell-ufcgresooc"))
		assert.is_nil(frame:GetAttribute("*spell-ufcgport"))
		assert.equals(0, #CG.bindingErrors)
		assert.is_nil(Click("MiddleButton"))
		Mock.dead.party1 = true
		assert.is_nil(Click("LeftButton"))
	end)

	describe("resurrect", function()
		it("casts Revive on a dead druid target out of combat and Rebirth in combat, by name", function()
			Class("DRUID")
			assert.equals("LeftButton", frame:GetAttribute("ufcg-resurrect-button"))
			assert.equals("", frame:GetAttribute("ufcg-resurrect-modifiers"))
			assert.equals("spell", frame:GetAttribute("*type-ufcgresooc"))
			assert.equals("Spell 437138", frame:GetAttribute("*spell-ufcgresooc"))
			assert.equals("Spell 20484", frame:GetAttribute("*spell-ufcgrescombat"))
			assert.is_nil(Click("LeftButton"), "a living member keeps the binding")
			Mock.dead.party1 = true
			assert.equals("ufcgresooc", Click("LeftButton"))
			Mock.inCombat = true
			assert.equals("ufcgrescombat", Click("LeftButton"))
			Mock.inCombat = false
			assert.is_nil(Click("RightButton"), "other buttons keep their binding")
			keys.shift = true
			assert.is_nil(Click("LeftButton"), "other modifiers keep their binding")
		end)

		it("skips released ghosts and leaves combat clicks alone without a combat resurrection", function()
			Class("PRIEST")
			assert.equals("Spell 2006", frame:GetAttribute("*spell-ufcgresooc"))
			assert.is_nil(frame:GetAttribute("*type-ufcgrescombat"))
			Mock.dead.party1 = true
			assert.equals("ufcgresooc", Click("LeftButton"))
			Mock.inCombat = true
			assert.is_nil(Click("LeftButton"))
			Mock.inCombat = false
			Mock.dead.party1, Mock.ghosts.party1 = nil, true
			assert.is_nil(Click("LeftButton"))
		end)

		it("resolves the target's unit suffix for member targets", function()
			Class("PALADIN")
			frame = CG.headers.party:GetAttribute("child1").Target
			Mock.dead.party1target = true
			assert.equals("ufcgresooc", Click("LeftButton"))
		end)

		it("follows the trigger, custom spells and off switches, keeping unknown spell intent", function()
			Class("SHAMAN")
			assert.is_true(CG.Config:SetSmart("resurrect", "button", 3))
			assert.is_true(CG.Config:SetSmart("resurrect", "modifier", "ctrlshift"))
			assert.equals("MiddleButton", frame:GetAttribute("ufcg-resurrect-button"))
			assert.equals("ctrl-shift-", frame:GetAttribute("ufcg-resurrect-modifiers"))
			Mock.dead.party1 = true
			keys.ctrl, keys.shift = true, true
			assert.equals("ufcgresooc", Click("MiddleButton"))
			assert.is_true(CG.Config:SetSmart("resurrect", "inCombatSpell", "2061"))
			assert.equals("Flash Heal", frame:GetAttribute("*spell-ufcgrescombat"))
			Mock.unknownSpells[2061] = true
			Mock.FireEvent("SPELLS_CHANGED")
			assert.is_nil(frame:GetAttribute("*spell-ufcgrescombat"))
			assert.equals("2061", CG.Config:GetBindings().resurrect.inCombatSpell)
			assert.equals(1, #CG.bindingErrors)
			assert.is_not_nil(CG.bindingErrors[1]:find("Smart resurrect / in combat", 1, true))
			assert.is_true(CG.Config:SetSmart("resurrect", "enabled", false))
			assert.is_nil(frame:GetAttribute("ufcg-resurrect-button"))
			assert.is_nil(frame:GetAttribute("*spell-ufcgresooc"))
			assert.equals(0, #CG.bindingErrors)
			assert.equals("Smart resurrect: off", B:DescribeSmart(B.SMART[1], Resolved("resurrect")))
		end)

		it("defers edits in combat", function()
			Class("DRUID")
			Mock.inCombat = true
			CG.Config:SetSmart("resurrect", "inCombat", false)
			assert.equals("Spell 20484", frame:GetAttribute("*spell-ufcgrescombat"))
			Mock.inCombat = false
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			assert.is_nil(frame:GetAttribute("*spell-ufcgrescombat"))
			assert.equals("Spell 437138", frame:GetAttribute("*spell-ufcgresooc"))
		end)

		it("never spends Rebirth out of combat for a druid without Revive, and says why", function()
			Mock.unknownSpells[437138] = true
			Class("DRUID")
			Mock.dead.party1 = true
			assert.is_nil(Click("LeftButton"))
			assert.equals(1, #CG.bindingErrors)
			assert.is_not_nil(CG.bindingErrors[1]:find("Smart resurrect / out of combat", 1, true))
			Mock.inCombat = true
			assert.equals("ufcgrescombat", Click("LeftButton"))
		end)
	end)

	describe("summon", function()
		it("summons a living group member with the warlock's middle click", function()
			Class("WARLOCK")
			assert.equals("MiddleButton", frame:GetAttribute("ufcg-summon-button"))
			assert.equals("", frame:GetAttribute("ufcg-summon-modifiers"))
			assert.equals("macro", frame:GetAttribute("*type-ufcgport"))
			assert.equals("Spell 698", frame:GetAttribute("*spell-ufcgport"))
			assert.is_nil(frame:GetAttribute("ufcg-resurrect-button"), "warlocks have no resurrection")
			assert.equals("/cast Spell 698", frame:GetAttribute("*macrotext-ufcgport"))
			assert.equals("ufcgportaim", Press("MiddleButton"), "the press targets the member")
			assert.equals("ufcgporttarget", frame:GetAttribute("*helpbutton-ufcgportaim"))
			assert.equals("target", frame:GetAttribute("*type-ufcgporttarget"))
			assert.is_nil(frame:GetAttribute("*type-ufcgportaim"), "the client drops a direct target action")
			assert.equals("ufcgport", Click("MiddleButton"), "the release casts on that target")
			assert.is_nil(Click("LeftButton"))
			Mock.dead.party1 = true
			assert.is_nil(Click("MiddleButton"), "the dead keep the binding")
			Mock.dead.party1, grouped.party1 = nil, nil
			assert.is_nil(Click("MiddleButton"), "units outside the group keep the binding")
		end)

		it("casts only after a press that aimed at the same member", function()
			Class("WARLOCK")
			assert.is_false(Click("MiddleButton"), "no press")
			Press("MiddleButton")
			CG.headers.party:GetAttribute("child1"):SetAttribute("unit", "party2")
			grouped.party2 = true
			assert.is_false(Click("MiddleButton"), "the cell changed its member")
			Press("MiddleButton")
			keys.shift = true
			assert.is_false(Press("MiddleButton"), "a press without the trigger does nothing")
			keys.shift = nil
			assert.is_false(Click("MiddleButton"), "and clears the aim")
		end)

		it("takes the press of its trigger button only, and only while armed", function()
			assert.same({ "AnyUp" }, frame.__state.clicks)
			Class("WARLOCK")
			assert.same({ "AnyUp", "MiddleButtonDown" }, frame.__state.clicks)
			CG.Config:SetSmart("summon", "button", 4)
			assert.same({ "AnyUp", "Button4Down" }, frame.__state.clicks)
			CG.Config:SetSmart("summon", "enabled", false)
			assert.same({ "AnyUp" }, frame.__state.clicks)
		end)

		it("drops presses on dead members and on cells without a unit", function()
			Class("WARLOCK")
			Mock.dead.party1 = true
			assert.is_false(Press("MiddleButton"))
			CG.headers.party:GetAttribute("child1"):SetAttribute("unit", nil)
			frame:SetAttribute("unit", nil)
			assert.is_false(Press("MiddleButton"))
			assert.is_nil(Click("MiddleButton"))
		end)

		it("never summons the player", function()
			Class("WARLOCK")
			CG.headers.party:GetAttribute("child1"):SetAttribute("unit", "player")
			grouped.player = true
			assert.is_nil(Click("MiddleButton"))
		end)

		it("follows its own trigger next to resurrect", function()
			Class("WARLOCK")
			assert.is_true(CG.Config:SetSmart("summon", "button", 1))
			assert.is_true(CG.Config:SetSmart("summon", "modifier", "alt"))
			assert.equals("LeftButton", frame:GetAttribute("ufcg-summon-button"))
			assert.equals("alt-", frame:GetAttribute("ufcg-summon-modifiers"))
			assert.is_nil(Click("LeftButton"))
			keys.alt = true
			assert.equals("ufcgportaim", Press("LeftButton"))
			assert.equals("ufcgport", Click("LeftButton"))
			assert.equals("Smart summon (Alt + Left): Spell 698", B:DescribeSmart(B.SMART[2], Resolved("summon")))
			assert.is_true(CG.Config:SetSmart("summon", "enabled", false))
			assert.is_nil(frame:GetAttribute("ufcg-summon-button"))
			assert.is_nil(frame:GetAttribute("*spell-ufcgport"))
		end)
	end)

	it("describes the active spells on the binding grid", function()
		Class("DRUID")
		assert.equals("Smart resurrect (Left): Spell 437138 out of combat, Spell 20484 in combat",
			B:DescribeSmart(B.SMART[1], Resolved("resurrect")))
		assert.equals("Smart summon: no spell for your class", B:DescribeSmart(B.SMART[2], Resolved("summon")))
	end)
end)
