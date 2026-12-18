local Helpers = require("helpers")

describe("Workbench presentation pages", function()
	it("summarises text slots from effective content and refreshes after writes and resets", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		wb:SelectFeaturePage("@health", "style:text.right")
		local function Label()
			for _, choice in ipairs(Helpers.Values(wb.localSections)) do
				if choice[1] == "style:text.right" then return choice[2] end
			end
		end
		local initial = Label()
		assert.is_not_nil(initial:find(" — ", 1, true))
		UF.Config:SetUnitValue("player", "health.right.format", "custom")
		assert.equals("Right Text — Custom", Label())
		UF.Config:SetUnitValue("player", "health.right.format", "none")
		assert.equals("Right Text — None", Label())
		UF.Config:SetUnitValue("player", "health.right.format", nil)
		assert.equals(initial, Label())
	end)

	it("routes member portrait and panel state links to their canonical ClickGrid stores", function()
		local _, _, wb = Helpers.LoadClickGrid(true)
		wb:Open("clickgrid.member")
		wb:SelectSection("@portrait")
		local aura
		for _, link in ipairs(wb.contextDestinations) do
			if link.record.path:match("^categoryAuras%.") then aura = link.record; break end
		end
		assert.is_not_nil(aura)
		assert.equals("clickgrid.panel", aura.entryId)
		assert.equals("member", aura.targetId)
		wb:OpenDestination(aura)
		wb:SelectSection("@states")
		assert.is_true(#wb.contextDestinations > 0)
		assert.equals("clickgrid.member", wb.contextDestinations[1].record.entryId)
		wb.contextLinks:Pick(1)
		assert.equals("clickgrid.member", wb.entry.id)
		assert.is_not_nil(wb.inspector.revealedPath:match("%.format$"))
	end)

	it("offers a distinct aura overview linking to canonical sections and retains old aliases", function()
		local _, _, wb = Helpers.LoadClickGrid(true)
		for _, entryId in ipairs({ "unit.player", "clickgrid.panel", "clickgrid.target" }) do
			wb:Open(entryId)
			wb:SelectFeaturePage("@auras", "@overview")
			assert.equals("@overview", wb.activeFeatureSection.id)
			assert.equals(0, #wb.activeFeatureSection.paths)
			assert.is_false(wb.inspector:GetFrame():IsShown())
			assert.is_true(#wb.contextDestinations > 0)
			local destination = wb.contextDestinations[1].record
			wb.contextLinks:Pick(1)
			assert.equals(destination.sectionId, wb.activeFeatureSection.id)
			assert.is_true(wb.inspector:GetFrame():IsShown())
		end
		wb:Open("unit.player")
		wb:SelectSection("auras")
		assert.equals("style:auras", wb.activeFeatureSection.id)
		assert.is_true(wb:ValidateCatalogue())
	end)

	it("links independent cast bars, portrait overlays and supported state text without editing settings", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		local before = UF.Util.Copy(UF.Config:GetUnitConfig("player"))
		wb:SelectSection("@castbar")
		assert.equals("timers", wb.contextDestinations[1].record.entryId)
		wb.contextLinks:Pick(1)
		assert.equals("timers", wb.entry.id)
		assert.equals("castbar.enabled", wb.inspector.revealedPath)
		wb:Select("unit.player")
		wb:SelectSection("@portrait")
		assert.is_true(#wb.contextDestinations > 1)
		local links = wb.contextDestinations
		for _, link in ipairs(links) do
			assert.is_true(wb:OpenDestination(link.record))
			assert.equals("unit.player", wb.entry.id)
		end
		wb:SelectSection("resting")
		assert.is_true(#wb.contextDestinations > 0)
		wb.contextLinks:Pick(1)
		assert.is_not_nil(wb.inspector.revealedPath:match("%.format$"))
		assert.same(before, UF.Config:GetUnitConfig("player"))
		wb:Select("unit.target")
		wb:SelectSection("@states")
		assert.is_true(#wb.contextDestinations > 0)
	end)
	it("keeps global pages directly accessible and orders navigation independently of registration", function()
		local _, _, wb = Helpers.LoadClickGrid(true)
		wb:Open("unit.player")
		local headers, globals, inGlobals = {}, {}, false
		for _, item in ipairs(wb.list.items) do
			if item.header then
				headers[#headers + 1] = item.text
				inGlobals = item.text == "Global Settings"
			elseif inGlobals then
				globals[#globals + 1] = item.text
				assert.equals("theme", item.entryId)
				assert.is_nil(item.depth)
			end
		end
		assert.same({ "Quick Settings", "Global Settings", "Unit Frames", "Party & Raid", "Cast Bar & Swing Timers" }, headers)
		assert.same({ "Fonts", "Bars, Borders & Backgrounds", "Colours", "Aura Icons", "General" }, globals)
		local playerSession = wb.session
		Helpers.PickNav(wb, "theme|@artwork")
		assert.equals("theme", wb.entry.id)
		assert.is_true(playerSession.released)
		assert.equals("@artwork", wb.state.section)
		assert.equals("Global Settings > Bars, Borders & Backgrounds", wb.sectionTitle:GetText())
		local themeSession = wb.session
		Helpers.PickNav(wb, "theme|@colours")
		assert.equals(themeSession, wb.session)
		assert.equals("@colours", wb.state.section)
		assert.equals("theme|@colours", wb.list:GetValue())
		wb:Select("unit.target")
		Helpers.PickNav(wb, "theme|@fonts")
		assert.equals("@fonts", wb.state.section)
	end)

	it("lists every frame's pages and lets the nav collapse them", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		assert.is_false(wb.list:IsCollapsed("unit.player"))
		assert.is_true(wb.list:IsCollapsed("unit.target"))
		local item = Helpers.PickNav(wb, "unit.target|@health")
		assert.equals("unit.target", item.entryId)
		assert.equals("unit.target", wb.entry.id)
		assert.equals("@health", wb.state.section)
		assert.equals("unit.target|@health", wb.list:GetValue())
		assert.is_false(wb.list:IsCollapsed("unit.target"))
		-- The player's pages stay listed after leaving it.
		Helpers.PickNav(wb, "unit.player|@health")
		assert.equals("unit.player", wb.entry.id)
	end)

	it("splits profiles and developer tools into tabs on the top rail", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		assert.equals("frames", wb.tabs:GetValue())
		local function Ids()
			local ids = {}
			for _, item in ipairs(wb.list.items) do
				if not item.depth then ids[#ids + 1] = item.header and "#" .. item.text or item.entryId or item.id end
			end
			return ids
		end
		for _, id in ipairs(Ids()) do assert.is_true(id ~= "profiles" and id ~= "bar.health") end

		wb.tabs:Pick("developer")
		assert.equals("developer", wb.tab)
		assert.is_true(wb.entry.developer)
		assert.is_true(wb.split:IsPaneShown("nav"))
		for _, id in ipairs(Ids()) do assert.is_true(wb.entries[id] and wb.entries[id].developer, id) end
		wb:Select("bar.power")

		wb.tabs:Pick("profiles")
		assert.equals("profiles", wb.entry.id)
		-- Its one page leaves the nav to the profiles.
		assert.is_true(wb.split:IsPaneShown("nav"))
		assert.same({ "#Profiles", "profiles" }, Ids())

		-- Each tab comes back at the entry it last showed; search results switch tabs.
		wb.tabs:Pick("developer")
		assert.equals("bar.power", wb.entry.id)
		wb:Open("unit.target")
		assert.equals("frames", wb.tabs:GetValue())
		assert.is_true(wb.split:IsPaneShown("nav"))
	end)

	it("offers every buff and debuff option on the global Aura Icons page", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("theme")
		Helpers.PickNav(wb, "theme|@auraIcons")
		local page = wb.pageModel.byId["@auraIcons"]
		local labels = {}
		for index, section in ipairs(page.sections) do labels[index] = section.label end
		assert.same({ "Buffs", "Debuffs", "Spacing & shared side", "Time & stacks", "Debuff colours & glow", "Icon frame" }, labels)
		local shared = {}
		for _, section in ipairs(page.sections) do
			for _, path in ipairs(section.paths) do shared[path] = true end
		end
		local inherited = 0
		for _, record in ipairs(wb:GetCatalogue().models["unit.target"].records) do
			if record.path:match("^auras%.buffs%.") or record.path:match("^auras%.debuffs%.") or record.path == "auras.spacing" then
				assert.equals(record.path, record.opt.inherit)
				assert.is_true(shared[record.path] == true, record.path .. " has no shared default")
				inherited = inherited + 1
			end
		end
		assert.is_true(inherited > 30)
		wb:SelectFeaturePage("@auraIcons", "style:auraBuffs")
		assert.is_not_nil(wb.navigationMessage:GetText():find("external icons of every frame", 1, true))
	end)

	it("only offers detailed adjustments on sections with available offset controls", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		wb:SelectSection("@layout")
		assert.is_false(wb.detailsCheck:GetFrame():IsShown())
		wb:SelectFeaturePage("@health", "style:shields")
		assert.is_false(wb.detailsCheck:GetFrame():IsShown())
		wb:SelectSection("raidTarget")
		local offset
		for _, row in ipairs(wb.inspector.page.rows) do
			if row.path == "raidTarget.offsetX" then offset = row end
		end
		assert.is_not_nil(offset)
		assert.is_true(wb.detailsCheck:GetFrame():IsShown())
		assert.is_false(offset.region:IsShown())
		wb.detailsCheck:GetFrame():RunScript("OnClick")
		assert.is_true(offset.region:IsShown())
		assert.is_true(wb.detailsCheck:GetValue())
		wb:SelectSection("@layout")
		assert.is_false(wb.detailsCheck:GetFrame():IsShown())
		wb:SelectSection("raidTarget")
		assert.is_true(wb.detailsCheck:GetValue())
		assert.is_true(offset.region:IsShown())
		wb.detailsCheck:GetFrame():RunScript("OnClick")
		assert.is_false(offset.region:IsShown())
	end)

	it("updates detail availability when real prerequisites change without revealing hidden controls", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		local schema = {
			{ key = "enabled", type = "toggle", default = false },
			{ key = "offsetX", type = "range", min = -10, max = 10, default = 0,
				hidden = function(values) return not values.enabled end },
		}
		local target = UF.Workbench.Inspector.TableTarget(schema, {})
		wb.inspector:SetTarget(target, "conditional-details", { paths = { "enabled", "offsetX" }, details = { offsetX = true } })
		assert.is_false(wb.detailsCheck:GetFrame():IsShown())
		target.set("enabled", true)
		wb.inspector:Refresh()
		assert.is_true(wb.detailsCheck:GetFrame():IsShown())
		wb.detailsCheck:GetFrame():RunScript("OnClick")
		assert.is_true(wb.inspector.page.rows[2].region:IsShown())
		target.set("enabled", false)
		wb.inspector:Refresh()
		assert.is_false(wb.detailsCheck:GetFrame():IsShown())
		assert.is_false(wb.inspector.page.rows[2].region:IsShown())
		target.set("enabled", true)
		wb.inspector:Refresh()
		assert.is_true(wb.detailsCheck:GetFrame():IsShown())
		assert.is_true(wb.detailsCheck:GetValue())
	end)

	it("disconnects cached pages from retired preview targets before another entry is created", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("bar.health")
		wb:SelectSection("row")
		local page, control = wb.inspector.page, wb.inspector.page.rows[1].control
		wb:Select("unit.player")
		assert.is_nil(page.target)
		assert.has_no_error(function() Helpers.Change(control, false) end)
		wb:Select("bar.health")
		wb:SelectSection("row")
		assert.equals(page, wb.inspector.page)
		Helpers.Change(control, false)
		assert.is_false(wb.handle.parts.row:IsEnabled())
	end)

	it("groups existing icon and effect paths without duplicating navigation or changing stores", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		local ids = {}
		for _, item in ipairs(wb.sections) do if item.id then ids[item.id] = true end end
		assert.is_true(ids["@states"])
		assert.is_true(ids["@health"])
		assert.is_nil(ids.raidTarget)
		assert.is_nil(ids.range)
		wb:SelectSection("@effects")
		assert.equals("Player > Indicators & States", wb.sectionTitle:GetText())
		local spell
		for _, row in ipairs(wb.inspector.page.rows) do if row.path == "range.spell" then spell = row end end
		assert.is_not_nil(spell)
		assert.is_false(spell.region:IsShown())
		wb.styleTarget.set("range.mode", "spell")
		assert.is_true(spell.region:IsShown())
		Helpers.Change(spell.control, "133")
		assert.equals("133", UF.Config:GetUnitConfig("player").range.spell)
		assert.is_true(spell.reset:IsShown())
		spell.reset:RunScript("OnClick")
		assert.is_nil(UF.Config:GetUnitConfig("player").range.spell)
		assert.is_false(spell.reset:IsShown())
	end)

	it("retains scroll per cached page and maps remembered schema sections to their new page", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		-- A short window, so the page scrolls in the inspector.
		wb.window:GetFrame():SetSize(1240, 300)
		Helpers.Mock.Advance(0.1)
		wb:SelectSection("@effects")
		local effects = wb.inspector.page
		wb.inspector.scroll:ScrollTo(60, true)
		assert.equals(60, wb.inspector.scroll:GetScroll())
		wb:SelectSection("raidTarget")
		assert.equals(0, wb.inspector.scroll:GetScroll())
		wb.inspector.scroll:ScrollTo(25, true)
		wb:SelectSection("range")
		assert.equals(effects, wb.inspector.page)
		assert.equals(60, wb.inspector.scroll:GetScroll())
		wb.state.section = "readyCheck"
		wb:Select("unit.player")
		assert.equals("@states", wb.state.section)
		wb:Select("unit.target")
		wb:SelectSection("@effects")
		for _, row in ipairs(wb.inspector.page.rows) do assert.is_false(row.path == "resting") end
	end)

	it("uses original ancestor visibility for mixed root and nested option references", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		local schema = {
			{ key = "hide", type = "toggle", default = false },
			{ key = "group", type = "group", hidden = function(root) return root.hide end, schema = {
				{ key = "enabled", type = "toggle", default = true },
				{ key = "value", type = "text", default = "", hidden = function(group) return not group.enabled end },
			} },
		}
		local config = {}
		local target = UF.Workbench.Inspector.TableTarget(schema, config)
		local selection = { paths = { "hide", "group.value" } }
		local inspector = wb.inspector
		inspector:SetTarget(target, "mixed", selection)
		local value = inspector.page.rows[2]
		assert.is_true(value.region:IsShown())
		target.set("group.enabled", false)
		inspector:Refresh()
		assert.is_false(value.region:IsShown())
		target.set("group.enabled", true)
		target.set("hide", true)
		inspector:Refresh()
		assert.is_false(value.region:IsShown(), "hidden ancestor is respected even without its header")
		assert.has_error(function() inspector:SetTarget(target, "invalid", { paths = { "missing" } }) end)
	end)

	it("retargets cached callbacks and releases discarded page controls on schema or page revisions", function()
		local UF, wb = Helpers.LoadWorkbench()
		wb:Open("unit.player")
		local schema = { { key = "value", type = "text", default = "" } }
		local old, current = {}, {}
		local first = UF.Workbench.Inspector.TableTarget(schema, old)
		local second = UF.Workbench.Inspector.TableTarget(schema, current)
		local inspector, selection = wb.inspector, { paths = { "value" } }
		inspector:SetTarget(first, "retarget", selection)
		local page, input = inspector.page, inspector.page.rows[1].control
		inspector:SetTarget(second, "retarget", selection)
		assert.equals(page, inspector.page)
		Helpers.Change(input, "new")
		assert.equals("new", current.value)
		assert.is_nil(old.value)
		second.revision = 2
		inspector:SetTarget(second, "retarget", selection)
		assert.is_true(input.released)
		assert.is_nil(page.target)
		assert.is_false(page.frame:IsShown())
		local replacement = inspector.page
		selection.revision = 1
		inspector:SetTarget(second, "retarget", selection)
		assert.is_nil(replacement.target)
		assert.is_false(replacement == inspector.page)
	end)
end)
