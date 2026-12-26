local _, CG = ...
local UF = CG.UF

function CG.MergeChanges(into, changes)
	if into.full then return into end
	if changes.full then
		wipe(into)
		into.full = true
		return into
	end
	for key, value in pairs(changes) do if value then into[key] = true end end
	return into
end

function CG:RefreshChanges(kind, path)
	if kind == "roster" then return { roster = true } end
	if not path then return { full = true } end
	if kind == "member" or kind == "target" or kind == "pet" then
		if not UF.Schema.Find(self:StyleSchema(kind), path) then return { full = true } end
		if kind == "pet" and path == "interactive" then return { petInteraction = true } end
		-- The mouseover highlight restyles the bars only: nothing moves.
		if path == "hover" or path:match("^hover%.") then return { [kind] = true } end
		if kind == "pet" and (path == "gap" or path == "side" or path == "includeInWidth") then return { layout = true } end
		if kind == "target" and (path == "emptyText" or path:match("^emptyText%.")) then return { emptyText = true } end
		local changes = { layout = true, [kind] = true }
		if kind == "member" then
			changes.indicators = true
			-- Markers share the aura artwork, and one look colours the health bar.
			local group = path:match("^[^%.]+")
			changes.slots = group == "auras" or group == "health"
		end
		return changes
	end
	if kind ~= "settings" or not UF.Schema.Find(self.Config.schema, path) then return { full = true } end
	local root = path:match("^[^%.]+")
	if root == "indicators" or root == "slots" or root == "missingBuffs" then return { [root] = true } end
	if root == "titles" or root == "border" or root == "panel" then
		return { layout = true, blizzard = root ~= "titles" }
	end
	return { full = true }
end

-- Theme colours no group bar shows.
local UNUSED_COLORS = { experience = true, rested = true, comboPoints = true }

-- What a theme change restyles, nil for nothing. Every other theme value
-- reaches the bars, buff markers, titles and panel border; colours move
-- nothing. Click bindings and Blizzard's frames never follow the theme.
function CG:ThemeChanges(path)
	local color = path:match("^colors%.(.+)$")
	if color and UNUSED_COLORS[color] then return nil end
	return { member = true, target = true, pet = true, indicators = true, slots = not color, layout = not color }
end

function CG:ApplyUnitStyle(uf, kind, changes, layout, force)
	local full = not changes or changes.full
	local fillHeight = kind == "target" and layout.cellHeight or kind == "pet" and self.metrics.pet.fillHeight or nil
	local fillChanged = uf.fillHeight ~= fillHeight
	if not full and not force and not changes[kind] and not fillChanged then return false end
	uf:SetFillHeight(fillHeight)
	uf:Apply(self.Config:GetStyle(kind))
	return true
end

function CG:ApplyExtras(uf, extras, changes, force)
	local full = not changes or changes.full
	local changed = false
	if extras.status and (full or force or changes.indicators) then
		extras.status:Apply(self.Config:GetIndicators())
		changed = true
	end
	if extras.targetMark and (full or force or changes.indicators) then
		extras.targetMark:Apply(self.Config:GetIndicators())
		changed = true
	end
	if extras.slots and (full or force or changes.slots) then
		extras.slots:Apply(self:SlotConfig(uf))
		changed = true
	end
	return changed
end

local function DisableAuras(uf)
	for _, key in ipairs({ "auras", "auraBar" }) do
		local auras = uf:GetPart(key)
		if auras then auras:SetEnabled(false) end
	end
end

function CG:DeactivateFrame(frame)
	local button = self:GetGridButton(frame)
	if button.inactive then return end
	frame:Disable()
	RegisterAttributeDriver(frame, "state-visibility", "hide")
	frame:PauseAllElements()
	DisableAuras(frame.uf)
	frame.uf:SetHovered(false)
	if button.slots then button.slots:SetEnabled(false) end
	if frame.uf:GetReadyCheck() then frame.uf:GetReadyCheck():Set(nil) end
	UF.Units:ClearTags(frame)
	button.inactive = true
end

local function RefreshFrame(self, frame, changes, layout)
	local button = self:GetGridButton(frame)
	local kind, cell = button.kind, frame:GetParent()
	local activated = button.inactive or not button.refreshed
	if button.inactive then
		button.inactive = nil
		UnregisterAttributeDriver(frame, "state-visibility")
		frame:SetAttribute("statehidden", nil)
		frame:ResumeAllElements()
		frame:Enable()
	end
	if kind == "member" then self:ReserveMember(frame.uf, cell.Pet ~= nil, cell.Pet ~= nil and cell.Pet:IsShown()) end
	local styled = self:ApplyUnitStyle(frame.uf, kind, changes, layout, activated)
	if styled then UF.Units:Bind(frame) end
	local extrasChanged = self:ApplyExtras(frame.uf, button, changes, activated)
	local layoutChanged = not changes or changes.full or changes.layout or activated
	if layoutChanged then
		frame:ClearAllPoints()
		if kind == "target" then
			frame:SetPoint("TOPLEFT", cell, "TOPLEFT", layout.targetX, 0)
		else frame:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, 0) end
		cell:SetSize(layout.cellWidth, layout.cellHeight)
	end
	if kind == "target" and (styled or layoutChanged or changes and changes.emptyText) then
		button.empty:Apply(frame.uf, layout.cellHeight, self.metrics.target.shown)
	end
	if kind == "target" and (styled or layoutChanged) then
		if self.metrics.target.shown then
			UnregisterAttributeDriver(frame, "state-visibility")
			frame:SetAttribute("statehidden", nil)
			frame:ResumeAllElements()
			frame:Enable()
		else
			frame:Disable()
			RegisterAttributeDriver(frame, "state-visibility", "hide")
			frame:PauseAllElements()
			DisableAuras(frame.uf)
		end
	end
	if (styled or extrasChanged) and (kind ~= "target" or self.metrics.target.shown) then
		UF.Units:UpdateFrame(frame, "UnitFramesClickGridRefresh")
	end
	button.refreshed = true
	return activated
end

function CG:RefreshFrame(frame, changes, layout)
	if self:GetGridButton(frame).kind == "pet" then return self:RefreshPet(frame, changes, layout) end
	return frame.uf:GetDecorations():Batch(RefreshFrame, self, frame, changes, layout)
end

function CG:CommitLayout()
	self.revision = (self.revision or 0) + 1
	for key, header in pairs(self.headers) do
		-- Without raid headers, separate pets follow the party units too.
		if key ~= "party" and self.activeHeaders[header] and (self.raidReady or key ~= "pets") then
			header:SetAttribute("showRaid", true)
		end
		header:SetAttribute("ufcg-refresh", self.revision)
	end
end
