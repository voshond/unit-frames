local Helpers = require("helpers")
local Mock = Helpers.Mock

local HEADERS = Helpers.ClientSource
	.. "/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureGroupHeaders.lua"

local function Party(size)
	Mock.inRaid, Mock.inParty, Mock.groupSize, Mock.raidSubgroups = false, size > 1, size > 1 and size or 0, {}
	Mock.FireEvent("GROUP_ROSTER_UPDATE")
end

-- Announces a raid without running the frames that build its cells.
local function Raid(subgroups)
	Mock.inRaid, Mock.groupSize, Mock.raidSubgroups = true, #subgroups, subgroups
	Mock.FireEvent("GROUP_ROSTER_UPDATE")
end

-- The group units the client has: party tokens name the other members of the
-- player's own subgroup.
local function Exists(unit)
	local kind, index = unit:match("^(%a+)(%d+)$")
	index = tonumber(index)
	if kind == "raid" then return Mock.inRaid and index <= Mock.groupSize end
	return kind == "party" and index <= GetNumSubgroupMembers()
end

-- What a secure driver of [@unit,exists] conditions resolves to now.
local function Resolve(driver)
	for clause in driver:gsub("^custom ", ""):gmatch("[^;]+") do
		local conditions, result = clause:match("^%s*(%[.*%])%s*(%S+)%s*$")
		if not conditions then return clause:match("^%s*(%S+)") end
		for unit in conditions:gmatch("%[@(%w+),exists%]") do
			if Exists(unit) then return result end
		end
	end
end

describe("ClickGrid raid that forms in combat", function()
	local CG
	before_each(function() _, CG = Helpers.LoadClickGrid() end)

	local function Keys()
		local keys = {}
		for key in pairs(CG.headers) do keys[#keys + 1] = key end
		table.sort(keys)
		return keys
	end

	-- The headers the secure drivers show now, in name order.
	local function Shown()
		local keys = {}
		for _, key in ipairs(Keys()) do
			if Resolve(CG.headers[key].visibility) == "show" then keys[#keys + 1] = key end
		end
		return keys
	end

	local function Roster() return Resolve(CG.panel.__state.drivers.roster) end
	local function Panel() return Resolve(CG.panel.__state.drivers["state-visibility"]) end

	local GROUPS = { "group1", "group2", "group3", "group4", "group5", "group6", "group7", "group8" }

	it("builds the raid cells of a party two per frame, and none for a solo character", function()
		assert.is_false(CG.raidBuilder:IsShown())
		Party(2)
		assert.same({ "party" }, Keys())
		assert.is_true(CG.raidBuilder:IsShown())
		CG.raidBuilder:RunScript("OnUpdate", 0.016)
		assert.is_not_nil(CG.headers.group1:GetAttribute("child2"))
		assert.is_nil(CG.headers.group1:GetAttribute("child3"))
		Helpers.BuildRaid()
		assert.is_true(CG.raidReady)
		for _, key in ipairs(GROUPS) do assert.is_not_nil(CG.headers[key]:GetAttribute("child5"), key) end
		assert.same({ "party" }, Shown())
		assert.equals("party2", Roster())
	end)

	it("spreads the cells of a party over frames at login too", function()
		_, CG = Helpers.LoadClickGrid(nil, nil, function() Mock.inParty, Mock.groupSize = true, 3 end)
		assert.same({ "party" }, Keys())
		assert.is_true(CG.raidBuilder:IsShown())
	end)

	it("builds nothing for a party while the panel is switched off", function()
		CG.Config:Set("panel.enabled", false)
		Party(3)
		assert.is_false(CG.raidBuilder:IsShown())
		CG.Config:Set("panel.enabled", true)
		assert.is_true(CG.raidBuilder:IsShown())
	end)

	it("stops when the party ends and goes on with the next one", function()
		Party(2)
		CG.raidBuilder:RunScript("OnUpdate", 0.016)
		Party(1)
		assert.is_false(CG.raidBuilder:IsShown())
		Party(2)
		Helpers.BuildRaid()
		assert.is_true(CG.raidReady)
	end)

	it("shows every subgroup at once, with styled and bound cells", function()
		CG.Config:SetAction(2, "shift", "friendly", { action = "spell", spell = "2061" })
		Party(5)
		Helpers.BuildRaid()
		local frames = #CG.frames
		Mock.inCombat = true
		assert.has_no_error(function() Raid({ 1, 1, 1, 1, 1, 2, 2, 8 }) end)
		assert.same(GROUPS, Shown())
		assert.equals("raid", Roster())
		assert.equals(frames, #CG.frames)
		for group, key in ipairs(GROUPS) do
			local header = CG.headers[key]
			assert.is_true(header:GetAttribute("showRaid"))
			assert.equals(tostring(group), header:GetAttribute("groupFilter"))
			for index = 1, 5 do
				local member = header:GetAttribute("child" .. index).Member
				assert.is_nil(CG:GetGridButton(member).inactive)
				assert.equals("Flash Heal", member:GetAttribute("shift-spell-heal2"))
			end
		end
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.same({ 1, 2, 8 }, CG.layout.groups)
	end)

	it("shows the flat grid and the tank section at once", function()
		CG.Config:Set("panel.mode", "flat")
		CG.Config:Set("panel.tanks", true)
		Party(5)
		Helpers.BuildRaid()
		assert.same({ "party" }, Shown())
		Mock.inCombat = true
		Raid({ 1, 1, 1, 1, 1, 2 })
		assert.same({ "raid", "tanks" }, Shown())
		assert.is_not_nil(CG.headers.raid:GetAttribute("child40"))
	end)

	it("gives each member a cell of their subgroup through Blizzard's header code", function()
		local file = io.open(HEADERS)
		if not file then return end
		local source = file:read("*a")
		file:close()
		local environment = setmetatable({}, { __index = _G })
		local chunk = assert(loadstring(source))
		setfenv(chunk, environment)
		chunk()
		Party(5)
		Helpers.BuildRaid()
		Mock.inCombat = true
		Raid({ 1, 1, 1, 1, 1, 2, 2, 8 })
		local function Units(key)
			Mock.RunUntainted(environment.SecureGroupHeader_Update, CG.headers[key])
			local units = {}
			for index = 1, 5 do units[index] = CG.headers[key]:GetAttribute("child" .. index):GetAttribute("unit") end
			return units
		end
		assert.same({ "raid1", "raid2", "raid3", "raid4", "raid5" }, Units("group1"))
		assert.same({ "raid6", "raid7" }, Units("group2"))
		assert.same({}, Units("group3"))
		assert.same({ "raid8" }, Units("group8"))
	end)

	it("returns to the party cells when the raid becomes a party in combat", function()
		Party(5)
		Helpers.BuildRaid()
		Mock.inCombat = true
		Raid({ 1, 1, 1, 2 })
		Party(4)
		assert.same({ "party" }, Shown())
		assert.equals("party4", Roster())
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.same({ "party" }, Shown())
		assert.equals(CG.layout.partySizes[4].height, CG.panel:GetHeight())
	end)

	it("leaves no raid cells when the raid ends in combat", function()
		CG.Config:Set("panel.showSolo", false)
		assert.equals("hide", Panel())
		Party(3)
		Helpers.BuildRaid()
		assert.equals("show", Panel())
		Mock.inCombat = true
		Raid({ 1, 1, 2 })
		assert.equals("show", Panel())
		assert.same(GROUPS, Shown())
		Party(1)
		assert.same({}, Shown())
		assert.equals("solo", Roster())
		assert.equals("hide", Panel())
	end)

	it("keeps the panel for a raid whose own subgroup has no other member", function()
		CG.Config:Set("panel.showSolo", false)
		Party(2)
		Helpers.BuildRaid()
		Mock.inCombat = true
		Raid({ 1, 2 })
		assert.is_false(Exists("party1"))
		assert.equals("show", Panel())
		assert.same(GROUPS, Shown())
	end)

	it("shows aura icons on a cell that gets its first member in combat #auras", function()
		Helpers.LoadAuraButtons()
		Party(2)
		Helpers.BuildRaid()
		local auras = CG.headers.group8:GetAttribute("child5").Member.uf:GetPart("auras")
		assert.is_not_nil(auras:GetContainer("debuffs"), "its container is ready before combat")
		assert.same({}, auras:ContainerGroups("debuffs"))
		assert.is_nil(auras.watchedUnit)
		Mock.State.SetUnit("raid40", { name = "Late" })
		Mock.State.AddAura("raid40", { name = "Curse", spellId = 1, isHarmful = true, isRaid = true, dispelName = "Curse" })
		Mock.inCombat = true
		Mock.blockedCalls = {}
		auras:SetUnit("raid40")
		assert.is_not_nil(auras:GetContainer("debuffs"):GetAuraGroupFrame("debuffs", 1))
		assert.same({}, Mock.blockedCalls)
		Mock.inCombat = false
	end)

	it("keeps the empty subgroups clear of the separate pets", function()
		CG.Config:SetStyle("pet", "display", "group")
		Party(2)
		Helpers.BuildRaid()
		local layout = CG.layout
		for group = 2, 8 do
			assert.is_true(layout.sections["group" .. group].y
				>= layout.petOffsets.raid + layout.sections.pets.capacity.height)
		end
	end)
end)
