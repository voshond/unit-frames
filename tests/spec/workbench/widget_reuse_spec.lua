local Helpers = require("helpers")

-- The client never frees a frame, so coming back to a page must not make
-- its widgets again.
describe("Workbench widget reuse", function()
	local wb, made, new, Widget
	before_each(function()
		wb = select(3, Helpers.LoadClickGrid(true))
		wb:Toggle()
		Widget = LibStub("FramesUI-1.0").Widget
		new, made = Widget.New, 0
		Widget.New = function(...) made = made + 1; return new(...) end
	end)
	after_each(function() Widget.New = new end)

	local function Visit(id)
		made = 0
		wb:Select(id)
		for _, item in ipairs(wb.sections) do
			if not item.header and not item.destinationEntry then
				wb:SelectSection(item.id)
				local page = wb.pageModel and wb.pageModel.byId[item.id]
				for _, section in ipairs(page and page.sections or {}) do wb:SelectFeaturePage(page.id, section.id) end
			end
		end
		return made
	end

	it("makes no widget on the second visit to a settings entry", function()
		for _, id in ipairs({ "unit.player", "theme", "profiles", "clickgrid.member", "clickgrid.buffs", "clickgrid.bindings" }) do
			assert.is_true(Visit(id) > 0, id)
			wb:Select("quick")
			assert.equals(0, Visit(id), id)
		end
	end)

	it("keeps the click-spell grid and clears its message", function()
		wb:Select("clickgrid.bindings")
		local handle = wb.handle
		local cell = handle.cells["1:1"]
		handle.message = "Rejected"
		wb:Select("quick")
		assert.is_false(handle.frame:IsShown())
		assert.is_false(handle:Receive(cell.lines.friendly, { action = "spell", spell = "139" }))
		wb:Select("clickgrid.bindings")
		assert.equals(handle, wb.handle)
		assert.is_true(handle.frame:IsShown())
		assert.is_nil(handle.message)
	end)

	it("follows binding changes made while the grid was away", function()
		local cg = UnitFrames.ClickGrid
		wb:Select("clickgrid.bindings")
		local slot = wb.handle.cells["1:1"].lines.friendly.slot
		wb:Select("quick")
		cg.Config:SetAction(1, "none", "friendly", { action = "focus" })
		wb:Select("clickgrid.bindings")
		assert.equals("Focus", slot.name:GetText())
	end)

	it("empties the profile string box on leaving", function()
		wb:Select("profiles")
		local handle = wb.handle
		handle.box:SetText("UF1:abc")
		handle.nameBox:SetText("Raid")
		handle:SetMessage("Broken string.", true)
		wb:Select("quick")
		wb:Select("profiles")
		assert.equals(handle, wb.handle)
		assert.equals("", handle.box:GetText())
		assert.equals("", handle.nameBox:GetText())
		assert.is_nil(handle.box:GetError())
	end)
end)
