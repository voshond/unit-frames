local _, CG = ...
local UF, Preview = CG.UF, CG.Preview

local function EnableAuras(uf, enabled)
	for _, key in ipairs({ "auras", "auraBar" }) do
		local part = uf:GetPart(key)
		if part then part:SetEnabled(enabled and part.resolved.enabled) end
	end
end

function Preview:CreatePet(host)
	local pet = UF.Units:CreateFromDefinition(CG.definitions.pet, host, CG.Config:GetStyle("pet"))
	pet:SetCombatDeferred(true)
	pet:SetThemeManaged(true)
	return { uf = pet, dirty = true }
end

function Preview:StylePet(pet, host, member)
	CG:ApplyUnitStyle(pet.uf, "pet", nil, self.layout, true)
	local frame = pet.uf:GetFrame()
	frame:ClearAllPoints()
	if member then
		local point, x, y = member:GetReserveAnchor()
		frame:SetPoint(point, host, point, x, y)
		frame:SetFrameLevel(host:GetFrameLevel() + 1)
	else
		frame:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
	end
	frame:SetScale(1)
	pet.dirty = nil
end

function Preview:FeedPet(pet, index, live, unit, present)
	pet.uf:GetFrame():SetShown(present)
	EnableAuras(pet.uf, present)
	if not present then return end
	if live then
		self:ShowLive(pet.uf, unit, pet)
		return
	end
	local values = pet.values
	if not values then
		values = UF.Util.Copy(UF.Units.SAMPLE)
		values.buffs, values.debuffs = {}, {}
		pet.values = values
	end
	values.name, values.lastname, values.class, values.isPlayer = "Pet " .. index, "", nil, false
	values.showCast, values.raidTarget = false, nil
	-- Only the player's own pet, the first one, has a mood; animated previews cycle it.
	values.happiness = index == 1 and (self.source == "animated" and math.floor(self.time / 2) % 3 + 1 or 3) or nil
	values.health = values.healthMax * (self.source == "animated" and (0.3 + 0.7 * (math.sin(self.time + index) + 1) / 2) or 0.65)
	UF.Units:ShowSample(pet.uf, values)
end

function Preview:FeedInlinePet(cell, index, live, unit)
	if CG.metrics.pet.mode ~= "inline" then
		if cell.pet then self:FeedPet(cell.pet, index, live, nil, false) end
		self:LayoutPetMember(cell, false)
		return
	end
	cell.pet = cell.pet or self:CreatePet(cell.frame)
	local petUnit = live and (cell.petUnit or CG.PetUnit(unit))
	local present = live and petUnit and UnitExists(petUnit) or not live and index % 3 == 1
	self:LayoutPetMember(cell, present == true)
	if cell.pet.dirty then self:StylePet(cell.pet, cell.member:GetFrame(), cell.member) end
	self:FeedPet(cell.pet, index, live, petUnit, present == true)
end

function Preview:LayoutPetMember(cell, present)
	CG:ReserveMember(cell.member, CG.metrics.pet.mode == "inline", present)
end

function Preview:PetRoster(live, count)
	if CG.metrics.pet.mode ~= "group" then return 0 end
	if not live then return math.ceil(count / 3) end
	return CG:PetCount()
end

function Preview:ShowPetGroup(live, count)
	self.petCells = self.petCells or {}
	local section = self.layout.sections.pets
	local label = self.labels.pets
	if section and count > 0 then
		if not label then label = self.frame:CreateFontString(nil, "OVERLAY"); self.labels.pets = label end
		CG.Layout.TitleInPreview(label, self.frame, "pets", section, self.cfg.titles, section.grid.height, self.layout.titlePadding)
	end
	for index = 1, section and count or 0 do
		local cell = self.petCells[index]
		if not cell then
			local host = CreateFrame("Frame", nil, self.frame)
			cell = { frame = host, pet = self:CreatePet(host) }
			self.petCells[index] = cell
		end
		local x, y = CG.Layout.Cell(index, section.grid.columns, section.capacity.rows, self.cfg.panel.flow,
			CG.metrics.pet.width, CG.metrics.pet.height, self.cfg.panel.spacingX, self.cfg.panel.spacingY)
		cell.frame:ClearAllPoints()
		cell.frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", section.x + x, -section.y - y)
		cell.frame:SetSize(CG.metrics.pet.width, CG.metrics.pet.height)
		cell.frame:Show()
		if cell.pet.dirty then self:StylePet(cell.pet, cell.frame, false) end
		local source = live and CG.headers.pets and CG.headers.pets:GetAttribute("child" .. index)
		local unit = source and source.Pet.__unit
		self:FeedPet(cell.pet, index, live, unit, not live or unit and UnitExists(unit) == true)
	end
	for index = (section and count or 0) + 1, #self.petCells do
		local cell = self.petCells[index]
		cell.frame:Hide()
		EnableAuras(cell.pet.uf, false)
	end
end

function Preview:DirtyPets(changes)
	if changes and not changes.full and not changes.pet and not changes.layout then return end
	for _, cell in ipairs(self.cells) do if cell.pet then cell.pet.dirty = true end end
	for _, cell in ipairs(self.petCells or {}) do cell.pet.dirty = true end
end

function Preview:ReleasePets()
	for _, cell in ipairs(self.cells) do if cell.pet then cell.pet.uf:Release() end end
	for _, cell in ipairs(self.petCells or {}) do
		cell.pet.uf:Release()
		cell.frame:Hide()
	end
end
