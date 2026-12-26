local _, wb = ...
local UF = UnitFrames
local Util = UF.Util

--[[
Builds a panel of FramesUI controls from a schema (see Core/Schema.lua) and
keeps it in sync with a config. The Workbench's settings column.

  inspector:SetTarget(target, cacheKey, groupPath)

With groupPath (e.g. "health.bar", "" for the top level) only that group's own
options are shown, not its sub-groups: one settings section at a time.
Without it, the whole schema is shown with nested groups as headers.
groupPath may also be { paths = { "range", "readyCheck", ... }, revision? }:
a presentation page referring to existing groups or individual option paths.

  target = {
    schema   = schema,
    get      = function(path) end        -- raw value at path, nil = inherited/default
    set      = function(path, value) end  -- value nil = reset to inherited/default
    resolved = function() end              -- effective values (same shape as schema)
    invoke   = function(path) end          -- optional UI action on the current target; may
                                           -- return the settings path to show next
    revision = value                       -- optional; change when schema structure changes
    resets   = false                       -- optional; a form whose values are never overridden
  }

Controls are built once per cacheKey and reused when switching back.
Options whose value is set (not inherited) show their label in the accent
colour and get a reset button.

Extra option types understood only here:
  action     { key, type = "action", label } -> target.invoke(path)
  actionslot { key, type = "actionslot", label, accept, describe, empty, extras }
             -> a FramesUI ActionSlot drop target (see FramesUI's Components/ActionSlot.lua).
             It needs target.set to return true, or false plus a reason.
]]
local Inspector = {}
Inspector.__index = Inspector
wb.Inspector = Inspector
wb.Workbench.Inspector = Inspector

function Inspector:New(parent)
	local inspector = setmetatable({ pages = {} }, Inspector)
	inspector.scroll = wb.UI:ScrollArea(parent, {})
	inspector.frame = inspector.scroll:GetFrame()
	inspector.empty = wb.UI:Text(inspector.scroll:GetContent(), { style = "muted",
		text = "Nothing to set here; pick a section below it." })
	inspector.empty:SetPoint("TOPLEFT", 0, -4)
	-- Row widths depend on the panel width.
	inspector.frame:HookScript("OnSizeChanged", function() inspector:Refresh() end)
	-- The content narrows when the scroll bar shows and widens when it goes.
	inspector.scroll:GetContent():HookScript("OnSizeChanged", function(content)
		if content:GetWidth() ~= inspector.width then inspector:Refresh() end
	end)
	return inspector
end

function Inspector:GetFrame() return self.frame end
function Inspector:SetPoint(...) self.frame:SetPoint(...) end
function Inspector:ClearAllPoints() self.frame:ClearAllPoints() end
function Inspector:Show() self.frame:Show() end
function Inspector:Hide() self.frame:Hide() end
function Inspector:SetShown(shown) self.frame:SetShown(shown) end
function Inspector:IsShown() return self.frame:IsShown() end

function Inspector:ClearTarget()
	if self.page then
		self:ClearReveal()
		self:FinishEditing()
		self.page.scrollOffset = self.scroll:GetScroll()
		self.page.frame:Hide()
		self.page.target = nil
		self.page = nil
	end
	self.empty:Hide()
end

function Inspector:FinishEditing()
	if not self.page then return end
	for _, row in ipairs(self.page.rows) do
		local control = row.control
		if control then
			if control.Close then control:Close() end
			if control.ClearFocus then control:ClearFocus() end
			if control.ClosePicker then control:ClosePicker() end
		end
	end
end

function Inspector:SetTarget(target, cacheKey, groupPath)
	self:ClearTarget()
	cacheKey = cacheKey or target
	local page = self.pages[cacheKey]
	local selection = type(groupPath) == "table" and groupPath or nil
	local path = not selection and groupPath or nil
	if not page or page.revision ~= target.revision or page.groupPath ~= path
		or not Util.Equals(page.selection, selection) then
		if page then self:DiscardPage(page) end
		page = self:BuildPage(target, groupPath)
		self.pages[cacheKey] = page
	end
	page.target = target
	self.page = page
	page.frame:Show()
	self:Refresh()
	self.scroll:ScrollTo(page.scrollOffset or 0, true)
end

function Inspector:DiscardPage(page)
	page.target = nil
	for _, row in ipairs(page.rows) do
		if row.control then row.control:Release() end
		if row.sourceLink then row.sourceLink:Release() end
		if row.resetButton then row.resetButton:Release() end
		if row.widget then row.widget:Release() end
	end
	page.rows = {}
	page.frame:Hide()
	page.frame:ClearAllPoints()
end
