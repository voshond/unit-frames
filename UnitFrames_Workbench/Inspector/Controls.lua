local _, wb = ...
local UF = UnitFrames
local Schema, Util, Media = UF.Schema, UF.Util, UF.Media
local Inspector = wb.Inspector
local FUI = LibStub("FramesUI-1.0")

-- Between a label's text and its reset button.
local RESET_GAP = 4

-- Media kinds whose options preview themselves, and how.
local MEDIA_PREVIEW = { font = "font", statusbar = "texture", background = "texture" }

local function SchemaOptions(opt)
	local options = {}
	for _, choice in ipairs(Schema.GetValues(opt)) do
		options[#options + 1] = { value = choice[1], label = choice[2] }
	end
	return options
end

local function MediaOptions(kind)
	local options, preview = {}, MEDIA_PREVIEW[kind]
	for _, key in ipairs(Media:List(kind)) do
		local option = { value = key, label = key }
		if preview then option[preview] = Media:Fetch(kind, key) end
		options[#options + 1] = option
	end
	return options
end

--[[
One FramesUI control per option type:
  create(UI, parent, opts, opt, Set)  opts carries label and tooltip
  show(control, value)                the resolved value, never calling onChange
  options(opt)                        for Selects: options read again on every refresh
]]
local KINDS = {
	toggle = {
		create = function(UI, parent, opts, _, Set)
			opts.onChange = function(_, value) Set(value) end
			return UI:Toggle(parent, opts)
		end,
		show = function(control, value) control:SetValue(value) end,
	},
	range = {
		create = function(UI, parent, opts, opt, Set)
			opts.min, opts.max, opts.step = opt.min, opt.max, opt.step
			opts.onChange = function(_, value) Set(value) end
			return UI:Slider(parent, opts)
		end,
		show = function(control, value) control:SetValue(value) end,
	},
	select = {
		create = function(UI, parent, opts, _, Set)
			opts.onChange = function(_, value) Set(value) end
			return UI:Select(parent, opts)
		end,
		show = function(control, value) control:SetValue(value) end,
		options = SchemaOptions,
	},
	color = {
		create = function(UI, parent, opts, opt, Set)
			opts.hasAlpha = opt.hasAlpha
			opts.onChange = function(_, color) Set(color) end
			return UI:ColorSwatch(parent, opts)
		end,
		show = function(control, value) control:SetColor(value) end,
	},
	text = {
		create = function(UI, parent, opts, _, Set)
			opts.onSubmit = function(_, text) Set(text) end
			return UI:Input(parent, opts)
		end,
		show = function(control, value)
			if not control:HasFocus() then control:SetText(value) end
		end,
	},
	spells = {
		create = function(UI, parent, opts, _, Set)
			opts.onChange = Set
			return wb.SpellList:New(UI, parent, opts)
		end,
		show = function(control, value) control:SetValue(value) end,
	},
	actionslot = {
		-- ClickGrid's drop target for spells and macros. Its tooltip is a GameTooltip spec.
		create = function(UI, parent, opts, opt, Set)
			opts.accept, opts.describe, opts.empty, opts.extras = opt.accept, opt.describe, opt.empty, opt.extras
			opts.tooltip = opts.tooltipText and { title = opts.tooltip, text = opts.tooltipText }
			opts.onChange = Set
			return UI:ActionSlot(parent, opts)
		end,
		show = function(control, value) control:SetValue(value) end,
	},
}

local MEDIA_KIND = {
	create = KINDS.select.create,
	show = KINDS.select.show,
}

function Inspector.KindOf(opt)
	if KINDS[opt.type] then return KINDS[opt.type] end
	if Media.TYPES[opt.type] then
		return setmetatable({ options = function() return MediaOptions(opt.type) end }, { __index = MEDIA_KIND })
	end
end

function Inspector:CreateControl(page, opt, path)
	local UI = wb.UI
	local function Set(value)
		if not page.target then return false end
		local ok, reason = page.target.set(path, value)
		self:Refresh()
		return ok, reason
	end
	if opt.type == "action" then
		return UI:Button(page.frame, { text = opt.label or opt.key, size = "sm", tooltip = opt.tooltip and (opt.label or opt.key),
			tooltipText = opt.tooltip, onClick = function()
				if not page.target then return end
				local destination = page.target.invoke(path)
				self:Refresh()
				if destination and self.onDestination then self.onDestination(destination) end
			end })
	end
	local kind = Inspector.KindOf(opt)
	if not kind then error("Inspector: unsupported option type " .. tostring(opt.type)) end
	local label = opt.label or opt.key
	local opts = { label = label, tooltip = opt.tooltip and label, tooltipText = opt.tooltip,
		onResize = function() self:Refresh() end }
	if kind.options then opts.options = kind.options(opt) end
	local control = kind.create(UI, page.frame, opts, opt, Set)
	control.kind = kind
	return control
end

function Inspector:UpdateControl(row, target, resolved)
	local opt, control = row.opt, row.control
	if opt.type == "action" then
		return
	end
	local kind = control.kind
	if kind.options then control:SetOptions(kind.options(opt)) end
	-- Unit-level options (Show frame) are not in a preview's resolved style:
	-- read the saved value instead.
	local value = Util.GetPath(resolved, row.path)
	if value == nil then value = target.get(row.path) end
	if value == nil then value = opt.default end
	if value ~= nil then kind.show(control, value) end
	-- A label that follows the settings beside it (the FramesUI border size).
	if opt.liveLabel and control.label and not control.SetLabelColor then
		local parent = row.path:match("^(.*)%.[^%.]+$")
		control.label:SetText(opt.liveLabel(value, parent and Util.GetPath(resolved, parent) or resolved)
			or opt.label or opt.key)
	end
	local overridden = target.get(row.path) ~= nil
	if control.label then control.label:SetColor(overridden and "accent" or nil) end
	if row.reset then
		row.reset:ClearAllPoints()
		-- Right after the label's text.
		local label = control.label and control.label:GetFrame()
		if label then
			row.reset:SetPoint("LEFT", label, "LEFT", FUI.Widget.TextWidth(label) + RESET_GAP, 0)
		else
			row.reset:SetPoint("TOPRIGHT", row.region, "TOPRIGHT", 0, 0)
		end
		row.reset:SetShown(overridden)
	end
end

-- Convenience target for a plain config table (no theme, e.g. Workbench data).
function Inspector.TableTarget(schema, config, onChange, resolve)
	return UF.Store:New({
		schema = schema,
		read = function() return type(config) == "function" and config() or config end,
		changed = onChange,
	}):Target(nil, resolve)
end
