local _, wb = ...
local UF = UnitFrames
local Workbench, Skin = wb.Workbench, UF.Skin

local TextHeight = LibStub("FramesUI-1.0").Widget.TextHeight

local GAP = 8

-- The three columns, split by rails the user drags; the preview takes the rest.
local PANES = {
	{ key = "nav", size = 240, min = 180, max = 360 },
	{ key = "settings", size = 440, min = 360, max = 720 },
	{ key = "preview", min = 380 },
}

function Workbench:Build()
	local db = self:GetDB()
	self.window = wb.Window:New(UIParent, {
		name = "UnitFramesWorkbench",
		title = "UnitFrames Workbench - " .. UF.version,
		width = 1240, height = 700, minWidth = 1180, minHeight = 500,
		db = db.window,
		onHide = function()
			self:SetForcedRestrictions(false)
		end,
	})
	local UI, panel = wb.UI, self.window.panel
	self.tabs = UI:Tabs(panel, { tabs = Workbench.TABS, value = "frames", right = 48,
		onChange = function(_, tab) self:SelectTab(tab) end })
	self:BuildSearch()

	-- Under the header, its rails meeting the header rail and the walls.
	self.split = UI:SplitPanel(panel:GetFrame(), { border = false, padding = "md", panes = PANES,
		onResize = function(_, sizes) db.window.split = sizes end })
	self.split:SetPoint("TOPLEFT", panel:GetFrame(), "TOPLEFT", 0, -panel.headerHeight)
	self.split:SetPoint("BOTTOMRIGHT", panel:GetFrame(), "BOTTOMRIGHT", 0, 0)
	if db.window.split then self.split:SetSizes(db.window.split) end
	self.split:Bound(self.window:GetFrame())

	-- 1: entries, with the pages of the selected one under them, and the
	-- active profile with the guide at the foot.
	local nav = self.split:GetPane("nav")
	self.nav = nav
	self.gettingStarted = UI:Button(nav, { text = "Getting started", size = "sm",
		tooltip = "Getting started",
		tooltipText = "Pick a preset look, try the most important options and find your way around. Your current style stays in its profile.",
		onClick = function() UF:OpenOnboarding() end })
	self.gettingStarted:SetPoint("BOTTOMLEFT")
	self.gettingStarted:SetPoint("BOTTOMRIGHT")
	self.profileLabel = UI:Text(nav, { style = "muted" })
	self.profileLabel:SetPoint("BOTTOMLEFT", self.gettingStarted:GetFrame(), "TOPLEFT", 0, GAP)
	self.profileLabel:SetPoint("BOTTOMRIGHT", self.gettingStarted:GetFrame(), "TOPRIGHT", 0, GAP)
	self.list = UI:NavList(nav, {
		backing = "panel",
		onSelect = function(_, _, item)
			if item.entryId and (not self.entry or self.entry.id ~= item.entryId) then self:Select(item.entryId) end
			if item.pageId then self:SelectSection(item.pageId)
			else self:Select(item.id) end
		end,
	})
	self.list:SetPoint("TOPLEFT")
	self.list:SetPoint("BOTTOMRIGHT", self.profileLabel:GetFrame(), "TOPRIGHT", 0, GAP)

	-- 2: settings of the selected section: a header stack over the inspector.
	local settings = self.split:GetPane("settings")
	self.settingsPane = settings
	self.previewToggle = UI:Button(settings, { text = "Hide preview", size = "sm", onClick = function()
		db.stage.preview = not self.split:IsPaneShown("preview")
		self:LayoutWorkbench()
	end })
	self.previewToggle:SetPoint("TOPRIGHT")
	self.sectionTitle = UI:Heading(settings, { level = 2, color = "accent" })
	self.scopeLabel = UI:Text(settings, { style = "muted" })
	self.localSections = UI:Select(settings, { label = "Section", onChange = function(_, value)
		self:SelectFeaturePage(self.state.section, value)
	end })
	self.navigationMessage = UI:Paragraph(settings, {})
	self.prerequisiteButton = UI:Button(settings, { text = "Open controlling setting", size = "sm", onClick = function()
		if self.prerequisiteDestination then self:OpenDestination(self.prerequisiteDestination) end
	end })
	self.prerequisiteButton:Hide()
	self.frameReset = UI:Button(settings, { text = "Reset frame style", size = "sm", onClick = function()
		if self.entry.reset then self.entry.reset() end
	end })
	self.frameReset:Hide()
	self.detailsCheck = UI:Toggle(settings, { label = "Detailed adjustments",
		tooltip = "Detailed adjustments", tooltipText = "Show horizontal and vertical offsets available in this section.",
		onChange = function(_, value) self.inspector:SetDetails(value) end })
	self.contextLinks = UI:Select(settings, { label = "Related settings", placeholder = "Open related settings…",
		onChange = function(_, value)
			local link = self.contextDestinations[value]
			self.contextLinks:SetValue(nil)
			if link then self:OpenDestination(link.record) end
		end })
	self.contextLinks:Hide()
	self.inspector = wb.Inspector:New(settings)
	self.inspector.onDetailsChanged = function(available, expanded)
		self.detailsCheck:SetValue(expanded)
		self.detailsCheck:SetShown(available and not self.prerequisiteDestination)
		self:LayoutSettingsHeader()
	end
	self.inspector.onInherited = function(path)
		local model = self:GetCatalogue().models.theme
		local destination = model and model.owners["style|" .. path]
		if destination then self:OpenDestination(destination) end
	end
	self.inspector:SetPoint("BOTTOMRIGHT")

	-- 3: preview: toolbar, stage, status line.
	local center = self.split:GetPane("preview")
	self.previewPane = center
	self:BuildToolbar(center)

	local stage = CreateFrame("Frame", nil, center)
	stage:SetPoint("TOPLEFT", self.toolbar, "BOTTOMLEFT", 0, -GAP)
	stage:SetPoint("BOTTOMRIGHT", 0, 22)
	stage:SetClipsChildren(true)
	-- The chosen background colour under a FramesUI border.
	local stageBox = UI:Box(stage, { fill = false, shadow = "inner" })
	local stageInset = stageBox:GetInset()
	stage.background = stage:CreateTexture(nil, "BACKGROUND")
	stage.background:SetPoint("TOPLEFT", stageInset, -stageInset)
	stage.background:SetPoint("BOTTOMRIGHT", -stageInset, stageInset)
	self.stage = stage
	stage:SetScript("OnSizeChanged", function() self:FitStage() end)

	self.holder = CreateFrame("Frame", nil, stage)
	self.holder:SetSize(1, 1)
	self.holder:SetPoint("CENTER")

	self.bounds = CreateFrame("Frame", nil, self.holder, "BackdropTemplate")
	self.bounds:SetBackdrop({ edgeFile = Skin.WHITE, edgeSize = 1 })
	self.bounds:SetBackdropBorderColor(1, 0.2, 0.2, 0.9)
	self.bounds:SetFrameLevel(self.holder:GetFrameLevel() + 50) -- above the entry's frames

	self.banner = UI:Text(stage, { style = "h3", color = "danger",
		text = "FORCED COMBAT RESTRICTIONS: live values are secret" })
	self.banner:SetPoint("TOP", 0, -12)

	self.status = UI:Text(center, { style = "small" })
	self.status:SetPoint("BOTTOMLEFT", 2, 4)
	self.status:SetPoint("BOTTOMRIGHT", -2, 4)

	self.eventFrame = CreateFrame("Frame")
	self.eventFrame:SetScript("OnEvent", function(_, event, ...)
		self:OnUnitEvent(event, ...)
	end)

	self.window:GetFrame():SetScript("OnUpdate", function(_, elapsed)
		self:OnUpdate(elapsed)
	end)
	self.window:GetFrame():HookScript("OnHide", function()
		self.resultPanel:Hide()
		self.search:ClearFocus()
		self.inspector:ClearReveal()
		self.inspector:FinishEditing()
		if self.session then self.session:ActivateEvents(self.eventFrame, false) end
	end)
	self.window:GetFrame():HookScript("OnShow", function()
		self:RegisterEntryEvents()
		self:UpdateData()
	end)

	self:ApplyStageOptions()
	self:FillList()
	local first = db.selected and self.entries[db.selected] and db.selected or (self.order[1] and self.order[1].id)
	if first then
		self.list:Select(first)
		self:Select(first)
	end
	self:LayoutWorkbench()
end

-- Shows the nav unless the tab has a single page, and the preview unless the
-- user hid it (entries that fill the stage always show it).
function Workbench:LayoutWorkbench()
	local fills = self.entry and self.entry.fillStage
	local shown = fills or self:GetDB().stage.preview ~= false
	self.split:SetPaneShown("preview", shown and true or false)
	self.split:SetPaneShown("nav", self.navShown ~= false)
	self.previewToggle:SetText(shown and "Hide preview" or "Show preview")
	self.previewToggle:SetShown(not fills)
	self:FitStage()
end

-- Stacks the shown parts of the settings header and starts the inspector
-- under them; call it after showing or hiding any of them.
function Workbench:LayoutSettingsHeader()
	local settings = self.settingsPane
	if not settings then return end
	local y = 0
	local function Place(widget)
		if not widget:IsShown() then return end
		widget:ClearAllPoints()
		widget:SetPoint("TOPLEFT", settings, "TOPLEFT", 0, -y)
		widget:SetPoint("TOPRIGHT", settings, "TOPRIGHT", 0, -y)
		-- Text widgets are font strings: measure what they show.
		local frame = widget:GetFrame()
		local height = frame:GetObjectType() == "FontString" and TextHeight(frame) or widget:GetHeight()
		y = y + height + GAP
	end
	Place(self.sectionTitle)
	-- The title shares its line with the preview button.
	if self.previewToggle:IsShown() then
		self.sectionTitle:SetPoint("TOPRIGHT", self.previewToggle:GetFrame(), "TOPLEFT", -GAP, 0)
	end
	Place(self.scopeLabel)
	Place(self.localSections)
	if (self.navigationMessage:GetText() or "") ~= "" then Place(self.navigationMessage) end
	-- One row: the button on the left, the details switch on the right.
	local button = self.prerequisiteButton:IsShown() and self.prerequisiteButton
		or self.frameReset:IsShown() and self.frameReset
	local rowHeight = 0
	if button then
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", settings, "TOPLEFT", 0, -y)
		rowHeight = button:GetHeight()
	end
	if self.detailsCheck:IsShown() then
		self.detailsCheck:ClearAllPoints()
		self.detailsCheck:SetPoint("TOPRIGHT", settings, "TOPRIGHT", 0, -y)
		rowHeight = math.max(rowHeight, self.detailsCheck:GetHeight())
	end
	if rowHeight > 0 then y = y + rowHeight + GAP end
	Place(self.contextLinks)
	self.inspector:ClearAllPoints()
	self.inspector:SetPoint("TOPLEFT", settings, "TOPLEFT", 0, -y)
	self.inspector:SetPoint("BOTTOMRIGHT")
end
