local _, wb = ...
local UF = UnitFrames
local Workbench, Skin = wb.Workbench, UF.Skin

local TextHeight = LibStub("FramesUI-1.0").Widget.TextHeight

-- Height of the row above the columns: the active profile and its buttons.
local TOP = 34
local GAP = 8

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
	local content = self.window:GetContent()
	self.content = content
	self.tabs = wb.UI:Tabs(self.window.panel, { tabs = Workbench.TABS, value = "frames", right = 48,
		onChange = function(_, tab) self:SelectTab(tab) end })
	self:BuildSearch(content)

	-- 1: entries, with the pages of the selected one under it. The pinned
	-- headers of the NavList draw on the background fill, so the box has it.
	local nav = CreateFrame("Frame", nil, content)
	nav:SetPoint("TOPLEFT", 0, -TOP)
	nav:SetPoint("BOTTOMLEFT")
	nav:SetWidth(210)
	self.nav = nav
	local navBox = wb.UI:Box(nav, { fill = "background", shadow = "inner" })
	local inset = navBox:GetInset()
	self.list = wb.UI:NavList(nav, {
		onSelect = function(_, _, item)
			if item.entryId and (not self.entry or self.entry.id ~= item.entryId) then self:Select(item.entryId) end
			if item.pageId then self:SelectSection(item.pageId)
			else self:Select(item.id) end
		end,
	})
	self.list:SetPoint("TOPLEFT", inset, -inset)
	self.list:SetPoint("BOTTOMRIGHT", -inset, inset)

	-- 3: settings of the selected section: a header stack over the inspector.
	local UI = wb.UI
	local settings = CreateFrame("Frame", nil, content)
	settings:SetWidth(380)
	self.settingsPane = settings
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

	-- 4: preview: toolbar, stage, status line.
	local center = CreateFrame("Frame", nil, content)
	self.previewPane = center
	center:SetPoint("TOPLEFT", settings, "TOPRIGHT", 12, 0)
	center:SetPoint("BOTTOMRIGHT")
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
	content:HookScript("OnSizeChanged", function() self:LayoutWorkbench() end)
	self:FillList()
	local first = db.selected and self.entries[db.selected] and db.selected or (self.order[1] and self.order[1].id)
	if first then
		self.list:Select(first)
		self:Select(first)
	end
	self:LayoutWorkbench()
end

function Workbench:LayoutWorkbench()
	local available = self.content:GetWidth()
	if available <= 0 then available = self.window:GetFrame():GetWidth() - 24 end
	local preference = self:GetDB().stage.preview
	local shown = preference == true or (preference ~= false and available >= 1160)
	if self.entry and self.entry.fillStage then shown = true end
	self.previewPane:SetShown(shown)
	self.previewToggle:SetText(shown and "Hide preview" or "Show preview")
	local navShown = self.navShown ~= false
	self.nav:SetShown(navShown)
	local settings = self.settingsPane
	settings:ClearAllPoints()
	if navShown then
		settings:SetPoint("TOPLEFT", self.nav, "TOPRIGHT", 12, 0)
		settings:SetPoint("BOTTOMLEFT", self.nav, "BOTTOMRIGHT", 12, 0)
	else
		settings:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -TOP)
		settings:SetPoint("BOTTOMLEFT")
	end
	local used = navShown and 222 or 0
	settings:SetWidth(shown and 380 or math.max(380, available - used))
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
