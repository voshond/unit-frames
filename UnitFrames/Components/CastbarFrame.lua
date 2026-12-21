local _, ns = ...
local Castbar, TextBar = ns.Components.Castbar, ns.Components.TextBar
local CastbarFrame = ns.Component:Extend("CastbarFrame")

CastbarFrame.SWING_ROWS = {
	{ key = "mainHand", label = "Main hand" },
	{ key = "offHand", label = "Off hand" },
	{ key = "ranged", label = "Ranged" },
}

local SWING_SPEC = {
	textDefaults = { left = "none", right = "none" },
	barDefaults = { smooth = false, spark = true },
}

local function RowSchema(schema, height)
	return ns.Schema.Insert(schema, "enabled", {
		{ key = "visibility", type = "select", label = "Visibility", default = "active", values = {
			{ "active", "While active" }, { "always", "Always" }, { "combat", "In combat" }, { "hidden", "Hidden" },
		}, tooltip = "When to display this row. Hidden rows keep their layout space. Idle rows never show a spark." },
		{ key = "height", type = "range", label = "Height", min = 2, max = 100, step = 1, default = height },
	})
end

-- The standalone timers: a tall castbar with the global cooldown, and the
-- ranged swing timer as text only.
CastbarFrame.STANDALONE_DEFAULTS = {
	width = 230,
	castbar = { height = 30, gcd = { enabled = true }, icon = { gap = 0 }, bar = { smooth = true } },
	ranged = { enabled = true, bar = { enabled = false } },
}

function CastbarFrame.BuildSchema(spec)
	local defaults = spec and spec.standalone and CastbarFrame.STANDALONE_DEFAULTS or {}
	local schema = {
		{ key = "enabled", type = "toggle", label = "Enabled", default = true },
		{ key = "width", type = "range", label = "Width", min = 80, max = 800, step = 1, default = defaults.width or 280 },
		{ key = "gap", type = "range", label = "Row spacing", min = 0, max = 20, step = 1, default = 2 },
		{ key = "castbar", type = "group", label = "Castbar",
			schema = RowSchema(Castbar.BuildSchema({ playerCast = true }), 24), defaults = defaults.castbar },
	}
	for _, row in ipairs(CastbarFrame.SWING_ROWS) do
		schema[#schema + 1] = { key = row.key, type = "group", label = row.label,
			schema = RowSchema(TextBar.BuildSchema(SWING_SPEC), 10),
			defaults = ns.Util.Merge({ enabled = false }, defaults[row.key] or {}) }
	end
	return schema
end

function CastbarFrame:OnCreate(parent)
	self.frame = CreateFrame("Frame", nil, parent)
	self.castHost = CreateFrame("Frame", nil, self.frame)
	self.castHost:SetAllPoints(self.frame)
	self.castbar = self:NewChild("castbar", Castbar.New, Castbar, self.castHost, self:ChildConfig("castbar"), { playerCast = true })
	self.castbar:Hide()
	self.rows = {}
	for _, row in ipairs(self.SWING_ROWS) do
		self.rows[row.key] = self:NewChild(row.key, TextBar.New, TextBar, self.frame, self:ChildConfig(row.key), SWING_SPEC)
		self.rows[row.key]:SetRange(0, 1)
		self.rows[row.key]:SetValue(0)
		self.rows[row.key]:GetBar():SetSparkActive(false)
	end
end

function CastbarFrame:OnApply(cfg)
	self:ApplyChild(self.castbar, "castbar", cfg)
	for _, row in ipairs(self.SWING_ROWS) do
		self:ApplyChild(self.rows[row.key], row.key, cfg)
	end
	local height, count = 0, 0
	local function Place(component, options)
		component:ClearAllPoints()
		if not options.enabled then return end
		if count > 0 then height = height + cfg.gap end
		component:SetSize(cfg.width, options.height)
		component:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -height)
		height = height + options.height
		count = count + 1
	end
	Place(self.castbar, cfg.castbar)
	for _, row in ipairs(self.SWING_ROWS) do
		Place(self.rows[row.key], cfg[row.key])
	end
	self.hasRows = count > 0
	self.frame:SetSize(cfg.width, math.max(1, height))
end

function CastbarFrame:SetEnabled(enabled)
	self.enabled = enabled and true or false
	self.frame:SetShown(self.enabled and self.hasRows)
	if self.enabled then return end
	self.castbar:Hide()
	self.castbar:StopGCD()
end

function CastbarFrame:GetCastbar()
	return self.castbar
end

function CastbarFrame:GetRow(key)
	return self.rows[key]
end
