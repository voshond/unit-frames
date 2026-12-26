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
		-- FramesUI tweens the active card's line; the proof has no frames to tick it.
		LibStub("FramesUI-1.0").motion = false
		workbench:Open("clickgrid.buffs")
		return workbench.handle.cards[index].frame
	end
end

-- One sample member with nothing but these buff markers in its corners.
local function Markers(markers, class)
	return function()
		local _, cg, workbench = Helpers.LoadClickGrid(true)
		class = class or "PRIEST"
		UnitClass = function() return class, class, 5 end
		cg.Config:SetStyle("member", "auras.buffs.enabled", false)
		cg.Config:Set("indicators.role", false)
		cg.Config.settings:Edit("slots", function(slots)
			for index, marker in ipairs(markers or cg.BuffPresets.Markers("heals", "markers", class)) do
				marker.enabled = true
				slots["slot" .. index] = marker
			end
		end)
		workbench:Open("clickgrid.panel")
		return workbench.handle.cells[2].frame
	end
end

local function Marker(fields)
	fields.spell, fields.offsetX = "139", fields.offsetX or 0
	return Markers({ fields })
end

-- The settings of a marker that was just added.
local function MarkerSettings()
	local _, cg, workbench = Helpers.LoadClickGrid(true)
	LibStub("FramesUI-1.0").motion = false
	workbench:Open("clickgrid.panel")
	workbench:SelectFeaturePage(cg.Markers.Add(cg.Config.settings))
	workbench.styleTarget.set("slots.slot1.spell", "139")
	workbench.styleTarget.set("slots.slot1.look", "bar")
	Helpers.LayoutPass(workbench.window:GetFrame())
	return workbench.window:GetFrame()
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

-- The click-spell grid with a bound, an inactive and the default actions,
-- and the inspector's drop slot for the selected cell.
local function ClickSpells(part)
	return function()
		local _, cg, workbench = Helpers.LoadClickGrid(true)
		LibStub("FramesUI-1.0").motion = false
		Helpers.Mock.unknownSpells[139] = true
		cg.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "2061" })
		cg.Config:SetAction(2, "shift", "friendly", { action = "spell", spell = "139" })
		workbench:Open("clickgrid.bindings")
		if part == "grid" then
			workbench.handle.frame:SetSize(700, 460)
			return workbench.handle.frame
		end
		if part == "announce" then cg.Config:SetSmart("resurrect", "announce", true) end
		workbench:SelectSection(part == "announce" and "resurrect" or "friendly")
		local content = workbench.inspector.scroll:GetContent()
		content:SetParent(UIParent)
		content:ClearAllPoints()
		content:SetPoint("TOPLEFT")
		content:SetSize(320, part == "announce" and 420 or 200)
		workbench.inspector:Refresh()
		return content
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
	{ name = "clickgrid-bindings", build = ClickSpells("grid") },
	{ name = "clickgrid-binding-slot", build = ClickSpells("slot") },
	{ name = "clickgrid-announce", build = ClickSpells("announce") },
	{ name = "clickgrid-buffs-outside", build = BuffShowcase(1) },
	{ name = "clickgrid-buffs-inside", build = BuffShowcase(2) },
	{ name = "clickgrid-buffs-bar", build = BuffShowcase(3) },
	{ name = "clickgrid-buffs-markers", build = BuffShowcase(4) },
	{ name = "clickgrid-marker-icon", build = Marker({ look = "icon", size = 18 }) },
	{ name = "clickgrid-marker-square", build = Marker({ look = "square", size = 10 }) },
	{ name = "clickgrid-marker-bar", build = Marker({ look = "bar", width = 40, height = 6 }) },
	{ name = "clickgrid-marker-number", build = Marker({ look = "number", size = 14 }) },
	{ name = "clickgrid-marker-health", build = Marker({ look = "health", color = { 0.75, 0.45, 1, 1 } }) },
	{ name = "clickgrid-markers-priest", build = Markers(nil, "PRIEST") },
	{ name = "clickgrid-markers-druid", build = Markers(nil, "DRUID") },
	{ name = "clickgrid-markers-paladin", build = Markers(nil, "PALADIN") },
	{ name = "clickgrid-markers-shaman", build = Markers(nil, "SHAMAN") },
	{ name = "clickgrid-marker-settings", build = MarkerSettings },
	{ name = "clickgrid-group-tools-leader", build = GroupTools(true, true) },
	{ name = "clickgrid-group-tools-member", build = GroupTools(false, true) },
	{ name = "clickgrid-group-tools-closed", build = GroupTools(false, false) },
}
