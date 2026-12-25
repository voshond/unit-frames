local _, wb = ...
local UF = UnitFrames
local Util = UF.Util

--[[
Workbench: shows one component (or a small composition) at a time on a stage,
with its settings and fake or live data to drive it.

Four columns:
  entries | sections (the settings tree of the entry) | settings of the section | preview

Entries register themselves:
  Workbench:Register({
    id, category, name,
    size = { width, height },        default stage size
    create = function(stage) return handle end,  usually Workbench.Composite(...)
    defaultConfig = { ... },         style config used before the user changes anything
    presets = { { name, config, size? }, ... },
    data = {
      schema = { ... },              options for the Data tab
      update = function(handle, data, entryState) end,           on any change
      tick = function(handle, data, entryState, elapsed) end,    every frame (animated/live)
      tickStatic = true,            opt-in for actions that must finish in static mode
      events = { "UNIT_SPELLCAST_START", ... },                   unit events for live sources
      globalEvents = { "SPELL_UPDATE_COOLDOWN", ... },            unitless events for live sources
      onEvent = function(handle, data, entryState, event, ...) end,
    },
    styleTarget = function(handle) return target end,  optional, replaces the style inspector target
    settingsPages = { { id = "@icons", label = "Icons", paths = { "raidTarget", "pvp" }, revision? } },
                                     optional navigation pages referring to existing schema paths
    autoSize = true,                 the component sizes itself (no width/height sliders)
    fitToStage = true,               opt-in for ordinary, plain-sized preview frames
    fillStage = true,                the frame is anchored to fill the stage (implies autoSize);
                                     the entry lays itself out from its own OnSizeChanged
    keepStage = true,                the handle is made once and kept: it has Suspend() and Resume() for
                                     leaving and coming back, instead of Release()
    refreshOn = { "Event", { "Event", match } },  restyle the preview on these core events
                                     (a table entry only matches when the first payload equals `match`)
                                     notifyOnly = true on a watch updates the inspector/stage only,
                                     when a runtime owner already refreshed the preview
    reset = function() end,          optional, what the "Reset" button does instead of clearing the config
    navItems = function() return { { value, text }, ... } end,  optional, listed in the nav under
                                     navTitle instead of the entry and its pages
    navValue = function() return value end,           the listed item to mark as chosen
    onNavSelect = function(handle, value) end,        a click on a listed item
  })

create returns a handle:
  frame                          the stage frame to centre and size
  schema                         style schema (unless styleTarget replaces it)
  Apply(config), Resolved(), Release() (with keepStage: Suspend() and Resume())
  parts                          optional, components by key for data hooks
  SetThemeManaged(managed)       optional; the session then restyles on ThemeChanged
  SetSizeChangedCallback(fn)     optional, with fitToStage: ordinary sizes only
Workbench.Composite and Workbench.ComponentHandle build the common ones.
]]
-- UI: the window's FramesUI context, for companion entries that draw on the stage.
local Workbench = { UI = wb.UI }
UF.Workbench = Workbench
wb.Workbench = Workbench

Workbench.entries = {}
Workbench.order = {}

-- Combat restriction CVars: with these on, the live API returns real secret
-- values outside combat (docs/01 §3.2).
local RESTRICTION_CVARS = { "addonCombatRestrictionsForced", "addonEncounterRestrictionsForced" }

function Workbench:Register(entry)
	assert(entry.id and not self.entries[entry.id], "Workbench: missing or duplicate entry id")
	if not entry.settingsTargets then entry.developer, entry.category = true, "Developer tools" end
	self.entries[entry.id] = entry
	self.order[#self.order + 1] = entry
	self.catalogue = nil
	if self.window and not self.registering then
		self:FillList()
		if self.UpdateSearch then self:UpdateSearch() end
	end
end

function Workbench:BeginRegistration()
	self.registering = true
end

function Workbench:EndRegistration()
	self.registering = nil
	if not self.window then return end
	self:FillList()
	self:UpdateSearch()
end

--[[
Wraps components as one inspectable handle. Each part becomes a group in the
style inspector and gets its own sub-table of the entry's config.
  parts: array of { key, label, component }
]]
function Workbench.Composite(parts, frame)
	local handle = { parts = {}, frame = frame or parts[1].component:GetFrame() }
	local schema = {}
	for _, part in ipairs(parts) do
		handle.parts[part.key] = part.component
		schema[#schema + 1] = { key = part.key, type = "group", label = part.label, schema = part.component:GetSchema() }
	end
	handle.schema = schema

	function handle:Apply(config)
		for _, part in ipairs(parts) do
			part.component:Apply(config[part.key] or {})
		end
	end

	function handle:Resolved()
		local out = {}
		for _, part in ipairs(parts) do
			out[part.key] = part.component.resolved
		end
		return out
	end

	function handle:Release()
		for _, part in ipairs(parts) do
			part.component:Release()
		end
	end

	function handle:SetThemeManaged(managed)
		for _, part in ipairs(parts) do part.component:SetThemeManaged(managed) end
	end

	return handle
end

-- One component configured from elsewhere (e.g. a saved unit style), so the
-- entry's own config is ignored.
function Workbench.ComponentHandle(key, component, getConfig)
	return {
		frame = component:GetFrame(),
		parts = { [key] = component },
		schema = component:GetSchema(),
		Apply = function() component:Apply(getConfig()) end,
		Resolved = function() return component.resolved end,
		Release = function() component:Release() end,
		SetThemeManaged = function(_, managed) component:SetThemeManaged(managed) end,
	}
end

-- Saved state ---------------------------------------------------------------

-- Bump when saved entry configs no longer fit the entries; old ones are dropped.
local DB_VERSION = 3

function Workbench:GetDB()
	UnitFramesWorkbenchDB = UnitFramesWorkbenchDB or {}
	local db = UnitFramesWorkbenchDB
	if db.version ~= DB_VERSION then
		db.entries = nil
		db.version = DB_VERSION
	end
	db.window = db.window or {}
	db.entries = db.entries or {}
	db.tabEntries = db.tabEntries or {}
	db.stage = db.stage or { background = "dark", scale = 1, bounds = false }
	return db
end

function Workbench:GetState(entry)
	local db = self:GetDB()
	local state = db.entries[entry.id]
	if not state then
		state = {
			config = Util.Copy(entry.defaultConfig or {}),
			data = {},
			width = entry.size and entry.size[1] or 200,
			height = entry.size and entry.size[2] or 24,
		}
		db.entries[entry.id] = state
	end
	return state
end

-- Window ----------------------------------------------------------------------

function Workbench:Toggle()
	if not self.window then
		self:Build() -- new windows start shown
		return
	end
	self.window:Toggle()
end

-- Shows the Workbench at a given entry, optionally at the settings page
-- holding `path` (a schema path or its prefix, e.g. "auras").
function Workbench:Open(id, path)
	if not self.window then
		self:Build()
	end
	self.window:Show()
	if self.entries[id] then
		self.list:Select(id)
		self:Select(id)
		if path and self.pageModel then self:SelectFeaturePage(path) end
	end
end

-- Tabs on the window's top rail; every entry belongs to one of them.
Workbench.TABS = {
	{ value = "frames", label = "Frame Options" },
	{ value = "profiles", label = "Profiles" },
	{ value = "developer", label = "Developer Tools" },
}

function Workbench.TabOf(entry)
	if entry.developer then return "developer" end
	if entry.category == "Profiles" then return "profiles" end
	return "frames"
end

-- The categories of a tab in navigation order, each with its entries.
function Workbench:TabCategories(tab)
	local categories, byCategory = {}, {}
	for _, entry in ipairs(self.order) do
		if Workbench.TabOf(entry) == tab then
			if not byCategory[entry.category] then
				byCategory[entry.category] = { name = entry.category }
				categories[#categories + 1] = byCategory[entry.category]
			end
			table.insert(byCategory[entry.category], entry)
		end
	end
	local order = { ["Quick settings"] = 0, ["Shared appearance"] = 1, ["Unit frames"] = 2, ["Party & raid (ClickGrid)"] = 3,
		["Cast bar & swing timers"] = 4 }
	table.sort(categories, function(a, b)
		local left, right = order[a.name] or 5, order[b.name] or 5
		if left ~= right then return left < right end
		return a.name < b.name
	end)
	return categories
end

-- Shows a tab at the entry it last showed, or at its first entry.
function Workbench:SelectTab(tab)
	local id = self:GetDB().tabEntries[tab]
	local entry = id and self.entries[id]
	if not entry or Workbench.TabOf(entry) ~= tab then
		local first = self:TabCategories(tab)[1]
		entry = first and first[1]
	end
	if not entry then return end
	self.list:Select(entry.id)
	self:Select(entry.id)
end

function Workbench:FillList()
	local categories = self:TabCategories(self.tab or "frames")
	local items = {}
	for _, category in ipairs(categories) do
		-- A tab of one category needs no header: the tab names it.
		if #categories > 1 then
			items[#items + 1] = { text = wb.Presentation.CategoryLabel(category.name), header = true }
		end
		for _, entry in ipairs(category) do
			if entry.navItems then
				-- Under a category header of the same name, its own would repeat it.
				local title = entry.navTitle or entry.name
				if not (#categories > 1 and title == category.name) then
					items[#items + 1] = { text = wb.Presentation.NavLabel(title), header = true }
				end
				for _, item in ipairs(entry.navItems()) do
					items[#items + 1] = { id = entry.id .. "|nav:" .. item.value, text = item.text,
						entryId = entry.id, navValue = item.value }
				end
			elseif entry.id == "theme" then
				for _, page in ipairs(self:GetCatalogue().models.theme.pages) do
					items[#items + 1] = { id = entry.id .. "|" .. page.id, text = wb.Presentation.NavLabel(page.label),
						entryId = entry.id, pageId = page.id }
				end
			else
				-- Every entry lists its pages; the NavList collapses all but the
				-- selected one at first, and keeps what the user opens or closes.
				items[#items + 1] = { id = entry.id, text = wb.Presentation.NavLabel(entry.name),
					collapsed = self.entry ~= entry }
				local sections = self.entry == entry and self.sections
					or self:GetCatalogue().models[entry.id] and self:FeatureSections(entry) or {}
				for _, page in ipairs(sections) do
					items[#items + 1] = { id = page.id and entry.id .. "|" .. page.id, text = wb.Presentation.NavLabel(page.text),
						depth = 1 + (page.depth or 0), entryId = entry.id, pageId = page.id, header = page.header }
				end
			end
		end
	end
	self.list:SetItems(items)
	-- A tab with a single page and nothing to list gives the nav's room to its settings.
	local single = #categories == 1 and #categories[1] == 1
	local navShown = not (single and not categories[1][1].navItems and #(self.sections or {}) <= 1)
	if navShown ~= self.navShown then
		self.navShown = navShown
		if self.settingsPane then self:LayoutWorkbench() end
	end
	if self.entry and self.entry.navValue then
		self.list:Select(self.entry.id .. "|nav:" .. self.entry.navValue())
	elseif self.entry and self.state then
		self.list:Select(self.state.section and self.entry.id .. "|" .. self.state.section or self.entry.id)
	end
end

-- Entries ---------------------------------------------------------------------

function Workbench:Select(id)
	local entry = self.entries[id]
	if not entry then
		return
	end
	self.inspector:ClearTarget()
	self.pageTargets = nil
	if self.navigationMessage then self.navigationMessage:SetText("") end
	if self.prerequisiteButton then self.prerequisiteButton:Hide() end
	if self.session then self.session:Release() end
	self.session, self.handle = nil, nil
	self.eventFrame:UnregisterAllEvents()
	local db = self:GetDB()
	db.selected = id
	self.tab = Workbench.TabOf(entry)
	db.tabEntries[self.tab] = id
	if self.tabs then self.tabs:SetValue(self.tab) end
	self.entry = entry
	self.entryState = { time = 0 } -- scratch space for animations, reset on every select
	local state = self:GetState(entry)
	self.state = state

	local session = wb.PreviewSession:New(entry, state, self.entryState, self.holder)
	local handle = session.handle
	self.session = session
	self.handle = handle
	session.onRefresh = function()
		if self.session ~= session then return end
		self.inspector:Refresh()
		self:FitStage()
		self:UpdateFeatureHeader()
		-- What the nav lists may follow the same events (the active profile).
		if entry.navItems then self:FillList() end
	end
	session:WatchSize(function() if self.session == session then self:FitStage() end end)
	handle.frame:ClearAllPoints()
	if entry.fillStage then
		-- Anchors resolve on screen, so the stage scale only scales the content.
		-- The stage has no well then: the pane's padding is the only margin.
		handle.frame:SetPoint("TOPLEFT", self.stage, "TOPLEFT")
		handle.frame:SetPoint("BOTTOMRIGHT", self.stage, "BOTTOMRIGHT")
	else
		handle.frame:SetPoint("CENTER", self.holder, "CENTER")
	end
	handle:Apply(state.config)
	self:ApplySize()
	self.bounds:ClearAllPoints()
	self.bounds:SetPoint("TOPLEFT", handle.frame, "TOPLEFT", -1, 1)
	self.bounds:SetPoint("BOTTOMRIGHT", handle.frame, "BOTTOMRIGHT", 1, -1)

	self.styleTarget = entry.styleTarget and entry.styleTarget(handle) or self:StyleTarget(handle, state)
	self.dataTarget = nil
	if entry.data then
		self.dataTarget = wb.Inspector.TableTarget(entry.data.schema, function() return state.data end, function(path)
			session:InvalidateData()
			if path == "source" then
				self:RegisterEntryEvents()
			end
			self:UpdateData()
		end)
		self.dataTarget.invoke = function(path) self:RunAction(path) end
	end
	self:FillSections()

	self:BuildPresets(entry)
	self:ApplyStageOptions()
	self:RegisterEntryEvents()
	self:UpdateData()
	self:LayoutWorkbench()
	local developer = not entry.settingsTargets
	self.boundsCheck:SetShown(developer)
	self.secretCheck:SetShown(developer)
	self.status:SetShown(developer)
	self:LayoutToolbar()
	self.profileLabel:SetText("Active profile: " .. UF.Profiles:GetCurrent())
end

function Workbench:ApplyPreset(preset)
	local entry, state = self.entry, self.state
	if preset.reset and entry.reset then
		entry.reset()
	elseif preset.reset then
		state.config = Util.Copy(entry.defaultConfig or {})
		state.width, state.height = entry.size[1], entry.size[2]
	else
		state.config = Util.Copy(preset.config or {})
		if preset.size then
			state.width, state.height = preset.size[1], preset.size[2]
		end
	end
	-- The style target reads state.config through closures, so rebuild it.
	self:Select(entry.id)
end

-- Data --------------------------------------------------------------------------

function Workbench:GetData()
	return self.session and self.session:GetData()
end

function Workbench:UpdateData()
	if self.session then self.session:Update() end
end

-- Re-reads the current inspector page, e.g. after an entry changes what its
-- target edits without changing the schema.
function Workbench:RefreshInspector()
	if self.inspector then self.inspector:Refresh() end
end

-- Runs a named action of the current entry (buttons in the Data tab).
function Workbench:RunAction(name)
	if self.session then self.session:Invoke(name) end
end

function Workbench:RegisterEntryEvents()
	self.eventFrame:UnregisterAllEvents()
	if self.session then
		self.session:ActivateEvents(self.eventFrame, self.window:IsShown())
	end
end

function Workbench:OnUnitEvent(event, ...)
	if self.session then self.session:OnEvent(event, ...) end
end

local STATUS_INTERVAL = 0.5

function Workbench:OnUpdate(elapsed)
	if self.pendingStageFit and not InCombatLockdown() then self:FitStage() end
	-- Select clears the previous handle before constructing the next preview.
	-- If creation raises, keep its original error visible without sending
	-- every subsequent frame/event to an entry that has no active preview.
	if self.session then self.session:Tick(elapsed) end
	self.statusElapsed = (self.statusElapsed or STATUS_INTERVAL) + elapsed
	if self.statusElapsed >= STATUS_INTERVAL then
		self.statusElapsed = 0
		self:UpdateStatus()
	end
end

function Workbench:UpdateStatus()
	if self.profileLabel then self.profileLabel:SetText("Active profile: " .. UF.Profiles:GetCurrent()) end
	if not self.entry or not self.entry.developer then return end
	local health = UnitHealth("player")
	local secret = UF.Util.IsSecret(health)
	self.status:SetText(string.format("UnitHealth(\"player\") is %s   |   combat restrictions forced: %s   |   in combat: %s",
		secret and "|cffff5555SECRET|r" or "|cff55ff55readable|r",
		self.forcedRestrictions and "yes" or "no",
		InCombatLockdown() and "yes" or "no"))
end

function Workbench:SetForcedRestrictions(enabled)
	if not enabled and not self.forcedRestrictions then
		return
	end
	local value = enabled and "1" or "0"
	for _, cvar in ipairs(RESTRICTION_CVARS) do
		-- External boundary: the client may refuse; report instead of failing.
		local ok, err = pcall(C_CVar.SetCVar, cvar, value)
		if not ok then
			UF:Print("could not set", cvar, err)
		end
	end
	self.forcedRestrictions = enabled
	if self.stage then
		self:ApplyStageOptions()
		self:UpdateData()
	end
end
