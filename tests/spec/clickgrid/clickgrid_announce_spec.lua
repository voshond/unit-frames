local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid cast announcements #bindings", function()
	local CG, frame, messages, lockdown, instance

	local function Class(file)
		_G.UnitClass = function() return file, file, 1 end
		Mock.FireEvent("SPELLS_CHANGED")
	end

	local function Click(button)
		Helpers.SmartClick(CG, frame, button, true)
		return Helpers.SmartClick(CG, frame, button, false)
	end
	local function Start(spellID, event)
		Mock.FireEvent(event or "UNIT_SPELLCAST_START", "player", "cast-guid", spellID, 1)
	end

	before_each(function()
		local _
		_, CG = Helpers.LoadClickGrid()
		messages, lockdown, instance = {}, false, false
		_G.UnitName = function(unit) return "Name " .. unit end
		_G.LE_PARTY_CATEGORY_INSTANCE = 2
		_G.IsInGroup = function(category) return category == nil and Mock.inParty or category == 2 and instance end
		C_ChatInfo.InChatMessagingLockdown = function() return lockdown end
		C_ChatInfo.SendChatMessage = function(text, channel) messages[#messages + 1] = channel .. ": " .. text end
		Mock.inParty = true
		local cell = CG.headers.party:GetAttribute("child1")
		cell:SetAttribute("unit", "party1")
		frame = cell.Member
		local _, grouped = Helpers.InstallSmartClicks(CG)
		grouped.party2 = true
	end)

	it("stays silent until its toggle is on, each on its own", function()
		Class("PRIEST")
		Mock.dead.party1 = true
		assert.equals("ufcgresooc", Click("LeftButton"))
		Start(2006)
		assert.same({}, messages)
		assert.is_true(CG.Config:SetSmart("summon", "announce", true))
		Click("LeftButton")
		Start(2006)
		assert.same({}, messages)
		assert.is_true(CG.Config:SetSmart("resurrect", "announce", true))
		Click("LeftButton")
		Start(2006)
		assert.same({ "PARTY: Resurrecting Name party1" }, messages)
	end)

	it("announces Rebirth in combat", function()
		Class("DRUID")
		CG.Config:SetSmart("resurrect", "announce", true)
		Mock.dead.party1, Mock.inCombat = true, true
		assert.equals("ufcgrescombat", Click("LeftButton"))
		Start(20484)
		assert.same({ "PARTY: Resurrecting Name party1" }, messages)
	end)

	it("announces one summon once, though its cast becomes a channel", function()
		Class("WARLOCK")
		CG.Config:SetSmart("summon", "announce", true)
		Mock.inRaid = true
		assert.equals("ufcgport", Click("MiddleButton"))
		Start(698)
		Start(698, "UNIT_SPELLCAST_CHANNEL_START")
		assert.same({ "RAID: Summoning Name party1, please click the portal" }, messages)
	end)

	it("says nothing for failed clicks, other spells and late casts", function()
		Class("PRIEST")
		CG.Config:SetSmart("resurrect", "announce", true)
		Mock.dead.party1 = true
		Start(2006)
		Click("LeftButton")
		Start(2061)
		assert.same({}, messages)
		Mock.time = Mock.time + 3
		Start(2006)
		assert.same({}, messages)
	end)

	it("repeats for the same member only after ten seconds, and at once for another", function()
		Class("PRIEST")
		CG.Config:SetSmart("resurrect", "announce", true)
		Mock.dead.party1, Mock.dead.party2 = true, true
		local function Cast()
			Click("LeftButton")
			Start(2006)
			return #messages
		end
		assert.equals(1, Cast())
		assert.equals(1, Cast())
		Mock.time = Mock.time + 11
		assert.equals(2, Cast())
		CG.headers.party:GetAttribute("child1"):SetAttribute("unit", "party2")
		assert.equals(3, Cast())
	end)

	it("uses the custom message, and the default when it is empty", function()
		Class("PRIEST")
		CG.Config:SetSmart("resurrect", "announce", true)
		CG.Config:SetSmart("resurrect", "message", "100% up |cff: %t")
		Mock.dead.party1, instance = true, true
		Click("LeftButton")
		Start(2006)
		CG.Config:SetSmart("resurrect", "message", "  ")
		Mock.time = Mock.time + 11
		Click("LeftButton")
		Start(2006)
		assert.same({ "INSTANCE_CHAT: 100% up cff: Name party1", "INSTANCE_CHAT: Resurrecting Name party1" }, messages)
	end)

	it("sends nothing in a chat lockdown, outside a group or for a secret name", function()
		Class("PRIEST")
		CG.Config:SetSmart("resurrect", "announce", true)
		Mock.dead.party1, lockdown = true, true
		Click("LeftButton")
		Start(2006)
		lockdown, Mock.inParty = false, false
		Click("LeftButton")
		Start(2006)
		Mock.inParty = true
		_G.UnitName = function() return Mock.Secret("Name") end
		Click("LeftButton")
		Start(2006)
		assert.same({}, messages)
	end)
end)
