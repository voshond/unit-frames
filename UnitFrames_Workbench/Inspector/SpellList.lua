local _, wb = ...
local UF = UnitFrames
local AuraSpells = UF.AuraSpells
local FUI = LibStub("FramesUI-1.0")

--[[
The control of a "spells" option (Core/Schema.lua): a field taking a spell
name, an ID or a dropped spell, and under it a line per listed spell with a
button that removes it.

  SpellList:New(UI, parent, {
    label, tooltip, tooltipText,
    onChange = function(list) end,   -- the new list string
    onResize = function() end,       -- an error appeared or went: lay out again
  })
]]
local SpellList = UF.Object:Extend("SpellList")
wb.SpellList = SpellList

local ROW, ICON, GAP = 24, 20, 6

function SpellList:Init(UI, parent, opts)
	self.UI, self.opts, self.list, self.rows = UI, opts, "", {}
	self.frame = CreateFrame("Frame", nil, parent)
	self.input = UI:Input(self.frame, { label = opts.label, placeholder = "Spell name or ID, or drop a spell",
		onSubmit = function(_, text) self:Submit(text) end })
	self.input:SetPoint("TOPLEFT")
	self.label = self.input.label
	-- A drag ends in OnReceiveDrag; a spell picked up by a click is put down by another.
	for _, target in ipairs({ self.input.edit, self.input.control }) do
		target:SetScript("OnReceiveDrag", function() self:Receive() end)
		target:HookScript("OnMouseUp", function() self:Receive() end)
	end
	FUI.Widget.AttachTooltip(self.input.edit, opts.tooltip, opts.tooltipText)
	self.frame:HookScript("OnSizeChanged", function(_, width)
		if width == self.width then return end
		self.width = width
		self.input:SetWidth(width)
		self:Layout()
	end)
	self:Layout()
end

function SpellList:Fail(reason)
	self.input:SetError(reason)
	self:Layout()
	self.opts.onResize()
end

-- Saves `list`, or shows why there is none. Spells already listed change
-- nothing: an inherited list stays inherited.
function SpellList:Commit(list, reason)
	if not list then return self:Fail(reason) end
	self:Clear()
	if list ~= self.list then
		self.opts.onChange(list)
	else
		self.opts.onResize()
	end
end

function SpellList:Clear()
	self.input:SetError(nil)
	self.input:SetText("")
	self:Layout()
end

function SpellList:Submit(text)
	self:Commit(AuraSpells.AddText(self.list, text))
end

function SpellList:Receive()
	local spellID, reason = AuraSpells.FromCursor()
	if spellID then
		ClearCursor()
		self:Commit(AuraSpells.Add(self.list, spellID))
	elseif reason then
		self:Fail(reason)
	end
end

function SpellList:CreateRow(index)
	local row = { frame = CreateFrame("Frame", nil, self.frame) }
	row.frame:SetHeight(ROW)
	row.icon = self.UI:Icon(row.frame, { size = ICON })
	row.icon:SetPoint("LEFT")
	row.remove = self.UI:IconButton(row.frame, { glyph = "close", size = "xs", variant = "ghost", inset = false,
		tooltip = "Remove from the list",
		onClick = function() self.opts.onChange(AuraSpells.Remove(self.list, row.spellID)) end })
	row.remove:SetPoint("RIGHT")
	row.name = self.UI:Text(row.frame, { style = "body" })
	row.name:GetFrame():SetWordWrap(false)
	row.name:SetPoint("LEFT", row.icon:GetFrame(), "RIGHT", GAP, 0)
	row.name:SetPoint("RIGHT", row.remove:GetFrame(), "LEFT", -GAP, 0)
	self.rows[index] = row
	return row
end

function SpellList:SetValue(list)
	if list == self.list then return end
	self.list = list
	local ids = AuraSpells.IDs(list)
	for index, spellID in ipairs(ids) do
		local row = self.rows[index] or self:CreateRow(index)
		row.spellID = spellID
		local name, texture = AuraSpells.Describe(spellID)
		row.name:SetText(name)
		row.icon:SetTexture(texture or QUESTION_MARK_ICON)
		row.frame:Show()
	end
	for index = #ids + 1, #self.rows do self.rows[index].frame:Hide() end
	self.count = #ids
	self:Layout()
end

function SpellList:Layout()
	local height = self.input:GetHeight()
	for index = 1, self.count or 0 do
		local row = self.rows[index].frame
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -(height + GAP + (index - 1) * ROW))
		row:SetPoint("RIGHT", self.frame, "RIGHT", 0, 0)
	end
	if (self.count or 0) > 0 then height = height + GAP + self.count * ROW end
	self.frame:SetHeight(height)
end

function SpellList:GetFrame() return self.frame end
function SpellList:GetHeight() return self.frame:GetHeight() end
function SpellList:SetGlow(...) self.input:SetGlow(...) end

-- The page closes: a refused entry does not wait there.
function SpellList:ClearFocus()
	self.input:ClearFocus()
	if self.input:GetError() then self:Clear() end
end

function SpellList:Release()
	for _, row in ipairs(self.rows) do
		row.icon:Release()
		row.name:Release()
		row.remove:Release()
	end
	self.input:Release()
	self.frame:Hide()
	self.frame:ClearAllPoints()
end
