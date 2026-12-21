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
		assert.is_not_nil(CG.headers.raid)
		assert.is_true(CG.raidReady)
	end)
end)
