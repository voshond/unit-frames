local _, CG = ...
local UF, oUF = CG.UF, CG.UF.oUF

--[[
The secure headers and their cells. The party header is made at start. Raid
headers hold most of the panel's cells, so they are made the first time a
layout runs inside a party or raid: a few cells per frame, since one cell is
several styled unit frames. A party gets them ahead of time, because it can
become a raid in combat, when no cell can be created. Until all of them exist
(raidReady), the panel keeps its party shape.

Everything here runs out of combat. Cells must be created and styled before
the secure header assigns units to them in combat, also those of empty
subgroups.
]]
-- A cell cost about 8 ms on 2026-12-21, without its auras.
local CELLS_PER_FRAME = 2
local GROUP_SIZE, RAID_SIZE = 5, 40

-- Title font strings per secure header, kept off the header itself:
-- { label = section title, columns = flat raid column titles }.
local headerTitles = {}
-- How many cells each header has.
local cellCounts = {}

function CG:GetHeaderTitles(header)
	return headerTitles[header]
end

-- Creates the header's cells up to `capacity`; it keeps those it has. The
-- native header's negative starting index requests that many dummy children.
-- It creates them while visible, so it leaves the panel meanwhile.
function CG:GrowHeader(header, capacity)
	local count = cellCounts[header] or 0
	if capacity <= count then return end
	local metrics = header == self.headers.pets and self.metrics.pet or self.metrics.member
	header:Hide()
	header:SetParent(UIParent)
	header:SetAttribute("_ignore", true)
	header:SetAttribute("member-width", metrics.width)
	header:SetAttribute("cell-height", metrics.height)
	header:SetAttribute("unitsPerColumn", capacity)
	header:SetAttribute("maxColumns", 1)
	header:SetAttribute("startingIndex", -capacity)
	header:SetAttribute("_ignore", nil)
	header:Show()
	for i = count + 1, capacity do
		local cell = header:GetAttribute("child" .. i)
		assert(cell, "Secure header did not prepare its full capacity")
		cell:SetSize(metrics.width, metrics.height)
	end
	cellCounts[header] = capacity
	header:Hide()
	header:SetParent(self.panel)
	header:SetAttribute("startingIndex", 1)
end

function CG:CreateHeader(key, capacity, filter, role, pet)
	UF.Perf:Count("headerCreate")
	local previous = oUF:GetActiveStyle()
	oUF:SetActiveStyle(self.STYLE)
	-- SpawnHeader hides Blizzard party frames only if showParty is supplied
	-- here. Configure it later through normal header attributes instead.
	local header = oUF:SpawnHeader("UnitFramesClickGrid" .. key, pet and "SecureGroupPetHeaderTemplate" or "SecureGroupHeaderTemplate", {
		template = pet and "UnitFramesClickGridPetCellTemplate" or "UnitFramesClickGridCellTemplate", showRaid = true, showPlayer = true,
		showSolo = true, groupFilter = filter, roleFilter = role,
		["oUF-initialConfigFunction"] = [[
			local header = self:GetParent()
			if not self:GetAttribute("oUF-onlyProcessChildren") then
				header = header:GetParent()
				self:SetAttribute("useparent-unit", true)
				self:SetAttribute("toggleForVehicle", not self:GetAttribute("ufcg-target") and not self:GetAttribute("ufcg-pet"))
			end
			self:SetWidth(header:GetAttribute("member-width"))
			self:SetHeight(header:GetAttribute("cell-height"))
		]],
	})
	oUF:SetActiveStyle(previous)
	self.headers[key] = header
	self:GrowHeader(header, capacity)
	header:SetAttribute("showSolo", false)
	local titles = { label = header:CreateFontString(nil, "OVERLAY"), columns = {} }
	titles.label:Hide()
	headerTitles[header] = titles
	return header
end

-- The raid layout's headers for `panel`, each with the cells it needs: the
-- flat raid grid or the eight subgroups, and the tank section.
local function RaidHeaders(panel)
	local list = {}
	if panel.mode == "flat" then list[1] = { key = "raid", capacity = RAID_SIZE }
	else
		for group = 1, 8 do list[group] = { key = "group" .. group, capacity = GROUP_SIZE, filter = tostring(group) } end
	end
	if panel.tanks then
		local columns, rows = CG.Layout.TankGrid(panel)
		list[#list + 1] = { key = "tanks", capacity = columns * rows, role = "TANK" }
	end
	return list
end

local function Missing(self, wanted)
	return math.max(0, wanted.capacity - (cellCounts[self.headers[wanted.key]] or 0))
end

-- Gives a raid header `count` more cells; the first ones create it.
local function AddCells(self, wanted, count)
	local header = self.headers[wanted.key]
	if header then self:GrowHeader(header, cellCounts[header] + count)
	else header = self:CreateHeader(wanted.key, count, wanted.filter, wanted.role) end
	return header
end

local function PrepareAuras(uf)
	for _, key in ipairs({ "auras", "auraBar" }) do
		local auras = uf:GetPart(key)
		if auras then auras:PrepareContainers() end
	end
end

-- Styles and binds the new cells too, so the layout that ends the build
-- finds nothing left to do on them.
local function BuildCells(self, wanted, count)
	local first = #self.frames + 1
	local header = AddCells(self, wanted, count)
	self.building[header] = true
	if self.metrics.pet.mode == "inline" then self:EnsureInlinePets(self.panelConfig) end
	-- Its pets only style while their header counts as active.
	self.activeHeaders[header] = true
	for index = first, #self.frames do
		self:RefreshFrame(self.frames[index], nil, self.layout)
		PrepareAuras(self.frames[index].uf)
	end
	self.activeHeaders[header] = false
	self:BindFrames(first)
end

-- Shown while the raid cells are being built.
local builder = CreateFrame("Frame")
CG.raidBuilder = builder
builder:Hide()
builder:SetScript("OnUpdate", function()
	-- The layout after combat goes on with the build.
	if InCombatLockdown() then
		builder:Hide()
		CG:RequestRefresh("roster")
		return
	end
	-- Headers cannot create cells under a hidden UI (Alt-Z).
	if not UIParent:IsVisible() then return end
	local left = CELLS_PER_FRAME
	for _, wanted in ipairs(RaidHeaders(CG.panelConfig)) do
		local count = math.min(left, Missing(CG, wanted))
		if count > 0 then
			UF.Schema.Shared(BuildCells, CG, wanted, count)
			left = left - count
		end
	end
	if left == CELLS_PER_FRAME then
		builder:Hide()
		CG:RequestRefresh("roster")
	end
end)

-- Headers that have been complete once: only a setting makes them grow.
local finished = {}

function CG:EnsureHeaders(panel)
	-- Behind the loading screen everything is built at once: a player who
	-- reloads in a fight needs the cells before combat locks them. A party
	-- only may need them, so its login stays short.
	local atOnce = IsInRaid() and not self.layout
	-- A hidden panel does not prepare for a raid that may never form.
	local wantsRaid = IsInRaid() or IsInGroup() and panel.enabled
	local headers = {}
	self.raidReady = true
	for _, wanted in ipairs(RaidHeaders(panel)) do
		local header, missing = self.headers[wanted.key], Missing(self, wanted)
		if missing > 0 and (atOnce or finished[header or false]) then
			header, missing = AddCells(self, wanted, missing), 0
		end
		if missing > 0 then self.raidReady = false else finished[header] = true end
		if header then headers[header] = true end
	end
	-- Headers waiting for the rest of the cells: a refresh leaves them alone.
	self.building = wantsRaid and not self.raidReady and headers or nil
	builder:SetShown(self.building ~= nil)
	if self.metrics.pet.mode == "group" and not self.headers.pets then
		local header = self:CreateHeader("pets", RAID_SIZE, nil, nil, true)
		header:SetAttribute("showParty", true)
		SecureHandlerSetFrameRef(self.panel, "pets", header)
	end
	if self.metrics.pet.mode == "inline" then self:EnsureInlinePets(panel) end
end
