local _, ns = ...
local Backdrop, Border, TextBar = ns.Components.Backdrop, ns.Components.Border, ns.Components.TextBar
local Castbar, Portrait, Auras = ns.Components.Castbar, ns.Components.Portrait, ns.Components.Auras
local RaidTarget, PvPFlag, Classification = ns.Components.RaidTarget, ns.Components.PvPFlag, ns.Components.Classification
local ReadyCheckIcon, PointBar = ns.Components.ReadyCheckIcon, ns.Components.PointBar
local RestingIcon, ExecuteIcon = ns.Components.RestingIcon, ns.Components.ExecuteIcon
local HappinessIcon, LowHealth = ns.Components.HappinessIcon, ns.Components.LowHealth
local CategoryAuras, Totems = ns.Components.CategoryAuras, ns.Components.Totems

--[[
A unit frame made of rows stacked top to bottom inside one bordered frame.
Each row is a TextBar (bar + left/centre/right text) with its own height and
on/off toggle; switched-off rows collapse and the frame shrinks.

Optional extras:
  portrait  a column left or right, spanning all or the first few visible rows
  castbar   placed as an extra row at the top or bottom, or over the health
            row (it covers the health bar only while casting)
  comboPoints  a row of points at the top, below the power bar or at the bottom
  auras     independently positioned buffs and debuffs on any side
  raidTarget  raid marker on a border, the centre or inside the portrait
  pvp       the unit's PvP flag, placed like the raid marker
  classification  elite, rare or boss marker, placed like the raid marker
  executeIcon  the player's execute ability while its hit would kill the
            unit (target), placed like the raid marker
  restingIcon  the player's resting zZz, placed like the raid marker
  happiness  the player's hunter pet's mood, placed like the raid marker
  readyCheckIcon  ready check mark, driven with the ready check tints
  categoryAuras  crowd control and defensive auras over the portrait or
            on an edge anchor
  totems    the player's active totems with their time left, on any side
  lowHealth  a glow, a tint and optionally a screen edge while the unit's
            health is below a limit

Edge icons (the raid marker, PvP flag, elite marker, resting zZz and
companions' status icons) share one
DecorationStack per frame, so icons on the same anchor stay grouped.

The component only builds and lays out the visuals. Feeding unit data is
done by the owner: oUF for live frames (Units/), fake values in the Workbench.

spec:
  frame     use this frame as the root (the oUF unit button); else one is created
  width     default width (of the rows area, including the border padding)
  borderDefaults  frame border option defaults, e.g. { enabled = false }
  rangeDefaults  out-of-range opacity option defaults, e.g. { enabled = true }
  hoverDefaults  mouseover highlight option defaults, e.g. { color = { 0.2, 0.8, 1, 0.35 } }
  resting  offer the resting border (player)
  threat    { defaults } to offer the threat glow: the player's threat on the
            unit as a soft halo in the threat stage colours (SetThreat)
  playerFrame  the frame always shows the player: its texts offer player-only
            sources (XP, resting)
  readyCheck  offer ready check bar tints
  lazyParts  create a part or row text the first time it is switched on, so
            many small frames (group cells) hold only what they show
  rows      array of {
              key, label,
              spec      TextBar spec (segments, colorInherit, formats, textDefaults)
              defaults  row option defaults, e.g. { height = 24, right = { size = 9 } }
              options   extra row options (schema entries), e.g. health colour mode
            }
  portrait, castbar, comboPoints, auras, auraBar, raidTarget, pvp, classification,
  executeIcon, restingIcon, happiness, readyCheckIcon, categoryAuras, totems, lowHealth
            { defaults, ... } to offer that part (see UnitFrame.PARTS;
            classification also offers the Elite & rare border, except on
            the player frame;
            auras also take cancelBuffs and clickThrough; auraBar takes
            collapsible: the row can lend its space to the health bar;
            comboPoints takes available = false: the player's class has none,
            so the row takes no space; totems with available = false offers
            the settings only, without a component;
            lowHealth takes screen: offer the red screen edge)

Access: GetRow(key) and GetPart(key) return a row's TextBar or a present
part's component; Rows() and Parts() iterate them with their resolved config.
With lazyParts, a part that was never switched on is not present.
GetReadyCheck() returns the ReadyCheck presenter when the spec offers one.
SetUnitState(state) shows the dead/ghost ("dead") or offline look (bars,
portrait, border, texts); nil restores the frame. SetThreat(status, percent)
tints the threat glow (either may be secret; nil off the threat list).
SetClassification(classification) colours the border gold or silver for
elite and rare units (a plain UnitClassification result; nil for none).
SetHovered(hovered) shows the mouseover highlight; owners call it from the
unit button's mouse scripts (Units.HookMouse).
]]
local UnitFrame = ns.Component:Extend("UnitFrame")

UnitFrame.CASTBAR_PLACEMENTS = {
	{ "top", "Extra row at the top" },
	{ "bottom", "Extra row at the bottom" },
	{ "health", "Over the health bar" },
	{ "portrait", "Replace portrait while casting" },
	{ "below", "Below the frame" },
}

-- Between the frame and a castbar placed below it.
UnitFrame.CASTBAR_GAP = 2

UnitFrame.POINT_BAR_POSITIONS = {
	{ "top", "Extra row at the top" },
	{ "power", "Below the power bar" },
	{ "bottom", "Extra row at the bottom" },
}

UnitFrame.SIDES = {
	{ "LEFT", "Left" },
	{ "RIGHT", "Right" },
}

UnitFrame.RANGE_MODES = {
	{ "group", "Group range" },
	{ "spell", "Spell range" },
}

-- Shared choices keep copied settings valid on units with fewer rows.
UnitFrame.PORTRAIT_ROW_SPANS = {
	{ 0, "All rows" },
	{ 1, "1 row" },
	{ 2, "2 rows" },
	{ 3, "3 rows" },
	{ 4, "4 rows" },
}

-- A component's schema with `extra` options after "enabled" (or at the
-- top), leaving out keys listed in `skip`.
local function GroupSchema(options, extra, skip)
	return ns.Schema.Without(ns.Schema.Insert(options, "enabled", extra), skip)
end

local function HeightOption(default, hidden)
	return { key = "height", type = "range", label = "Height", min = 2, max = 100, step = 1, default = default or 20,
		hidden = hidden }
end

--[[
Optional parts, declared once. A unit offers a part when its spec has the
key ({ defaults, ... }); the order is creation, apply, binding and frame-level
order. Every part is an owned child component, found with GetPart(key).
Adding a part here is enough for schema, lifecycle and iteration; its data
(oUF binding, samples, polled previews) is declared in Units/Drivers.lua.
  schema(partSpec)     the part's option group (beforeRows: listed above the rows)
  create(frame, ps, native)  builds the component (first, see
                       Component:NewChild); native: the frame uses native
                       layout (see IsNativeLayout). On a lazyParts frame it
                       runs when the part's `enabled` option is first on
  apply(part, cfg)     optional, after the part's config is applied
  stack                a StackIcon: joins the frame's DecorationStack
  omit(partSpec)       optional: true leaves the component out and keeps the
                       settings (a profile can be shared between classes)
]]
UnitFrame.PARTS = {
	{ key = "portrait", label = "Portrait", beforeRows = true,
		schema = function()
			return GroupSchema(Portrait.schema, {
				{ key = "position", type = "select", label = "Side", values = UnitFrame.SIDES, default = "LEFT" },
				{ key = "rowSpan", type = "select", label = "Rows to span", values = UnitFrame.PORTRAIT_ROW_SPANS, default = 0,
					tooltip = "Count visible rows from the top, including a castbar in its own row. Disabled rows are skipped. Rows below the portrait use the full width. All rows follows the whole frame." },
				{ key = "size", type = "range", label = "Width", min = 0, max = 200, step = 1, default = 0,
					tooltip = "0 = square, as wide as the rows the portrait spans are tall." },
				{ key = "gap", type = "range", label = "Gap to the bars", min = 0, max = 20, step = 1, default = 2 },
				{ key = "includeInWidth", type = "toggle", label = "Width includes portrait", default = true,
					tooltip = "Frame width covers bars and portrait together, so frames with the same width line up whatever their portrait size. Off: the portrait is added beside bars of that width." },
			})
		end,
		create = function(frame, partSpec, _, config)
			return Portrait:New(frame, config, { lazyBackends = partSpec.lazyBackends })
		end },
	{ key = "castbar", label = "Castbar",
		schema = function(partSpec)
			local function OverHealth(cfg)
				return cfg.placement == "health" or cfg.placement == "portrait"
			end
			local schema = ns.Schema.Override(Castbar.BuildSchema(partSpec), "portraitLayout", {
				hidden = function(cfg) return cfg.placement ~= "portrait" end,
			})
			return GroupSchema(schema, {
				{ key = "placement", type = "select", label = "Placement", values = UnitFrame.CASTBAR_PLACEMENTS,
					default = "bottom" },
				HeightOption(18, OverHealth),
			})
		end,
		create = function(frame, partSpec, native, config, schemaOwner)
			local castbar = Castbar:New(frame, config,
				{ nativeLayout = native, playerCast = partSpec.playerCast, schemaOwner = schemaOwner })
			castbar:Hide()
			return castbar
		end },
	{ key = "comboPoints", label = "Combo points",
		schema = function()
			local schema = ns.Schema.Override(PointBar.schema, "enabled", {
				tooltip = "Rogues and druids. Combo points are stored on your target: the target frame shows yours on it, and a player frame row shows those on your current target. For other classes the row takes no space.",
			})
			return GroupSchema(schema, {
				{ key = "position", type = "select", label = "Placement", values = UnitFrame.POINT_BAR_POSITIONS,
					default = "power" },
				HeightOption(8),
			})
		end,
		create = function(frame, partSpec) return PointBar:New(frame, {}, { available = partSpec.available }) end,
		-- A class without combo points neither shows nor binds the row.
		apply = function(points, cfg) points:SetEnabled(cfg.enabled and points.spec.available ~= false) end },
	{ key = "auras", label = "Buffs & debuffs",
		schema = function() return Auras.schema end,
		create = function(frame, partSpec, _, config)
			return Auras:New(frame, config, { cancelBuffs = partSpec.cancelBuffs, clickThrough = partSpec.clickThrough })
		end },
	{ key = "auraBar", label = "Buff & debuff icon row",
		schema = function(partSpec) return ns.Components.AuraBar.BuildSchema(partSpec) end,
		create = function(frame, partSpec, _, config, schemaOwner)
			return ns.Components.AuraBar:New(frame, config,
				{ clickThrough = true, collapsible = partSpec.collapsible, schemaOwner = schemaOwner })
		end },
	{ key = "totems", label = "Totems",
		schema = function() return Totems.schema end,
		omit = function(partSpec) return partSpec.available == false end,
		create = function(frame, _, _, config) return Totems:New(frame, config) end },
	{ key = "raidTarget", label = "Raid target icon", stack = true,
		schema = function() return RaidTarget.schema end,
		create = function(frame, _, native, config) return RaidTarget:New(frame, config, { nativeLayout = native }) end },
	{ key = "pvp", label = "PvP flag icon", stack = true,
		schema = function() return PvPFlag.schema end,
		create = function(frame, _, native, config) return PvPFlag:New(frame, config, { nativeLayout = native }) end },
	{ key = "classification", label = "Elite / rare icon", stack = true,
		schema = function() return Classification.schema end,
		create = function(frame, _, native, config) return Classification:New(frame, config, { nativeLayout = native }) end },
	{ key = "executeIcon", label = "Execute icon", stack = true,
		schema = function() return ExecuteIcon.schema end,
		create = function(frame, _, native, config) return ExecuteIcon:New(frame, config, { nativeLayout = native }) end },
	{ key = "restingIcon", label = "Resting icon", stack = true,
		schema = function() return RestingIcon.schema end,
		create = function(frame, _, native, config) return RestingIcon:New(frame, config, { nativeLayout = native }) end },
	{ key = "happiness", label = "Pet mood icon", stack = true,
		schema = function() return HappinessIcon.schema end,
		create = function(frame, _, native, config) return HappinessIcon:New(frame, config, { nativeLayout = native }) end },
	{ key = "readyCheckIcon", label = "Ready check icon", stack = true,
		schema = function() return ReadyCheckIcon.schema end,
		create = function(frame, _, native, config) return ReadyCheckIcon:New(frame, config, { nativeLayout = native }) end },
	{ key = "categoryAuras", label = "Crowd control & defensives", stack = true,
		schema = function() return CategoryAuras.schema end,
		create = function(frame, partSpec, _, config)
			return CategoryAuras:New(frame, config, { noMouse = partSpec.noMouse })
		end },
	{ key = "lowHealth", label = "Low health warning",
		schema = function(partSpec) return LowHealth.BuildSchema(partSpec) end,
		create = function(frame, partSpec, _, config, schemaOwner)
			return LowHealth:New(frame, config, { screen = partSpec.screen, schemaOwner = schemaOwner })
		end },
}

local function Offers(spec, part)
	local partSpec = spec[part.key]
	return partSpec ~= nil and not (part.omit and part.omit(partSpec))
end

-- newChild: NewChild during construction, NewLateChild while applying.
function UnitFrame:CreatePart(part, newChild)
	local spec, key = self.spec, part.key
	self.partsByKey[key] = newChild(self, key, part.create, self.frame, spec[key], self.nativeLayout,
		self:ChildConfig(key), UnitFrame.SchemaOwner(spec, key))
end

-- The present parts, always in declaration order, however late one came.
function UnitFrame:ListParts()
	self.parts = {}
	for _, part in ipairs(UnitFrame.PARTS) do
		local component = self.partsByKey[part.key]
		if component then self.parts[#self.parts + 1] = { def = part, component = component } end
	end
end

-- lazyParts: a part stays once created, so later toggles reuse it. Live
-- group cells defer Apply in combat, so their parts also wait for its end.
function UnitFrame:CreateEnabledParts(cfg)
	local created = false
	for _, part in ipairs(UnitFrame.PARTS) do
		local key = part.key
		if Offers(self.spec, part) and not self.partsByKey[key] and cfg[key].enabled ~= false then
			self:CreatePart(part, self.NewLateChild)
			created = true
		end
	end
	if created then self:ListParts() end
end

function UnitFrame:OnCreate(parent, spec)
	self.frame = spec.frame or CreateFrame("Frame", nil, parent)
	self.rangeInRange, self.rangeChecked = true, false
	-- The unit button may not be a BackdropTemplate frame; draw the border on a
	-- child (Border: Backdrop, or one FramesUI Box in the FramesUI style).
	self.border = CreateFrame("Frame", nil, self.frame, "BackdropTemplate")
	self.border:SetAllPoints(self.frame)
	self.border:SetFrameLevel(self.frame:GetFrameLevel())

	self.rows = {}
	self.rowsByKey = {}
	local native = spec.auraBar and spec.auraBar.collapsible or nil
	self.nativeLayout = native
	for _, def in ipairs(spec.rows) do
		local rowSpec = UnitFrame.RowSpec(spec, def)
		-- Its bar follows a collapsing icon row's native extent.
		if native and def.key == "health" then
			rowSpec.nativeLayout = true
		end
		local row = self:NewChild(def.key, TextBar.New, TextBar, self.frame, self:ChildConfig(def.key), rowSpec)
		self.rows[#self.rows + 1] = { def = def, component = row }
		self.rowsByKey[def.key] = row
	end
	self.decorations = ns.DecorationStack:New()
	self.partsByKey = {}
	if not spec.lazyParts then
		for _, part in ipairs(UnitFrame.PARTS) do
			if Offers(spec, part) then self:CreatePart(part, self.NewChild) end
		end
	end
	self:ListParts()
	-- Mouseover wash on a raised child: textures on the unit button itself
	-- render below its bars. Layout keeps it inside the frame border.
	self.hoverHost = CreateFrame("Frame", nil, self.frame)
	self.hover = self.hoverHost:CreateTexture(nil, "ARTWORK")
	self.hover:SetAllPoints()
	self.hover:Hide()
	self.hovered = false
	-- Under the frame, so its background and contents sit on top of the glow.
	if spec.threat then self.threatGlow = ns.Glow.Create(self.frame, self.frame) end
	if spec.readyCheck then
		self.readyCheck = ns.ReadyCheck:New(self.frame, function(color, amount)
			self.readyTint, self.readyTintAmount = color, amount
			self:ApplyRowTints()
		end)
		self.readyCheck:Attach(self.partsByKey.readyCheckIcon)
	end
end

-- The schema owner of a row or part `key` on frames of a definition, whose
-- structure is fixed per definition. Nil for frames without an owner.
local childSchemaOwners = setmetatable({}, { __mode = "k" })
function UnitFrame.SchemaOwner(spec, key)
	if not spec.schemaOwner then return nil end
	local owners = childSchemaOwners[spec.schemaOwner]
	if not owners then owners = {}; childSchemaOwners[spec.schemaOwner] = owners end
	owners[key] = owners[key] or {}
	return owners[key]
end

-- A row's spec on this frame: its texts learn what the frame provides.
function UnitFrame.RowSpec(spec, def)
	local rowSpec = ns.Util.Merge(ns.Util.Copy(def.spec), { textContext = { player = spec.playerFrame == true } })
	rowSpec.schemaOwner = UnitFrame.SchemaOwner(spec, def.key)
	rowSpec.lazyTexts = spec.lazyParts
	return rowSpec
end

local function StateOff(cfg) return not cfg.enabled end

-- A unit state's look: greyscale, blended towards `color` (or the theme
-- colour at `inherit`).
local function UnitStateSchema(tooltip, colorLabel, color, inherit)
	return {
		{ key = "enabled", type = "toggle", label = "Enabled", default = true, tooltip = tooltip },
		{ key = "color", type = "color", label = colorLabel, default = color, inherit = inherit, hidden = StateOff },
		{ key = "strength", type = "range", label = "Strength", min = 0, max = 1, step = 0.05, default = 0.85, hidden = StateOff,
			tooltip = "How far bars, portrait artwork, border and texts blend towards the colour. 3D portraits only turn greyscale." },
		{ key = "bars", type = "toggle", label = "Bars", default = true, hidden = StateOff },
		{ key = "portrait", type = "toggle", label = "Portrait", default = true, hidden = StateOff },
		{ key = "border", type = "toggle", label = "Border", default = true, hidden = StateOff },
		{ key = "texts", type = "toggle", label = "Texts", default = true, hidden = StateOff },
	}
end

UnitFrame.HOVER_SCHEMA = {
	{ key = "enabled", type = "toggle", label = "Enabled", default = true,
		tooltip = "Lightens the frame under the mouse, so you can see which unit your clicks and mouseover casts will reach." },
	{ key = "color", type = "color", label = "Mouseover colour", hasAlpha = true, default = { 1, 1, 1, 0.12 }, hidden = StateOff },
}

UnitFrame.THREAT_COLOR_BY = {
	{ "percent", "Threat %" },
	{ "status", "Threat status" },
}

UnitFrame.THREAT_SHOW_FROM = {
	{ "low", "Low (any threat)" },
	{ "medium", "Medium" },
	{ "high", "High" },
	{ "aggro", "Aggro" },
}

UnitFrame.THREAT_SCHEMA = GroupSchema(ns.Glow.UNDER_SCHEMA, {
	{ key = "enabled", type = "toggle", label = "Enabled", default = true,
		tooltip = "A soft glow around the frame while you are on the unit's threat list, in the theme's threat colours. Works in combat." },
	{ key = "colorBy", type = "select", label = "Colour by", values = UnitFrame.THREAT_COLOR_BY, default = "percent",
		tooltip = "Threat %: low below 50%, medium from 50%, high from 80% and aggro at 100%, when you pull it. Suits damage dealers. Threat status: the game's threat situation: low while another unit holds aggro, medium when you are about to pull it, high while you tank it insecurely and aggro while you tank it securely. Suits tanks." },
	{ key = "showFrom", type = "select", label = "Show from", values = UnitFrame.THREAT_SHOW_FROM, default = "medium",
		tooltip = "The first stage that shows the glow. Earlier stages show nothing." },
})

UnitFrame.BLIZZARD_AURAS_SCHEMA = {
	{ key = "hideBuffs", type = "toggle", label = "Hide Blizzard buffs", default = false,
		tooltip = "Hide Blizzard's player buff section, including temporary weapon enchants. Changes wait until combat ends. Turning this off restores Blizzard's visibility rules." },
	{ key = "hideDebuffs", type = "toggle", label = "Hide Blizzard debuffs", default = false,
		tooltip = "Hide Blizzard's player debuff section, including the private aura warnings it anchors. Changes wait until combat ends. Turning this off restores Blizzard's visibility rules." },
}

UnitFrame.ELITE_BORDER_SCHEMA = {
	{ key = "enabled", type = "toggle", label = "Enabled", default = true,
		tooltip = "Colours the frame border gold for elite and boss units and silver for rare and rare elite units. Requires a visible frame border." },
	{ key = "elite", type = "color", label = "Elite colour", default = { 1, 0.82, 0, 1 }, hidden = StateOff },
	{ key = "rare", type = "color", label = "Rare colour", default = { 0.78, 0.8, 0.84, 1 }, hidden = StateOff },
}

-- Which Elite & rare border colour a UnitClassification result takes.
UnitFrame.ELITE_BORDER_COLORS = { elite = "elite", worldboss = "elite", rare = "rare", rareelite = "rare" }

UnitFrame.UNIT_STATES = {
	{ key = "dead", label = "Dead & ghost", schema = UnitStateSchema(
		"While the unit is dead or a ghost, turn this frame greyscale and tint it with the ghost colour. Bar fills take one uniform colour; the health bar shows it across its whole length instead of an empty or 1 health fill.",
		"Ghost colour", { 0.48, 0.65, 0.70, 1 }, "colors.dead") },
	{ key = "offline", label = "Offline", schema = UnitStateSchema(
		"While the unit is offline, turn this frame greyscale. Bar fills take one uniform grey; the health bar shows it across its whole length.",
		"Offline colour", { 0.62, 0.62, 0.62, 1 }) },
}

function UnitFrame.BuildSchema(spec)
	local schema = {
		{ key = "barLayout", type = "select", label = "Arrange bars", default = spec.barLayout or "rows",
			values = { { "rows", "Rows" }, { "columns", "Columns" } },
			tooltip = "Columns use each bar's Column width and span the available frame height. Without a containing frame, the row heights determine the natural frame height. Fill orientation is configured separately per bar. Portraits span all columns; extra castbars and icon/point rows stay above or below. Aura rows do not collapse in column mode." },
		{ key = "width", type = "range", label = "Width", min = 30, max = 600, step = 1, default = spec.width or 230,
			hidden = function(cfg) return cfg.barLayout == "columns" end },
		{ key = "spacing", type = "range", label = "Bar spacing", min = 0, max = 20, step = 1, default = 1 },
		{ key = "border", type = "group", label = "Frame border", schema = Backdrop.schema,
			defaults = ns.Util.Merge({ enabled = true }, spec.borderDefaults or {}) },
		{ key = "range", type = "group", label = "Out-of-range opacity", defaults = spec.rangeDefaults, schema = {
			{ key = "enabled", type = "toggle", label = "Enabled", default = false },
			{ key = "outsideAlpha", type = "range", label = "Out-of-range opacity", min = 0, max = 1, step = 0.05, default = 0.55,
				tooltip = "0 = transparent, 1 = fully opaque. In-range and unavailable checks stay fully opaque. Fades the whole frame, including its extras." },
			{ key = "mode", type = "select", label = "Range check", values = UnitFrame.RANGE_MODES, default = "group",
				tooltip = "Group range uses the game's group-member check (normally 40 yards), not enemy distance. Spell range checks the chosen spell against this frame's unit, including enemy targets." },
			{ key = "spell", type = "text", label = "Spell ID or name", default = "",
				prerequisite = { path = "range.mode", message = "Choose Spell range under Range check to set a spell." },
				hidden = function(cfg) return cfg.mode ~= "spell" end,
				tooltip = "Choose a spell you know that applies to this unit (a heal for allies, an attack for enemies). Unknown spells, invalid targets and spells without a range check do not fade the frame. Names must match your client language." },
		} },
		{ key = "hover", type = "group", label = "Mouseover highlight", schema = UnitFrame.HOVER_SCHEMA,
			defaults = spec.hoverDefaults },
	}
	if spec.resting then
		schema[#schema + 1] = { key = "resting", type = "group", label = "Resting border", schema = {
			{ key = "enabled", type = "toggle", label = "Enabled", default = true },
			{ key = "color", type = "color", label = "Resting colour", default = { 1, 0.753, 0.157, 1 } },
			{ key = "period", type = "range", label = "Pulse duration (seconds)", min = 2, max = 10, step = 0.5, default = 4,
				tooltip = "Time for one slow fade to the resting colour and back. Requires a visible frame border." },
		} }
	end
	if spec.classification and not spec.playerFrame then
		schema[#schema + 1] = { key = "eliteBorder", type = "group", label = "Elite & rare border", schema = UnitFrame.ELITE_BORDER_SCHEMA }
	end
	if spec.blizzardAuras then
		schema[#schema + 1] = { key = "blizzardAuras", type = "group", label = "Blizzard buffs & debuffs", schema = UnitFrame.BLIZZARD_AURAS_SCHEMA }
	end
	if spec.threat then
		schema[#schema + 1] = { key = "threat", type = "group", label = "Threat glow", schema = UnitFrame.THREAT_SCHEMA,
			defaults = spec.threat.defaults }
	end
	if spec.readyCheck then
		schema[#schema + 1] = { key = "readyCheck", type = "group", label = "Ready check", schema = ns.ReadyCheck.schema }
	end
	for _, state in ipairs(UnitFrame.UNIT_STATES) do
		schema[#schema + 1] = { key = state.key, type = "group", label = state.label, schema = state.schema }
	end
	local function AddParts(beforeRows)
		for _, part in ipairs(UnitFrame.PARTS) do
			local partSpec = spec[part.key]
			if partSpec and (part.beforeRows or false) == beforeRows then
				schema[#schema + 1] = { key = part.key, type = "group", label = part.label,
					schema = part.schema(partSpec), defaults = partSpec.defaults }
			end
		end
	end
	AddParts(true)
	for _, row in ipairs(spec.rows) do
		local extra = { HeightOption(),
			{ key = "columnWidth", type = "range", label = "Column width", min = 2, max = 200, step = 1, default = 20 } }
		for _, opt in ipairs(row.options or {}) do
			extra[#extra + 1] = opt
		end
		schema[#schema + 1] = { key = row.key, type = "group", label = row.label,
			schema = GroupSchema(TextBar.BuildSchema(UnitFrame.RowSpec(spec, row)), extra), defaults = row.defaults }
	end
	AddParts(false)
	return schema
end

local function Apply(self, cfg)
	-- The Box in the FramesUI style (nil otherwise): it also draws the threat glow.
	self.box = select(2, Border.ApplyTo(self.border, cfg.border))
	for _, row in ipairs(self.rows) do
		self:ApplyChild(row.component, row.def.key, cfg)
	end
	if self.spec.lazyParts then self:CreateEnabledParts(cfg) end
	for _, part in ipairs(self.parts) do
		self:ApplyChild(part.component, part.def.key, cfg)
		if part.def.apply then part.def.apply(part.component, cfg[part.def.key]) end
	end
	self:Layout()
	self:ApplyRangeOpacity()
	self:ApplyUnitState()
	-- Prepare the glow even when disabled. Threat events only change its tint.
	if self.threatGlow then
		-- The FramesUI style glows on the border's Box, other styles on
		-- the holder's line-less Box under the frame.
		self.threatGlow:SetShown(self.box == nil and self:HasThreatGlow())
		local placed = self:ApplyBoxGlow()
		self:ApplyThreatGlow(not placed)
	end
	self:ApplyHover()
	if self.readyCheck then
		self.readyCheck:Apply(cfg.readyCheck)
		local icon = self.partsByKey.readyCheckIcon
		if self.spec.lazyParts and icon and not self.readyCheck:GetIcon() then self.readyCheck:Attach(icon) end
	end
end

function UnitFrame:OnApply(cfg)
	self.decorations:Batch(Apply, self, cfg)
end

-- The unit state look's colour and strength for `target` ("bars",
-- "portrait", "border", "texts"), or nil while it does not apply.
function UnitFrame:StateTint(target)
	local cfg = self.unitState and self.resolved[self.unitState]
	if not (cfg and cfg.enabled and cfg[target]) then return nil end
	return cfg.color, cfg.strength
end

-- "dead", "offline" or nil: plain states only (Drivers.UnitState).
function UnitFrame:SetUnitState(state)
	if self.unitState == state then return end
	self.unitState = state
	self:ApplyUnitState()
end

function UnitFrame:GetUnitState()
	return self.unitState
end

function UnitFrame:ApplyUnitState()
	self:ApplyRowTints()
	local barColor, barStrength = self:StateTint("bars")
	for _, row in ipairs(self.rows) do
		local bar = row.component:GetBar()
		if barColor then bar:SetGhost(barColor[1], barColor[2], barColor[3], barStrength, row.def.key == "health")
		else bar:SetGhost(nil) end
	end
	local portrait = self.partsByKey.portrait
	if portrait then
		local color, strength = self:StateTint("portrait")
		if color then portrait:SetGhost(color[1], color[2], color[3], strength) else portrait:SetGhost(nil) end
	end
	local textColor, textStrength = self:StateTint("texts")
	for _, row in ipairs(self.rows) do
		for _, text in pairs(row.component.texts) do
			if textColor then text:SetTint(textColor[1], textColor[2], textColor[3], textStrength)
			else text:SetTint(nil) end
		end
	end
	self:ApplyRestingBorder()
end

-- Bars blend the unit state tint and a ready check tint; the check draws over it.
function UnitFrame:ApplyRowTints()
	local state, strength = self:StateTint("bars")
	local ready, amount = self.readyTint, self.readyTintAmount or 0
	local r, g, b, t
	if ready and state then
		r = state[1] + (ready[1] - state[1]) * amount
		g = state[2] + (ready[2] - state[2]) * amount
		b = state[3] + (ready[3] - state[3]) * amount
		t = strength + (1 - strength) * amount
	elseif ready then
		r, g, b, t = ready[1], ready[2], ready[3], amount
	elseif state then
		r, g, b, t = state[1], state[2], state[3], strength
	end
	for _, row in ipairs(self.rows) do
		row.component:SetTint(r, g, b, t)
	end
end

-- Resting is a plain player state (IsResting), never opaque unit data.
-- Only the unprotected border child gets an update script.
local function PulseRestingBorder(_, elapsed, component)
	component.restingElapsed = (component.restingElapsed + elapsed) % component.resolved.resting.period
	component:ColorRestingBorder(0.5 - 0.5 * math.cos(component.restingElapsed * 2 * math.pi / component.resolved.resting.period))
end

-- The configured border colour (or the elite / rare colour), blended towards
-- the unit state tint.
function UnitFrame:BorderColor()
	local eliteBorder, colorKey = self.resolved.eliteBorder, UnitFrame.ELITE_BORDER_COLORS[self.classification]
	local base = eliteBorder and eliteBorder.enabled and colorKey and eliteBorder[colorKey] or self.resolved.border.color
	local r, g, b, a = ns.Util.UnpackColor(base)
	local state, t = self:StateTint("border")
	if not state then return r, g, b, a end
	return r + (state[1] - r) * t, g + (state[2] - g) * t, b + (state[3] - b) * t, a
end

function UnitFrame:ColorRestingBorder(amount)
	local tint = self.resolved.resting.color
	local r, g, b, a = self:BorderColor()
	Border.SetColor(self.border,
		r * (1 - amount) + tint[1] * amount,
		g * (1 - amount) + tint[2] * amount,
		b * (1 - amount) + tint[3] * amount,
		a * (1 - amount) + (tint[4] or 1) * amount)
end

function UnitFrame:ApplyRestingBorder()
	local cfg = self.resolved
	self.border:SetScript("OnUpdate", nil)
	if cfg.resting and cfg.resting.enabled and self.resting and cfg.border.enabled and cfg.border.border ~= "None" then
		if self.restingAnimated ~= false then
			self.restingElapsed = self.restingElapsed or 0
			PulseRestingBorder(self.border, 0, self)
			self.border:SetScript("OnUpdate", function(border, elapsed) PulseRestingBorder(border, elapsed, self) end)
		else
			self:ColorRestingBorder(1)
		end
	else
		self.restingElapsed = 0
		Border.SetColor(self.border, self:BorderColor())
	end
end

function UnitFrame:SetResting(resting, animated)
	self.resting, self.restingAnimated = resting, animated
	self:ApplyRestingBorder()
end

-- classification: a plain UnitClassification result, or nil for none.
function UnitFrame:SetClassification(classification)
	if self.classification == classification then return end
	self.classification = classification
	self:ApplyRestingBorder()
end

-- The glow stays shown while enabled: the stage curve makes it transparent
-- before the chosen stage, so secret threat values are never tested. Off
-- the threat list (nil, a plain type check) it is transparent.
-- unchanged (Apply on the Box): skip the colour when the glow and the stage
-- curve are as last coloured; the threat value only changes through SetThreat.
local NO_THREAT = {}

function UnitFrame:ApplyThreatGlow(unchanged)
	if not self:HasThreatGlow() then return end
	local box = self:GlowBox()
	if not box then return end
	local cfg = self.resolved.threat
	local value = self.threatPercent
	if cfg.colorBy == "status" then value = self.threatStatus end
	local curve = type(value) == "nil" and NO_THREAT or ns.Colors.ThreatStageCurve(cfg.colorBy, cfg.showFrom)
	if unchanged and self.glowCurve == curve then return end
	self.glowCurve = curve
	ns.Perf:Count("threatGlowWrite")
	if type(value) == "nil" then
		box:SetGlowColor(0, 0, 0, 0)
	else
		box:SetGlowColor(curve:Evaluate(value):GetRGBA())
	end
end

-- The Box that draws the threat glow: the border's in the FramesUI style,
-- the holder's otherwise (nil while FramesUI is refused).
function UnitFrame:GlowBox()
	return self.box or self.threatGlow.box
end

--[[
The threat glow is a Box's outer glow (Glow.Place): the frame's border Box
in the FramesUI style, the holder's line-less Box under the frame in other
styles. Placed here, out of events, and only when its settings change (true
when it did: the glow then needs its colour again).
]]
function UnitFrame:ApplyBoxGlow()
	local cfg, layout = self.resolved.threat, self.layout
	local enabled = self:HasThreatGlow() and true or false
	local width, height = layout.width, layout.height
	if self.box then
		local _, texel = Border.MetricsOf(self.border)
		self.boxGlow = self.boxGlow or {}
		return ns.Glow.Place(self.box, self.boxGlow, cfg, width, height, texel, enabled)
	end
	-- Built once the glow is on; a frame without it draws no glow art.
	local holder = self.threatGlow
	if not (enabled or holder.box) then return false end
	ns.Glow.SyncLevel(holder)
	local size, texel = ns.Glow.Metrics(self.frame)
	local box = ns.Glow.Box(holder, size, texel, width, height)
	return box ~= nil and ns.Glow.PlaceOnHolder(holder, cfg, width, height, texel, enabled)
end

-- The player's threat situation (0..3) and scaled threat % on the unit;
-- nil while it isn't on the unit's threat list.
-- A plain value equal to the last one keeps the colour: threat events fire
-- for every unit, so most change nothing here. Secret values always write.
local function Same(a, b)
	return not issecretvalue(a) and not issecretvalue(b) and a == b
end

function UnitFrame:SetThreat(status, percent)
	if Same(self.threatStatus, status) and Same(self.threatPercent, percent) then
		ns.Perf:Count("threatGlowSkip")
		return
	end
	self.threatStatus, self.threatPercent = status, percent
	self:ApplyThreatGlow()
end

-- Whether the threat glow is offered and switched on.
function UnitFrame:HasThreatGlow()
	return self.threatGlow ~= nil and self.resolved.threat.enabled and ns.Caps.curves
end

-- Hover is plain mouse state, so it may change in combat: only the
-- unprotected wash shows or hides.
function UnitFrame:ApplyHover()
	local cfg = self.resolved.hover
	self.hover:SetColorTexture(ns.Util.UnpackColor(cfg.color))
	self.hover:SetShown(self.hovered and cfg.enabled and not self.released)
end

function UnitFrame:SetHovered(hovered)
	self.hovered = hovered and true or false
	self:ApplyHover()
end

-- The ReadyCheck presenter (tints and icon), or nil when not offered.
function UnitFrame:GetReadyCheck()
	return self.readyCheck
end

-- Neither range result may be tested in Lua: both can be secret in combat.
-- Native selection also restores full opacity when no range check was made.
function UnitFrame:ApplyRangeOpacity()
	local cfg = self.resolved.range
	local fade = cfg.enabled and ns.Caps.booleanAlpha
	local portrait = self.partsByKey.portrait
	if self.unitAbsent then
		self.frame:SetAlpha(0)
		if portrait then portrait:SetRangeFade(false, true, 0) end
		return
	end
	if fade then
		self.frame:SetAlphaFromBoolean(self.rangeInRange, 1, cfg.outsideAlpha)
		self.frame:SetAlphaFromBoolean(self.rangeChecked, self.frame:GetAlpha(), 1)
	else
		self.frame:SetAlpha(1)
	end
	-- A 3D model ignores this inherited fade and repeats it on its own frame.
	if portrait then
		if fade then portrait:SetRangeFade(self.rangeInRange, self.rangeChecked, cfg.outsideAlpha)
		else portrait:SetRangeFade(nil) end
	end
end

function UnitFrame:SetRangeState(inRange, checkedRange)
	self.rangeInRange, self.rangeChecked = inRange, checkedRange
	self:ApplyRangeOpacity()
end

-- A frame whose unit is gone turns transparent where combat forbids hiding it.
function UnitFrame:SetUnitAbsent(absent)
	if absent == (self.unitAbsent == true) then return end
	self.unitAbsent = absent
	self:ApplyRangeOpacity()
end

-- A companion layout can ask for a taller frame; the health row absorbs
-- the difference at the next Apply/Layout. nil restores the natural height.
function UnitFrame:SetFillHeight(height)
	self.fillHeight = height
end

local function ReserveLayout(base, reserve, active)
	if not reserve then return base end
	local inset = active and reserve.width or 0
	local leftInset = reserve.side == "LEFT" and inset or 0
	local rightInset = reserve.side == "RIGHT" and inset or 0
	local grow = reserve.included and 0 or reserve.width
	local layout = ns.Util.Copy(base)
	layout.width = base.width + grow
	for _, item in ipairs(layout.rows) do
		if item.rightAligned then
			item.left = item.left + grow - rightInset
		else
			item.left = item.left + leftInset
		end
		item.right = item.right + rightInset
	end
	local portrait = layout.portrait
	if portrait and portrait.side == reserve.side then portrait.x = portrait.x + leftInset - rightInset end
	return layout
end

function UnitFrame:Layout()
	ns.Perf:Count("unitLayout")
	ns.Perf:Begin("unit layout")
	self.baseLayout = ns.UnitFrameLayout.Compute(self.spec, self.resolved, self.fillHeight)
	local layout = ReserveLayout(self.baseLayout, self.reserve, self.reserveActive)
	local previous = self.layout
	self.layout = layout
	local placements = self.rowPlacements or {}
	self.rowPlacements = placements
	for _, row in ipairs(self.rows) do
		local key = row.def.key
		if not self.resolved[key].enabled and placements[key] then
			row.component:ClearAllPoints()
			placements[key] = nil
		end
	end
	self:PlaceContent(layout, previous)

	self:Resize(layout.width, layout.height)
	local bounds = layout.portrait
	local portrait = self.partsByKey.portrait
	self.layoutContext = { root = self.frame, portrait = bounds and {
		frame = portrait:GetFrame(), width = bounds.width, height = bounds.height,
	} or nil, name = self:GetLeadingName(), decorations = self.decorations }
	self.decorations:SetContext(self.layoutContext)
	for _, row in ipairs(self.rows) do
		local pending = row.component:GetBar().pendingDamage
		if pending then pending:Layout(self.layoutContext, row.component.enabled) end
	end

	local auras, totems = self.partsByKey.auras, self.partsByKey.totems
	local bottomRoom = self:CastbarBelowRoom() or 0
	if totems then
		totems:SetBottomClearance(bottomRoom)
		bottomRoom = bottomRoom + totems:BottomRoom()
	end
	if auras then
		auras:SetBottomClearance(bottomRoom)
		auras:Layout(layout.width, layout.height)
	end
	for _, part in ipairs(self.parts) do
		if part.def.stack then part.component:Layout(self.layoutContext) end
	end
	self.decorations:Reflow()
	-- Inside the border padding: chamfered and soft border edges are partly
	-- transparent, so a wash under them would show past the corners.
	local left, right, top, bottom = Backdrop.Padding(self.resolved.border)
	self.hoverHost:ClearAllPoints()
	self.hoverHost:SetPoint("TOPLEFT", self.frame, "TOPLEFT", left, -top)
	self.hoverHost:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -right, bottom)
	self.hoverHost:SetFrameLevel(self.frame:GetFrameLevel() + Backdrop.LEVELS.hover)
	local lowHealth = self.partsByKey.lowHealth
	if lowHealth then lowHealth:Layout(layout.width, layout.height, self.resolved.border, self.hoverHost) end
	Border.SetLevel(self.border, self.frame:GetFrameLevel() + Backdrop.LEVELS.frame)
	ns.Perf:End("unit layout")
end

function UnitFrame:PlaceContent(layout, previous)
	local placements = self.rowPlacements
	local portrait = self.partsByKey.portrait
	if portrait then
		local bounds = layout.portrait
		if not previous or not ns.Util.Equals(previous.portrait, bounds) then
			portrait:ClearAllPoints()
			if bounds then
				portrait:SetSize(bounds.width, bounds.height)
				portrait:SetPoint("TOP" .. bounds.side, self.frame, "TOP" .. bounds.side, bounds.x, bounds.y)
			end
		end
	end

	local auraBar = self.partsByKey.auraBar
	if auraBar then auraBar:SetCollapse(layout.auraBarCollapses and self.resolved.spacing or nil) end
	for _, item in ipairs(layout.rows) do
		local component = self.partsByKey[item.key] or self.rowsByKey[item.key]
		if not self.rowsByKey[item.key] or not ns.Util.Equals(placements[item.key], item)
			or previous and previous.width ~= layout.width then
			component:ClearAllPoints()
			component:SetPoint("TOPLEFT", self.frame, item.rightAligned and "TOPRIGHT" or "TOPLEFT",
				item.rightAligned and item.left - layout.width or item.left, item.y)
			component:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -item.right, item.y)
			component:GetFrame():SetHeight(item.height)
			if self.rowsByKey[item.key] then component:SetKnownSize(layout.width - item.left - item.right, item.height) end
			placements[item.key] = item
			ns.Perf:Count("rowLayoutWrite")
		end
		if item.key == "auraBar" or item.key == "comboPoints" then
			component:Layout(layout.width - item.left - item.right)
		end
	end
	if auraBar and auraBar.spec.collapsible then self:LayoutCollapse(layout) end
	self:LayoutCastbar(layout)
end

function UnitFrame:SetReserve(side, width, included)
	local reserve = self.reserve
	if not reserve and not side then return end
	if reserve and reserve.side == side and reserve.width == width and reserve.included == included then return end
	self.reserve = side and { side = side, width = width, included = included } or nil
	if self.baseLayout then self:Layout() end
end

function UnitFrame:SetReserveActive(active)
	active = active == true
	if self.reserveActive == active then return end
	self.reserveActive = active
	if not self.reserve or not self.baseLayout then return end
	local previous = self.layout
	self.layout = ReserveLayout(self.baseLayout, self.reserve, active)
	self:PlaceContent(self.layout, previous)
	self.decorations:Reflow()
end

function UnitFrame:GetReserveAnchor()
	local left, right, top = Backdrop.Padding(self.resolved.border)
	if self.reserve.side == "LEFT" then return "TOPLEFT", left, -top end
	return "TOPRIGHT", -right, -top
end

function UnitFrame.InnerHeight(cfg, height)
	local _, _, top, bottom = Backdrop.Padding(cfg.border)
	return math.max(1, height - top - bottom)
end

-- A collapsible icon row lends its space to the health bar: the bar's edge
-- next to the row follows the row's native viewport, its texts with it. The
-- row frame (a covering castbar's host) keeps the configured health height.
function UnitFrame:LayoutCollapse(layout)
	local health, rowItem, barItem = self.rowsByKey.health
	for _, item in ipairs(layout.rows) do
		if item.key == "health" then rowItem = item elseif item.key == "auraBar" then barItem = item end
	end
	if rowItem then health:SetKnownSize(layout.width - rowItem.left - rowItem.right, rowItem.height) end
	if not layout.auraBarCollapses then
		health:ExtendBar(nil)
	elseif self.resolved.auraBar.position == "top" then
		health:ExtendBar("TOP", self.partsByKey.auraBar:GetViewport(), rowItem.left - barItem.left)
	else
		health:ExtendBar("BOTTOM", self.partsByKey.auraBar:GetViewport(), barItem.right - rowItem.right)
	end
end

-- Row placements are positioned with the rows. A covering castbar ("health",
-- "portrait") instead sits over its host, opaque, and replaces it while a
-- cast is shown; icons before the health row's name hide with it. Portrait
-- placement needs a visible portrait. Over a health bar that lends its edge
-- to a collapsing aura bar, the castbar follows the bar's native edge so it
-- grows and shrinks with it.
function UnitFrame:LayoutCastbar(layout)
	local castbar = self.partsByKey.castbar
	if not castbar then return end
	local placement = layout.castbarPlacement
	local portrait = layout.portrait and self.partsByKey.portrait
	local host, hostLevel, onCoverChanged, coverArea
	local width, height, maxHeight
	local rowKey = placement == "health" and "health" or "castbar"
	for _, item in ipairs(layout.rows) do
		if item.key == rowKey then
			width, height = layout.width - item.left - item.right, item.height
			break
		end
	end
	if placement == "health" then
		host = self.rowsByKey.health:GetFrame()
		hostLevel = host:GetFrameLevel()
		coverArea = layout.auraBarCollapses and self.rowsByKey.health:GetBar():GetFrame() or host
		onCoverChanged = function(alpha) self.decorations:SetNameAlpha(alpha) end
	elseif placement == "portrait" and portrait then
		width, height = layout.portrait.width, layout.portrait.height
		host = portrait:GetFrame()
		hostLevel = (portrait.model or portrait.viewport or host):GetFrameLevel()
		onCoverChanged = function(alpha) portrait:SetCoverAlpha(alpha) end
	elseif placement == "below" then
		-- Outside the frame's border: the frame keeps its size.
		width, height = layout.width, self.resolved.castbar.height
		castbar:ClearAllPoints()
		castbar:SetPoint("TOPLEFT", self.frame, "BOTTOMLEFT", 0, -UnitFrame.CASTBAR_GAP)
		castbar:SetPoint("TOPRIGHT", self.frame, "BOTTOMRIGHT", 0, -UnitFrame.CASTBAR_GAP)
		castbar:GetFrame():SetHeight(height)
	end

	castbar:SetPortraitPlacement(placement == "portrait")
	castbar:SetEnabled(placement ~= "off" and (placement ~= "portrait" or portrait ~= nil))
	if host then
		castbar:ClearAllPoints()
		castbar:SetAllPoints(coverArea or host)
		-- Above category auras covering the portrait.
		castbar:GetFrame():SetFrameLevel(hostLevel + CategoryAuras.LEVELS + 6)
	else
		castbar:GetFrame():SetFrameLevel(self.frame:GetFrameLevel() + 1)
	end
	if coverArea and coverArea ~= host then
		maxHeight = height
		for _, item in ipairs(layout.rows) do
			if item.key == "auraBar" then maxHeight = maxHeight + self.resolved.spacing + item.height end
		end
	end
	castbar:SetKnownSize(width, height, maxHeight)
	castbar:SetOpaque(host ~= nil)
	castbar:SetCovered(host, onCoverChanged)
end

-- An enabled, left-aligned name text on the health row. Icons placed
-- "before the name" make room in it.
function UnitFrame:GetLeadingName()
	local row = self.rowsByKey.health
	if row and row:IsEnabled() then
		for _, text in row:EnabledTexts() do
			if text.resolved.rotation == 0 and text.resolved.justifyH == "LEFT" and text:LeadsWithName() then
				return text
			end
		end
	end
end

-- Whether the health bar and its texts can follow native (secret) geometry.
-- Frames a companion may anchor to them, such as icons placed before the
-- name, must then be created with DisableUntrustedLayoutScriptsTemplate.
function UnitFrame:IsNativeLayout()
	return self.nativeLayout == true
end

-- The edge icon stack; members join through DecorationStack:Set.
function UnitFrame:GetDecorations()
	return self.decorations
end

function UnitFrame:GetLayoutContext()
	return self.layoutContext
end

-- Unit buttons are protected: resizing them waits until combat ends.
function UnitFrame:Resize(width, height)
	if self.frame:IsProtected() and InCombatLockdown() then
		ns.AfterCombat:Queue("layout", self, UnitFrame.Layout)
		return
	end
	self.frame:SetSize(width, height)
end

function UnitFrame:OnRelease()
	self.border:SetScript("OnUpdate", nil)
	Border.Release(self.border)
	self.hover:Hide()
	self.onReadyCheckChanged = nil
	if self.readyCheck then self.readyCheck:Release() end
	self.decorations:Release()
end

-- A row's TextBar, by key ("health", "power", ...).
function UnitFrame:GetRow(key)
	return self.rowsByKey[key]
end

-- Resolved row config (enabled, height, extra options, ...).
function UnitFrame:GetRowConfig(key)
	return self.resolved[key]
end

-- Iterates rows: for key, row, rowConfig in frame:Rows() do ... end
function UnitFrame:Rows()
	local i = 0
	return function()
		i = i + 1
		local row = self.rows[i]
		if row then
			return row.def.key, row.component, self.resolved[row.def.key]
		end
	end
end

-- Iterates present optional parts in declaration order:
-- for key, part, partConfig in frame:Parts() do ... end
function UnitFrame:Parts()
	local i = 0
	return function()
		i = i + 1
		local part = self.parts[i]
		if part then
			return part.def.key, part.component, self.resolved[part.def.key]
		end
	end
end

-- Room a castbar placed below the frame takes under its bottom edge, or nil.
function UnitFrame:CastbarBelowRoom()
	if self.layout.castbarPlacement ~= "below" then return nil end
	return self.resolved.castbar.height + UnitFrame.CASTBAR_GAP
end

-- How far a sample frame's parts reach past its top and bottom edges: a
-- castbar below and aura rows, from settings and the shown sample counts.
function UnitFrame:SampleOverhang()
	local auras = self.partsByKey.auras
	local castbar = self:CastbarBelowRoom() or 0
	if not auras then return 0, castbar end
	return auras:SampleDepth("top"), math.max(castbar, auras:SampleDepth("bottom"))
end

-- A present optional part's component ("portrait", "castbar", ...), else nil:
-- not offered, or not switched on yet on a lazyParts frame.
function UnitFrame:GetPart(key)
	return self.partsByKey[key]
end
