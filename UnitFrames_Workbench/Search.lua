local _, wb = ...
local UF = UnitFrames
local Workbench = wb.Workbench
local GROUP_LABELS = { settings = "Settings", preview = "Preview Only — Simulation", developer = "Developer Tools" }

-- Matched words in the theme's accent colour.
local function HighlightCode()
	local r, g, b = wb.UI:ColorRGBA("accent")
	return string.format("|cff%02x%02x%02x", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

local function Location(record)
	if record.breadcrumb:lower():find(record.scope:lower(), 1, true) then return record.breadcrumb end
	return record.breadcrumb .. "  ·  " .. record.scope
end

local function GroupByLocation(results)
	local sections, ordered = {}, {}
	for _, result in ipairs(results) do
		local key = result.record.group .. "|" .. Location(result.record)
		if not sections[key] then
			sections[key] = {}
			sections[#sections + 1] = sections[key]
		end
		table.insert(sections[key], result)
	end
	for _, section in ipairs(sections) do
		for _, result in ipairs(section) do ordered[#ordered + 1] = result end
	end
	return ordered
end

local function Highlight(text, query)
	local lower, marks = text:lower(), {}
	for token in wb.Catalogue.Normalise(query):gmatch("%S+") do
		for _, word in ipairs(wb.Catalogue.Alternatives(token)) do
			local start, stop = lower:find(word, 1, true)
			while start do
				for index = start, stop do marks[index] = true end
				start, stop = lower:find(word, stop + 1, true)
			end
		end
	end
	local parts, index, highlight = {}, 1, HighlightCode()
	while index <= #text do
		local stop = index
		while stop < #text and marks[stop + 1] == marks[index] do stop = stop + 1 end
		local chunk = text:sub(index, stop)
		parts[#parts + 1] = marks[index] and highlight .. chunk .. "|r" or chunk
		index = stop + 1
	end
	return table.concat(parts)
end

local SEARCH_SCOPES = {
	{ value = "all", label = "All" }, { value = "frame", label = "This frame" },
	{ value = "page", label = "This page" }, { value = "preview", label = "With previews" },
	{ value = "developer", label = "With dev tools" },
}

-- The search sits in the middle of the window's title row, its scope picker
-- inside the field; results drop down under it.
function Workbench:BuildSearch(content)
	local UI = wb.UI
	local header = self.window.panel:GetHeader()
	self.search = UI:SearchBox(header, {
		width = 380, placeholder = "Search settings", scopes = SEARCH_SCOPES, scope = "all",
		onChange = function(_, query) self.searchQuery = query; self:UpdateSearch() end,
		onScopeChange = function(_, scope) self.searchScope = scope; self:UpdateSearch() end,
		onArrow = function(_, key)
			if key ~= "UP" and key ~= "DOWN" then return end
			local count = #(self.searchResults or {})
			if count == 0 then return end
			self.searchSelection = math.max(1, math.min(count, (self.searchSelection or 1) + (key == "UP" and -1 or 1)))
			self.resultList:Select(self.searchSelection)
		end,
		onEnter = function()
			local result = (self.searchResults or {})[self.searchSelection or 1]
			if result then self:OpenSearchResult(result.record) end
		end,
		onEscape = function() self.resultPanel:Hide() end,
	})
	self.search:SetPoint("CENTER", header, "CENTER")
	self.search.edit:HookScript("OnEditFocusGained", function() self:UpdateSearch() end)

	self.previewToggle = UI:Button(content, { text = "Hide preview", size = "sm", onClick = function()
		local db = self:GetDB()
		db.stage.preview = not self.previewPane:IsShown()
		self:LayoutWorkbench()
	end })
	self.previewToggle:SetPoint("TOPRIGHT")
	self.gettingStarted = UI:Button(content, { text = "Getting started", size = "sm",
		tooltip = "Getting started",
		tooltipText = "Pick a preset look, try the most important options and find your way around. Your current style stays in its profile.",
		onClick = function() UF:OpenOnboarding() end })
	self.gettingStarted:SetPoint("TOPRIGHT", self.previewToggle:GetFrame(), "TOPLEFT", -8, 0)
	self.profileLabel = UI:Text(content, { style = "muted" })
	self.profileLabel:SetPoint("LEFT", content, "TOPLEFT", 0, -self.previewToggle:GetHeight() / 2)

	local panel = CreateFrame("Frame", nil, self.window:GetFrame())
	panel:SetPoint("TOP", self.search:GetFrame(), "BOTTOM", 0, -6)
	panel:SetSize(520, 380)
	panel:SetFrameStrata("DIALOG")
	panel:EnableMouse(true)
	local box = UI:Box(panel, { fill = "background", shadow = "outer" })
	local inset = box:GetInset()
	self.resultPanel = panel
	self.resultCount = UI:Text(panel, { style = "muted" })
	self.resultCount:SetPoint("TOPLEFT", inset + 8, -inset - 6)
	self.resultList = UI:NavList(panel, { rowHeight = 22, onSelect = function(_, id, item)
		self.searchSelection = id
		self:OpenSearchResult(item.record)
	end })
	self.resultList:SetPoint("TOPLEFT", inset, -inset - 26)
	self.resultList:SetPoint("BOTTOMRIGHT", -inset, inset)
	panel:Hide()
end

function Workbench:UpdateSearch()
	if not self.resultPanel then return end
	if wb.Catalogue.Normalise(self.searchQuery) == "" then
		self.searchResults = {}
		self.searchContext = nil
		self.searchSelection = nil
		self.resultPanel:Hide()
		return
	end
	local scope = self.searchScope
	local options = { currentEntry = self.entry and self.entry.id, preview = scope == "preview", developer = scope == "developer" }
	if scope == "frame" or scope == "page" then options.entryId = options.currentEntry end
	if scope == "page" and self.state then options.pageId = self.state.section end
	local catalogue = self:GetCatalogue()
	local context = table.concat({ self.searchQuery, scope or "all", options.entryId or "", options.pageId or "" }, "|")
	if context == self.searchContext and catalogue == self.searchCatalogue then
		self.resultPanel:Show()
		return
	end
	local previous = self.searchResults and self.searchResults[self.searchSelection or 1]
	self.searchResults = GroupByLocation(wb.Catalogue.Query(catalogue, self.searchQuery, options))
	local selection = 1
	if context == self.searchContext and previous then
		for index, result in ipairs(self.searchResults) do
			local record, old = result.record, previous.record
			if record.entryId == old.entryId and record.targetId == old.targetId and record.path == old.path
				and record.label == old.label then selection = index; break end
		end
	end
	self.searchContext, self.searchCatalogue = context, catalogue
	local items = {}
	local count = #self.searchResults
	local mixed = count > 0 and self.searchResults[1].record.group ~= self.searchResults[count].record.group
	local group, location
	for index, result in ipairs(self.searchResults) do
		local record = result.record
		if record.group ~= group then
			group, location = record.group, nil
			if mixed then items[#items + 1] = { header = true, text = GROUP_LABELS[group] } end
		end
		if Location(record) ~= location then
			location = Location(record)
			items[#items + 1] = { header = true, sticky = true, text = Highlight(location, self.searchQuery) }
		end
		items[#items + 1] = { id = index, record = record, text = Highlight(record.label, self.searchQuery)
			.. (not record.path and " (page/editor)" or record.opt.type == "action" and " (action)" or "") }
	end
	self.resultList:SetItems(items)
	self.searchSelection = selection
	self.resultList:Select(selection)
	self.resultCount:SetText(count > 0 and (count .. " results") or "No results — try fewer words or the All scope.")
	self.resultPanel:SetShown(wb.Catalogue.Normalise(self.searchQuery) ~= "")
end

function Workbench:OpenSearchResult(record)
	self.search:ClearFocus()
	self.resultPanel:Hide()
	self:OpenDestination(record)
end
