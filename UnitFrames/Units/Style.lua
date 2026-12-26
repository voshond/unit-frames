local _, ns = ...
local oUF, Units, Formats = ns.oUF, ns.Units, ns.Formats

--[[
oUF integration: the style builds our UnitFrame component inside the oUF unit
button, then binds it to oUF elements through the data drivers
(Units/Drivers.lua). oUF decides when values update (and keeps to the
secret-safe paths); our components decide how it looks.

Re-binding after a config change enables/disables elements and re-tags texts.
]]

Units.STYLE = "UnitFrames"

-- Frames whose elements oUF has enabled. Init callbacks run right after it
-- enabled them, for every frame of this oUF (unit buttons and companions'
-- header children alike).
local ready = setmetatable({}, { __mode = "k" })
oUF:RegisterInitCallback(function(frame) ready[frame] = true end)

-- What oUF read when it last enabled each element, per frame (driver
-- signatures). Compared entry by entry: signatures may contain nils.
local signatures = setmetatable({}, { __mode = "k" })
local presetTags = setmetatable({}, { __mode = "k" })
local clearedTags = setmetatable({}, { __mode = "k" })

local function ClearTag(frame, fs)
	if clearedTags[fs] then return end
	presetTags[fs] = nil
	ns.TextTags.Unbind(fs)
	ns.TextEvents.Untag(frame, fs)
	fs:SetText("")
	clearedTags[fs] = true
	ns.Perf:Count("textTagClear")
end

function Units:ClearTags(frame)
	for _, row in frame.uf:Rows() do
		for _, text in pairs(row.texts) do ClearTag(frame, text:GetFrame()) end
	end
end

local function SameSignature(a, b)
	if a == b then return true end
	if not a or not b then return false end
	for k, v in pairs(a) do if b[k] ~= v then return false end end
	for k, v in pairs(b) do if a[k] ~= v then return false end end
	return true
end

-- Points an oUF element at `widget` (nil switches it off). A different widget
-- (e.g. 3D model vs. texture portrait) or a changed `signature` (sub-widgets
-- or modes oUF reads on enable) needs the element re-enabled. Before oUF has
-- enabled the elements (inside the style function) only the key is set.
local function SetElement(frame, element, widget, signature)
	local bound = signatures[frame] or {}
	signatures[frame] = bound
	local changed = not SameSignature(bound[element], signature)
	bound[element] = signature
	local enabled = ready[frame]
	if enabled and frame:IsElementEnabled(element) and (widget ~= frame[element] or changed) then
		frame:DisableElement(element)
	end
	frame[element] = widget
	if enabled and widget and not frame:IsElementEnabled(element) then
		frame:EnableElement(element)
	end
end

Units.SetElement = SetElement

-- Binds a driver's element (Units/Drivers.lua); `on` false switches it off.
-- Drivers without a binding are driven by something else.
local function BindDriver(frame, driver, component, on)
	if not driver.bind then return end
	local widget, signature
	if on then widget, signature = driver.bind(component) end
	SetElement(frame, driver.element, widget, signature)
end

-- Presets the host fully shows use their shared [uf:<id>] tag; other slots
-- a reusable handle tag (Units/TextTags.lua).
local function TagRow(frame, row, rowEnabled)
	ns.Perf:Begin("bind tags")
	local TextTags = ns.TextTags
	for _, slot in ipairs(ns.Components.TextBar.SLOTS) do
		local text = row:GetText(slot.key)
		local fs = text and text:GetFrame()
		if text and rowEnabled and text:IsEnabled() and not text:GetTemplate().empty then
			local preset = text:GetPresetTag()
			clearedTags[fs] = nil
			if preset then
				TextTags.Unbind(fs)
				if presetTags[fs] ~= preset then
					ns.TextEvents.Tag(frame, fs, Formats.TagName(preset))
					presetTags[fs] = preset
					ns.Perf:Count("presetTagBind")
				end
			else
				presetTags[fs] = nil
				TextTags.Bind(frame, fs, text:GetTemplate())
			end
		elseif text then
			ClearTag(frame, fs)
		end
	end
	ns.Perf:End("bind tags")
end

-- Points oUF elements and tags at the current frame state, rows and parts.
function Units:Bind(frame)
	ns.Perf:Count("unitBind")
	ns.Perf:Begin("bind")
	local uf, Drivers = frame.uf, ns.UnitDrivers
	ns.Perf:Begin("bind drivers")
	-- Companions attach their own ready check icon later: rebind on changes.
	local readyCheck = uf:GetReadyCheck()
	if readyCheck then
		readyCheck:SetChangedCallback(function() BindDriver(frame, Drivers.frame.readyCheck, uf, true) end)
	end
	for _, driver in ipairs(Drivers.frame) do
		BindDriver(frame, driver, uf, true)
	end
	ns.Perf:End("bind drivers")
	for key, row, cfg in uf:Rows() do
		ns.Perf:Begin("bind drivers")
		BindDriver(frame, Drivers.Row(key), row, cfg.enabled)
		ns.Perf:End("bind drivers")
		TagRow(frame, row, cfg.enabled)
	end
	ns.Perf:Begin("bind drivers")
	for key, part in uf:Parts() do
		BindDriver(frame, Drivers.Part(key), part, part:IsEnabled())
	end
	ns.Perf:End("bind drivers")
	-- Element enable/disable can hide artwork after the component layout.
	ns.Perf:Begin("bind decorations")
	uf:GetDecorations():Reflow()
	ns.Perf:End("bind decorations")
	ns.Perf:End("bind")
end

-- oUF's own refresh of every element and tag on a live frame.
function Units:UpdateFrame(frame, reason)
	local Perf = ns.Perf
	Perf:Count("updateAllElements")
	Perf:Begin("oUF elements")
	frame:UpdateAllElements(reason)
	Perf:End("oUF elements")
	Perf:Begin("oUF tags")
	frame:UpdateTags()
	Perf:End("oUF tags")
end

-- Re-applies config to a live frame and refreshes everything shown on it.
local function Refresh(self, frame, unit)
	frame.uf:Apply(ns.Config:GetUnitConfig(unit))
	self:Bind(frame)
	self:UpdateFrame(frame, "UnitFramesRefresh")
end

function Units:Refresh(unit)
	local frame = self.frames[unit]
	if not frame then return end
	frame.uf:GetDecorations():Batch(Refresh, self, frame, unit)
end

-- Copy effective settings, not just overrides: the units have different
-- defaults (notably the compact target-of-target). Keep theme inheritance
-- where the player hasn't overridden it and the target already matches.
local function CopySettings(schema, source, overrides, defaults)
	local result = {}
	for _, opt in ipairs(schema) do
		local value, raw = source[opt.key], overrides and overrides[opt.key]
		if opt.type == "group" and type(value) == "table" then
			local group = CopySettings(opt.schema, value, raw, defaults[opt.key])
			if next(group) then result[opt.key] = group end
		elseif opt.type ~= "group" and opt.type ~= "action" and value ~= nil
			and (raw ~= nil or not ns.Util.Equals(value, defaults[opt.key])) then
			result[opt.key] = ns.Util.Copy(value)
		end
	end
	return result
end

-- Text slots copy only what the destination can show (Text.AdaptCopy).
local function AdaptTexts(schema, source, copy)
	for _, opt in ipairs(schema) do
		if opt.type == "group" and type(source[opt.key]) == "table" then
			if opt.textSlot then
				local group = ns.Components.Text.AdaptCopy(copy[opt.key] or {}, source[opt.key], opt.textSlot)
				if next(group) then copy[opt.key] = group end
			else
				local child = copy[opt.key] or {}
				AdaptTexts(opt.schema, source[opt.key], child)
				if next(child) then copy[opt.key] = child end
			end
		end
	end
end

function Units:CopyPlayerSettings(unit)
	local player, target = self.frames.player, self.frames[unit]
	if unit == "player" or not player or not target then return false end
	local schema, theme = target.uf:GetSchema(), ns.Config:GetTheme()
	local overrides = ns.Config:GetUnitConfig("player")
	local source = ns.Schema.Resolve(player.uf:GetSchema(), overrides, theme)
	local defaults = ns.Schema.Resolve(schema, nil, theme)
	-- Positions live separately in Edit Mode. The target's schema excludes XP.
	local copy = CopySettings(schema, source, overrides, defaults)
	AdaptTexts(schema, source, copy)
	-- The player's combo point row is opt-in and the target's on by default:
	-- each frame keeps its own.
	copy.comboPoints = ns.Util.Copy(ns.Config:GetUnitConfig(unit).comboPoints)
	-- The player frame has no threat glow: each frame keeps its own.
	copy.threat = ns.Util.Copy(ns.Config:GetUnitConfig(unit).threat)
	-- The player frame has no elite border: each frame keeps its own.
	copy.eliteBorder = ns.Util.Copy(ns.Config:GetUnitConfig(unit).eliteBorder)
	-- The player frame has no execute icon: the target keeps its own.
	copy.executeIcon = ns.Util.Copy(ns.Config:GetUnitConfig(unit).executeIcon)
	-- The player frame has no pet mood icon: the pet keeps its own.
	copy.happiness = ns.Util.Copy(ns.Config:GetUnitConfig(unit).happiness)
	-- Hiding a frame is per frame, not part of its style.
	copy.shown = ns.Config:GetUnitConfig(unit).shown
	return ns.Config:UnitStore(unit):Replace(copy)
end

-- Unit tooltip hooks for oUF frames. Blizzard's UnitFrame_OnEnter reads
-- self.unit, which oUF frames don't have; oUF keeps the current unit in __unit.
function Units.ShowTooltip(frame)
	if not frame.__unit then return end
	GameTooltip_SetDefaultAnchor(GameTooltip, frame)
	if GameTooltip:SetUnit(frame.__unit) then
		GameTooltip:Show()
	end
end

function Units.HideTooltip()
	GameTooltip:Hide()
end

local function OnEnter(frame)
	frame.uf:SetHovered(true)
	Units.ShowTooltip(frame)
end

local function OnLeave(frame)
	frame.uf:SetHovered(false)
	Units.HideTooltip()
end

-- The unit tooltip and mouseover highlight of an oUF frame with a UnitFrame
-- (frame.uf). Hooks cannot be removed: the highlight checks its own state.
function Units.HookMouse(frame)
	frame:HookScript("OnEnter", OnEnter)
	frame:HookScript("OnLeave", OnLeave)
end

oUF:RegisterStyle(Units.STYLE, function(frame, unit)
	frame.uf = Units:CreateFrame(unit, UIParent, frame)
	frame.uf:SetThemeManaged(true)
	frame:RegisterForClicks("AnyUp")
	Units.HookMouse(frame)
	Units:Bind(frame)
end)

-- Visibility ------------------------------------------------------------------

-- A hidden frame drops oUF's unit watch, so the game no longer shows it. The
-- watch is protected: changes made in combat wait for it to end.
function Units:ApplyShown(unit)
	local frame = self.frames[unit]
	if not frame then return end
	local shown = ns.Config:UnitStore(unit):Value("shown")
	if not shown == not frame:IsEnabled() then return end
	if InCombatLockdown() then
		ns.AfterCombat:Queue("layout", frame, function() self:ApplyShown(unit) end)
		return
	end
	if shown then frame:Enable() else frame:Disable() end
end

-- Spawning --------------------------------------------------------------------

local function Spawn(factory, unit)
	ns.Perf:Begin("unit spawn")
	local def = Units.definitions[unit]
	local name = "UnitFrames" .. unit:gsub("^%l", string.upper)
	local frame = factory:Spawn(unit, name)
	Units.frames[unit] = frame
	ns.TargetFollow:Attach(frame, unit)
	Units:ApplyShown(unit)
	ns.Perf:End("unit spawn")
	ns.Perf:Begin("edit mode registration")
	ns.EditMode:Register(frame, unit, "UnitFrames: " .. def.label, def.defaultPosition)
	ns.Perf:End("edit mode registration")
	return frame
end

oUF:Factory(function(factory)
	factory:SetActiveStyle(Units.STYLE)
	-- Text slots and other groups without config resolve once for all
	-- frames (Schema.Shared), as in a refresh.
	ns.Perf:Startup("units", ns.Schema.Shared, function()
		for _, unit in ipairs(Units.order) do Spawn(factory, unit) end
	end)
end)

ns.Events.RegisterCallback(Units, "UnitConfigChanged", function(_, unit)
	Units:Refresh(unit)
	Units:ApplyShown(unit)
end)

-- Colours come from the theme too (power colours, health gradient).
ns.Events.RegisterCallback(Units, "ThemeChanged", function()
	for unit in pairs(Units.frames) do
		Units:Refresh(unit)
	end
end)
