local _, ns = ...
local AuraIcon = ns.AuraIcon

-- Independent buff/debuff containers. Blizzard owns selection, sorting,
-- cooldowns, durations, counts and dispel colours, including secret auras.
-- Our ordinary root frame never depends on a container's secret dimensions.
local Auras = ns.Component:Extend("Auras")
local KINDS = { "buffs", "debuffs" }
local OWN_GROUPS = { buffs = { "buffs" }, debuffs = { "debuffs" } }
Auras.POSITIONS = {
	{ "top", "Top" }, { "bottom", "Bottom" },
	{ "left", "Left" }, { "right", "Right" },
}

Auras.ALIGNMENTS = {
	{ "start", "Left / top" }, { "center", "Centre" }, { "end", "Right / bottom" },
}

Auras.GROWTH = {
	{ "forward", "Right / down" }, { "reverse", "Left / up" },
}

Auras.DURATION_POSITIONS = AuraIcon.DURATION_POSITIONS

Auras.SHARED_SIDE = {
	{ "combined", "Combined" }, { "stacked", "Stacked" },
}

Auras.STACK_FIRST = {
	{ "buffs", "Buffs" }, { "debuffs", "Debuffs" },
}

Auras.MY_HEALS, Auras.EXTERNALS, Auras.RAID_BUFFS = "MY_HEALS", "EXTERNALS", "RAID_BUFFS"

Auras.BUFF_FILTERS = {
	{ "HELPFUL", "All buffs" }, { "HELPFUL|PLAYER", "Cast by me" }, { "HELPFUL|RAID", "Raid buffs" },
	{ Auras.MY_HEALS, "My heals & shields" },
	{ Auras.EXTERNALS, "Externals & defensives (anyone's, all ranks)" },
	{ Auras.RAID_BUFFS, "Raid buffs of every class (all ranks)" },
	{ "HELPFUL|PLAYER|RAID_IN_COMBAT", "My raid-flagged buffs (not all ranks, no shields)" },
	{ "HELPFUL|BIG_DEFENSIVE", "Big defensives" }, { "HELPFUL|EXTERNAL_DEFENSIVE", "External defensives" },
	{ "HELPFUL|IMPORTANT", "Important" },
}

Auras.DEBUFF_FILTERS = {
	{ "HARMFUL", "All debuffs" }, { "HARMFUL|PLAYER", "Cast by me" }, { "HARMFUL|RAID", "Dispellable by me" },
	{ "HARMFUL|CROWD_CONTROL", "Crowd control" },
}

-- Plain sample flags named after native filter components.
Auras.SAMPLE_FILTER_FLAGS = {
	RAID = "isRaid", RAID_IN_COMBAT = "isRaidInCombat", CROWD_CONTROL = "isCrowdControl",
	BIG_DEFENSIVE = "isBigDefensive", EXTERNAL_DEFENSIVE = "isExternalDefensive", IMPORTANT = "isImportant",
}

local CLASSIFIED_FILTERS = { BIG_DEFENSIVE = true, EXTERNAL_DEFENSIVE = true, IMPORTANT = true }
local ALL_FILTERS = { buffs = "HELPFUL", debuffs = "HARMFUL" }
local CATALOG_FILTERS = {}
for name, set in pairs(ns.BuffSpells.SETS) do
	CATALOG_FILTERS[name] = { filter = set.filter, spellIDs = function() return ns.BuffSpells.SetIDs(name) end }
end

function Auras.IncludeSpellIDs(filter)
	local catalog = CATALOG_FILTERS[filter]
	return catalog and catalog.spellIDs() or nil
end

function Auras.FilterSupported(filter)
	if ns.Caps.auraClassification then return true end
	for component in filter:gmatch("[^|]+") do
		if CLASSIFIED_FILTERS[component] then return false end
	end
	return true
end

function Auras.GroupFilter(kind, filter)
	if CATALOG_FILTERS[filter] then return CATALOG_FILTERS[filter].filter end
	return Auras.FilterSupported(filter) and filter or ALL_FILTERS[kind]
end

local function SupportedFilters(filters)
	return function()
		local out = {}
		for _, entry in ipairs(filters) do
			if Auras.FilterSupported(entry[1]) then out[#out + 1] = entry end
		end
		return out
	end
end

-- Where the client applies spell lists (CanApplyIdentityCandidateFilters in
-- Blizzard_AuraContainerUtil.lua).
Auras.SPELL_LIST_HINTS = {
	buffs = "Works on you, your group and friendly units. On enemies the game ignores Hide, and Show only leaves the row empty.",
	debuffs = "Works on enemies. On you and friendly units the game ignores Hide for most debuffs, and Show only leaves them out.",
}

local function GroupSchema(kind, filters, size, position)
	return {
		{ key = "enabled", type = "toggle", label = "Show " .. kind, default = true },
		{ key = "filter", type = "select", label = "Which", values = SupportedFilters(filters), default = filters[1][1] },
		{ key = "hideSpells", type = "spells", label = "Hide these spells", default = "",
			tooltip = "Type a spell name or ID, or drop a spell here. Every rank is hidden. Outside combat, Shift + left-click on an icon beside a unit frame adds its spell, while Show tooltips is on. /uf unhide takes the last one back." },
		{ key = "showSpells", type = "spells", label = "Show only these spells", default = "", hint = Auras.SPELL_LIST_HINTS[kind],
			tooltip = "Type a spell name or ID, or drop a spell here. With any spell listed, the row shows only those of the auras chosen under Which, in every rank." },
		{ key = "max", type = "range", label = "Maximum shown", min = 1, max = 40, step = 1, default = 16 },
		{ key = "maxDuration", type = "range", label = "Maximum total duration", min = 0, max = 7200, step = 1, default = 0,
			tooltip = "0 = unrestricted. A limit excludes permanent effects and compares total duration, not time left." },
		{ key = "sort", type = "select", label = "Order", default = "expiration", values = {
			{ "expiration", "Time left" }, { "default", "Native priority" }, { "unitDebuff", "Raid debuff priority" },
		} },
		{ key = "swipe", type = "select", label = "Cooldown swipe", default = "normal", values = {
			{ "normal", "Progressing" }, { "reverse", "Decreasing" }, { "none", "None" },
		} },
		{ key = "showSwipeEdge", type = "toggle", label = "Show swipe edge", default = true,
			tooltip = "Show the spinning line along the cooldown swipe. Hidden when Cooldown swipe is None." },
		{ key = "size", type = "range", label = "Icon size", min = 10, max = 64, step = 1, default = size,
			tooltip = "With a separate icon height, this sets the icon width." },
		{ key = "separateHeight", type = "toggle", label = "Separate icon height", default = false,
			tooltip = "Enable to set the icon height on its own. The artwork fills the icon and is cropped to its shape.",
			onSet = function(config, value, before)
				if value and not before.separateHeight and config.height == nil then config.height = before.size end
			end },
		{ key = "height", type = "range", label = "Icon height", min = 6, max = 64, step = 1, default = size,
			hidden = function(cfg) return not cfg.separateHeight end },
		{ key = "position", type = "select", label = "Side", values = Auras.POSITIONS, default = position },
		{ key = "alignment", type = "select", label = "Alignment", values = Auras.ALIGNMENTS, default = "start",
			tooltip = "Align the whole aura block along the selected side. Centre aligns the block, including wrapped rows." },
		{ key = "growth", type = "select", label = "Grow direction", values = Auras.GROWTH, default = "forward",
			tooltip = "Top/bottom: icons flow horizontally. Left/right: icons flow vertically. New rows or columns grow away from the frame." },
		{ key = "gap", type = "range", label = "Gap to the frame", min = 0, max = 30, step = 1, default = 2 },
		{ key = "offsetX", type = "range", label = "Offset X", min = -200, max = 200, step = 1, default = 0 },
		{ key = "offsetY", type = "range", label = "Offset Y", min = -200, max = 200, step = 1, default = 0 },
		{ key = "lineSize", type = "range", label = "Row / column length", min = 0, max = 600, step = 1, default = 0,
			tooltip = "0 follows the frame width (top/bottom) or height (left/right). Stack buffs and debuffs placed on the same side, or separate them with offsets." },
	}
end

-- The shared artwork options sit between the spacing and the two groups.
local ownSchema = ns.Schema.Insert({
	{ key = "enabled", type = "toggle", label = "Enabled", default = true },
	{ key = "tooltips", type = "toggle", label = "Show tooltips", default = true,
		tooltip = "Turn off to skip mouse input on this frame's aura icons, which saves work with many icons. Right-click still cancels your own buffs." },
	{ key = "spacing", type = "range", label = "Icon spacing", min = 0, max = 10, step = 1, default = 2 },
	{ key = "sharedSide", type = "select", label = "Buffs and debuffs on one side", values = Auras.SHARED_SIDE, default = "combined",
		hidden = function(cfg) return cfg.buffs.position ~= cfg.debuffs.position end,
		tooltip = "Combined flows both blocks together as one, placed by the block closest to the frame. Stacked moves the outer block past the full capacity of the inner one (its maximum shown), so they never overlap." },
	{ key = "stackFirst", type = "select", label = "Closest to the frame", values = Auras.STACK_FIRST, default = "buffs",
		hidden = function(cfg) return cfg.buffs.position ~= cfg.debuffs.position end,
		tooltip = "Combined: the block leading the shared rows, whose side settings place both. Stacked: the block nearest the frame." },
	{ key = "buffs", type = "group", label = "Buffs", schema = GroupSchema("buffs", Auras.BUFF_FILTERS, 20, "top") },
	{ key = "debuffs", type = "group", label = "Debuffs", schema = GroupSchema("debuffs", Auras.DEBUFF_FILTERS, 26, "bottom") },
}, "spacing", ns.Util.Copy(AuraIcon.schema))

-- Without theme inheritance, for displays deriving their own options (AuraBar).
Auras.ownSchema = ownSchema

-- Everything but the on/off switch and tooltips is also edited globally:
-- the theme's "auras" group (started by AuraIcon) gains the two groups and
-- the layout options, and every frame inherits them unless it sets its own
-- value.
local LAYOUT_KEYS = { spacing = true, sharedSide = true, stackFirst = true }
local inheriting, themeSchema = ns.Schema.Inheriting(ns.Schema.Without(ownSchema, { enabled = true, tooltips = true }), "auras.")
Auras.schema = ns.Schema.Concat({ ownSchema[1], ownSchema[2] }, inheriting)
local themeGroup = ns.Schema.Find(ns.Theme.schema, "auras")
themeGroup.schema = ns.Schema.Concat(ns.Schema.Without(themeSchema, LAYOUT_KEYS),
	ns.Schema.Without(themeSchema, { buffs = true, debuffs = true }), themeGroup.schema)

function Auras:OnCreate(parent)
	self.frame = CreateFrame("Frame", nil, parent)
	self.frame:SetAllPoints(parent)
	self.containers, self.groups = {}, {}
end

-- Adding a native aura group builds a batch of ten buttons at once (each
-- with its artwork and dispel tint), whatever its maximum. Groups are made
-- the first time their unit has a matching aura, so empty grid cells and
-- frames without auras cost nothing. The buttons are styled as the engine
-- makes them (initializeFrame): in combat that is the only moment addon
-- code may touch them, so an aura first seen in combat is styled too.
-- Frames cannot be destroyed: once made, containers and groups stay.
-- Parts with lazy = false make every group when first enabled.
Auras.lazy = true

-- The container for `containerKind`, made on first use.
function Auras:Container(containerKind)
	local container = self.containers[containerKind]
	if not container then
		container = CreateFrame("AuraContainer", nil, self:GetContainerParent(containerKind), "CustomAuraContainerTemplate")
		self.containers[containerKind] = container
		self.groups[containerKind] = {}
		if self.unit then container:SetUnit(self.unit) end
	end
	return container
end

function Auras:HasGroup(containerKind, kind)
	local groups = self.groups[containerKind]
	return groups ~= nil and groups[kind] ~= nil
end

-- Adds group `kind` to `containerKind`'s container. True when added now.
function Auras:AddGroup(containerKind, kind)
	if self:HasGroup(containerKind, kind) then return false end
	ns.Perf:Begin("aura containers")
	local container = self:Container(containerKind)
	local groups = self.groups[containerKind]
	groups[kind] = true
	groups[#groups + 1] = kind
	container:AddAuraGroup(kind, kind == "buffs" and "HELPFUL" or "HARMFUL", {
		maxFrameCount = 16,
		sortMethod = AuraContainerSortMethod.ExpirationOnly,
		sortDirection = AuraContainerSortDirection.Normal,
		initializeFrame = function(button)
			ns.Perf:Begin("aura button init")
			self:InitButton(button, kind)
			ns.Perf:End("aura button init")
		end,
	})
	ns.Perf:End("aura containers")
	return true
end

-- Every group at once: both containers with their own group, and the
-- combined group when the sides share. True when any was added now.
function Auras:CreateContainers()
	local created = false
	for _, kind in ipairs(KINDS) do
		created = self:AddGroup(kind, kind) or created
	end
	if self:CombinedFirstKind() then created = self:AddGroup("buffs", "debuffs") or created end
	return created
end

-- While auras are secret (in combat) the client answers no aura question of an
-- addon: it raises an error.
local function AurasSecret()
	return C_Secrets.ShouldAurasBeSecret()
end

-- Whether `unit` has an aura `filter` accepts. Where the client does not say,
-- it counts as one: the group is made. pcall: a single unit can be closed to
-- addons while auras as a whole are not secret.
local function HasAura(unit, filter)
	if AurasSecret() then return true end
	local readable, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, 1, filter)
	return not readable or issecretvalue(aura) or aura ~= nil
end

-- The groups the live display needs and lacks: (host container, kind) pairs.
function Auras:MissingGroups()
	local missing = {}
	local cfg = self.resolved
	if not (self.enabled and cfg and self.unit) or self.previewData then return missing end
	for _, kind in ipairs(KINDS) do
		local host = self:GroupHost(kind)
		if cfg[kind].enabled and not self:HasGroup(host, kind) then missing[#missing + 1] = { host, kind } end
	end
	return missing
end

-- Parts waiting for a group, by unit: UNIT_AURA probes them again.
local watching = {}

-- While auras are secret every aura event makes its part's groups, so the start
-- of a raid fight would make those of all cells at once: a few per frame.
local GROWN_PER_FRAME = 2
local growing = {}
local grower = CreateFrame("Frame")
Auras.grower = grower
grower:Hide()
grower:SetScript("OnUpdate", function()
	for _ = 1, GROWN_PER_FRAME do
		local auras = table.remove(growing, 1)
		if not auras then break end
		growing[auras] = nil
		-- It may have found its groups or lost its unit since.
		if auras.watchedUnit then auras:Grow() end
	end
	if #growing == 0 then grower:Hide() end
end)

local function GrowSoon(auras)
	if growing[auras] then return end
	growing[auras] = true
	growing[#growing + 1] = auras
	grower:Show()
end

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, _, unit)
	local parts = watching[unit]
	if not parts then return end
	local secret = AurasSecret()
	for auras in pairs(parts) do
		if secret then GrowSoon(auras) else auras:Grow() end
	end
end)

local function Unwatch(auras)
	local unit = auras.watchedUnit
	if not unit then return end
	auras.watchedUnit = nil
	watching[unit][auras] = nil
	if next(watching[unit]) then return end
	watching[unit] = nil
	if not next(watching) then watcher:UnregisterEvent("UNIT_AURA") end
end

local function Watch(auras, unit)
	if auras.watchedUnit == unit then return end
	Unwatch(auras)
	if not unit then return end
	if not next(watching) then watcher:RegisterEvent("UNIT_AURA") end
	watching[unit] = watching[unit] or {}
	watching[unit][auras] = true
	auras.watchedUnit = unit
end

-- Makes the groups this part needs now: all of them (lazy = false), or
-- those whose unit has a matching aura. Containers (without buttons) are
-- made once the part has a unit, outside combat only; a unit first given in
-- combat waits for its end. True when anything was made now.
function Auras:Prepare()
	if not self.lazy then return self:CreateContainers() end
	local created, waiting = false, false
	for _, entry in ipairs(self:MissingGroups()) do
		local host, kind = entry[1], entry[2]
		if not self.containers[host] then
			if InCombatLockdown() then
				ns.AfterCombat:Queue("create", self, Auras.Grow)
			else
				self:Container(host)
				created = true
			end
		end
		if self.containers[host] then
			if HasAura(self.unit, Auras.GroupFilter(kind, self.resolved[kind].filter)) then
				created = self:AddGroup(host, kind) or created
			else
				waiting = true
			end
		end
	end
	Watch(self, waiting and self.unit or nil)
	return created
end

-- Adds the groups the unit's auras now need and configures them. Eager
-- parts build only when enabled or applied.
function Auras:Grow()
	if self.lazy and self:Prepare() then
		self:OnApply(self.resolved)
		self:SetEnabled(self.enabled)
	end
end

-- Makes the empty containers ahead of a unit. A cell that first gets a member
-- in combat can then still make its groups: only containers need calm, and
-- without groups they hold no buttons and listen to nothing.
function Auras:PrepareContainers()
	if not (self.enabled and self.resolved) or self.previewData then return end
	for _, kind in ipairs(KINDS) do
		if self.resolved[kind].enabled then self:Container(self:GroupHost(kind)) end
	end
end

function Auras:ContainerGroups(containerKind)
	return self.groups[containerKind] or {}
end

function Auras:GetContainerParent(kind)
	return self.frame
end

function Auras:GetArtworkConfig()
	return self.resolved
end

function Auras:GetSampleLimit(kind)
	return self.resolved[kind].max
end

-- Blocks retain their supplied fixture order. Other presentations may define
-- a plain-data ordering policy without touching live native selection.
function Auras:GetSampleOrder(kind)
	return self.previewData[kind] or {}
end

function Auras:DrawSample(button, aura)
	AuraIcon.DrawSample(button, aura, self.dispelColors)
end

function Auras:HideSample(button)
	button:Hide()
end

function Auras:InitButton(button, kind, preview)
	AuraIcon.Create(button, kind, preview, { harmful = kind == "debuffs",
		cancelBuffs = self.spec.cancelBuffs, clickThrough = self.spec.clickThrough, metricsRegion = self.frame })
	if self.resolved then
		ns.Perf:Begin("aura button style")
		self:StyleButton(button)
		button.ufStyleToken = self.styleToken
		ns.Perf:End("aura button style")
	end
end

-- Restyling every owned button dominates an apply (containers keep their
-- buttons, ~20 each, with or without auras), and most applies change
-- nothing about them. Buttons remember the token they were styled with; it
-- changes with anything their style reads: resolved settings, dispel
-- colours, and the font and border artwork those name (media can register
-- late).
local function StyleToken(auras, previous)
	local art = auras:GetArtworkConfig()
	local token = { resolved = auras.resolved, dispelColors = auras.dispelColors,
		font = ns.Media:Fetch("font", art.font), border = ns.Components.Backdrop.Info(art.border) }
	if previous and previous.dispelColors == token.dispelColors and previous.font == token.font
		and previous.border == token.border
		-- Shared settings (Schema.Shared) are compared once per refresh.
		and ns.Schema.Memo(ns.Util.Equals, previous.resolved, token.resolved) then
		return previous
	end
	return token
end

-- Before containers are created: their new buttons take this token, so the
-- following restyle skips them.
function Auras:UpdateStyleToken()
	self.styleToken = StyleToken(self, self.styleToken)
end

-- A group's configured icon width and height; square without a separate height.
function Auras.IconSize(group)
	return group.size, group.separateHeight and group.height or group.size
end

function Auras:StyleButton(button)
	ns.Perf:Count("auraButtonStyle")
	local group = self.resolved[button.ufKind]
	local width, height = Auras.IconSize(group)
	AuraIcon.Apply(button, self:GetArtworkConfig(), width, height, self.dispelColors, group.swipe, group.showSwipeEdge)
	AuraIcon.ApplyMouse(button, self.resolved.tooltips ~= false)
end

-- The only spells a group shows, as a set of IDs: its catalogue filter's, its
-- show list's, or those in both. nil = any spell.
local function ShownSpellIDs(group)
	local catalog, listed = Auras.IncludeSpellIDs(group.filter), ns.AuraSpells.Expand(group.showSpells)
	if not (catalog and listed) then return catalog or listed end
	local both = {}
	for id in pairs(listed) do both[id] = catalog[id] end
	return both
end

-- A group's native candidate filters (nil = none). Any ID set makes the
-- container rebuild on UNIT_FLAGS and UNIT_FACTION: an empty list sets none.
function Auras.CandidateFilters(group)
	local include, exclude = ShownSpellIDs(group), ns.AuraSpells.Expand(group.hideSpells)
	if group.maxDuration <= 0 and not include and not exclude then return nil end
	return { maxDuration = group.maxDuration > 0 and group.maxDuration or nil, includeSpellIDs = include, excludeSpellIDs = exclude }
end

-- Native setters that do engine work even for unchanged values: candidate
-- filters re-register events and rebuild every aura; sort and group layout
-- request reassignment/relayout. Repeats are skipped per container and group.
-- (Enabled, filter string, maximum count and flow layout compare natively.)
local appliedGroups = setmetatable({}, { __mode = "k" })
local function Applied(container, kind)
	local groups = appliedGroups[container]
	if not groups then
		groups = {}
		appliedGroups[container] = groups
	end
	local applied = groups[kind]
	if not applied then
		applied = {}
		groups[kind] = applied
	end
	return applied
end

function Auras.ApplyGroupCandidates(container, kind, group)
	local applied, candidates = Applied(container, kind), Auras.CandidateFilters(group)
	if applied.hasCandidates and ns.Util.Equals(applied.candidates, candidates) then return end
	applied.hasCandidates, applied.candidates = true, candidates
	container:SetAuraGroupCandidateFilters(kind, candidates)
end

function Auras.ApplyGroupSort(container, kind, method, direction)
	local applied = Applied(container, kind)
	if applied.sortMethod == method and applied.sortDirection == direction then return end
	applied.sortMethod, applied.sortDirection = method, direction
	container:SetAuraGroupSortMethod(kind, method, direction)
end

function Auras.ApplyGroupLayout(container, kind, width, height, spacing, lineSpacing, layoutIndex)
	local applied = Applied(container, kind)
	if applied.width == width and applied.height == height and applied.spacing == spacing
		and applied.lineSpacing == lineSpacing and applied.layoutIndex == layoutIndex then return end
	applied.width, applied.height, applied.spacing, applied.lineSpacing = width, height, spacing, lineSpacing
	applied.layoutIndex = layoutIndex
	container:SetAuraGroupLayout(kind, {
		elementWidth = width, elementHeight = height, elementSpacing = spacing, lineSpacing = lineSpacing,
		layoutIndex = layoutIndex,
	})
end

function Auras:OnApply(cfg)
	local Perf = ns.Perf
	Perf:Begin("aura groups")
	self.dispelColors = AuraIcon.DispelColors(cfg, self.dispelColors)
	self:UpdateStyleToken()
	if cfg.enabled then self:Prepare() end
	for _, containerKind in ipairs(KINDS) do
		local container = self.containers[containerKind]
		for _, kind in ipairs(self:ContainerGroups(containerKind)) do
			local group = cfg[kind]
			container:SetAuraGroupEnabled(kind, group.enabled and self:GroupHost(kind) == containerKind)
			container:SetAuraGroupFilterString(kind, Auras.GroupFilter(kind, group.filter))
			container:SetAuraGroupMaxFrameCount(kind, group.max)
			Auras.ApplyGroupCandidates(container, kind, group)
			local sort = group.sort == "default" and AuraContainerSortMethod.Default
				or group.sort == "unitDebuff" and AuraContainerSortMethod.UnitFrameDebuff or AuraContainerSortMethod.ExpirationOnly
			Auras.ApplyGroupSort(container, kind, sort, AuraContainerSortDirection.Normal)
		end
	end
	Perf:End("aura groups")
	Perf:Begin("aura layout")
	self:Layout()
	Perf:End("aura layout")
	Perf:Begin("aura restyle")
	self:RestyleButtons()
	Perf:End("aura restyle")
end

local function VerticalSide(group)
	return group.position == "left" or group.position == "right"
end

function Auras:LineLength(group)
	local vertical = VerticalSide(group)
	local length = group.lineSize > 0 and group.lineSize or vertical and self.hostHeight or self.hostWidth
	local width, height = Auras.IconSize(group)
	return math.max(length, vertical and height + AuraIcon.TextRoom(self:GetArtworkConfig()) or width)
end

local function OtherKind(kind)
	return kind == "buffs" and "debuffs" or "buffs"
end

function Auras:SharedSideMode()
	local cfg = self.resolved
	if not cfg.sharedSide or not (cfg.buffs.enabled and cfg.debuffs.enabled)
		or cfg.buffs.position ~= cfg.debuffs.position then return nil end
	return cfg.sharedSide
end

-- The kind placed past the other on a shared, stacked side (nil = none).
function Auras:StackedOuterKind()
	if self:SharedSideMode() ~= "stacked" then return nil end
	return OtherKind(self.resolved.stackFirst)
end

function Auras:CombinedFirstKind()
	if self:SharedSideMode() ~= "combined" then return nil end
	return self.resolved.stackFirst
end

function Auras:GroupHost(kind)
	return self:CombinedFirstKind() and "buffs" or kind
end

function Auras:FlowKinds(containerKind)
	local firstKind = self:CombinedFirstKind()
	if not firstKind then return OWN_GROUPS[containerKind] end
	return { firstKind, OtherKind(firstKind) }
end

-- Distance from the frame past the inner block, from plain configuration:
-- its full capacity, since the native container's size may be secret.
function Auras:StackDepth(group)
	local vertical = VerticalSide(group)
	local textRoom = AuraIcon.TextRoom(self:GetArtworkConfig())
	local spacing = self.resolved.spacing
	local width, height = Auras.IconSize(group)
	local along = vertical and height + textRoom or width
	local across = vertical and width or height + textRoom
	local perLine = math.max(1, math.floor((self:LineLength(group) + spacing) / (along + spacing)))
	local lines = math.ceil(group.max / perLine)
	local side = group.position
	local outward = side == "top" and group.offsetY or side == "bottom" and -group.offsetY
		or side == "right" and group.offsetX or -group.offsetX
	return group.gap + outward + lines * across + (lines - 1) * spacing
end

-- How far the rows a container flows reach from the frame: its sample icons
-- broken into lines as the flow layout does, from plain configuration.
function Auras:FlowDepth(kind, group)
	local spacing = self.resolved.spacing
	local textRoom = AuraIcon.TextRoom(self:GetArtworkConfig())
	local length = self:LineLength(group)
	local lines, total, lineWidth, lineHeight = 0, 0, 0, 0
	for _, flowKind in ipairs(self:FlowKinds(kind)) do
		local width, height = Auras.IconSize(self.resolved[flowKind])
		for _ = 1, #self.previewContainers[flowKind].ufElements do
			if lineWidth > 0 and lineWidth + spacing + width > length then
				lines, total, lineWidth, lineHeight = lines + 1, total + lineHeight, 0, 0
			end
			lineWidth = lineWidth + (lineWidth > 0 and spacing or 0) + width
			lineHeight = math.max(lineHeight, height + textRoom)
		end
	end
	if lineWidth > 0 then lines, total = lines + 1, total + lineHeight end
	if lines == 0 then return 0 end
	local gap = group.gap + (group.position == "top" and group.offsetY or -group.offsetY)
	if kind == self:StackedOuterKind() then gap = gap + self:StackDepth(self.resolved[OtherKind(kind)]) end
	if group.position == "bottom" then gap = gap + (self.bottomClearance or 0) end
	return gap + total + (lines - 1) * spacing
end

-- How far the sample auras reach past the frame's top or bottom edge
-- (`side`), never measured from a container.
function Auras:SampleDepth(side)
	if not (self.enabled and self.previewData) then return 0 end
	local depth = 0
	for _, kind in ipairs(KINDS) do
		local group = self.resolved[self:CombinedFirstKind() or kind]
		if self.resolved[kind].enabled and self:GroupHost(kind) == kind and group.position == side then
			depth = math.max(depth, self:FlowDepth(kind, group))
		end
	end
	return depth
end

-- Room the host keeps under its bottom edge (a castbar or totems below the frame):
-- groups on the bottom side start under it from the next Layout.
function Auras:SetBottomClearance(clearance)
	self.bottomClearance = clearance
end

-- Only the container's anchor refers to our ordinary host. We never read
-- secret sizes, install OnSizeChanged on it, or anchor another frame to it.
function Auras:Layout(width, height)
	self.hostWidth = width or self.hostWidth or self.frame:GetParent():GetWidth()
	self.hostHeight = height or self.hostHeight or self.frame:GetParent():GetHeight()
	local outerKind = self:StackedOuterKind()
	local firstKind = self:CombinedFirstKind()
	for _, containerKind in ipairs(KINDS) do
		for _, kind in ipairs(self:ContainerGroups(containerKind)) do
			local width, height = Auras.IconSize(self.resolved[kind])
			Auras.ApplyGroupLayout(self.containers[containerKind], kind, width,
				height + AuraIcon.TextRoom(self:GetArtworkConfig()), self.resolved.spacing, self.resolved.spacing,
				firstKind and kind ~= firstKind and 2 or 1)
		end
	end
	for _, kind in ipairs(KINDS) do
		local container = self.previewData and self.previewContainers[kind] or self.containers[kind]
		if container and self:GroupHost(kind) == kind then self:PlaceContainer(container, kind, outerKind, firstKind) end
	end
end

-- Where a container sits and how its icons flow, from plain configuration:
-- its `point` at the host's `framePoint` plus x, y; icons start in the
-- `anchor` corner and break into lines of `length`.
function Auras:Placement(kind, outerKind, firstKind)
	local group = self.resolved[firstKind or kind]
	local side = group.position
	local vertical = VerticalSide(group)
	local gap = group.gap
	if kind == outerKind then gap = gap + self:StackDepth(self.resolved[OtherKind(kind)]) end
	if side == "bottom" then gap = gap + (self.bottomClearance or 0) end
	local reverse = group.growth == "reverse"
	local align = group.alignment
	local x, y = group.offsetX, group.offsetY
	local point, framePoint, horizontal, upward
	if vertical then
		local edge = align == "center" and "" or align == "end" and "BOTTOM" or "TOP"
		point = edge .. (side == "left" and "RIGHT" or "LEFT")
		framePoint = edge .. side:upper()
		x = x + (side == "left" and -gap or gap)
		horizontal, upward = side == "right", reverse
	else
		local edge = align == "center" and "" or align == "end" and "RIGHT" or "LEFT"
		point = (side == "top" and "BOTTOM" or "TOP") .. edge
		framePoint = side:upper() .. edge
		y = y + (side == "top" and gap or -gap)
		horizontal, upward = not reverse, side == "top"
	end
	return {
		point = point, framePoint = framePoint, x = x, y = y, length = self:LineLength(group),
		axis = vertical and AnchorUtil.FlowLayoutAxis.Vertical or AnchorUtil.FlowLayoutAxis.Horizontal,
		anchor = (upward and "BOTTOM" or "TOP") .. (horizontal and "LEFT" or "RIGHT"),
		directionX = horizontal and AnchorUtil.FlowDirection.Right or AnchorUtil.FlowDirection.Left,
		directionY = upward and AnchorUtil.FlowDirection.Up or AnchorUtil.FlowDirection.Down,
	}
end

function Auras.ConfigureFlow(flow, placement)
	flow:SetLayoutAxis(placement.axis)
	flow:SetAnchorPoint(placement.anchor)
	flow:SetGrowthDirection(placement.directionX, placement.directionY)
	flow:SetMaximumLineSize(placement.length)
end

function Auras:PlaceContainer(container, kind, outerKind, firstKind)
	local placement = self:Placement(kind, outerKind, firstKind)
	container:ClearAllPoints()
	container:SetPoint(placement.point, self.frame:GetParent(), placement.framePoint, placement.x, placement.y)
	if self.previewData then
		local flow = container.ufFlow
		Auras.ConfigureFlow(flow, placement)
		local groups = {}
		for index, flowKind in ipairs(self:FlowKinds(kind)) do
			groups[index] = { elements = self.previewContainers[flowKind].ufElements,
				elementSpacing = self.resolved.spacing, lineSpacing = self.resolved.spacing }
		end
		flow:Apply(container, groups)
	else
		container:SetFlowLayoutAxis(placement.axis)
		container:SetFlowLayoutAnchorPoint(placement.anchor)
		container:SetFlowLayoutGrowthDirection(placement.directionX, placement.directionY)
		container:SetFlowLayoutMaximumLineSize(placement.length)
	end
end

-- Access to existing buttons (including enumeration) may be denied while
-- aura data is secret. Reapply at the next combat end in that case.
local function Restyle(auras)
	for _, containerKind in ipairs(KINDS) do
		local container = auras.containers[containerKind]
		for _, kind in ipairs(auras:ContainerGroups(containerKind)) do
			for index = 1, container:GetAuraGroupFrameCount(kind) do
				local button = container:GetAuraGroupFrame(kind, index)
				if button.ufStyleToken ~= auras.styleToken then
					auras:StyleButton(button)
					button.ufStyleToken = auras.styleToken
				end
			end
		end
	end
end

function Auras:RestyleButtons()
	if self.previewData then
		ns.AfterCombat:Cancel(self, "restyle")
		for _, kind in ipairs(KINDS) do
			for _, button in ipairs(self.previewContainers[kind].ufButtons) do
				self:StyleButton(button)
			end
		end
		self:RenderSamples()
		return
	end
	if InCombatLockdown() then
		ns.AfterCombat:Queue("restyle", self, Auras.RestyleButtons)
		return
	end
	local ok, reason = pcall(Restyle, self)
	if not ok then
		if not ns.AfterCombat:IsQueued(self, "restyle") then ns.Logs:Error("Auras restyle deferred", reason) end
		ns.AfterCombat:Queue("restyle", self, Auras.RestyleButtons)
	else
		ns.AfterCombat:Cancel(self, "restyle")
	end
end

function Auras:SetEnabled(enabled)
	self.enabled = enabled and true or false
	-- Enabled without enabled settings (an owner's override): configure the
	-- groups created now as an apply would have.
	if self.enabled and self:Prepare() then self:OnApply(self.resolved) end
	if not self.enabled then
		Watch(self, nil)
		ns.AfterCombat:Cancel(self, "create")
	end
	self.frame:SetShown(self.enabled)
	for _, kind in ipairs(KINDS) do
		local enabledGroup = self.enabled and self.resolved[kind].enabled
		if self.containers[kind] then
			local live = enabledGroup and self:GroupHost(kind) == kind and not self.previewData
			self.containers[kind]:SetShown(live)
			self.containers[kind]:SetEnabled(live)
		end
		if self.previewContainers then
			self.previewContainers[kind]:SetShown(enabledGroup and self.previewData ~= nil)
		end
	end
end

function Auras:OnRelease()
	-- Disabling clears auras and unregisters dynamic events/private callbacks.
	-- SetUnit requires a string; nil is not a supported cleanup operation.
	self:SetEnabled(false)
end

function Auras:GetContainer(kind)
	return self.containers[kind]
end

function Auras:SetUnit(unit)
	if self.previewData then
		self.previewData = nil
		self:SetEnabled(self.enabled)
		self:Layout()
		self:RestyleButtons()
	end
	self.unit = unit
	for _, container in pairs(self.containers) do
		ns.AuraContainers.Follow(container, unit)
	end
	self:Grow()
end

-- Sample buttons are ordinary addon widgets: no restricted aura instances,
-- global data-provider changes, or writes to engine-owned display elements.
-- Their visuals and Blizzard flow layout use the same settings as live auras.
function Auras:ShowSample(values)
	if not self.previewContainers then
		self.previewContainers = {}
		for _, kind in ipairs(KINDS) do
			local container = CreateFrame("Frame", nil, self:GetContainerParent(kind))
			container.ufFlow = AnchorUtil.CreateFlowLayout()
			container.ufButtons, container.ufElements = {}, {}
			self.previewContainers[kind] = container
		end
	end
	self.previewData = values
	ns.AfterCombat:Cancel(self, "restyle")
	self:SetEnabled(self.enabled)
	self:RenderSamples()
end

function Auras.MatchesSampleFilter(aura, filter, maxDuration, includeSpellIDs, excludeSpellIDs)
	if includeSpellIDs and not includeSpellIDs[aura.spellId] then return false end
	if excludeSpellIDs and excludeSpellIDs[aura.spellId] then return false end
	for component in filter:gmatch("[^|]+") do
		if component == "PLAYER" and aura.sourceUnit ~= "player" then return false end
		local flag = Auras.SAMPLE_FILTER_FLAGS[component]
		if flag and not aura[flag] then return false end
	end
	if maxDuration > 0 and ((aura.duration or 0) == 0 or aura.duration > maxDuration) then return false end
	return true
end

-- Shared artwork for flowing groups and companion fixed-slot samples.
function Auras:RenderSamples()
	self.renderingSamples = true
	for _, kind in ipairs(KINDS) do
		local container, cfg = self.previewContainers[kind], self.resolved[kind]
		local elements = {}
		if cfg.enabled then
			local filter, candidates = Auras.GroupFilter(kind, cfg.filter), Auras.CandidateFilters(cfg) or {}
			for _, aura in ipairs(self:GetSampleOrder(kind)) do
				if #elements >= self:GetSampleLimit(kind) then break end
				if Auras.MatchesSampleFilter(aura, filter, cfg.maxDuration, candidates.includeSpellIDs, candidates.excludeSpellIDs) then
					local index = #elements + 1
					local button = container.ufButtons[index]
					if not button then
						button = CreateFrame("Button", nil, container)
						self:InitButton(button, kind, true)
						container.ufButtons[index] = button
					end
					self:DrawSample(button, aura)
					button:Show()
					elements[index] = button
				end
			end
		end
		for index = #elements + 1, #container.ufButtons do self:HideSample(container.ufButtons[index]) end
		container.ufElements = elements
	end
	self:Layout()
	self.renderingSamples = nil
end
