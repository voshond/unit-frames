local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
A context is one addon's handle on the library: its theme, and the widgets
and borders made through it. Addons share the library code but never a
theme.

	local UI = FUI:New("Golddigger", { preset = "gold", border = { size = 12 } })
	UI:Button(parent, opts)      -- any class in FUI.Widgets, by name
	UI:SetTheme({ preset = "grey" })
]]
local Theme = FUI.Theme

local Context = {}
FUI.Context = Context

function Context.__index(context, key)
	local method = Context[key]
	if method ~= nil then return method end
	local class = FUI.Widgets[key]
	if class then
		return function(self, parent, opts) return class:New(self, parent, opts) end
	end
	return nil
end

local function BuildTheme(spec)
	spec = spec or {}
	local overrides = {}
	for key, value in pairs(spec) do
		if key ~= "preset" then overrides[key] = value end
	end
	return Theme.Build(spec.preset or "grey", overrides)
end

-- Every context, across library upgrades, for screen changes.
FUI.contexts = FUI.contexts or {}

function FUI:New(name, theme)
	assert(type(name) == "string", "FramesUI: New(name, theme) needs the addon's name")
	local context = setmetatable({ name = name, members = {}, order = {} }, Context)
	context.theme = BuildTheme(theme)
	table.insert(FUI.contexts, context)
	return context
end

-- Borders are drawn on whole pixels, so a new UI scale or resolution
-- redraws them.
local screen = FUI.screenEvents or CreateFrame("Frame")
FUI.screenEvents = screen
screen:RegisterEvent("UI_SCALE_CHANGED")
screen:RegisterEvent("DISPLAY_SIZE_CHANGED")
screen:SetScript("OnEvent", function()
	for _, context in ipairs(FUI.contexts) do
		setmetatable(context, Context)
		context:RefreshAll()
	end
end)

-- Replaces the theme and restyles every widget and border of this context.
function Context:SetTheme(theme)
	self.theme = BuildTheme(theme)
	self:RefreshAll()
end

-- Widgets and borders restyle through Apply(); released ones unregister.
function Context:Register(member)
	if self.members[member] then return end
	self.members[member] = true
	self.order[#self.order + 1] = member
end

function Context:Unregister(member)
	if not self.members[member] then return end
	self.members[member] = nil
	for index, other in ipairs(self.order) do
		if other == member then table.remove(self.order, index); break end
	end
end

-- In creation order, so a parent restyles before its children.
function Context:RefreshAll()
	for _, member in ipairs(self.order) do member:Apply() end
end

-- A colour from a token name or a colour table; unknown tokens are an error
-- so typos show at once.
function Context:Color(token)
	if type(token) == "table" then return token end
	local color = self.theme.colors[token]
	if not color then error("FramesUI: unknown colour token " .. tostring(token), 2) end
	return color
end

function Context:ColorRGBA(token)
	local color = self:Color(token)
	return color[1], color[2], color[3], color[4] or 1
end

-- Font file, size and flags of a text style ("body", "h1", ...).
function Context:Font(style)
	local fonts = self.theme.fonts
	local spec = self.theme.text[style]
	local size = fonts[spec and spec.font or style] or fonts.body
	local face = fonts.faces[spec and spec.face or "regular"] or fonts.faces.regular
	return FUI:FontFile(face), size, fonts.flags
end

function Context:Spacing(key)
	if type(key) == "number" then return key end
	return self.theme.spacing[key] or 0
end

-- The drawn border size and one texel on a region (UIParent by default):
-- the theme's size rounded to whole physical pixels per texel.
function Context:BorderSize(region)
	return FUI.Pieces.Metrics(region or UIParent, self.theme.border.size)
end
