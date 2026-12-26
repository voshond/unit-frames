local _, CG = ...

-- When the panel and its headers count as in a raid or in a group. They name
-- units: [group:raid] and [group] may keep their state from before combat
-- until it ends (an EllesmereUI comment says so, untested here). A raid's or
-- party's other members always fill their unit tokens from 1.
local IN_RAID = "[@raid1,exists]"
local IN_GROUP = IN_RAID .. "[@party1,exists]"

-- Plain roster shape the layout follows: member count and populated raid
-- subgroups in order. Outside a raid, a converted party starts in group 1.
function CG:Roster()
	local count = math.max(1, GetNumGroupMembers())
	if not IsInRaid() then return { count = count, groups = { 1 }, raid = false, party = IsInGroup() } end
	local populated, groups = {}, {}
	for index = 1, GetNumGroupMembers() do
		local _, _, subgroup = GetRaidRosterInfo(index)
		if subgroup then populated[subgroup] = true end
	end
	for group = 1, 8 do
		if populated[group] then groups[#groups + 1] = group end
	end
	if #groups == 0 then groups[1] = 1 end
	return { count = count, groups = groups, raid = true }
end

-- Joining a party or converting it to a raid can keep the count and group 1,
-- but may need the raid headers built: the kind of group is part of the key.
function CG:RosterKey(roster, mode)
	local key = mode == "flat" and tostring(roster.count) or table.concat(roster.groups, ",")
	return key .. ":" .. tostring(roster.pets or 0) .. (roster.raid and ":raid" or roster.party and ":party" or "")
end

function CG:RequestRoster()
	if not self.started or not self.roster then return end
	local mode = self.panelConfig.mode
	local roster = self:Roster()
	roster.pets = self:PetCount()
	if self:RosterKey(roster, mode) == self:RosterKey(self.roster, mode) then return end
	self:RequestRefresh("roster")
end

function CG:LayoutPanel()
	CG.UF.Perf:Count("clickgridPanelLayout")
	self:Measure()
	local cfg = self.Config:Resolved()
	self:EnsureHeaders(cfg.panel)
	local roster = self:Roster()
	roster.pets = self:PetCount()
	local layout = self.Layout.Compute(cfg.panel, self.metrics.member, self.metrics.target, cfg.titles, cfg.border,
		roster.count, nil, roster.groups, self.metrics.pet)
	self.PetLayout(layout, cfg.panel, self.metrics.pet, roster.pets, IsInRaid(), roster.count, cfg.titles, cfg.border)
	self.layout, self.activeHeaders, self.panelConfig, self.roster = layout, {}, cfg.panel, roster
	for state, y in pairs(layout.petOffsets or {}) do self.panel:SetAttribute(state .. "-pets-y", y) end
	if layout.sections.pets then self.panel:SetAttribute("pets-x", layout.sections.pets.x) end
	self.panel:SetAttribute("pets-flat", cfg.panel.mode == "flat")
	self.panel:SetAttribute("pets-gap", cfg.panel.sectionGap + self.Layout.TitleHeight(cfg.titles))
	if self.headers.raid then SecureHandlerSetFrameRef(self.panel, "pets-raid", self.headers.raid) end
	self.panel:SetScale(cfg.panel.scale)
	for _, state in ipairs({ "party", "raid", "solo" }) do
		self.panel:SetAttribute(state .. "-width", layout[state].width)
		self.panel:SetAttribute(state .. "-height", layout[state].height)
	end
	for count = 2, 5 do
		self.panel:SetAttribute("party" .. count .. "-width", layout.partySizes[count].width)
		self.panel:SetAttribute("party" .. count .. "-height", layout.partySizes[count].height)
	end
	local size = IsInRaid() and layout.raid or IsInGroup()
		and layout.partySizes[math.max(2, math.min(5, GetNumGroupMembers()))] or layout.solo
	self.panel:SetSize(size.width, size.height)
	-- Until the raid headers exist (combat began before they were built), the
	-- panel keeps its party shape: party units are the player's subgroup.
	local raid = self.raidReady
	RegisterStateDriver(self.panel, "roster", (raid and IN_RAID .. " raid; " or "")
		.. "[@party4,exists] party5; [@party3,exists] party4; [@party2,exists] party3; [@party1,exists] party2; solo")
	RegisterAttributeDriver(self.panel, "state-visibility", not cfg.panel.enabled and "hide"
		or cfg.panel.showSolo and "show" or IN_GROUP .. " show; hide")
	self.Layout.Backdrop(self.background, self.panel, cfg.titles, cfg.border)
	for key, header in pairs(self.headers) do
		local section = layout.sections[key]
		local visible = section ~= nil and (raid or key == "party" or key == "pets")
		self.activeHeaders[header] = visible
		if key ~= "party" and not (visible and (raid or key ~= "pets")) then header:SetAttribute("showRaid", false) end
		local titles = self:GetHeaderTitles(header)
		for _, label in ipairs(titles.columns) do label:Hide() end
		if section then
			header:SetAttribute("_ignore", true)
			header:SetAttribute("groupBy", key ~= "pets" and cfg.panel.roleOrder ~= "roster" and "ASSIGNEDROLE" or nil)
			header:SetAttribute("groupingOrder", key ~= "pets" and cfg.panel.roleOrder ~= "roster" and cfg.panel.roleOrder or nil)
			header:SetAttribute("sortMethod", "INDEX")
			header:SetAttribute("sortDir", "ASC")
			if key == "raid" then
				titles.label:Hide()
				for column = 1, section.grid.columns do
					local label = titles.columns[column]
					if not label then
						label = header:CreateFontString(nil, "OVERLAY")
						titles.columns[column] = label
					end
					self.Layout.TitleOnHeader(label, header, "group" .. column,
						{ grid = { width = layout.cellWidth } }, cfg.titles, layout.titlePadding,
						(column - 1) * (layout.cellWidth + cfg.panel.spacingX))
				end
			elseif section.parked then titles.label:Hide()
			else self.Layout.TitleOnHeader(titles.label, header, key, section, cfg.titles, layout.titlePadding) end
			header:ClearAllPoints()
			if key == "pets" and cfg.panel.mode == "flat" and raid and IsInRaid() then
				header:SetPoint("TOPLEFT", self.headers.raid, "BOTTOMLEFT", 0, -self.panel:GetAttribute("pets-gap"))
			else header:SetPoint("TOPLEFT", self.panel, "TOPLEFT", section.x, -section.y) end
			for attribute, value in pairs(self.Layout.Attributes(section.capacity or section.grid, cfg.panel)) do header:SetAttribute(attribute, value) end
			header:SetAttribute("_ignore", nil)
		else titles.label:Hide() end
		if key == "pets" then
			header:SetAttribute("showSolo", cfg.panel.showSolo)
			header:SetVisibility(visible and (cfg.panel.showSolo and "custom show" or "custom " .. IN_GROUP .. " show; hide") or "custom hide")
		elseif key == "party" then
			header:SetAttribute("showSolo", cfg.panel.showSolo)
			header:SetVisibility("custom " .. (raid and IN_RAID .. " hide; " or "")
				.. (cfg.panel.showSolo and "show" or IN_GROUP .. " show; hide"))
		else header:SetVisibility(visible and "custom " .. IN_RAID .. " show; hide" or "custom hide") end
	end
end
