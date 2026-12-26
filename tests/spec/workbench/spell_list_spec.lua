local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("Workbench spell lists #spelllists", function()
	local ns, workbench, control
	local PATH = "auras.buffs.hideSpells"

	before_each(function()
		ns, workbench = Helpers.LoadWorkbench()
		Mock.spells[139] = { name = "Renew" }
		Mock.spells[17] = { name = "Power Word: Shield" }
		workbench:Open("unit.player", PATH)
		for _, row in ipairs(workbench.inspector.page.rows) do
			if row.path == PATH and row.control then control = row.control end
		end
	end)

	local function Saved()
		return ns.Config:UnitStore("player"):Get(PATH)
	end

	local function Lines()
		local names = {}
		for _, row in ipairs(control.rows) do
			if row.frame:IsShown() then names[#names + 1] = row.name:GetFrame():GetText() end
		end
		return names
	end

	it("adds a typed spell and lists it by name", function()
		local empty = control:GetHeight()
		control:Submit("renew")
		assert.equals("139", Saved())
		assert.same({ "Renew" }, Lines())
		assert.is_true(control:GetHeight() > empty)
	end)

	it("adds a dropped spell and clears the cursor", function()
		Mock.cursorInfo = { "spell", 3, "spell", 17 }
		control.input.edit:RunScript("OnReceiveDrag")
		assert.equals("17", Saved())
		assert.is_nil(Mock.cursorInfo)
	end)

	it("shows why a spell was refused and saves nothing", function()
		control:Submit("Bogus")
		assert.is_nil(Saved())
		assert.is_not_nil(control.input:GetError():find("Bogus", 1, true))
	end)

	it("removes a spell with its button", function()
		control:Submit("Renew, 17")
		control.rows[1].remove:GetFrame():RunScript("OnClick")
		assert.equals("17", Saved())
		assert.same({ "Power Word: Shield" }, Lines())
	end)
end)
