local _, wb = ...
local UF = UnitFrames
local Session = UF.Object:Extend("PreviewSession")
wb.PreviewSession = Session

-- One active preview and source. Inspector pages never capture this session;
-- their current targets are replaced when the controller selects another entry.
function Session:Init(entry, state, scratch, parent)
	-- The client never frees a frame. A stage drawn from many widgets
	-- (keepStage) is made once: it hides between visits instead of being
	-- released and built again.
	local handle = entry.stageHandle
	if handle then handle:Resume()
	else
		handle = entry.create(parent)
		if entry.keepStage then entry.stageHandle = handle end
	end
	self.entry, self.state, self.scratch, self.handle = entry, state, scratch, handle
	if handle.SetThemeManaged then
		handle:SetThemeManaged(true)
		UF.Events.RegisterCallback(self, "ThemeChanged", function() self:RefreshStyle() end)
	end
	-- refreshOn: event names, or { event, match } where the first payload
	-- argument must equal `match` (e.g. a unit's UnitConfigChanged).
	-- notifyOnly: the runtime owner already restyled and fed this preview.
	for _, watch in ipairs(entry.refreshOn or {}) do
		local event, match = watch, nil
		if type(watch) == "table" then event, match = watch[1], watch[2] end
		UF.Events.RegisterCallback(self, event, function(_, key)
			if match == nil or key == match then
				if type(watch) == "table" and watch.notifyOnly then
					if self.onRefresh then self.onRefresh() end
				else self:RefreshStyle() end
			end
		end)
	end
end

function Session:RefreshStyle()
	if self.released then return end
	self.handle:Apply(self.state.config)
	if self.eventFrame then self:ActivateEvents(self.eventFrame, self.eventsShown) end
	self:Update()
	if self.onRefresh then self.onRefresh() end
end

-- Resolved data is cached until the data target reports an edit.
function Session:GetData()
	local data = self.entry.data
	if not data then return nil end
	if not self.values then
		self.values = UF.Schema.Resolve(data.schema, self.state.data, nil)
	end
	return self.values
end

function Session:InvalidateData()
	self.values = nil
end

function Session:Update()
	if self.released then return end
	local data = self.entry.data
	if self.eventsShown == false and data and data.deactivate then return end
	if data and data.update then data.update(self.handle, self:GetData(), self.scratch) end
end

function Session:Invoke(name)
	if self.released then return end
	local data = self.entry.data
	local action = data and data.actions and data.actions[name]
	if action then action(self.handle, self:GetData(), self.scratch) end
end

function Session:ActivateEvents(eventFrame, shown)
	eventFrame:UnregisterAllEvents()
	self.eventFrame, self.eventsShown = eventFrame, shown
	local data = self.entry.data
	if self.released then return end
	if data and data.deactivate then data.deactivate(self.handle) end
	if not shown or not data or not data.events then return end
	local values = self:GetData()
	if not wb.Data.IsLive(values) then return end
	if data.registerEvents then data.registerEvents(self.handle, eventFrame); return end
	for _, event in ipairs(data.events) do eventFrame:RegisterUnitEvent(event, values.source) end
	for _, event in ipairs(data.globalEvents or {}) do eventFrame:RegisterEvent(event) end
end

function Session:OnEvent(event, ...)
	local data = self.entry.data
	if not self.released and data and data.onEvent then
		data.onEvent(self.handle, self:GetData(), self.scratch, event, ...)
	end
end

function Session:Tick(elapsed)
	local data = self.entry.data
	if self.released or not data or not data.tick then return end
	local values = self:GetData()
	-- Castbar test actions need to finish/fade even with a static source.
	if values.source == "static" and not data.tickStatic then return end
	self.scratch.time = self.scratch.time + elapsed
	data.tick(self.handle, values, self.scratch, elapsed)
end

function Session:WatchSize(callback)
	if self.entry.fitToStage and self.handle.SetSizeChangedCallback then
		self.handle:SetSizeChangedCallback(callback)
	end
end

function Session:Release()
	if self.released then return end
	self.released = true
	UF.Events.UnregisterAllCallbacks(self)
	self.onRefresh = nil
	if self.eventFrame then self.eventFrame:UnregisterAllEvents() end
	self:WatchSize(nil)
	if self.entry.keepStage then self.handle:Suspend() else self.handle:Release() end
end
