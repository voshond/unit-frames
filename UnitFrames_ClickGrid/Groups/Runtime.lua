local _, CG = ...
local UF = CG.UF

local Start

function CG:Start()
	if self.started or not self.loaded or InCombatLockdown() then return end
	-- Members and targets are built from one style each: share their
	-- resolution while creating them, as a refresh does (Schema.Shared).
	UF.Perf:Startup("clickgrid", UF.Schema.Shared, Start, self)
end

function Start(self)
	self:Measure()
	self.panel = CreateFrame("Frame", "UnitFramesClickGridPanel", UIParent, "SecureHandlerStateTemplate")
	function self.panel.SmartCast(_, ...) self.Announce:Arm(...) end
	self.background = CreateFrame("Frame", nil, self.panel, "BackdropTemplate")
	self.background:SetAllPoints()
	self.panel:SetAttribute("_onstate-roster", [[
		self:SetWidth(self:GetAttribute(newstate.."-width"))
		self:SetHeight(self:GetAttribute(newstate.."-height"))
		local pets = self:GetFrameRef("pets")
		local y = self:GetAttribute(newstate.."-pets-y")
		if pets and y then
			pets:ClearAllPoints()
			local raid = newstate == "raid" and self:GetAttribute("pets-flat") and self:GetFrameRef("pets-raid")
			if raid then
				pets:SetPoint("TOPLEFT", raid, "BOTTOMLEFT", 0, -self:GetAttribute("pets-gap"))
			else
				pets:SetPoint("TOPLEFT", self, "TOPLEFT", self:GetAttribute("pets-x"), -y)
			end
		end
	]])
	self:CreateHeader("party", 5)
	self.headers.party:SetAttribute("showParty", true)
	self.headers.party:SetAttribute("showRaid", false)
	self.started = true
	UF.EditMode:Register(self.panel, "clickgrid.panel", "UnitFrames: ClickGrid", { point = "CENTER", x = 0, y = 0 }, "clickgrid.panel")
	self:Refresh()
	self:RegisterWorkbench()
end

local function OnlyRoster(changes)
	return changes ~= nil and changes.roster and next(changes) == "roster" and next(changes, "roster") == nil
end

local Refresh

-- Members and targets share one style each, so a refresh resolves each
-- style once (Schema.Shared) instead of per frame.
function CG:Refresh(changes)
	UF.Schema.Shared(Refresh, self, changes)
end

function Refresh(self, changes)
	UF.Perf:Count("clickgridRefresh")
	assert(not InCombatLockdown(), "Healing panel changes must wait until combat ends")
	local full = not changes or changes.full or not self.layout
	if full then changes = nil end
	UF.Perf:Count(full and "clickgridFullRefresh" or "clickgridTargetedRefresh")
	local layoutChanged = full or changes.layout or changes.roster
	if full or changes.blizzard then self:UpdateBlizzardFrames() end
	if layoutChanged then self:LayoutPanel() end
	local bindings = full or changes.bindings
	for _, frame in ipairs(self.frames) do
		local header = frame:GetParent():GetParent()
		if self.activeHeaders[header] then
			local activated = self:RefreshFrame(frame, changes, self.layout)
			bindings = bindings or activated
		elseif self.building and self.building[header] then
			-- Already styled for the raid cells still being built. Other changes
			-- than the roster restyle it when it shows.
			if not OnlyRoster(changes) then self:GetGridButton(frame).refreshed = nil end
		else
			self:DeactivateFrame(frame)
		end
	end
	if bindings then
		UF.Perf:Begin("bindings")
		self:ApplyBindings(true)
		UF.Perf:End("bindings")
	end
	if layoutChanged then self:CommitLayout() end
	if layoutChanged or changes.missingBuffs then self.MissingBuffs:Refresh() end
	for preview in pairs(self.previews) do preview:Apply(changes) end
end

-- The open previews alone, ahead of the panel (CG:RequestThemeRefresh).
function CG:RefreshPreviews(changes)
	if next(self.previews) == nil then return end
	UF.Schema.Shared(function()
		self:Measure()
		for preview in pairs(self.previews) do preview:Apply(changes) end
	end)
end

-- Compiles the current specialization's bindings and writes the changed
-- attributes to every frame. `notify` announces the result to the binding
-- grid when no config change does (spell, macro and spec updates).
function CG:ApplyBindings(notify)
	UF.Perf:Count("clickgridBindingsCompile")
	local bindings = self.Config:GetBindings()
	self.Bindings:SettleRanks(bindings)
	local plan, errors = self.Bindings:Compile(bindings)
	self.bindingErrors = errors
	-- An equal plan stays the same object, which frames that have it skip.
	if not self.Bindings.SamePlan(self.bindingPlan, plan) then self.bindingPlan = plan end
	if not self.Bindings:IsExternal() then self.Bindings.Hover:Arm(self.panel, plan.hover.bind) end
	self:BindFrames(1)
	if notify then UF.Events:Fire("ClickGridBindingsCompiled") end
end

-- Gives the active frames from index `first` on the current binding plan.
function CG:BindFrames(first)
	if self.Bindings:IsExternal() then return end
	for index = first, #self.frames do
		local frame = self.frames[index]
		if not self:GetGridButton(frame).inactive then
			self.Bindings:Apply(frame, self.bindingPlan)
			if ClickCastFrames then ClickCastFrames[frame] = nil end
		end
	end
end
