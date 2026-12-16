local Helpers = require("helpers")

local function UnitPreview(entry)
	return function()
		local _, workbench = Helpers.LoadWorkbench()
		workbench:Open(entry)
		return workbench.handle.parts.uf:GetFrame()
	end
end

local function ClickGridPreview(entry)
	return function()
		local _, _, workbench = Helpers.LoadClickGrid(true)
		workbench:Open(entry)
		return workbench.handle.frame
	end
end

local function DruidMemberHeals()
	local _, _, workbench = Helpers.LoadClickGrid(true)
	UnitClass = function() return "Druid", "DRUID", 11 end
	workbench:Open("clickgrid.panel")
	return workbench.handle.cells[1].frame
end

local function BuffShowcase(index)
	return function()
		local _, _, workbench = Helpers.LoadClickGrid(true)
		UnitClass = function() return "Druid", "DRUID", 11 end
		workbench:Open("clickgrid.buffs")
		return workbench.handle.cards[index].frame
	end
end

-- The group tools on the left screen edge, as a raid leader or a party
-- member, open or closed. The root grows over the drawer and its tab so one
-- snapshot shows both.
local function GroupTools(leader, open)
	return function()
		local _, cg = Helpers.LoadClickGrid()
		-- FramesUI tweens colours; the proof has no frames to tick them.
		LibStub("FramesUI-1.0").motion = false
		Helpers.groupAPI.leader = leader
		Helpers.Mock.inParty, Helpers.Mock.inRaid = true, leader
		Helpers.Mock.groupSize = leader and 17 or 3
		Helpers.Mock.raidTargets = { target = 8 }
		cg.Config.db.char.groupToolsOpen = open
		cg.Config:Set("panel.hideBlizzardFrames", true)
		local tools = cg:GetGroupTools()
		-- wowproof paints the HIGHLIGHT layer always, without ADD blending;
		-- the client shows it on mouseover only.
		for _, child in ipairs({ tools.drawer:GetChildren() }) do
			local highlight = child.GetHighlightTexture and child:GetHighlightTexture()
			if highlight then highlight:Hide() end
		end
		if not open then return tools.tab end
		tools.root:SetSize(tools.drawer:GetWidth() + tools.tab:GetWidth(), tools.drawer:GetHeight())
		return tools.root
	end
end

local function GlobalSettingsMenu()
	local _, workbench = Helpers.LoadWorkbench()
	workbench:Open("theme")
	Helpers.PickNav(workbench, "theme|@auraIcons")
	return workbench.list:GetFrame()
end

-- The whole window on a tab, at its default size.
local function Window(tab)
	return function()
		local _, workbench = Helpers.LoadWorkbench()
		-- FramesUI tweens colours; the proof has no frames to tick them.
		LibStub("FramesUI-1.0").motion = false
		workbench:Open("unit.player")
		if tab ~= "frames" then workbench.tabs:Pick(tab) end
		Helpers.LayoutPass(workbench.window:GetFrame())
		return workbench.window:GetFrame()
	end
end

-- The landing page on a frame, after a few quick edits.
local function QuickSettings(unit)
	return function()
		local _, workbench = Helpers.LoadWorkbench()
		LibStub("FramesUI-1.0").motion = false
		workbench:Toggle()
		Helpers.PickNav(workbench, "quick|nav:" .. unit)
		workbench.styleTarget.set("width", 200)
		workbench.styleTarget.set("textSize", 14)
		workbench.styleTarget.set("healthColor", "gradient")
		Helpers.LayoutPass(workbench.window:GetFrame())
		return workbench.window:GetFrame()
	end
end

local function GlobalAuraIcons(configure)
	return function()
		local ns, workbench = Helpers.LoadWorkbench()
		if configure then configure(ns) end
		workbench:Open("theme")
		Helpers.PickNav(workbench, "theme|@auraIcons")
		return workbench.handle.frame
	end
end

local function LargeSharedDebuffs(ns)
	ns.Config:SetThemeValue("auras.debuffs.size", 34)
	ns.Config:SetThemeValue("auras.buffs.max", 6)
	ns.Config:SetThemeValue("auras.spacing", 4)
end

local function HiddenPetLayout()
	local ns, workbench = Helpers.LoadWorkbench()
	ns.Config:SetUnitValue("pet", "shown", false)
	workbench:Open("unit.pet")
	workbench:SelectSection("layout")
	local content = workbench.inspector.scroll:GetContent()
	content:SetParent(UIParent)
	content:ClearAllPoints()
	content:SetPoint("TOPLEFT")
	content:SetSize(420, 330)
	workbench.inspector:Refresh()
	return content
end

return {
	{ name = "workbench-pet-hidden", build = HiddenPetLayout },
	{ name = "workbench-window", build = Window("frames") },
	{ name = "workbench-quick-settings", build = QuickSettings("target") },
	{ name = "workbench-window-developer", build = Window("developer") },
	{ name = "workbench-window-profiles", build = Window("profiles") },
	{ name = "workbench-global-settings-menu", build = GlobalSettingsMenu },
	{ name = "workbench-global-aura-icons", build = GlobalAuraIcons() },
	{ name = "workbench-global-aura-icons-changed", build = GlobalAuraIcons(LargeSharedDebuffs) },
	{ name = "workbench-player", build = UnitPreview("unit.player") },
	{ name = "workbench-target", build = UnitPreview("unit.target") },
	{ name = "clickgrid-panel", build = ClickGridPreview("clickgrid.panel") },
	{ name = "clickgrid-member-heals", build = DruidMemberHeals },
	{ name = "clickgrid-buffs-outside", build = BuffShowcase(1) },
	{ name = "clickgrid-buffs-inside", build = BuffShowcase(2) },
	{ name = "clickgrid-buffs-bar", build = BuffShowcase(3) },
	{ name = "clickgrid-group-tools-leader", build = GroupTools(true, true) },
	{ name = "clickgrid-group-tools-member", build = GroupTools(false, true) },
	{ name = "clickgrid-group-tools-closed", build = GroupTools(false, false) },
}
