local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("ClickGrid group tools", function()
	local UF, CG, api

	-- Unavailable actions dim (their FramesUI widget's disabled look) instead
	-- of disabling the button.
	local function Lit(button)
		return not button.widget.state.disabled
	end

	-- In a party: the tools wait for a group before they build.
	local function Load()
		UF, CG = Helpers.LoadClickGrid()
		Mock.inParty = true
		api = Helpers.groupAPI
		-- The tab's restricted snippet reads it; the client exposes it there.
		_G.PlayerInCombat = function() return Mock.inCombat == true end
		-- Slides end at once, so the specs see where they land.
		LibStub("FramesUI-1.0").motion = false
	end

	-- A real tab click: the secure snippet, then PostClick.
	local function Click(tools)
		Mock.RunRestrictedSnippet(tools.tab, tools.tab:GetAttribute("_onclick"), tools.tab)
		tools.tab:GetScript("PostClick")(tools.tab)
	end

	-- Drags `frame` by (dx, dy) in screen units.
	local function Drag(tools, frame, dx, dy)
		Mock.cursor.x, Mock.cursor.y = 0, 0
		frame:GetScript("OnDragStart")(frame)
		Mock.cursor.x, Mock.cursor.y = dx, dy
		local update = tools.root:GetScript("OnUpdate")
		if update then update(tools.root, 0.016) end
		frame:GetScript("OnDragStop")(frame)
	end

	local function Hide()
		CG.Config:Set("panel.hideBlizzardFrames", true)
		return CG:GetGroupTools()
	end

	it("replaces Blizzard's raid manager by default once the player joins a group", function()
		UF, CG = Helpers.LoadClickGrid()
		assert.is_nil(CG:GetGroupTools())
		Mock.inParty = true
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		assert.is_true(CG:GetGroupTools().root:IsShown())
	end)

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

	it("builds no widget solo and builds when the player joins a group #framesui", function()
		UF, CG = Helpers.LoadClickGrid()
		Hide()
		assert.is_nil(CG:GetGroupTools())
		assert.is_false(Helpers.WidgetsLoaded())
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		assert.is_nil(CG:GetGroupTools())
		Mock.inParty, Mock.inCombat = true, true
		Mock.FireEvent("GROUP_ROSTER_UPDATE")
		assert.is_nil(CG:GetGroupTools())
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		local tools = CG:GetGroupTools()
		assert.is_not_nil(tools)
		assert.is_true(tools.root:IsShown())
		assert.is_true(Helpers.WidgetsLoaded())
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
		assert.is_false(tools.drawer:IsShown())
		assert.equals("through", tools.tab.widget.box.opts.corners.bl)
		assert.is_false(tools.tab.widget.box.lightShown)
		assert.is_true(tools.tab:IsProtected())
		Mock.inCombat = true
		Click(tools)
		assert.is_true(tools.drawer:IsShown())
		assert.is_true(CG.Config.db.char.groupToolsOpen)
		assert.equals(tools.drawer, select(2, tools.tab:GetPoint(1)))
		-- Open, the tab joins the drawer's right wall with a chamfer.
		assert.equals("joinChamfer", tools.tab.widget.box.opts.corners.bl)
		-- and lights up inside its walls as a chosen tab does.
		assert.is_true(tools.tab.widget.box.lightShown)
		-- The gold ribbon chevron points back in, and brightens under the mouse.
		local symbols = LibStub("FramesUI-1.0").Atlas.symbols
		local left = symbols.finishes.gold.ribbon_chevron_left[1] * symbols.cell / symbols.width
		assert.equals(left, tools.tab.arrow.__state.texCoords[1])
		assert.equals(0.9, tools.tab.arrow.__state.vertexColor[1])
		tools.tab:GetScript("OnEnter")(tools.tab)
		assert.equals(1, tools.tab.arrow.__state.vertexColor[1])
		tools.tab:GetScript("OnLeave")(tools.tab)
		Click(tools)
		assert.is_false(tools.drawer:IsShown())
		assert.is_false(CG.Config.db.char.groupToolsOpen)
		assert.is_false(tools.tab.widget.box.lightShown)
		Mock.inCombat = false
	end)

	it("slides the drawer out of combat, the secure snippet leaving it alone", function()
		Load()
		local tools = Hide()
		Mock.RunRestrictedSnippet(tools.tab, tools.tab:GetAttribute("_onclick"), tools.tab)
		assert.is_false(tools.drawer:IsShown())
		tools.tab:GetScript("PostClick")(tools.tab)
		assert.is_true(tools.drawer:IsShown())
		assert.is_true(CG.Config.db.char.groupToolsOpen)
		assert.equals(tools.drawer, select(2, tools.tab:GetPoint(1)))
		Click(tools)
		assert.is_false(tools.drawer:IsShown())
		assert.equals(tools.root, select(2, tools.tab:GetPoint(1)))
	end)

	it("keeps the drawer shown while it slides out", function()
		Load()
		LibStub("FramesUI-1.0").motion = true
		local tools = Hide()
		Click(tools)
		assert.is_true(tools.drawer:IsShown())
		Click(tools)
		assert.is_false(CG.Config.db.char.groupToolsOpen)
		assert.is_true(tools.drawer:IsShown())
		LibStub("FramesUI-1.0").motion = false
	end)

	it("drags up and down, and the open drawer's margin up to 100", function()
		Load()
		local tools = Hide()
		local saved = CG.Config.db.char
		-- The drag keeps the tools on screen, so the screen needs a size.
		UIParent:SetSize(1920, 1080)
		Drag(tools, tools.tab, 40, -30)
		assert.equals(-170, saved.groupToolsY)
		assert.is_nil(saved.groupToolsMargin)
		assert.equals(-170, select(5, tools.root:GetPoint(1)))
		Click(tools)
		Drag(tools, tools.drawer, 60, 0)
		assert.equals(60, saved.groupToolsMargin)
		assert.equals(60, select(4, tools.drawer:GetPoint(1)))
		Drag(tools, tools.drawer, 500, 0)
		assert.equals(100, saved.groupToolsMargin)
		Drag(tools, tools.drawer, -500, 0)
		assert.equals(0, saved.groupToolsMargin)
		-- The closed tab stays on the screen's edge whatever the margin.
		Drag(tools, tools.drawer, 80, 0)
		Click(tools)
		assert.equals(0, select(4, tools.tab:GetPoint(1)))
	end)

	it("keeps the release that ends a drag from toggling the drawer", function()
		Load()
		local tools = Hide()
		Drag(tools, tools.tab, 0, -20)
		Click(tools)
		assert.is_false(tools.drawer:IsShown())
		Mock.RunTimers()
		Click(tools)
		assert.is_true(tools.drawer:IsShown())
	end)

	it("doesn't drag in combat", function()
		Load()
		local tools = Hide()
		Mock.inCombat = true
		Drag(tools, tools.tab, 0, -50)
		Mock.inCombat = false
		assert.is_nil(CG.Config.db.char.groupToolsY)
	end)

	it("gates leader actions on lead or assist", function()
		Load()
		local tools = Hide()
		assert.is_false(Lit(tools.readyCheck))
		assert.is_false(Lit(tools.convert))
		api.leader = true
		Mock.inCombat = true
		Mock.FireEvent("PARTY_LEADER_CHANGED")
		Mock.inCombat = false
		assert.is_true(Lit(tools.readyCheck))
		assert.is_true(Lit(tools.countdown))
		assert.is_true(Lit(tools.rolePoll))
		assert.is_true(Lit(tools.convert))
		tools.rolePoll:GetScript("OnClick")(tools.rolePoll)
		tools.convert:GetScript("OnClick")(tools.convert)
		assert.same({ { "InitiateRolePoll" }, { "ConvertToRaid" } }, api.calls)
	end)

	it("runs protected group commands through secure macros", function()
		Load()
		local tools = Hide()
		for button, macro in pairs({ [tools.readyCheck] = "/readycheck", [tools.countdown] = "/countdown 10" }) do
			assert.is_true(button:IsProtected())
			assert.equals("macro", button:GetAttribute("type"))
			assert.equals(macro, button:GetAttribute("macrotext"))
		end
	end)

	it("draws with FramesUI in the bagsmith preset, widgets on top of the secure buttons", function()
		Load()
		local tools = Hide()
		local FUI = LibStub("FramesUI-1.0")
		assert.same(FUI.Theme.presets.bagsmith.colors.accent, tools.ui.theme.colors.accent)
		for _, button in ipairs({ tools.tab, tools.readyCheck, tools.markers[1], tools.pings[1] }) do
			local frame = button.widget:GetFrame()
			assert.equals(button, frame:GetParent())
			assert.is_false(frame:IsMouseEnabled() == true)
			assert.is_false(frame:IsProtected() == true)
		end
		local skull = tools.markers[1]
		skull:GetScript("OnEnter")(skull)
		assert.is_true(skull.widget.state.hover)
		skull:GetScript("OnLeave")(skull)
		assert.is_false(skull.widget.state.hover)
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

	it("marks the target through secure buttons and dims its current marker", function()
		Load()
		Mock.raidTargets = { target = 8 }
		local tools = Hide()
		local skull, star = tools.markers[1], tools.markers[8]
		Mock.inCombat = true
		Mock.FireEvent("PLAYER_TARGET_CHANGED")
		Mock.inCombat = false
		assert.is_false(Lit(skull))
		assert.is_true(Lit(star))
		assert.is_true(Lit(tools.clearMarker))
		for _, button in ipairs({ skull, star, tools.clearMarker }) do
			assert.is_true(button:IsProtected())
			assert.equals("raidtarget", button:GetAttribute("type"))
			assert.equals("target", button:GetAttribute("unit"))
		end
		assert.equals(8, skull:GetAttribute("marker"))
		assert.equals("set", star:GetAttribute("action"))
		assert.equals(1, star:GetAttribute("marker"))
		assert.equals("clear", tools.clearMarker:GetAttribute("action"))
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

	it("acts on mouse release whatever ActionButtonUseKeyDown says", function()
		Load()
		local tools = Hide()
		local buttons = { tools.readyCheck, tools.countdown, tools.clearMarker, tools.pings[1], tools.worldMarkers[1] }
		for _, button in ipairs(tools.markers) do buttons[#buttons + 1] = button end
		for _, button in ipairs(buttons) do assert.is_false(button:GetAttribute("useOnKeyDown")) end
	end)
end)
