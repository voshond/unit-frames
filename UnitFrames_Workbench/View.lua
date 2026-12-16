local _, wb = ...
local UF = UnitFrames
local Workbench, Skin = wb.Workbench, UF.Skin

local GAP = 8

-- The three columns, split by rails the user drags; the preview takes the rest.
-- Panes have no padding, so scroll bars sit on the rails; content pads itself.
local PANES = {
	{ key = "nav", size = 240, min = 180, max = 360 },
	{ key = "settings", size = 440, min = 360, max = 720 },
	{ key = "preview", min = 380 },
}
-- Fixed parts are railed off from what scrolls under or over them.
local HEAD_SIZE = 160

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
	local pad = UI:Spacing("md")
	self.split = UI:SplitPanel(panel:GetFrame(), { border = false, padding = 0, panes = PANES,
		onResize = function(_, sizes) db.window.split = sizes end })
	self.split:SetPoint("TOPLEFT", panel:GetFrame(), "TOPLEFT", 0, -panel.headerHeight)
	self.split:SetPoint("BOTTOMRIGHT", panel:GetFrame(), "BOTTOMRIGHT", 0, 0)
	if db.window.split then self.split:SetSizes(db.window.split) end
	self.split:Bound(self.window:GetFrame())

	-- 1: entries, with the pages of the selected one under them, and the
	-- active profile with the guide at the foot.
	self.navSplit = self.split:Split("nav", { orientation = "vertical", padding = 0, panes = {
		{ key = "list", min = 120 },
		{ key = "footer", size = 1, min = 1, fixed = true },
	} })
	local nav, footer = self.navSplit:GetPane("list"), self.navSplit:GetPane("footer")
	self.gettingStarted = UI:Button(footer, { text = "Getting started", size = "sm",
		tooltip = "Getting started",
		tooltipText = "Pick a preset look, try the most important options and find your way around. Your current style stays in its profile.",
		onClick = function() UF:OpenOnboarding() end })
	self.gettingStarted:SetPoint("BOTTOMLEFT", pad, pad)
	self.gettingStarted:SetPoint("BOTTOMRIGHT", -pad, pad)
	self.profileLabel = UI:Text(footer, { style = "muted" })
	self.profileLabel:SetPoint("BOTTOMLEFT", self.gettingStarted:GetFrame(), "TOPLEFT", 0, GAP)
	self.profileLabel:SetPoint("BOTTOMRIGHT", self.gettingStarted:GetFrame(), "TOPRIGHT", 0, GAP)
	self.list = UI:NavList(nav, {
		backing = "panel",
		onSelect = function(_, _, item)
			if item.entryId and (not self.entry or self.entry.id ~= item.entryId) then self:Select(item.entryId) end
			if item.navValue then self.entry.onNavSelect(self.handle, item.navValue)
			elseif item.pageId then self:SelectSection(item.pageId)
			else self:Select(item.id) end
		end,
	})
	self.list:SetAllPoints(nav)
	-- The footer is as tall as the profile line and the button in its padding.
	local textHeight = LibStub("FramesUI-1.0").Widget.TextHeight(self.profileLabel:GetFrame())
	self.navSplit:SetSizes({ footer = math.ceil(2 * pad + textHeight + GAP + self.gettingStarted:GetHeight()) })

	-- 2: settings of the selected section: a header stack over the inspector.
	-- The header sits in a pane as tall as it is, railed off from the inspector.
	self.settingsSplit = self.split:Split("settings", { orientation = "vertical", padding = 0, panes = {
		{ key = "head", size = HEAD_SIZE, min = 40, max = 600, fixed = true },
		{ key = "body", min = 120 },
	} })
	local head, body = self.settingsSplit:GetPane("head"), self.settingsSplit:GetPane("body")
	local settings = CreateFrame("Frame", nil, head)
	settings:SetPoint("TOPLEFT", pad, -pad)
	settings:SetPoint("BOTTOMRIGHT", -pad, pad)
	settings:SetScript("OnSizeChanged", function() self:LayoutSettingsHeader() end)
	self.settingsPane = settings
	-- From the header's top to its last part: the head pane follows its height.
	self.headerSizer = CreateFrame("Frame", nil, settings)
	self.headerSizer:SetWidth(1)
	self.headerSizer:SetScript("OnSizeChanged", function(_, _, height) self:FitHeader(height) end)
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
	-- Flush with the body's right and bottom: its bar sits on the rail.
	self.inspector = wb.Inspector:New(body)
	self.inspector:SetPoint("TOPLEFT", pad, 0)
	self.inspector:SetPoint("BOTTOMRIGHT")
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

	-- 3: preview: toolbar, stage, status line.
	local previewPane = self.split:GetPane("preview")
	local center = CreateFrame("Frame", nil, previewPane)
	center:SetPoint("TOPLEFT", pad, -pad)
	center:SetPoint("BOTTOMRIGHT", -pad, pad)
	self.previewPane = previewPane
	self:BuildToolbar(center)

	local stage = CreateFrame("Frame", nil, center)
	stage:SetClipsChildren(true)
	self.previewCenter = center
	-- The chosen background colour under a FramesUI border.
	local stageBox = UI:Box(stage, { fill = false, shadow = "inner" })
	self.stageBox = stageBox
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
	-- Every session starts at Quick settings; Open(id) goes on to its entry.
	local first = self.entries.quick and "quick" or db.selected and self.entries[db.selected] and db.selected
		or (self.order[1] and self.order[1].id)
	if first then
		self.list:Select(first)
		self:Select(first)
	end
	self:LayoutWorkbench()
end

-- Shows the nav unless the tab has a single page, and the preview unless the
-- user hid it (entries that fill the stage always show it). Entries that fill
-- the stage are no preview: no toolbar, no framed well, the whole column.
function Workbench:LayoutWorkbench()
	local fills = self.entry and self.entry.fillStage or false
	local shown = fills or self:GetDB().stage.preview ~= false
	self.split:SetPaneShown("preview", shown and true or false)
	self.split:SetPaneShown("nav", self.navShown ~= false)
	self.previewToggle:SetText(shown and "Hide preview" or "Show preview")
	self.previewToggle:SetShown(not fills)
	self.toolbar:SetShown(not fills)
	self.stageBox:SetShown(not fills)
	self.stage.background:SetShown(not fills)
	local stage = self.stage
	stage:ClearAllPoints()
	if fills then
		stage:SetPoint("TOPLEFT", self.previewCenter, "TOPLEFT")
		stage:SetPoint("BOTTOMRIGHT", self.previewCenter, "BOTTOMRIGHT")
	else
		stage:SetPoint("TOPLEFT", self.toolbar, "BOTTOMLEFT", 0, -GAP)
		stage:SetPoint("BOTTOMRIGHT", self.previewCenter, "BOTTOMRIGHT", 0, 22)
	end
	self:FitStage()
end

-- Stacks the shown parts of the settings header, each under the one before,
-- and hangs the inspector under them. Anchors let the client measure text
-- and controls as they draw; call it after showing or hiding any part.
function Workbench:LayoutSettingsHeader()
	local settings = self.settingsPane
	if not settings then return end
	local width = settings:GetWidth()
	local previous
	local function Stack(widget, widgetWidth)
		if not widget:IsShown() then return end
		widget:ClearAllPoints()
		if previous then
			widget:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -GAP)
		else
			widget:SetPoint("TOPLEFT", settings, "TOPLEFT")
		end
		widget:SetWidth(widgetWidth or width)
		previous = widget:GetFrame()
	end
	-- The title shares its line with the preview button.
	local toggle = self.previewToggle:IsShown() and self.previewToggle:GetWidth() + GAP or 0
	Stack(self.sectionTitle, math.max(0, width - toggle))
	Stack(self.scopeLabel)
	Stack(self.localSections)
	if (self.navigationMessage:GetText() or "") ~= "" then Stack(self.navigationMessage) end
	-- One row: the button on the left, the details switch on the right.
	local button = self.prerequisiteButton:IsShown() and self.prerequisiteButton
		or self.frameReset:IsShown() and self.frameReset
	local details = self.detailsCheck:IsShown() and self.detailsCheck
	if button then
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", previous or settings, previous and "BOTTOMLEFT" or "TOPLEFT", 0, previous and -GAP or 0)
	end
	if details then
		local detailsWidth = details:GetWidth()
		details:ClearAllPoints()
		details:SetPoint("TOPLEFT", previous or settings, previous and "BOTTOMLEFT" or "TOPLEFT",
			width - detailsWidth, previous and -GAP or 0)
	end
	previous = button and button:GetFrame() or details and details:GetFrame() or previous
	Stack(self.contextLinks)
	local sizer = self.headerSizer
	sizer:ClearAllPoints()
	sizer:SetPoint("TOPLEFT", settings, "TOPLEFT")
	sizer:SetPoint("BOTTOMLEFT", previous or settings, previous and "BOTTOMLEFT" or "TOPLEFT")
end

-- The head pane: the header's height and the padding around it.
function Workbench:FitHeader(height)
	if not height or height <= 0 then return end
	local size = math.floor(height + 2 * wb.UI:Spacing("md") + 0.5)
	if size ~= self.headSize then
		self.headSize = size
		self.settingsSplit:SetSizes({ head = size })
	end
end
