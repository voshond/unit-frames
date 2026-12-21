local _, wb = ...

-- The Workbench is load on demand and opens a window: it loads FramesUI's
-- widgets up front, since its files read widget classes (FUI.Widget) as
-- they load.
LibStub("FramesUI-1.0"):LoadWidgets()

-- The Workbench draws with FramesUI in the same preset as ClickGrid's group tools.
-- Nav header text takes the theme's accent, not Blizzard's category yellow.
local UI = LibStub("FramesUI-1.0"):New("UnitFrames_Workbench", { preset = "bagsmith",
	nav = { header = { text = "accent" } } })
wb.UI = UI

--[[
The Workbench window: a movable, resizable, closable FramesUI Panel that
remembers its position and size.
opts:
  name        global frame name (lets Escape close it)
  title
  width, height, minWidth, minHeight
  db          table where position and size are remembered
  onHide      callback
]]
local HEADER = 40

local Window = {}
Window.__index = Window
wb.Window = Window

function Window:New(parent, opts)
	local window = setmetatable({ opts = opts }, Window)
	local panel = UI:Panel(parent or UIParent, {
		name = opts.name, title = opts.title,
		width = opts.width or 600, height = opts.height or 400,
		minWidth = opts.minWidth or 300, minHeight = opts.minHeight or 200,
		movable = true, resizable = true, closable = true,
		-- Taller than the default title row: room around the search field.
		header = HEADER,
	})
	window.panel, window.title = panel, panel.title
	local frame = panel:GetFrame()
	window.frame = frame
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetPoint("CENTER")
	panel:GetHeader():HookScript("OnDragStop", function() window:SaveGeometry() end)
	panel.grip:GetFrame():HookScript("OnMouseUp", function() window:SaveGeometry() end)
	frame:SetScript("OnHide", function()
		if opts.onHide then opts.onHide(window) end
	end)
	if opts.name then tinsert(UISpecialFrames, opts.name) end
	window:RestoreGeometry()
	return window
end

function Window:GetFrame() return self.frame end
function Window:GetContent() return self.panel:GetContent() end
function Window:Show() self.frame:Show() end
function Window:Hide() self.frame:Hide() end
function Window:IsShown() return self.frame:IsShown() end
function Window:Toggle() self.frame:SetShown(not self.frame:IsShown()) end

function Window:SaveGeometry()
	local db = self.opts.db
	if not db then return end
	local point, _, relativePoint, x, y = self.frame:GetPoint(1)
	db.point = { point, relativePoint, x, y }
	db.size = { self.frame:GetSize() }
end

function Window:RestoreGeometry()
	local db = self.opts.db
	if not db then return end
	if db.size then self.frame:SetSize(db.size[1], db.size[2]) end
	if db.point then
		self.frame:ClearAllPoints()
		self.frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
	end
end
