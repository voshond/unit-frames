local Helpers = require("helpers")
local Mock = Helpers.Mock

local RAID_KEYS = { "group1", "group2", "group3", "group4", "group5", "group6", "group7", "group8" }

describe("ClickGrid lazy raid headers", function()
	local UF, CG
	before_each(function() UF, CG = Helpers.LoadClickGrid() end)

	local function Keys()
		local keys = {}
		for key in pairs(CG.headers) do keys[#keys + 1] = key end
		table.sort(keys)
		return keys
	end

	local function RosterDriver() return CG.panel.__state.drivers.roster end

	it("builds only the party header for a solo character", function()
		assert.same({ "party" }, Keys())
		assert.equals(1, #UF.oUF.headers)
		assert.is_false(CG.raidReady)
		assert.is_nil(RosterDriver():find("group:raid", 1, true))
		assert.equals("custom show", CG.headers.party.visibility)
	end)

	it("keeps a party on the party header", function()
		Mock.inParty, Mock.groupSize = true, 5
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		assert.same({ "party" }, Keys())
	end)

	it("builds the subgroup headers when a raid forms out of combat", function()
		Helpers.JoinRaid({ 1, 1, 2 })
		for _, key in ipairs(RAID_KEYS) do assert.is_not_nil(CG.headers[key], key) end
		assert.is_true(CG.raidReady)
		assert.is_not_nil(RosterDriver():find("[group:raid] raid; ", 1, true))
		assert.equals("custom [group:raid] hide; show", CG.headers.party.visibility)
		assert.equals("custom [group:raid] show; hide", CG.headers.group2.visibility)
		assert.is_true(CG.headers.group2:GetAttribute("showRaid"))
		local member = CG.headers.group2:GetAttribute("child1").Member
		assert.is_nil(CG:GetGridButton(member).inactive)
	end)

	it("builds the flat raid and tank headers for a flat layout", function()
		CG.Config:Set("panel.mode", "flat")
		CG.Config:Set("panel.tanks", true)
		assert.same({ "party" }, Keys())
		Helpers.JoinRaid({ 1, 1 })
		assert.same({ "party", "raid", "tanks" }, Keys())
		assert.is_true(CG.raidReady)
	end)

	it("builds the raid headers when a full party converts to a raid", function()
		Mock.inParty, Mock.groupSize = true, 5
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		Helpers.JoinRaid({ 1, 1, 1, 1, 1 })
		assert.is_not_nil(CG.headers.group1)
	end)

	it("keeps the party header until combat ends when a raid forms in combat", function()
		Mock.inParty, Mock.groupSize = true, 3
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		Mock.inCombat = true
		assert.has_no_error(function() Helpers.JoinRaid({ 1, 1, 1, 2 }) end)
		assert.same({ "party" }, Keys())
		assert.equals("custom show", CG.headers.party.visibility)
		assert.is_nil(RosterDriver():find("group:raid", 1, true))
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		Helpers.BuildRaid()
		assert.is_not_nil(CG.headers.group2)
		assert.is_true(CG.raidReady)
		assert.equals("custom [group:raid] hide; show", CG.headers.party.visibility)
		assert.is_not_nil(RosterDriver():find("[group:raid] raid; ", 1, true))
		assert.is_nil(CG:GetGridButton(CG.headers.group2:GetAttribute("child1").Member).inactive)
	end)

	it("keeps separate pets on party units until the raid headers exist", function()
		CG.Config:SetStyle("pet", "display", "group")
		assert.same({ "party", "pets" }, Keys())
		assert.is_false(CG.headers.pets:GetAttribute("showRaid"))
		Helpers.JoinRaid({ 1, 1 })
		assert.is_true(CG.headers.pets:GetAttribute("showRaid"))
	end)

	it("builds headers a raid needs after a layout change", function()
		Helpers.JoinRaid({ 1, 1 })
		assert.is_nil(CG.headers.raid)
		CG.Config:Set("panel.mode", "flat")
		Helpers.BuildRaid()
		assert.is_not_nil(CG.headers.raid)
		assert.is_true(CG.raidReady)
	end)

	-- Announces a raid without running the frames that build its cells.
	local function FormRaid(subgroups)
		Mock.inRaid, Mock.groupSize, Mock.raidSubgroups = true, #subgroups, subgroups
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
	end

	local function RunFrame() CG.raidBuilder:RunScript("OnUpdate", 0.016) end

	local function Members()
		local count = 0
		for _, frame in ipairs(CG.frames) do
			if CG:GetGridButton(frame).kind == "member" then count = count + 1 end
		end
		return count
	end

	it("builds two raid cells per frame and keeps the party shape until all exist", function()
		FormRaid({ 1, 1, 2 })
		assert.equals(5, Members())
		for cells = 2, 40, 2 do
			assert.is_true(CG.raidBuilder:IsShown())
			assert.is_false(CG.raidReady)
			assert.equals("custom show", CG.headers.party.visibility)
			RunFrame()
			assert.equals(5 + cells, Members())
		end
		assert.is_false(CG.raidReady)
		RunFrame()
		assert.is_true(CG.raidReady)
		assert.is_false(CG.raidBuilder:IsShown())
		assert.equals("custom [group:raid] hide; show", CG.headers.party.visibility)
		assert.equals("custom [group:raid] show; hide", CG.headers.group8.visibility)
	end)

	it("spreads the flat grid too, though it is one header", function()
		CG.Config:Set("panel.mode", "flat")
		FormRaid({ 1, 1 })
		RunFrame()
		assert.is_not_nil(CG.headers.raid:GetAttribute("child2"))
		assert.is_nil(CG.headers.raid:GetAttribute("child3"))
		Helpers.BuildRaid()
		assert.is_not_nil(CG.headers.raid:GetAttribute("child40"))
		assert.is_nil(CG.headers.raid:GetAttribute("child41"))
	end)

	it("styles and binds the cells while it builds, so the last layout restyles none", function()
		CG.Config:SetAction(2, "shift", "friendly", { action = "spell", spell = "2061" })
		FormRaid({ 1 })
		while CG.building and Members() < 45 do RunFrame() end
		local member = CG.headers.group8:GetAttribute("child5").Member
		assert.equals("Flash Heal", member:GetAttribute("shift-spell-heal2"))
		local applies = 0
		for _, frame in ipairs(CG.frames) do
			local apply = frame.uf.Apply
			frame.uf.Apply = function(...) applies = applies + 1; return apply(...) end
		end
		RunFrame()
		assert.is_true(CG.raidReady)
		assert.equals(0, applies)
	end)

	it("keeps built cells through roster updates and restyles them after a setting", function()
		FormRaid({ 1 })
		RunFrame()
		local member = CG.headers.group1:GetAttribute("child1").Member
		FormRaid({ 1, 2, 3 })
		assert.is_nil(CG:GetGridButton(member).inactive)
		assert.is_true(CG:GetGridButton(member).refreshed)
		CG.Config:SetStyle("member", "width", 191)
		Helpers.BuildRaid()
		assert.equals(191, member.uf.resolved.width)
		assert.equals(191, CG.headers.group8:GetAttribute("child5").Member.uf.resolved.width)
	end)

	it("pauses in combat and goes on after it", function()
		FormRaid({ 1, 2 })
		RunFrame()
		Mock.inCombat = true
		assert.has_no_error(RunFrame)
		assert.equals(7, Members())
		assert.is_false(CG.raidBuilder:IsShown())
		assert.is_false(CG.raidReady)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(CG.raidBuilder:IsShown())
		Helpers.BuildRaid()
		assert.is_true(CG.raidReady)
		assert.equals(45, Members())
	end)

	it("stops when the raid ends and goes on with the next one", function()
		FormRaid({ 1, 2 })
		RunFrame()
		Mock.inRaid, Mock.groupSize, Mock.raidSubgroups = false, 0, nil
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		assert.is_false(CG.raidBuilder:IsShown())
		assert.is_true(CG:GetGridButton(CG.headers.group1:GetAttribute("child1").Member).inactive)
		Helpers.JoinRaid({ 1, 2 })
		assert.is_true(CG.raidReady)
		assert.equals(45, Members())
		assert.is_nil(CG:GetGridButton(CG.headers.group1:GetAttribute("child1").Member).inactive)
	end)

	it("waits while the UI is hidden", function()
		FormRaid({ 1 })
		UIParent:Hide()
		RunFrame()
		assert.equals(5, Members())
		UIParent:Show()
		RunFrame()
		assert.equals(7, Members())
	end)

	it("creates only the tank cells the section can show, and more when it grows", function()
		CG.Config:Set("panel.tanks", true)
		CG.Config:Set("panel.tankSlots", 3)
		Helpers.JoinRaid({ 1, 1 })
		local tanks = CG.headers.tanks
		assert.is_not_nil(tanks:GetAttribute("child3"))
		assert.is_nil(tanks:GetAttribute("child4"))
		local first = tanks:GetAttribute("child1")
		CG.Config:Set("panel.tankSlots", 6)
		-- Six slots wrap into two rows of four columns. The panel stays up.
		assert.is_true(CG.raidReady)
		assert.is_not_nil(tanks:GetAttribute("child8"))
		assert.is_nil(tanks:GetAttribute("child9"))
		assert.equals(first, tanks:GetAttribute("child1"))
		assert.is_not_nil(tanks:GetAttribute("child8").Pet)
		assert.equals(1, tanks:GetAttribute("startingIndex"))
		assert.equals(CG.panel, tanks:GetParent())
		assert.equals(8, tanks:GetAttribute("unitsPerColumn") * tanks:GetAttribute("maxColumns"))
		CG.Config:Set("panel.tankSlots", 2)
		assert.is_not_nil(tanks:GetAttribute("child8"))
		assert.equals(2, tanks:GetAttribute("unitsPerColumn") * tanks:GetAttribute("maxColumns"))
	end)
end)

describe("ClickGrid login inside a raid", function()
	it("builds every raid cell behind the loading screen", function()
		local _, CG = Helpers.LoadClickGrid(nil, nil, function()
			Mock.inRaid, Mock.groupSize, Mock.raidSubgroups = true, 2, { 1, 2 }
		end)
		assert.is_true(CG.raidReady)
		assert.is_false(CG.raidBuilder:IsShown())
		assert.is_not_nil(CG.headers.group8:GetAttribute("child5"))
	end)
end)
