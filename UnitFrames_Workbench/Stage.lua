local _, wb = ...
local UF = UnitFrames
local Workbench = wb.Workbench

local STAGE_BACKGROUNDS = {
	{ value = "dark", label = "Dark" },
	{ value = "grey", label = "Grey" },
	{ value = "light", label = "Light" },
}
local STAGE_COLORS = {
	dark = { 0.02, 0.02, 0.03, 1 },
	grey = { 0.25, 0.25, 0.27, 1 },
	light = { 0.8, 0.8, 0.8, 1 },
}

local TOOLBAR_GAP = 12

function Workbench:BuildToolbar(parent)
	local UI, db = wb.UI, self:GetDB()
	local toolbar = CreateFrame("Frame", nil, parent)
	toolbar:SetPoint("TOPLEFT")
	toolbar:SetPoint("TOPRIGHT")
	self.toolbar = toolbar

	-- Stage options on top: sizes, zoom and background, then the developer switches.
	local row = CreateFrame("Frame", nil, toolbar)
	row:SetPoint("TOPLEFT")
	row:SetPoint("TOPRIGHT")
	self.toolbarRow = row
	row:SetScript("OnSizeChanged", function() self:LayoutToolbar() end)
	self.widthSlider = UI:Slider(row, { label = "Width", min = 10, max = 600, step = 1, width = 110,
		onChange = function(_, value) self:SetEntrySize(value, nil) end })
	self.heightSlider = UI:Slider(row, { label = "Height", min = 4, max = 300, step = 1, width = 110,
		onChange = function(_, value) self:SetEntrySize(nil, value) end })
	self.scaleSlider = UI:Slider(row, { label = "Zoom", min = 0.5, max = 3, step = 0.1, width = 110,
		onChange = function(_, value)
			db.stage.scale = value
			self:ApplyStageOptions()
		end })
	self.backgroundDropdown = UI:Select(row, { label = "Background", options = STAGE_BACKGROUNDS, width = 100,
		onChange = function(_, value)
			db.stage.background = value
			self:ApplyStageOptions()
		end })
	self.boundsCheck = UI:Toggle(row, { label = "Bounds", onChange = function(_, value)
		db.stage.bounds = value
		self:ApplyStageOptions()
	end })
	self.secretCheck = UI:Toggle(row, {
		label = "Force secrets",
		tooltip = "Force secrets",
		tooltipText = "Turns on the addonCombatRestrictionsForced and addonEncounterRestrictionsForced CVars so the live sources return real secret values outside combat. Turned off again when the Workbench closes.",
		onChange = function(_, value) self:SetForcedRestrictions(value) end,
	})

	-- Presets of the current entry below, wrapping onto more lines.
	self.presetRow = CreateFrame("Frame", nil, toolbar)
	self.presetRow:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -TOOLBAR_GAP)
	self.presetRow:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, -TOOLBAR_GAP)
	self.presetRow:SetScript("OnSizeChanged", function()
		self:LayoutPresets()
	end)
	self.presetButtons = {}
end

-- Flows the shown stage options left to right, onto more lines when the
-- column is narrow. The developer switches stack as one item.
function Workbench:LayoutToolbar()
	local row = self.toolbarRow
	local items = {}
	for _, widget in ipairs({ self.widthSlider, self.heightSlider, self.scaleSlider, self.backgroundDropdown }) do
		if widget:IsShown() then items[#items + 1] = { widget } end
	end
	local switches = {}
	for _, toggle in ipairs({ self.boundsCheck, self.secretCheck }) do
		if toggle:IsShown() then switches[#switches + 1] = toggle end
	end
	if #switches > 0 then items[#items + 1] = switches end
	local maxWidth = row:GetWidth()
	local x, y, lineHeight = 0, 0, 0
	for _, item in ipairs(items) do
		local width, height = 0, 0
		for _, widget in ipairs(item) do
			width = math.max(width, widget:GetWidth())
			height = height + widget:GetHeight() + (height > 0 and 4 or 0)
		end
		if x > 0 and maxWidth > 0 and x + width > maxWidth then
			x, y, lineHeight = 0, y + lineHeight + TOOLBAR_GAP, 0
		end
		local top = y
		for _, widget in ipairs(item) do
			widget:ClearAllPoints()
			widget:SetPoint("TOPLEFT", row, "TOPLEFT", x, -top)
			top = top + widget:GetHeight() + 4
		end
		x = x + width + TOOLBAR_GAP
		lineHeight = math.max(lineHeight, height)
	end
	row:SetHeight(math.max(1, y + lineHeight))
	self:LayoutPresets()
end

function Workbench:ApplyStageOptions()
	local stageDB = self:GetDB().stage
	self.stage.background:SetColorTexture(unpack(STAGE_COLORS[stageDB.background] or STAGE_COLORS.dark))
	self:FitStage()
	self.scaleSlider:SetValue(stageDB.scale)
	self.backgroundDropdown:SetValue(stageDB.background)
	self.boundsCheck:SetValue(stageDB.bounds)
	self.bounds:SetShown(stageDB.bounds and self.handle ~= nil)
	self.secretCheck:SetValue(self.forcedRestrictions)
	self.banner:SetShown(self.forcedRestrictions == true)
end

-- Only opt-in previews have ordinary, addon-owned dimensions. Never inspect
-- native aura/container bounds here: those can be secret even outside combat.
function Workbench:FitStage()
	if not self.holder then return end
	if self.entry and self.entry.fitToStage and InCombatLockdown() then
		self.pendingStageFit = true
		return
	end
	self.pendingStageFit = nil
	local scale = self:GetDB().stage.scale
	if self.entry and self.entry.fitToStage and self.handle then
		local width, height = self.handle.frame:GetSize()
		local availableWidth, availableHeight = self.stage:GetWidth() - 32, self.stage:GetHeight() - 32
		if width > 0 and height > 0 and availableWidth > 0 and availableHeight > 0 then
			scale = math.min(scale, availableWidth / width, availableHeight / height)
		end
	end
	if self.holder:GetScale() ~= scale then self.holder:SetScale(scale) end
end

function Workbench:BuildPresets(entry)
	for _, button in ipairs(self.presetButtons) do
		button:Hide()
	end
	local presets = {}
	for _, preset in ipairs(entry.presets or {}) do
		presets[#presets + 1] = preset
	end
	if not entry.settingsTargets then presets[#presets + 1] = { name = "Reset preview", reset = true } end

	for i, preset in ipairs(presets) do
		local button = self.presetButtons[i]
		if not button then
			button = wb.UI:Button(self.presetRow, { size = "sm" })
			self.presetButtons[i] = button
		end
		button:SetText(preset.name)
		button.opts.onClick = function()
			self:ApplyPreset(preset)
		end
		button:Show()
	end
	self.presetCount = #presets
	self:LayoutPresets()
end

-- Flows the preset buttons into lines that fit the preview column.
function Workbench:LayoutPresets()
	local maxWidth = self.presetRow:GetWidth()
	local x, line = 0, 0
	for i = 1, self.presetCount or 0 do
		local button = self.presetButtons[i]
		local width = button:GetFrame():GetWidth()
		if x > 0 and maxWidth > 0 and x + width > maxWidth then
			x, line = 0, line + 1
		end
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", self.presetRow, "TOPLEFT", x, -line * 30)
		x = x + width + 4
	end
	local height = (self.presetCount or 0) > 0 and (line + 1) * 30 or 0
	self.presetRow:SetHeight(math.max(height, 1))
	self.toolbar:SetHeight(self.toolbarRow:GetHeight() + TOOLBAR_GAP + height)
end

function Workbench:SetEntrySize(width, height)
	local state = self.state
	if not state then
		return
	end
	state.width = width or state.width
	state.height = height or state.height
	self:ApplySize()
end

function Workbench:ApplySize()
	local state, autoSize = self.state, self.entry.autoSize or self.entry.fillStage
	self.widthSlider:SetShown(not autoSize)
	self.heightSlider:SetShown(not autoSize)
	self:LayoutToolbar()
	if autoSize then
		return
	end
	self.handle.frame:SetSize(state.width, state.height)
	self.widthSlider:SetValue(state.width)
	self.heightSlider:SetValue(state.height)
end
