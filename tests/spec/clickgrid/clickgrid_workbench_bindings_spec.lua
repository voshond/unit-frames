local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid Workbench bindings", function()
	local UF, CG, wb
	before_each(function() UF, CG, wb = Helpers.LoadClickGrid(true); wb:Open("clickgrid.panel") end)

	it("edits another binding cell and refreshes on saves without rebuilding the preview", function()
		wb:Select("clickgrid.bindings")
		local session, handle = wb.session, wb.handle
		handle.cells["2:3"].lines.friendly.slot.slot:RunScript("OnClick")
		assert.equals(3, wb.styleTarget.resolved().button)
		assert.equals("shift", wb.styleTarget.resolved().modifier)
		assert.equals("style:friendly", wb.state.localSections["@bindings"])
		wb.styleTarget.set("friendly.action", "focus")
		assert.equals(session, wb.session)
		assert.is_false(handle.released == true)
		assert.equals("focus", CG.Config:GetBindings().button3.shift.friendly.action)
		CG.Config:SetBinding(1, "none", "hostile", "action", "assist")
		assert.equals(session, wb.session)
		assert.equals("Target", handle.cells["1:1"].lines.friendly.slot.name:GetText())
		assert.equals("Assist", handle.cells["1:1"].lines.hostile.slot.name:GetText())
	end)

	local function DropSlot(reaction)
		wb:Select("clickgrid.bindings")
		wb:SelectSection(reaction)
		local row = wb.inspector.page.rows[1]
		assert.equals(reaction .. ".drop", row.path)
		return row.control
	end

	local function LastCall(object, name)
		for i = #object.__calls, 1, -1 do
			if object.__calls[i][1] == name then return object.__calls[i] end
		end
	end

	it("saves a dropped spell as one action group and clears the cursor only after saving", function()
		local slot = DropSlot("hostile")
		local frame = CG.headers.party:GetAttribute("child1").Member
		Mock.cursorInfo = { "spell", 12, "spell", 2061 }
		slot.slot:RunScript("OnReceiveDrag")
		assert.is_nil(Mock.cursorInfo)
		assert.same({ action = "spell", spell = "2061", rank = "highest" }, CG.Config:GetBindings().button1.none.hostile)
		assert.equals("Flash Heal", frame:GetAttribute("spell-harm1"))
		assert.equals("target", frame:GetAttribute("type-heal1"))
		assert.is_nil(frame:GetAttribute("spell-heal1"))
		assert.equals("Flash Heal", slot.name:GetText())
		assert.equals("Active", slot.status:GetText())
		assert.equals(137061, slot.icon.texture:GetTexture())
		-- A click while carrying a spell takes the same path, into the newly selected cell.
		wb.handle.cells["2:3"].lines.hostile.slot.slot:RunScript("OnClick")
		Mock.cursorInfo = { "spell", 3, "spell", 139 }
		slot.slot:RunScript("OnClick")
		assert.is_nil(Mock.cursorInfo)
		assert.same({ action = "spell", spell = "139", rank = "highest" }, CG.Config:GetBindings().button3.shift.hostile)
		assert.same({ action = "spell", spell = "2061", rank = "highest" }, CG.Config:GetBindings().button1.none.hostile)
		assert.equals("Spell 139", frame:GetAttribute("shift-spell-harm3"))
		-- Dropped IDs keep their intent and resolve overrides at compile time.
		Mock.spellOverrides[139] = 140
		Mock.FireEvent("SPELLS_CHANGED")
		assert.equals("Spell 140", frame:GetAttribute("shift-spell-harm3"))
	end)

	it("rejects unsupported or unsaved drops without touching the binding or the cursor", function()
		local slot = DropSlot("friendly")
		for _, cursor in ipairs({ { "item", 6948, "item:6948" }, { "petaction", 5 } }) do
			Mock.cursorInfo = cursor
			slot.slot:RunScript("OnReceiveDrag")
			assert.equals(cursor, Mock.cursorInfo)
			assert.equals("Only spells and macros can be dropped here", slot.status:GetText())
		end
		Mock.cursorInfo = { "macro", 3 }
		slot.slot:RunScript("OnReceiveDrag")
		assert.same({ "macro", 3 }, Mock.cursorInfo)
		assert.equals("Macro information unavailable", slot.status:GetText())
		assert.is_nil(CG.Config:GetBindings().button1)
		Mock.cursorInfo = nil
		slot.slot:RunScript("OnClick")
		assert.is_nil(CG.Config:GetBindings().button1)
		local setAction = CG.Config.SetAction
		CG.Config.SetAction = function() return false, "Store rejected the action" end
		Mock.cursorInfo = { "spell", 12, "spell", 2061 }
		slot.slot:RunScript("OnReceiveDrag")
		CG.Config.SetAction = setAction
		assert.same({ "spell", 12, "spell", 2061 }, Mock.cursorInfo)
		assert.equals("Store rejected the action", slot.status:GetText())
		assert.is_nil(CG.Config:GetBindings().button1)
		assert.equals("target", CG.headers.party:GetAttribute("child1").Member:GetAttribute("type-heal1"))
	end)

	it("clears a slot to unbound and summarises both reactions with inactive states", function()
		Mock.unknownSpells[139] = true
		local slot = DropSlot("friendly")
		Mock.cursorInfo = { "spell", 12, "spell", 139 }
		slot.slot:RunScript("OnReceiveDrag")
		assert.is_nil(Mock.cursorInfo)
		assert.equals("Not learned in this specialization", slot.status:GetText())
		assert.is_true(LastCall(slot.icon.texture, "SetDesaturated")[2])
		local cell = wb.handle.cells["1:1"]
		assert.equals("Spell 139", cell.lines.friendly.slot.name:GetText())
		assert.equals(135139, cell.lines.friendly.slot.icon.texture:GetTexture())
		assert.is_true(LastCall(cell.lines.friendly.slot.icon.texture, "SetDesaturated")[2])
		assert.equals("danger", cell.lines.friendly.slot.name.opts.color)
		assert.equals("Target", cell.lines.hostile.slot.name:GetText())
		slot.clear.opts.onClick()
		assert.same({ action = "none" }, CG.Config:GetBindings().button1.none.friendly)
		assert.is_nil(CG.headers.party:GetAttribute("child1").Member:GetAttribute("type-heal1"))
		assert.equals("Unbound", slot.name:GetText())
		assert.is_false(LastCall(slot.clear.frame, "SetEnabled")[2])
		assert.equals("Unbound", cell.lines.friendly.slot.name:GetText())
		-- The manual alternative still edits the same group.
		wb.styleTarget.set("friendly.action", "spell")
		wb.styleTarget.set("friendly.spell", "Flash Heal")
		assert.equals("Flash Heal", CG.headers.party:GetAttribute("child1").Member:GetAttribute("spell-heal1"))
	end)

	it("binds spells dropped straight onto a grid line, like the drop slots", function()
		wb:Select("clickgrid.bindings")
		local handle, frame = wb.handle, CG.headers.party:GetAttribute("child1").Member
		local line = handle.cells["3:2"].lines.friendly
		Mock.cursorInfo = { "spell", 12, "spell", 2061 }
		line.slot.slot:RunScript("OnReceiveDrag")
		assert.is_nil(Mock.cursorInfo)
		assert.same({ action = "spell", spell = "2061", rank = "highest" }, CG.Config:GetBindings().button2.ctrl.friendly)
		assert.equals("Flash Heal", frame:GetAttribute("ctrl-spell-heal2"))
		assert.equals("Flash Heal", line.slot.name:GetText())
		assert.equals(137061, line.slot.icon.texture:GetTexture())
		-- The dropped cell becomes the edited one, on the dropped reaction's page.
		assert.equals(2, wb.styleTarget.resolved().button)
		assert.equals("ctrl", wb.styleTarget.resolved().modifier)
		assert.equals("style:friendly", wb.state.localSections["@bindings"])
		assert.equals("Flash Heal", wb.inspector.page.rows[1].control.name:GetText())
		assert.equals("accent", handle.cells["3:2"].box.borderToken)
		assert.equals("border", handle.cells["1:1"].box.borderToken)
		-- A click while carrying a spell binds instead of selecting.
		Mock.cursorInfo = { "spell", 3, "spell", 139 }
		handle.cells["3:2"].lines.hostile.slot.slot:RunScript("OnClick")
		assert.is_nil(Mock.cursorInfo)
		assert.equals("Spell 139", frame:GetAttribute("ctrl-spell-harm2"))
		assert.equals("style:hostile", wb.state.localSections["@bindings"])
	end)

	it("rejects grid drops without touching the binding or the cursor, and says why", function()
		wb:Select("clickgrid.bindings")
		local handle = wb.handle
		local line = handle.cells["1:1"].lines.friendly
		Mock.cursorInfo = { "item", 6948, "item:6948" }
		line.slot.slot:RunScript("OnReceiveDrag")
		assert.same({ "item", 6948, "item:6948" }, Mock.cursorInfo)
		assert.is_nil(CG.Config:GetBindings().button1)
		assert.equals("Target", line.slot.name:GetText())
		assert.is_true(handle.note:GetText():find("Only spells and macros can be dropped here", 1, true) ~= nil)
		local setAction = CG.Config.SetAction
		CG.Config.SetAction = function() return false, "Store rejected the action" end
		Mock.cursorInfo = { "spell", 12, "spell", 2061 }
		line.slot.slot:RunScript("OnClick")
		CG.Config.SetAction = setAction
		assert.same({ "spell", 12, "spell", 2061 }, Mock.cursorInfo)
		assert.is_true(handle.note:GetText():find("Store rejected the action", 1, true) ~= nil)
		assert.is_nil(CG.Config:GetBindings().button1)
		-- Selecting with an empty cursor clears the message.
		Mock.cursorInfo = nil
		line.slot.slot:RunScript("OnClick")
		assert.is_nil(handle.note:GetText():find("rejected", 1, true))
	end)

	it("binds dropped macros by name and follows them when macro indices shift #macros", function()
		Mock.macros.account = { { "Heal Focus", 136001, "/cast [@focus] Flash Heal" } }
		Mock.macros.character = { { "Cleanse", 136002, "/cast Purify" } }
		wb:Select("clickgrid.bindings")
		local handle, frame = wb.handle, CG.headers.party:GetAttribute("child1").Member
		local line = handle.cells["1:2"].lines.friendly
		Mock.cursorInfo = { "macro", 121 }
		line.slot.slot:RunScript("OnReceiveDrag")
		assert.is_nil(Mock.cursorInfo)
		assert.same({ action = "macro", macro = "Cleanse" }, CG.Config:GetBindings().button2.none.friendly)
		assert.equals("macro", frame:GetAttribute("type-heal2"))
		assert.equals(121, frame:GetAttribute("macro-heal2"))
		assert.equals("Cleanse", line.slot.name:GetText())
		assert.equals(136002, line.slot.icon.texture:GetTexture())
		-- The inspector slot takes macros too, and shows the bound one.
		wb:SelectSection("hostile")
		local slot = wb.inspector.page.rows[1].control
		Mock.cursorInfo = { "macro", 1 }
		slot.slot:RunScript("OnReceiveDrag")
		assert.same({ action = "macro", macro = "Heal Focus" }, CG.Config:GetBindings().button2.none.hostile)
		assert.equals("Heal Focus", slot.name:GetText())
		assert.equals(136001, slot.icon.texture:GetTexture())
		assert.equals(1, frame:GetAttribute("macro-harm2"))
		-- A new account macro shifts indices; the stored name keeps the binding.
		table.insert(Mock.macros.account, 1, { "Assist Tank", 136003, "/assist tank" })
		Mock.FireEvent("UPDATE_MACROS")
		assert.equals(2, frame:GetAttribute("macro-harm2"))
		assert.equals(121, frame:GetAttribute("macro-heal2"))
		-- A deleted macro leaves the binding inactive, shown in the open grid.
		Mock.macros.character = {}
		Mock.FireEvent("UPDATE_MACROS")
		assert.is_nil(frame:GetAttribute("type-heal2"))
		assert.is_nil(frame:GetAttribute("macro-heal2"))
		assert.equals("Right / None / friendly: Macro not found", CG.bindingErrors[1])
		assert.equals("danger", line.slot.name.opts.color)
		assert.equals("Macro not found", line.info.status)
		-- Typed names are the manual alternative; switching to a spell clears the macro.
		wb.styleTarget.set("hostile.action", "spell")
		wb.styleTarget.set("hostile.spell", "2061")
		assert.equals("spell", frame:GetAttribute("type-harm2"))
		assert.is_nil(frame:GetAttribute("macro-harm2"))
		wb.styleTarget.set("friendly.macro", "Assist Tank")
		assert.equals(1, frame:GetAttribute("macro-heal2"))
	end)

	it("opens the macro window only outside combat #macros", function()
		local opener = DropSlot("friendly").buttons[3]
		opener.opts.onClick()
		assert.equals(1, Mock.macroFrameOpened)
		Mock.FireEvent("PLAYER_REGEN_DISABLED")
		Mock.inCombat = true
		opener.opts.onClick()
		assert.equals(1, Mock.macroFrameOpened)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
	end)

	it("fills the stage and fits the binding grid to its size", function()
		wb:Select("clickgrid.bindings")
		local handle = wb.handle
		local point, relativeTo = handle.frame:GetPoint(1)
		assert.equals("TOPLEFT", point)
		assert.equals(wb.stage, relativeTo)
		assert.equals(wb.stage, select(2, handle.frame:GetPoint(2)))
		assert.is_false(wb.widthSlider:GetFrame():IsShown())
		local function Cell(key) return handle.cells[key] end
		Helpers.SizeStage(wb, 1000, 600)
		local wide, tall = Cell("1:1"):GetWidth(), Cell("1:1"):GetHeight()
		assert.equals(180, wide)
		assert.equals(select(4, Cell("1:1"):GetPoint()) + wide + 3, select(4, Cell("1:2"):GetPoint()))
		assert.is_true(tall > 30 and tall <= 52)
		assert.equals("Left", handle.columns[1]:GetText())
		assert.equals("Alt+Ctrl+Shift", handle.rows[8]:GetText())
		Helpers.SizeStage(wb, 500, 300)
		assert.equals(80, Cell("1:1"):GetWidth())
		assert.equals(30, Cell("1:1"):GetHeight())
		assert.equals(14, Cell("1:1").lines.friendly.frame:GetHeight())
		assert.equals(select(4, Cell("8:5"):GetPoint()), 84 + 3 + 4 * 83)
	end)

	it("shows the wheel and the keys as groups of the binding grid", function()
		Helpers.InstallHoverKeys(CG)
		wb:Select("clickgrid.bindings")
		local handle = wb.handle
		local function Labels()
			local labels = {}
			for column, label in ipairs(handle.columns) do labels[column] = label:GetText() end
			return labels
		end
		handle.switch:Pick(2)
		assert.same({ "Wheel up", "Wheel down", "", "", "" }, Labels())
		assert.is_true(handle.cells["1:2"]:IsShown())
		assert.is_false(handle.cells["1:3"]:IsShown())
		assert.equals(6, wb.styleTarget.resolved().button)
		-- A drop on a shown line binds that group's input.
		Mock.cursorInfo = { "spell", 12, "spell", 2061 }
		handle.cells["2:2"].lines.friendly.slot.slot:RunScript("OnReceiveDrag")
		assert.same({ action = "spell", spell = "2061", rank = "highest" }, CG.Config:GetBindings().wheeldown.shift.friendly)
		assert.equals("Flash Heal", handle.cells["2:2"].lines.friendly.slot.name:GetText())
		assert.equals("accent", handle.cells["2:2"].box.borderToken)
		-- A key slot shows its key; the inspector sets it.
		wb.styleTarget.set("button", 8)
		assert.equals("Key 1 (no key)", handle.columns[1]:GetText())
		assert.is_true(handle.cells["1:5"]:IsShown())
		wb.styleTarget.set("hoverkey", "Q")
		assert.equals("Q", CG.Config:GetBindings().hoverkeys.key1)
		assert.equals("Q", wb.styleTarget.resolved().hoverkey)
		assert.equals("Key 1 (Q)", handle.columns[1]:GetText())
		handle.switch:Pick(4)
		assert.equals("Key 6 (no key)", handle.columns[1]:GetText())
		assert.equals("Unbound", handle.cells["2:2"].lines.friendly.slot.name:GetText())
		handle.switch:Pick(1)
		assert.equals("Left", handle.columns[1]:GetText())
	end)

	it("hides the binding grid's drop targets when switching entries", function()
		wb:Select("clickgrid.bindings")
		local line = wb.handle.cells["1:1"].lines.friendly
		wb:Select("clickgrid.panel")
		assert.is_false(line.slot.slot:IsVisible())
	end)

	it("gives a drop slot's name and status the full width above its buttons", function()
		local slot = DropSlot("friendly")
		for _, text in ipairs({ slot.name, slot.status }) do
			local point, relativeTo, relativePoint = text:GetFrame():GetPoint(2)
			assert.same({ "RIGHT", slot.frame, "RIGHT" }, { point, relativeTo, relativePoint })
		end
		-- The FramesUI slot sits under its label, and its buttons on a row of their own under the slot.
		local point, _, relativePoint, x, y = slot.slot:GetPoint()
		assert.same({ "TOPLEFT", "TOPLEFT", 0 }, { point, relativePoint, x })
		assert.is_true(y < 0)
		local slotBottom = -y + slot.slot:GetHeight()
		local clearPoint, _, _, _, clearY = slot.clear.frame:GetPoint()
		assert.equals("TOPRIGHT", clearPoint)
		assert.is_true(-clearY > slotBottom)
		assert.equals(-clearY + slot.clear:GetHeight(), slot.frame:GetHeight())
		wb.handle.cells["2:1"].lines.friendly.slot.slot:RunScript("OnClick")
		assert.equals("Drop a spell or macro here", wb.inspector.page.rows[1].control.status:GetText())
	end)

	it("opens the spellbook only outside combat", function()
		local opener = DropSlot("friendly").buttons[2]
		opener.opts.onClick()
		assert.equals(1, Mock.spellBookOpened)
		Mock.FireEvent("PLAYER_REGEN_DISABLED")
		Mock.inCombat = true
		assert.is_false(LastCall(opener.frame, "SetEnabled")[2])
		opener.opts.onClick()
		assert.equals(1, Mock.spellBookOpened)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(LastCall(opener.frame, "SetEnabled")[2])
	end)
end)
