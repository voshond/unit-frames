local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid Workbench", function()
	local UF, CG, wb
	before_each(function() UF, CG, wb = Helpers.LoadClickGrid(true); wb:Open("clickgrid.panel") end)

	-- Anchors size the stage, so a test gives it a size of its own, then lets
	-- a frame step resize what its anchors hold.
	local function SizeStage(width, height)
		wb.stage:ClearAllPoints()
		wb.stage:SetPoint("TOPLEFT")
		wb.stage:SetSize(width, height)
		Mock.Advance(0.1)
	end

	it("edits ready-check icon and member tint destinations through their owning stores on one feature page", function()
		local model = wb:GetCatalogue().models["clickgrid.panel"]
		local icon = model.owners["style|indicators.ready"]
		local tint = model.owners["member|readyCheck.enabled"]
		assert.is_not_nil(tint)
		assert.equals(icon.pageId, tint.pageId)
		local session = wb.session
		local function Control(path)
			for _, row in ipairs(wb.inspector.page.rows) do if row.path == path and row.control then return row end end
		end
		wb:OpenDestination(icon)
		Helpers.Change(Control(icon.path).control, false)
		assert.is_false(CG.Config:Get().indicators.ready)
		assert.is_nil(CG.Config:GetStyle("member").indicators)
		wb:OpenDestination(tint)
		Helpers.Change(Control(tint.path).control, false)
		assert.is_false(CG.Config:GetStyle("member").readyCheck.enabled)
		Control(tint.path).reset:RunScript("OnClick")
		assert.is_nil(CG.Config:GetStyle("member").readyCheck)
		assert.equals(session, wb.session)
		local row = Control(tint.path)
		local control = row.control
		wb:Select("unit.player")
		Helpers.Change(control, false)
		assert.is_nil(CG.Config:GetStyle("member").readyCheck)
	end)

	it("routes member aura links to the canonical panel page and keeps member targets independent", function()
		wb:Select("clickgrid.member")
		wb:SelectSection("@auras")
		assert.equals("clickgrid.panel", wb.entry.id)
		assert.equals("@auras", wb.state.section)
		local member = wb:GetCatalogue().models["clickgrid.member"]
		local target = wb:GetCatalogue().models["clickgrid.target"]
		assert.is_nil(member.owners["style|auras.enabled"])
		assert.is_not_nil(target.owners["style|auras.enabled"])
	end)

	it("renders matching flat-grid column headings outside the single backdrop", function()
		CG.Config:Set("panel.mode", "flat")
		CG.Config:Set("panel.columns", 5)
		CG.Config:Set("panel.rows", 5)
		Mock.inRaid, Mock.groupSize = true, 25
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		Helpers.BuildRaid()
		wb.dataTarget.set("count", 25)
		local preview, header = wb.handle, CG.headers.raid
		assert.is_false(preview.labels.raid:IsShown())
		assert.is_false(CG:GetHeaderTitles(header).label:IsShown())
		for column = 1, 5 do
			assert.equals("Group " .. column, preview.labels["column" .. column]:GetText())
			assert.equals("Group " .. column, CG:GetHeaderTitles(header).columns[column]:GetText())
			assert.equals(preview.layout.cellWidth, preview.labels["column" .. column]:GetWidth())
		end
		local cfg = CG.Config:Resolved()
		local section = preview.layout.sections.raid
		local _, _, _, x, y = preview.labels.column2:GetPoint()
		assert.equals(section.x + preview.layout.cellWidth + cfg.panel.spacingX, x)
		assert.equals(-section.y + cfg.titles.gap + cfg.border.padding, y)
		assert.equals(-CG.Layout.TitleHeight(cfg.titles), select(5, preview.background:GetPoint()))
		CG.Config:Set("titles.group2", "Healers")
		assert.equals("Healers", preview.labels.column2:GetText())
		assert.equals("Healers", CG:GetHeaderTitles(header).columns[2]:GetText())
		CG.Config:Set("titles.enabled", false)
		assert.is_false(preview.labels.column2:IsShown())
		assert.is_false(CG:GetHeaderTitles(header).columns[2]:IsShown())
		CG.Config:Set("panel.mode", "subgroups")
		assert.is_false(preview.labels.column2:IsShown())
		assert.is_false(CG:GetHeaderTitles(header).columns[2]:IsVisible())
	end)

	it("previews five-by-five preferences with safe overflow rather than rewriting either control", function()
		CG.Config:Set("panel.mode", "flat")
		wb.styleTarget.set("panel.columns", 5)
		wb.styleTarget.set("panel.rows", 5)
		wb.dataTarget.set("count", 25)
		local grid = wb.handle.layout.sections.raid.grid
		assert.equals(5, grid.columns)
		assert.equals(5, grid.rows)
		wb.dataTarget.set("count", 40)
		grid = wb.handle.layout.sections.raid.grid
		assert.equals(8, grid.columns)
		assert.equals(5, grid.rows)
		assert.equals(5, CG.Config:Resolved().panel.columns)
		assert.equals(5, CG.Config:Resolved().panel.rows)
		CG.Config:Set("panel.flow", "across")
		grid = wb.handle.layout.sections.raid.grid
		assert.equals(5, grid.columns)
		assert.equals(8, grid.rows)
		assert.equals(40, #wb.handle.cells)
		wb.dataTarget.set("count", 25)
		assert.equals(5, wb.handle.layout.sections.raid.grid.rows)
		assert.is_false(wb.handle.cells[26].frame:IsShown())
	end)

	it("fits the whole configured raid grid inside the stage instead of clipping its first columns", function()
		Helpers.JoinRaid({ 1 })
		SizeStage(700, 400)
		wb:GetDB().stage.scale = 2
		CG.Config:SetStyle("member", "width", 600)
		wb.dataTarget.set("count", 40)
		local preview = wb.handle
		local width, height = preview.frame:GetSize()
		local expected = math.min(2, 668 / width, 368 / height)
		assert.equals(expected, wb.holder:GetScale())
		assert.equals(2, wb:GetDB().stage.scale)
		assert.same({ "CENTER", wb.holder, "CENTER", 0, 0 }, { preview.frame:GetPoint() })
		assert.same({ "TOPLEFT", preview.frame, "TOPLEFT", preview.layout.sections.group2.x,
			-preview.layout.sections.group2.y }, { preview.cells[6].frame:GetPoint() })
		assert.equals(600, CG.headers.group1:GetAttribute("child1").Member:GetWidth())
		assert.equals(1, CG.panel:GetScale())
		SizeStage(400, 300)
		assert.equals(math.min(2, 368 / width, 268 / height), wb.holder:GetScale())
		CG.Config:Set("panel.mode", "flat")
		width, height = preview.frame:GetSize()
		assert.equals(math.min(2, 368 / width, 268 / height), wb.holder:GetScale())
	end)

	it("refits on count changes and restores normal scale after leaving the group preview", function()
		SizeStage(500, 400)
		wb.dataTarget.set("count", 40)
		assert.is_true(wb.holder:GetScale() < 1)
		wb.dataTarget.set("count", 1)
		assert.equals(1, wb.holder:GetScale())
		local old = wb.handle
		wb:Select("clickgrid.member")
		assert.is_nil(old.frame:GetScript("OnSizeChanged"))
		assert.is_true(wb.entry.fitToStage)
		wb:GetDB().stage.scale = 1.5
		wb:Select("unit.player")
		assert.equals(1.5, wb.holder:GetScale())
	end)

	it("defers stage fitting during combat and resumes without touching native aura dimensions", function()
		SizeStage(700, 400)
		wb.dataTarget.set("count", 40)
		local before = wb.holder:GetScale()
		Mock.inCombat = true
		SizeStage(400, 300)
		assert.equals(before, wb.holder:GetScale())
		assert.is_true(wb.pendingStageFit)
		Mock.inCombat = false
		wb:OnUpdate(0.01)
		assert.is_nil(wb.pendingStageFit)
		local width, height = wb.handle.frame:GetSize()
		assert.equals(math.min(1, 368 / width, 268 / height), wb.holder:GetScale())
	end)

	it("shares custom title text and styling with live headers", function()
		Helpers.JoinRaid({ 1 })
		wb.dataTarget.set("count", 10)
		wb.styleTarget.set("titles.group1", "Healing team")
		CG.Config:Set("titles.size", 17)
		CG.Config:Set("titles.outline", "OUTLINE")
		CG.Config:Set("titles.color", { 0.2, 0.4, 0.6, 0.8 })
		CG.Config:Set("titles.alignment", "RIGHT")
		CG.Config:Set("titles.shadow", false)
		local live, preview = CG:GetHeaderTitles(CG.headers.group1).label, wb.handle.labels.group1
		assert.equals("Healing team", live:GetText())
		assert.equals(live:GetText(), preview:GetText())
		assert.equals("Group 2", wb.handle.labels.group2:GetText())
		assert.same(live.__state.font, preview.__state.font)
		assert.equals(17, preview.__state.font[2])
		assert.equals("OUTLINE", preview.__state.font[3])
		assert.same({ 0.2, 0.4, 0.6, 0.8 }, preview.__state.textColor)
		assert.equals(CG.layout.sections.group1.grid.width, preview:GetWidth())
		CG.Config:Set("titles.enabled", false)
		assert.is_false(preview:IsShown())
		assert.is_false(live:IsShown())
		CG.Config:Set("titles.enabled", true)
		assert.is_true(preview:IsShown())
		assert.is_true(CG.Config:Set("titles.outline", ""))
		assert.equals("", preview.__state.font[3])
	end)

	it("keeps below-title preview placement inside the solo panel", function()
		wb.dataTarget.set("count", 1)
		CG.Config:Set("titles.position", "below")
		CG.Config:Set("titles.offsetX", 4)
		CG.Config:Set("titles.offsetY", -2)
		local preview, cfg = wb.handle, CG.Config:Resolved()
		local section = preview.layout.sections.party
		assert.same({ "TOPLEFT", preview.frame, "TOPLEFT", section.x + 4,
			-section.y - preview.layout.cellHeight - cfg.titles.gap - cfg.border.padding - 2 }, { preview.labels.party:GetPoint() })
		assert.equals(preview.layout.solo.height, preview.frame:GetHeight())
	end)

	it("fits party previews to occupied rows for sample and live sources", function()
		for _, flow in ipairs({ "down", "across" }) do
			CG.Config:Set("panel.flow", flow)
			CG.Config:Set("titles.position", "below")
			for _, source in ipairs({ "static", "animated", "live" }) do
				wb.dataTarget.set("source", source)
				for _, count in ipairs({ 2, 5, 3, 1 }) do
					Mock.inParty, Mock.groupSize = count > 1, count
					wb.dataTarget.set("count", count)
					local preview, cfg = wb.handle, CG.Config:Resolved()
					local section = preview.layout.sections.party
					assert.equals(count, section.grid.rows)
					assert.equals(section.grid.height + CG.Layout.TitleHeight(cfg.titles)
						+ 2 * cfg.border.padding, preview.frame:GetHeight())
					assert.same({ "TOPLEFT", preview.frame, "TOPLEFT", section.x + cfg.titles.offsetX,
						-section.y - section.grid.height - cfg.titles.gap - cfg.border.padding + cfg.titles.offsetY },
						{ preview.labels.party:GetPoint() })
					if preview.cells[count + 1] then assert.is_false(preview.cells[count + 1].frame:IsShown()) end
				end
			end
		end
	end)

	it("renders enemy targets with NPC reaction colors instead of an absent class token", function()
		assert.has_error(function() C_ClassColor.GetClassColor(nil) end)
		CG.Config:SetStyle("target", "shown", true)
		local target = wb.handle.cells[1].target:GetRow("health"):GetBar()
		assert.same(UF.Config:GetTheme().colors.hostile, target.bar.__state.color)
		assert.has_no_error(function()
			wb:Select("clickgrid.target")
			wb.dataTarget.set("source", "animated")
			wb:OnUpdate(0.2)
		end)
		assert.same(UF.Config:GetTheme().colors.hostile, wb.handle.cells[1].target:GetRow("health"):GetBar().bar.__state.color)
		assert.same({ 0.5, 0.5, 0.5 }, { UF.Colors.Class(nil) })
		assert.same({ UF.Colors.Class("MAGE") }, { UF.Colors.Class(Mock.Secret("MAGE")) })
	end)

	it("does not populate hidden targets in static, animated or live previews", function()
		local target = wb.handle.cells[1].target
		local showSample, showLive = UF.Units.ShowSample, wb.handle.ShowLive
		local samples, liveUpdates = 0, 0
		UF.Units.ShowSample = function(self, uf, values)
			if uf == target then samples = samples + 1 end
			return showSample(self, uf, values)
		end
		wb.handle.ShowLive = function(self, uf, ...)
			if uf == target then liveUpdates = liveUpdates + 1 end
			return showLive(self, uf, ...)
		end
		wb.handle:Apply()
		wb.dataTarget.set("source", "animated")
		wb:OnUpdate(0.2)
		assert.equals(0, samples)
		assert.is_false(target:GetFrame():IsShown())
		CG.Config:SetStyle("target", "shown", true)
		assert.is_true(samples > 0)
		CG.Config:SetStyle("target", "shown", false)
		samples = 0
		wb:OnUpdate(0.2)
		assert.equals(0, samples)
		wb.dataTarget.set("source", "live")
		wb:OnUpdate(0.2)
		assert.equals(0, liveUpdates)
		CG.Config:SetStyle("target", "shown", true)
		assert.is_true(liveUpdates > 0)
	end)

	it("does not tick or apply config after a preview failed to build", function()
		local entry = wb.entries["clickgrid.panel"]
		local create = entry.create
		entry.create = function() error("preview construction failed") end
		assert.has_error(function() wb:Select("clickgrid.panel") end)
		entry.create = create
		assert.is_nil(wb.session)
		assert.has_no_error(function()
			wb:OnUpdate(0.005)
			CG.Config:Set("panel.columns", 2)
		end)
		assert.equals(0, wb.entryState.time)
		assert.has_no_error(function() wb:Select("clickgrid.panel"); wb:OnUpdate(0.005) end)
		assert.is_not_nil(wb.handle)
	end)

	it("uses saved settings for panel and both bar styles", function()
		assert.is_not_nil(wb.entries["clickgrid.bindings"])
		wb.styleTarget.set("panel.columns", 2)
		assert.equals(2, CG.Config:Resolved().panel.columns)
		wb:Select("clickgrid.member")
		wb.styleTarget.set("width", 205)
		assert.equals(205, wb.handle.cells[1].member:GetFrame():GetWidth())
		assert.equals(205, CG.headers.party:GetAttribute("child1").Member:GetWidth())
	end)

	it("matches role placement in previews and removes name reservations when released", function()
		local cell = wb.handle.cells[1]
		local role = cell.status.GroupRoleIndicator
		local name = cell.member:GetRow("health"):GetText("left")
		assert.equals(16, name.leadingSpace)
		-- Sample member 1: marker 12, role 14 and leader 14 at the top, 44 wide.
		CG.Config:Set("indicators.rolePosition", "TOP")
		local frame = cell.member:GetFrame()
		assert.same({ "CENTER", frame, "TOP", -16, 0 }, { cell.member:GetPart("raidTarget"):GetFrame():GetPoint() })
		assert.same({ "CENTER", frame, "TOP", -1, 0 }, { role:GetParent():GetPoint() })
		assert.same({ "CENTER", frame, "TOP", 15, 0 }, { cell.status.LeaderIndicator:GetParent():GetPoint() })
		assert.equals(0, name.leadingSpace)
		CG.Config:Set("indicators.rolePosition", "NAME")
		assert.equals(16, name.leadingSpace)
		CG.Config:SetStyle("member", "health.left.enabled", false)
		assert.is_false(role:GetParent():IsShown())
		assert.equals(0, name.leadingSpace)
		CG.Config:SetStyle("member", "health.left.enabled", true)
		assert.equals(16, name.leadingSpace)
		local status = cell.status
		wb:Select("unit.player")
		assert.equals(0, name.leadingSpace)
		assert.is_true(status.released)
		assert.is_false(status:GetFrame():IsShown())
	end)

	it("matches leader placement in samples and cleans up combined name reservations", function()
		CG.Config:Set("indicators.leaderPosition", "NAME")
		local cell = wb.handle.cells[1]
		local name = cell.member:GetRow("health"):GetText("left")
		assert.equals(32, name.leadingSpace)
		assert.is_true(cell.status.LeaderIndicator:IsShown())
		assert.is_true(wb.handle.cells[2].status.AssistantIndicator:IsShown())
		assert.is_false(wb.handle.cells[2].status.LeaderIndicator:IsShown())
		CG.Config:Set("indicators.leaderPosition", "TOP")
		assert.same({ "CENTER", cell.member:GetFrame(), "TOP", 7, 0 }, { cell.status.LeaderIndicator:GetParent():GetPoint() })
		assert.equals(16, name.leadingSpace)
		CG.Config:Set("indicators.leaderPosition", "NAME")
		wb:Select("unit.player")
		assert.equals(0, name.leadingSpace)
		assert.is_false(cell.status.LeaderIndicator:GetParent():IsVisible())
	end)

	it("samples ready checks, the dead and ghosts in grouped edge icons", function()
		CG.Config:Set("indicators.readyPosition", "TOP")
		CG.Config:Set("indicators.readySize", 14)
		local function Atlas(icon)
			for i = #icon.__calls, 1, -1 do
				if icon.__calls[i][1] == "SetAtlas" then return icon.__calls[i][2] end
			end
		end
		local second, third, fifth = wb.handle.cells[2], wb.handle.cells[3], wb.handle.cells[5]
		-- Member 2 has no marker: assistant 14 + gap 2 + ready check 14.
		local ready = second.status.ReadyCheckIndicator
		assert.is_true(ready:IsShown())
		assert.same({ "CENTER", second.member:GetFrame(), "TOP", -8, 0 }, { second.status.AssistantIndicator:GetParent():GetPoint() })
		assert.same({ "CENTER", second.member:GetFrame(), "TOP", 8, 0 }, { ready:GetParent():GetPoint() })
		local dead, ghost = third.status.UFCG_DeathIndicator, fifth.status.UFCG_DeathIndicator
		assert.is_true(dead:IsShown())
		assert.is_true(ghost:IsShown())
		assert.equals("RaidFrame-Icon-Rez", Atlas(dead))
		assert.equals(Atlas(dead), Atlas(ghost))
		assert.is_false(wb.handle.cells[4].status.UFCG_DeathIndicator:IsShown())
		assert.same({ "CENTER", third.member:GetFrame(), "TOP", -8, 0 }, { dead:GetParent():GetPoint() })
		assert.same({ "CENTER", third.member:GetFrame(), "TOP", 8, 0 }, { third.status.ResurrectIndicator:GetParent():GetPoint() })
		CG.Config:Set("indicators.death", false)
		assert.is_false(dead:IsShown())
		assert.is_false(dead:GetParent():IsShown())
		CG.Config:Set("indicators.readyOrder", 1)
		assert.same({ "CENTER", second.member:GetFrame(), "TOP", -8, 0 }, { ready:GetParent():GetPoint() })
		wb.dataTarget.set("source", "animated")
		wb:OnUpdate(0.2)
		assert.same({ "CENTER", second.member:GetFrame(), "TOP", -8, 0 }, { ready:GetParent():GetPoint() })
	end)

	it("previews green resurrection text and clears it on toggles and release", function()
		local third, fourth = wb.handle.cells[3], wb.handle.cells[4]
		local text = third.member:GetRow("health"):GetText("left")
		assert.same({ 0, 1, 0, 1 }, text:GetFrame().__state.textColor)
		assert.same({ 1, 1, 1, 1 }, fourth.member:GetRow("health"):GetText("left"):GetFrame().__state.textColor)
		assert.is_true(fourth.status.SummonIndicator:IsShown())
		assert.same({ "CENTER", fourth.member:GetFrame(), "TOP", 0, 0 }, { fourth.status.SummonIndicator:GetParent():GetPoint() })
		CG.Config:Set("indicators.resurrectionText", false)
		assert.equals("dead", third.member:GetUnitState(), "the dead sample member")
		assert.same({ text:BaseColor() }, text:GetFrame().__state.textColor, "back to the ghost-tinted colour")
		CG.Config:Set("indicators.resurrectionText", true)
		assert.same({ 0, 1, 0, 1 }, text:GetFrame().__state.textColor)
		CG.Config:Set("indicators.resurrection", false)
		assert.same({ text:BaseColor() }, text:GetFrame().__state.textColor)
		assert.same({ "CENTER", third.member:GetFrame(), "TOP", 0, 0 }, { third.status.UFCG_DeathIndicator:GetParent():GetPoint() })
		CG.Config:Set("indicators.resurrection", true)
		wb.dataTarget.set("source", "animated")
		wb:OnUpdate(0.2)
		assert.same({ 0, 1, 0, 1 }, text:GetFrame().__state.textColor)
		third.status:HideIndicators()
		assert.same({ text:BaseColor() }, text:GetFrame().__state.textColor)
		third.status:ShowSample(3)
		wb:Select("unit.player")
		assert.is_nil(text.colorCondition)
	end)

	it("previews 40 members, animated timers, configured slots and full-health shields #shields", function()
		wb.dataTarget.set("count", 40)
		assert.equals(40, #wb.handle.cells)
		CG.Config:Set("slots.slot1.spell", "139")
		CG.Config:Set("slots.slot1.enabled", true)
		wb:UpdateData()
		local cell = wb.handle.cells[1]
		assert.is_true(cell.slots.samples[1]:IsShown())
		local remaining = cell.member:GetPart("auras").previewData.buffs[3].remaining
		wb:OnUpdate(0.2)
		assert.equals(remaining, cell.member:GetPart("auras").previewData.buffs[3].remaining)
		wb.dataTarget.set("source", "animated")
		wb:OnUpdate(0.2)
		assert.is_true(remaining ~= cell.member:GetPart("auras").previewData.buffs[3].remaining)
		CG.Config:SetStyle("member", "health.bar.segments.absorb.placement", "append")
		wb.dataTarget.set("source", "static")
		assert.equals(28800, cell.member:GetRow("health"):GetBar():GetStatusBar().__state.max)
	end)

	it("shows live opaque data without secret arithmetic and defers source changes in combat", function()
		CG.headers.party:Assign(1, "player")
		assert.has_no_error(function() wb.dataTarget.set("source", "live") end)
		assert.is_true(Mock.IsSecret(wb.handle.cells[1].member:GetRow("health"):GetBar():GetStatusBar().__state.value))
		Mock.inCombat = true
		assert.has_no_error(function()
			wb.dataTarget.set("count", 40)
			wb.dataTarget.set("source", "static")
			wb:Select("clickgrid.target")
		end)
		assert.equals(0, #wb.handle.cells)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(#wb.handle.cells > 0)
		assert.is_nil(next(CG.retiredPreviews))
	end)

	it("previews only the populated subgroups of sparse live raids", function()
		Helpers.JoinRaid({ 8, 3 })
		CG.headers.group8:Assign(1, "raid1")
		CG.headers.group3:Assign(1, "raid2")
		wb.dataTarget.set("source", "live")
		local preview = wb.handle
		assert.same({ 3, 8 }, preview.layout.groups)
		assert.equals(10, #preview.cells)
		assert.equals("raid2", preview.cells[1].member:GetPart("auras").containers.buffs:GetUnit())
		assert.equals("raid1", preview.cells[6].member:GetPart("auras").containers.buffs:GetUnit())
		assert.is_true(preview.labels.group3:IsShown())
		assert.is_true(preview.labels.group8:IsShown())
		assert.is_false(preview.labels.group1 ~= nil and preview.labels.group1:IsShown())
		assert.equals(preview.layout.sections.group3.x, preview.layout.sections.group8.x
			- preview.layout.sections.group8.grid.width - CG.Config:Resolved().panel.spacingX)
	end)

	it("releases old previews and their native aura subscriptions when switching entries", function()
		local old = wb.handle
		wb:Select("clickgrid.bindings")
		assert.is_true(old.released)
		assert.is_nil(CG.previews[old])
		assert.is_false(old.cells[1].slots.container:IsEnabled())
		wb.styleTarget.set("friendly.action", "spell")
		wb.styleTarget.set("friendly.spell", "2061")
		assert.equals("Flash Heal", CG.headers.party:GetAttribute("child1").Member:GetAttribute("spell-heal1"))
		assert.has_no_error(function() wb:Select("unit.player"); wb:Select("clickgrid.bindings") end)
	end)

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
		SizeStage(1000, 600)
		local wide, tall = Cell("1:1"):GetWidth(), Cell("1:1"):GetHeight()
		assert.equals(180, wide)
		assert.equals(select(4, Cell("1:1"):GetPoint()) + wide + 3, select(4, Cell("1:2"):GetPoint()))
		assert.is_true(tall > 30 and tall <= 52)
		assert.equals("Left", handle.columns[1]:GetText())
		assert.equals("Alt+Ctrl+Shift", handle.rows[8]:GetText())
		SizeStage(500, 300)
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
		assert.same({ action = "spell", spell = "2061" }, CG.Config:GetBindings().wheeldown.shift.friendly)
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

	it("restyles only the ClickGrid entries when ClickGrid settings change", function()
		wb:Select("unit.player")
		local session = wb.session
		CG.Config:Set("panel.columns", 3)
		assert.equals(session, wb.session)
		assert.is_false(session.released == true)
	end)

	it("registers entries when Workbench was loaded before the companion", function()
		local core, workbench = Helpers.LoadWorkbench()
		Helpers.LoadToc("UnitFrames_ClickGrid/UnitFrames_ClickGrid.toc", "UnitFrames_ClickGrid")
		Mock.FireEvent("ADDON_LOADED", "UnitFrames_ClickGrid")
		Mock.FireEvent("PLAYER_LOGIN")
		assert.is_not_nil(workbench.entries["clickgrid.panel"])
		assert.equals(core.ClickGrid, UnitFrames.ClickGrid)
	end)
end)
