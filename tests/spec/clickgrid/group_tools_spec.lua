local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid group tools", function()
	local CG, api

	-- The mock records SetEnabled without modelling it.
	local function Enabled(frame)
		local value
		for _, call in ipairs(frame.__calls) do if call[1] == "SetEnabled" then value = call[2] end end
		return value
	end

	local function Load()
		local _
		_, CG = Helpers.LoadClickGrid()
		api = Helpers.groupAPI
	end

	local function Hide()
		CG.Config:Set("panel.hideBlizzardFrames", true)
		return CG:GetGroupTools()
	end

	it("is only built while Blizzard's group frames are hidden", function()
		Load()
		assert.is_nil(CG:GetGroupTools())
		Mock.inParty = true
		local tools = Hide()
		assert.is_true(tools.root:IsShown())
		CG.Config:Set("panel.groupTools", false)
		assert.is_false(tools.root:IsShown())
		CG.Config:Set("panel.groupTools", true)
		assert.is_true(tools.root:IsShown())
		CG.Config:Set("panel.hideBlizzardFrames", false)
		assert.is_false(tools.root:IsShown())
	end)

	it("waits for combat to end like the Blizzard frames", function()
		Load()
		Mock.inCombat = true
		CG.Config:Set("panel.hideBlizzardFrames", true)
		assert.is_nil(CG:GetGroupTools())
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_not_nil(CG:GetGroupTools())
	end)

	it("toggles the drawer from a secure tab in combat and remembers it", function()
		Load()
		local tools = Hide()
		local function Click()
			Mock.RunRestrictedSnippet(tools.tab, tools.tab:GetAttribute("_onclick"), tools.tab)
			tools.tab:GetScript("PostClick")(tools.tab)
		end
		assert.is_false(tools.drawer:IsShown())
		assert.is_true(tools.tab:IsProtected())
		Mock.inCombat = true
		Click()
		assert.is_true(tools.drawer:IsShown())
		assert.is_true(CG.Config.db.char.groupToolsOpen)
		assert.equals(tools.drawer, select(2, tools.tab:GetPoint(1)))
		Click()
		assert.is_false(tools.drawer:IsShown())
		assert.is_false(CG.Config.db.char.groupToolsOpen)
		Mock.inCombat = false
	end)

	it("gates leader actions on lead or assist", function()
		Load()
		Mock.inParty = true
		local tools = Hide()
		assert.is_false(Enabled(tools.readyCheck))
		assert.is_false(Enabled(tools.convert))
		api.leader = true
		Mock.FireEvent("PARTY_LEADER_CHANGED")
		assert.is_true(Enabled(tools.readyCheck))
		assert.is_true(Enabled(tools.countdown))
		assert.is_true(Enabled(tools.rolePoll))
		assert.is_true(Enabled(tools.convert))
		tools.readyCheck:GetScript("OnClick")(tools.readyCheck)
		tools.rolePoll:GetScript("OnClick")(tools.rolePoll)
		tools.countdown:GetScript("OnClick")(tools.countdown)
		tools.convert:GetScript("OnClick")(tools.convert)
		assert.same({ { "DoReadyCheck" }, { "InitiateRolePoll" }, { "DoCountdown", 10 }, { "ConvertToRaid" } }, api.calls)
	end)

	it("wears the panel border and follows its changes", function()
		Load()
		local tools = Hide()
		local border = CG.Config:Resolved().border
		local frames = { tools.drawer, tools.tab, tools.readyCheck, tools.convert }
		for _, frame in ipairs(frames) do
			assert.equals(border.size, frame:GetBackdrop().edgeSize)
		end
		CG.Config:Set("border.size", 16)
		for _, frame in ipairs(frames) do
			assert.equals(16, frame:GetBackdrop().edgeSize)
		end
	end)

	it("sends the ping wheel's pings through secure macros", function()
		Load()
		local tools = Hide()
		assert.equals(4, #tools.pings)
		for _, button in ipairs(tools.pings) do
			assert.is_true(button:IsProtected())
			assert.equals("macro", button:GetAttribute("type"))
		end
		assert.equals("/ping [@target,exists][@player] attack", tools.pings[1]:GetAttribute("macrotext"))
		assert.equals("/ping [@target,exists][@player] onmyway", tools.pings[3]:GetAttribute("macrotext"))
	end)

	it("marks the target and disables its current marker", function()
		Load()
		Mock.inParty = true
		Mock.raidTargets = { target = 8 }
		local tools = Hide()
		local skull, star = tools.markers[1], tools.markers[8]
		assert.equals(8, skull.marker)
		assert.is_false(Enabled(skull))
		assert.is_true(Enabled(star))
		assert.is_true(Enabled(tools.clearMarker))
		star:GetScript("OnClick")(star)
		tools.clearMarker:GetScript("OnClick")(tools.clearMarker)
		assert.same({ { "SetRaidTarget", "target", 1 }, { "SetRaidTarget", "target", 0 } }, api.calls)
		Mock.raidTargets = nil
	end)

	it("places world markers through secure action buttons", function()
		Load()
		local tools = Hide()
		local secure = tools.worldMarkers
		assert.equals(9, #secure)
		for _, button in ipairs(secure) do assert.equals("worldmarker", button:GetAttribute("type")) end
		assert.equals(8, secure[1]:GetAttribute("marker"))
		assert.equals("toggle", secure[1]:GetAttribute("action"))
		assert.equals("clear", secure[9]:GetAttribute("action"))
		for _, button in ipairs(secure) do assert.is_true(button:IsProtected()) end
	end)
end)
