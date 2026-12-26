local Helpers = require("helpers")
local Mock = Helpers.Mock

local RENEW, MENDING = 139, 401859

describe("ClickGrid buff markers #buffs", function()
	local UF, CG, Markers

	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		Markers = CG.Markers
	end)

	local function Member() return CG.headers.party:GetAttribute("child1").Member end
	local function Slots() return CG:GetGridButton(Member()).slots end
	local function Save(list)
		assert.is_true(CG.Config.settings:Edit("slots", function(slots)
			wipe(slots)
			for index, marker in ipairs(list) do slots["slot" .. index] = marker end
		end))
	end
	local function Spells()
		local spells, slots = {}, CG.Config:Resolved().slots
		for index = 1, Markers.MAX do
			local marker = slots["slot" .. index]
			if Markers.Exists(marker) then spells[#spells + 1] = marker.spell end
		end
		return spells
	end

	describe("list", function()
		it("adds markers up to the maximum, each on a free place", function()
			local store, anchors = CG.Config.settings, {}
			for index = 1, Markers.MAX do
				assert.equals("slots.slot" .. index, Markers.Add(store))
				local anchor = CG.Config:Resolved().slots["slot" .. index].anchor
				assert.is_nil(anchors[anchor], anchor)
				anchors[anchor] = true
			end
			Markers.Add(store)
			assert.equals(Markers.MAX, Markers.Count(CG.Config:Resolved().slots))
			assert.is_true(UF.Schema.Find(CG.SlotSchema, "add").hidden(CG.Config:Resolved().slots))
		end)

		it("closes the gap of a removed marker and keeps every place", function()
			Save({ { enabled = true, spell = "139" }, { enabled = true, spell = "17" }, { enabled = true, spell = "774" } })
			assert.equals("slots.slot1", Markers.Remove(CG.Config.settings, 1))
			assert.same({ "17", "774" }, Spells())
			local slots = CG.Config:Resolved().slots
			assert.equals(16, slots.slot1.offsetX, "the old slot's default offset moves along")
			assert.equals(32, slots.slot2.offsetX)
			Markers.Remove(CG.Config.settings, 1)
			assert.equals("slots.add", Markers.Remove(CG.Config.settings, 1))
			assert.same({}, Spells())
		end)

		it("moves markers and stops at the ends", function()
			Save({ { enabled = true, spell = "139" }, { enabled = true, spell = "17" }, { enabled = true, spell = "774" } })
			assert.equals("slots.slot2", Markers.Move(CG.Config.settings, 3, -1))
			assert.same({ "139", "774", "17" }, Spells())
			assert.equals("slots.slot1", Markers.Move(CG.Config.settings, 1, -1))
			assert.equals("slots.slot3", Markers.Move(CG.Config.settings, 3, 1))
			assert.same({ "139", "774", "17" }, Spells())
		end)

		it("keeps an empty marker that is switched off", function()
			Markers.Add(CG.Config.settings)
			CG.Config:Set("slots.slot1.enabled", false)
			assert.equals(1, Markers.Count(CG.Config:Resolved().slots))
		end)
	end)

	it("shows the three slots of an old profile as the same icons", function()
		-- As v1.9.0 saved them: only what differs from its defaults.
		Save({ { enabled = true, spell = "139" }, { enabled = true, spell = "17", own = false, size = 20 },
			{ enabled = false, spell = "774", anchor = "BOTTOMRIGHT", offsetY = 3 } })
		assert.equals(3, Markers.Count(CG.Config:Resolved().slots))
		local slots = Slots()
		for index, want in ipairs({ { 14, 0, "HELPFUL|PLAYER" }, { 20, 16, "HELPFUL" } }) do
			local button = slots.buttons[index]
			assert.equals("icon", button.ufLook)
			assert.equals(want[1], button.ufIconFrame:GetWidth())
			local point, _, _, x, y = button:GetPoint()
			assert.same({ "TOPLEFT", want[2], 0 }, { point, x, y })
			assert.equals(want[3], slots.container.__state.slots["slot" .. index].filter)
		end
		assert.is_nil(slots.buttons[3], "a slot that was off stays off")
	end)

	it("tracks a buff set with every rank and its usual caster", function()
		Markers.Add(CG.Config.settings)
		CG.Config:Set("slots.slot1.track", "externals")
		assert.is_false(CG.Config:Resolved().slots.slot1.own)
		assert.is_true(Slots().candidates.slot1[10278])
		CG.Config:Set("slots.slot1.track", "heals")
		assert.is_true(CG.Config:Resolved().slots.slot1.own)
	end)

	describe("native slots", function()
		it("keeps one container with one slot per marker, the first on top", function()
			Save({ { enabled = true, spell = "139" }, { enabled = true, spell = "17", look = "square" },
				{ enabled = true, spell = "401859", look = "bar" }, { enabled = true, spell = "774", look = "number" } })
			local slots = Slots()
			local container = slots.container
			for index = 1, 4 do assert.is_not_nil(slots.buttons[index]) end
			assert.is_nil(slots.buttons[5])
			for index = 2, 4 do
				assert.is_true(slots.buttons[index - 1]:GetFrameLevel() > slots.buttons[index]:GetFrameLevel())
			end
			CG.Config:Set("slots.slot2.look", "health")
			assert.equals(container, slots.container)
		end)

		it("binds only the shown look's timers", function()
			Helpers.LoadAuraButtons()
			local slots = CG.Slots:New(UIParent, { slot1 = { enabled = true, spell = "139" } })
			local button = slots.buttons[1]
			assert.is_not_nil(button:GetIcon())
			slots:Apply({ slot1 = { enabled = true, spell = "139", look = "bar", width = 40, height = 6 } })
			assert.equals("bar", button.ufLook)
			assert.is_nil(button:GetIcon())
			assert.is_nil(button:GetDurationCooldown())
			assert.is_not_nil(button:GetDurationBar())
			assert.is_false(button.ufIconFrame:IsShown())
			assert.equals(40, button:GetWidth())
			slots:Apply({ slot1 = { enabled = true, spell = "139", look = "icon" } })
			assert.is_nil(button:GetDurationBar())
			assert.is_not_nil(button:GetIcon())
			assert.is_true(button.ufIconFrame:IsShown())
			assert.is_false(button.ufBar:IsShown())
			slots:Release()
		end)

		it("colours the health fill under the shields and follows a new bar texture", function()
			Save({ { enabled = true, spell = "139", look = "health", color = { 1, 0, 0, 1 }, opacity = 0.5 } })
			local bar = Member().uf:GetRow("health"):GetBar()
			local button = Slots().buttons[1]
			assert.equals(bar:GetStatusBar():GetStatusBarTexture(), select(2, button:GetPoint()))
			assert.is_true(button:GetFrameLevel() > bar:GetStatusBar():GetFrameLevel())
			assert.is_true(button:GetFrameLevel() < bar.segments[1].bar:GetFrameLevel())
			CG.Config:SetStyle("member", "health.bar.texture", "Blizzard")
			assert.equals(bar:GetStatusBar():GetStatusBarTexture(), select(2, button:GetPoint()))
		end)

		it("follows auras in combat, for every look", function()
			Helpers.LoadAuraButtons()
			for _, look in ipairs(Markers.LOOKS) do
				local slots = CG.Slots:New(UIParent, { slot1 = { enabled = true, spell = "139", look = look[1] } })
				slots:SetUnit("party1")
				assert.is_false(slots.buttons[1]:HasAuraInstance())
				Mock.inCombat = true
				Mock.State.AddAura("party1", { name = "Renew", spellId = RENEW, sourceUnit = "player" })
				assert.is_true(slots.buttons[1]:HasAuraInstance(), look[1])
				Mock.inCombat = false
				slots:Release()
				Mock.State.ClearAuras("party1")
			end
		end)

		it("asks for all auras again when the unit token stays the same", function()
			Save({ { enabled = true, spell = "139" } })
			local slots = Slots()
			slots:SetUnit("raid5")
			local updates = slots.container.__state.updates
			slots:SetUnit("raid5")
			assert.equals(updates + 1, slots.container.__state.updates)
		end)

		it("adds and restyles markers only once combat ends", function()
			Save({ { enabled = true, spell = "139" } })
			local slots = Slots()
			Mock.inCombat = true
			CG.Config:Set("slots.slot1.look", "square")
			CG.Config.settings:Edit("slots", function(all) all.slot2 = { enabled = true, spell = "17" } end)
			assert.equals("icon", slots.buttons[1].ufLook)
			assert.is_nil(slots.buttons[2])
			Mock.inCombat = false
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			assert.equals("square", slots.buttons[1].ufLook)
			assert.is_not_nil(slots.buttons[2])
		end)

		it("waits for the end of combat when applied directly in it", function()
			local slots = CG.Slots:New(UIParent, {})
			slots:SetUnit("party1")
			Mock.inCombat = true
			assert.has_no_error(function() slots:Apply({ slot1 = { enabled = true, spell = "139" } }) end)
			assert.is_nil(slots.container)
			Mock.inCombat = false
			Mock.FireEvent("PLAYER_REGEN_ENABLED")
			assert.equals("party1", slots.container:GetUnit())
			assert.is_not_nil(slots.buttons[1])
			slots:Release()
		end)
	end)

	describe("samples", function()
		local BUFFS = { { spellId = RENEW, icon = "renew", sourceUnit = "player", duration = 15, remaining = 9 } }

		it("draws every look from plain values without a native container", function()
			local slots = CG.Slots:New(UIParent, { slot1 = { enabled = true, spell = "139" } }, { live = false })
			for _, look in ipairs(Markers.LOOKS) do
				slots:Apply({ slot1 = { enabled = true, spell = "139", look = look[1] } })
				slots:ShowSample({ buffs = BUFFS })
				assert.is_true(slots.samples[1]:IsShown(), look[1])
				assert.equals(look[1], slots.samples[1].ufLook)
			end
			slots:Apply({ slot1 = { enabled = true, spell = "139", look = "bar" } })
			assert.equals(9, slots.samples[1].ufBar.timer:GetValue())
			slots:Apply({ slot1 = { enabled = true, spell = "139", look = "number" } })
			assert.equals("9s", slots.samples[1].ufNumber.text:GetText())
			assert.is_nil(slots.container)
			slots:Release()
		end)

		it("makes up a sample for a spell the sample member lacks", function()
			local slots = CG.Slots:New(UIParent, { slot1 = { enabled = true, spell = tostring(MENDING) },
				slot2 = { enabled = true, spell = "" } }, { live = false })
			slots:ShowSample({ buffs = BUFFS })
			assert.is_nil(slots.samples[1])
			slots:ShowSample({ buffs = BUFFS, markerSamples = true })
			assert.is_true(slots.samples[1]:IsShown())
			assert.is_nil(slots.samples[2], "a marker without a spell shows nothing")
			slots:Release()
		end)
	end)
end)

describe("ClickGrid buff markers in the Workbench #buffs #workbench", function()
	local CG, wb

	before_each(function()
		local _
		_, CG, wb = Helpers.LoadClickGrid(true)
		wb:Open("clickgrid.panel")
		wb:SelectFeaturePage("slots.add")
	end)

	local function Press(path)
		for _, row in ipairs(wb.inspector.page.rows) do
			if row.path == path then row.control:GetFrame():RunScript("OnClick"); return end
		end
		error("no control for " .. path)
	end

	it("adds, reorders and removes markers, and shows the one it changed", function()
		assert.equals("style:slots", wb.activeFeatureSection.id)
		Press("slots.add")
		assert.equals("style:slots.slot1", wb.activeFeatureSection.id)
		wb.styleTarget.set("slots.slot1.spell", "139")
		wb:SelectFeaturePage("slots.add")
		Press("slots.add")
		assert.equals("style:slots.slot2", wb.activeFeatureSection.id)
		wb.styleTarget.set("slots.slot2.spell", "17")
		Press("slots.slot2.up")
		assert.equals("style:slots.slot1", wb.activeFeatureSection.id)
		assert.equals("17", CG.Config:Resolved().slots.slot1.spell)
		Press("slots.slot1.remove")
		assert.equals("139", CG.Config:Resolved().slots.slot1.spell)
		Press("slots.slot1.remove")
		assert.equals("style:slots", wb.activeFeatureSection.id)
	end)

	it("lists only the markers in use, by spell and look", function()
		local page = wb.pageModel.byId["@auras"]
		assert.is_false(wb:SectionShown(page.byId["style:slots.slot1"]))
		Press("slots.add")
		assert.is_true(wb:SectionShown(page.byId["style:slots.slot1"]))
		assert.is_false(wb:SectionShown(page.byId["style:slots.slot2"]))
		wb.styleTarget.set("slots.slot1.spell", "139")
		wb.styleTarget.set("slots.slot1.look", "square")
		assert.equals("Renew, coloured square", CG.Markers.Summary(CG.Config:Resolved().slots.slot1))
		wb:SelectFeaturePage("@auras", "style:slots.slot2")
		assert.equals("@overview", wb.activeFeatureSection.id)
		assert.is_true(wb:ValidateCatalogue())
	end)
end)
