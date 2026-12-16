local Helpers = require("helpers")

describe("Workbench quick settings #quick", function()
	local ns, wb
	before_each(function()
		ns, wb = Helpers.LoadWorkbench()
		wb:Toggle()
	end)

	local function Pick(unit)
		Helpers.PickNav(wb, "quick|nav:" .. unit)
	end

	it("is the landing page and lists the player, target and focus frames", function()
		assert.equals("quick", wb.entry.id)
		assert.is_nil(ns.Onboarding, "usable without the Getting started addon")
		local listed = {}
		for _, item in ipairs(wb.list.items) do
			if item.entryId == "quick" then listed[#listed + 1] = item.navValue end
		end
		assert.same({ "player", "target", "focus" }, listed)
		assert.equals("player", wb.handle.unit)
		Pick("focus")
		assert.equals("quick", wb.entry.id)
		assert.equals("focus", wb.handle.unit)
		wb:Open("unit.player")
		wb:Toggle()
		wb:Toggle()
		assert.equals("unit.player", wb.entry.id, "reopening the window keeps the page")
	end)

	it("edits only the chosen frame through its store", function()
		Pick("target")
		local target = wb.styleTarget
		local before = ns.Util.Copy(ns.Config:GetUnitConfig("player"))
		assert.is_true(target.set("width", 180))
		assert.is_true(target.set("healthHeight", 34))
		assert.is_true(target.set("healthColor", "gradient"))
		assert.is_true(target.set("power", false))
		assert.is_true(target.set("auras", false))
		assert.is_true(target.set("castbar", false))
		local resolved = ns.Config:UnitStore("target"):Resolved()
		assert.equals(180, resolved.width)
		assert.equals(34, resolved.health.height)
		assert.equals("gradient", resolved.health.colorMode)
		assert.is_false(resolved.power.enabled)
		assert.is_false(resolved.auras.enabled)
		assert.is_false(resolved.castbar.enabled)
		assert.equals(false, target.get("power"), "an explicit off counts as changed")
		assert.same(before, ns.Config:GetUnitConfig("player"))
		assert.same({}, ns.Config:GetUnitConfig("focus"))
		assert.equals(180, wb.handle.parts.uf.resolved.width, "the preview follows")
	end)

	it("moves every text by the same step and keeps custom texts", function()
		local store = ns.Config:UnitStore("player")
		store:Set("health.belowRight.size", 7)
		store:Set("health.belowLeft.format", "level:name")
		local before = store:Resolved()
		local target = wb.styleTarget
		assert.equals(before.health.left.size, target.resolved().textSize)
		assert.is_true(target.set("textSize", before.health.left.size + 3))
		local after = store:Resolved()
		for _, row in ipairs({ "health", "power" }) do
			for _, slot in ipairs({ "left", "center", "right", "belowLeft", "belowRight" }) do
				assert.equals(math.min(40, before[row][slot].size + 3), after[row][slot].size, row .. "." .. slot)
			end
		end
		assert.equals("level:name", after.health.belowLeft.format)
		assert.equals(before.health.left.format, after.health.left.format)
	end)

	it("changes the text that shows health and leaves the name alone", function()
		local target = wb.styleTarget
		local store = ns.Config:UnitStore("player")
		assert.equals("health:percent", target.resolved().healthText)
		assert.is_true(target.set("healthText", "health:current"))
		assert.equals("health:current", store:Resolved().health.right.format)
		assert.equals("name", store:Resolved().health.left.format)
		assert.is_true(target.set("healthText", "none"))
		assert.equals("none", store:Resolved().health.right.format)
		assert.is_true(target.set("healthText", "health:value"))
		assert.equals("health:value", target.resolved().healthText)
	end)

	it("switches the portrait on and off with its mode", function()
		local target = wb.styleTarget
		assert.is_true(target.set("portrait", "off"))
		assert.is_false(ns.Config:UnitStore("player"):Resolved().portrait.enabled)
		assert.equals("off", target.resolved().portrait)
		assert.is_true(target.set("portrait", "class"))
		assert.equals("class", target.resolved().portrait)
		assert.is_true(ns.Config:UnitStore("player"):Resolved().portrait.enabled)
	end)

	it("stays in step with the frame's own pages and with profile switches", function()
		local before = wb.styleTarget.resolved().width
		ns.Config:SetUnitValue("player", "width", 260)
		assert.equals(260, wb.styleTarget.resolved().width)
		assert.equals(260, wb.handle.parts.uf.resolved.width)
		local original = ns.Profiles:GetCurrent()
		assert.is_true(ns.Profiles:Create("Second"))
		assert.equals(before, wb.styleTarget.resolved().width)
		assert.equals(before, wb.handle.parts.uf.resolved.width)
		wb.styleTarget.set("width", 200)
		ns.Profiles:Switch(original)
		assert.equals(260, wb.styleTarget.resolved().width)
	end)
end)
