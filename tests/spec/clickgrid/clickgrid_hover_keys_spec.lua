local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid wheel and key bindings #bindings", function()
	local UF, CG, B, member, other, mouse
	local HEAL = { action = "spell", spell = "2061" }

	-- An input's index in B.inputs by its saved key.
	local function Input(key)
		for index, input in ipairs(B.inputs) do
			if input.key == key then return index end
		end
	end

	-- What `key` clicks now, or nil while it keeps its normal job.
	local function Bound(key)
		local binding = (Mock.overrideBindings[CG.panel] or {})[key]
		return binding and binding.command
	end

	local function Click(frame, virtual) return "CLICK " .. frame:GetName() .. ":" .. virtual end

	local function BindKey(slot, key, modifier, action)
		assert.is_true(CG.Config:SetHoverKey(Input("key" .. slot), key))
		assert.is_true(CG.Config:SetAction(Input("key" .. slot), modifier, "friendly", action or HEAL))
	end

	local function Combat(on)
		Mock.inCombat = on
		Mock.FireEvent(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
	end

	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		B = CG.Bindings
		member = CG.headers.party:GetAttribute("child1").Member
		other = CG.headers.party:GetAttribute("child2").Member
		CG.headers.party:GetAttribute("child1"):SetAttribute("unit", "party1")
		member:Show()
		other:Show()
		mouse = Helpers.InstallHoverKeys(CG)
	end)

	it("offers the wheel and at least ten keys, and touches no button until one is used", function()
		assert.is_not_nil(Input("wheelup"))
		assert.is_not_nil(Input("wheeldown"))
		assert.is_not_nil(Input("key10"))
		assert.is_nil(CG.panel:GetAttribute("ufcg-hover-bind"))
		assert.is_nil(member.__state.secureWrappers.OnEnter)
		assert.same({ "AnyUp" }, member.__state.clicks)
		mouse.Enter(member)
		assert.is_nil(next(Mock.overrideBindings))
	end)

	it("names every grid button in the template, which a key binding clicks by name", function()
		local file = assert(io.open("UnitFrames_ClickGrid/Groups/Targets.xml"))
		local xml = file:read("*a")
		file:close()
		local count = 0
		for tag in xml:gmatch("<Button [^>]*parentKey[^>]*>") do
			count = count + 1
			assert.equals("$parent" .. tag:match('parentKey="(%a+)"'), tag:match('name="([^"]+)"'))
		end
		assert.equals(3, count)
	end)

	it("binds only used combinations on enter and frees them on leave", function()
		CG.Config:SetAction(Input("wheelup"), "none", "friendly", HEAL)
		CG.Config:SetAction(Input("wheeldown"), "altctrlshift", "hostile", { action = "assist" })
		BindKey(1, "Q", "shift")
		assert.is_nil(Bound("MOUSEWHEELUP"), "nothing is bound away from the grid")
		mouse.Enter(member)
		assert.equals(Click(member, "ufcghoverwheelup"), Bound("MOUSEWHEELUP"))
		assert.equals(Click(member, "ufcghoverwheeldown"), Bound("ALT-CTRL-SHIFT-MOUSEWHEELDOWN"))
		assert.equals(Click(member, "ufcghoverkey1"), Bound("SHIFT-Q"))
		for _, key in ipairs({ "MOUSEWHEELDOWN", "SHIFT-MOUSEWHEELUP", "Q", "CTRL-Q" }) do assert.is_nil(Bound(key), key) end
		mouse.Leave(member)
		for _, key in ipairs({ "MOUSEWHEELUP", "ALT-CTRL-SHIFT-MOUSEWHEELDOWN", "SHIFT-Q" }) do assert.is_nil(Bound(key), key) end
	end)

	it("follows the cursor from cell to cell in combat, in either event order", function()
		BindKey(1, "Q", "none")
		Combat(true)
		mouse.Enter(member)
		assert.equals(Click(member, "ufcghoverkey1"), Bound("Q"))
		mouse.Leave(member)
		mouse.Enter(other)
		assert.equals(Click(other, "ufcghoverkey1"), Bound("Q"))
		mouse.Enter(member)
		mouse.Leave(other)
		assert.equals(Click(member, "ufcghoverkey1"), Bound("Q"), "a late leave keeps the new cell's keys")
		mouse.Leave(member)
		assert.is_nil(Bound("Q"))
	end)

	it("frees every key when the cell under the cursor hides in combat", function()
		CG.Config:SetAction(Input("wheelup"), "none", "friendly", HEAL)
		BindKey(1, "Q", "none")
		Combat(true)
		mouse.Enter(member)
		assert.is_not_nil(Bound("Q"))
		-- The secure header and the unit watch hide cells, in combat too.
		Mock.RunUntainted(other.Hide, other)
		assert.is_not_nil(Bound("Q"), "another cell's hide changes nothing")
		Mock.RunUntainted(member.Hide, member)
		assert.is_nil(Bound("Q"))
		assert.is_nil(Bound("MOUSEWHEELUP"))
		assert.is_nil(CG.panel:GetAttribute("ufcg-hovered"))
	end)

	it("drops a press for a cell that moved away from the cursor, and frees the keys", function()
		BindKey(1, "Q", "none")
		mouse.Enter(member)
		mouse.over = nil
		Combat(true)
		assert.is_false(Helpers.SmartClick(CG, member, "ufcghoverkey1", true))
		assert.is_nil(Bound("Q"))
	end)

	it("acts once, on the press", function()
		Helpers.InstallSmartClicks(CG)
		BindKey(1, "Q", "none")
		mouse.Enter(member)
		assert.same({ "AnyUp", "AnyDown" }, member.__state.clicks)
		assert.is_nil(Helpers.SmartClick(CG, member, "ufcghoverkey1", true), "the press keeps its binding")
		assert.is_false(Helpers.SmartClick(CG, member, "ufcghoverkey1", false), "the release does nothing")
		assert.is_false(Helpers.SmartClick(CG, member, "LeftButton", true), "mouse buttons still wait for their release")
		assert.is_nil(Helpers.SmartClick(CG, member, "LeftButton", false))
	end)

	it("gives spells, macros and unit actions their own attributes per modifier and reaction", function()
		Mock.macros.account = { { "Cleanse", 136002, "/cast Purify" } }
		BindKey(2, "F5", "ctrl")
		CG.Config:SetAction(Input("key2"), "ctrl", "hostile", { action = "macro", macro = "Cleanse" })
		CG.Config:SetAction(Input("wheeldown"), "none", "friendly", { action = "focus" })
		assert.equals("healkey2", member:GetAttribute("ctrl-helpbutton-ufcghoverkey2"))
		assert.equals("spell", member:GetAttribute("ctrl-type-healkey2"))
		assert.equals("Flash Heal", member:GetAttribute("ctrl-spell-healkey2"))
		CG.Config:SetBinding(Input("key2"), "ctrl", "friendly", "rank", "exact")
		assert.equals(2061, member:GetAttribute("ctrl-spell-healkey2"), "a key keeps its rank too")
		assert.equals("harmkey2", member:GetAttribute("ctrl-harmbutton-ufcghoverkey2"))
		assert.equals("macro", member:GetAttribute("ctrl-type-harmkey2"))
		assert.equals(1, member:GetAttribute("ctrl-macro-harmkey2"))
		assert.equals("focus", member:GetAttribute("type-healwheeldown"))
		CG.Config:SetAction(Input("key2"), "ctrl", "friendly", nil)
		assert.is_nil(member:GetAttribute("ctrl-type-healkey2"))
		assert.is_nil(member:GetAttribute("ctrl-helpbutton-ufcghoverkey2"))
		assert.equals("macro", member:GetAttribute("ctrl-type-harmkey2"))
	end)

	it("applies a change outside combat at once, also under the cursor", function()
		BindKey(1, "Q", "none")
		mouse.Enter(member)
		CG.Config:SetHoverKey(Input("key1"), "E")
		assert.is_nil(Bound("Q"))
		assert.equals(Click(member, "ufcghoverkey1"), Bound("E"))
		CG.Config:SetAction(Input("key1"), "none", "friendly", nil)
		assert.is_nil(Bound("E"))
		assert.is_nil(member:GetAttribute("ufcg-hover"))
		assert.same({ "AnyUp" }, member.__state.clicks)
		mouse.Leave(member)
		mouse.Enter(member)
		assert.is_nil(Bound("E"))
	end)

	it("holds a change in combat until it ends", function()
		BindKey(1, "Q", "none")
		mouse.Enter(member)
		Combat(true)
		CG.Config:SetHoverKey(Input("key1"), "E")
		assert.is_not_nil(Bound("Q"))
		assert.is_nil(Bound("E"))
		Combat(false)
		assert.is_nil(Bound("Q"))
		assert.is_not_nil(Bound("E"))
	end)

	it("says why an input is inactive: no key, a key in use, an unknown spell", function()
		CG.Config:SetAction(Input("key1"), "none", "friendly", HEAL)
		assert.same({ "Key 1: no key chosen" }, CG.bindingErrors)
		CG.Config:SetHoverKey(Input("key1"), "Q")
		assert.same({}, CG.bindingErrors)
		BindKey(2, "Q", "shift")
		assert.same({ "Key 2: Key 1 already has Q" }, CG.bindingErrors)
		mouse.Enter(member)
		assert.is_not_nil(Bound("Q"))
		assert.is_nil(Bound("SHIFT-Q"))
		CG.Config:SetHoverKey(Input("key2"), nil)
		CG.Config:SetAction(Input("key2"), "shift", "friendly", nil)
		Mock.unknownSpells[2061] = true
		Mock.FireEvent("SPELLS_CHANGED")
		assert.same({ "Key 1 / None / friendly: Not learned in this specialization" }, CG.bindingErrors)
		assert.is_nil(Bound("Q"), "an inactive action gives the key back")
		assert.is_false((CG.Config:SetHoverKey(Input("key1"), "ESCAPE")))
	end)

	it("resurrects a dead member with a key or the wheel as the trigger", function()
		Helpers.InstallSmartClicks(CG)
		_G.UnitClass = function() return "DRUID", "DRUID", 1 end
		Mock.FireEvent("SPELLS_CHANGED")
		assert.is_true(CG.Config:SetSmart("resurrect", "button", Input("key1")))
		assert.same({ "Key 1: no key chosen" }, CG.bindingErrors)
		CG.Config:SetHoverKey(Input("key1"), "R")
		mouse.Enter(member)
		assert.equals(Click(member, "ufcghoverkey1"), Bound("R"), "the trigger needs no action of its own")
		assert.is_nil(Helpers.SmartClick(CG, member, "ufcghoverkey1", true))
		Mock.dead.party1 = true
		assert.equals("ufcgresooc", Helpers.SmartClick(CG, member, "ufcghoverkey1", true))
		Combat(true)
		assert.equals("ufcgrescombat", Helpers.SmartClick(CG, member, "ufcghoverkey1", true))
		Combat(false)
		CG.Config:SetSmart("resurrect", "button", Input("wheelup"))
		assert.equals("ufcgresooc", Helpers.SmartClick(CG, member, "ufcghoverwheelup", true))
	end)

	it("keeps the summon trigger on mouse buttons", function()
		assert.is_false((CG.Config:SetSmart("summon", "button", Input("wheelup"))))
		assert.is_true((CG.Config:SetSmart("summon", "button", 5)))
	end)

	it("binds nothing while Clique owns the clicks", function()
		Clique = {}
		CG.Config:SetAction(Input("wheelup"), "none", "friendly", HEAL)
		assert.is_nil(CG.panel:GetAttribute("ufcg-hover-bind"))
		assert.is_nil(member:GetAttribute("ufcg-hover"))
		mouse.Enter(member)
		assert.is_nil(Bound("MOUSEWHEELUP"))
		Clique = nil
	end)
end)
