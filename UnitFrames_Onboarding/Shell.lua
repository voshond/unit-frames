local _, ob = ...
local UF = UnitFrames
local UI = ob.UI

--[[
The guide's frame: a dimmed full-screen backdrop (Escape closes it) and a
FramesUI window split by a rail. Left of it, the numbered steps: the current
one lit in the accent, finished ones ticked in gold, and Skip for now. Right
of it, the step's title, its page, and under a rail of their own Back, what
the primary action does, a step's second action and the primary action.
Pages fade and slide in.
]]
local Shell = UF.Object:Extend("OnboardingShell")
ob.Shell = Shell

Shell.WIDTH, Shell.HEIGHT, Shell.RAIL = 1080, 680, 250
local MARGIN, HEADER, FOOTER, PAGE_GAP = 28, 84, 64, 14
Shell.PAGE_WIDTH = Shell.WIDTH - Shell.RAIL - 2 * MARGIN
Shell.PAGE_HEIGHT = Shell.HEIGHT - HEADER - FOOTER - PAGE_GAP
local NODE, NODE_GAP, NODE_TOP, LABEL_GAP = 30, 72, -128, 14
local NEXT_WIDTH, ALT_WIDTH, BACK_WIDTH, NOTE_GAP = 184, 148, 96, 16
local TRANSITION, SLIDE, RAIL_LIGHT = 0.2, 24, 0.09
-- Blizzard's class crests; the player's own when the client says which.
local CLASS_CRESTS = [[Interface\Glues\CharacterCreate\UI-CharacterCreate-Classes]]
local WARRIOR_CREST = { 0, 0.25, 0, 0.25 }

local function Ease(progress)
	return 1 - (1 - progress) ^ 3
end

local function Crest(parent)
	local icon = UI:Icon(parent, { texture = CLASS_CRESTS, size = 40 })
	local _, class = UnitClass("player")
	local coords = type(class) == "string" and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] or WARRIOR_CREST
	icon.texture:SetTexCoord(unpack(coords))
	return icon
end

-- A step on the rail: its numbered box (ticked when done), label and caption.
local function Node(rail, index, step, owner)
	local node = CreateFrame("Button", nil, rail)
	node:SetSize(Shell.RAIL - 40, NODE)
	node.box = CreateFrame("Frame", nil, node)
	node.box:SetSize(NODE, NODE)
	node.box:SetPoint("TOPLEFT")
	node.boxStyle = UI:Box(node.box, { fill = "background", border = "borderDisabled", shadow = false, halo = "outer", shine = true })
	node.number = UI:Text(node.box, { text = tostring(index), style = "label", justify = "CENTER" })
	node.number:SetPoint("CENTER", 0, 0)
	node.check = node.box:CreateTexture(nil, "OVERLAY")
	ob.Pieces.SetSymbol(node.check, "check", "gold")
	node.check:SetSize(NODE - 6, NODE - 6)
	node.check:SetPoint("CENTER")
	node.label = UI:Heading(node, { text = step.label, level = 3 })
	node.label:SetPoint("TOPLEFT", node.box, "TOPRIGHT", LABEL_GAP, -1)
	node.caption = UI:Text(node, { text = step.caption, style = "description" })
	node.caption:SetPoint("TOPLEFT", node.label:GetFrame(), "BOTTOMLEFT", 0, -3)
	node:SetScript("OnClick", function() owner:Jump(index) end)
	return node
end

function Shell:BuildRail(window, steps, owner)
	local _, texel = UI:BorderSize(window)
	local inset = self.panel.box:GetInset()
	local side = CreateFrame("Frame", nil, window)
	side:SetPoint("TOPLEFT", inset, -inset)
	side:SetPoint("BOTTOMLEFT", inset, inset)
	side:SetWidth(Shell.RAIL + 3 * texel - inset)
	local fill = side:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(UI:ColorRGBA("background"))
	-- Faint amber light falling from the top, behind the crest.
	local light = side:CreateTexture(nil, "BORDER")
	ob.Pieces.SetBloom(light, "top")
	light:SetVertexColor(UI:ColorRGBA("accent"))
	light:SetAlpha(RAIL_LIGHT)
	light:SetPoint("TOPLEFT")
	light:SetPoint("TOPRIGHT")
	light:SetHeight(110)
	self.side = side
	UI:Rail(window, { axis = "v", from = { window, "TOPLEFT", Shell.RAIL, 0 }, to = { window, "BOTTOMLEFT", Shell.RAIL, 0 },
		ends = "tee", bases = { 3, 12 }, shadow = "inner" })

	local crest = Crest(side)
	crest:SetPoint("TOPLEFT", 28, -34)
	local brand = UI:Text(side, { text = "UNITFRAMES", style = "label", color = "accent" })
	brand:SetPoint("TOPLEFT", crest:GetFrame(), "TOPRIGHT", 12, -2)
	local title = UI:Heading(side, { text = "Getting started", style = "title" })
	title:SetPoint("TOPLEFT", brand:GetFrame(), "BOTTOMLEFT", 0, -3)

	-- The line through the boxes: one rail per gap, lit up to the current step.
	local center = 28 + NODE / 2 - 3.5 * texel
	self.nodes, self.links = {}, {}
	for index, step in ipairs(steps) do
		local node = Node(side, index, step, owner)
		node:SetPoint("TOPLEFT", 28, NODE_TOP - (index - 1) * NODE_GAP)
		self.nodes[index] = node
		if index > 1 then
			local top = NODE_TOP - (index - 2) * NODE_GAP - NODE - 4
			self.links[index - 1] = UI:Rail(side, { axis = "v", from = { side, "TOPLEFT", center, top },
				to = { side, "TOPLEFT", center, top - (NODE_GAP - NODE - 8) }, ends = "fade" })
		end
	end

	self.skip = UI:Button(side, { text = "Skip for now", variant = "ghost", onClick = function() owner:Close() end })
	self.skip:SetPoint("BOTTOMLEFT", 16, 46)
	local reopen = UI:Text(side, { text = "Reopen any time: /uf welcome", style = "description" })
	reopen:SetPoint("BOTTOMLEFT", 28, 28)
end

function Shell:BuildFooter(window, owner)
	local left = Shell.RAIL
	UI:Rail(window, { axis = "h", from = { window, "BOTTOMLEFT", left, FOOTER }, to = { window, "BOTTOMRIGHT", 0, FOOTER },
		ends = "tee", bases = { 3, 12 }, shadow = "inner" })
	local y = (FOOTER - UI.theme.controls.lg) / 2
	self.back = UI:Button(window, { text = "Back", size = "lg", width = BACK_WIDTH, onClick = function() owner:Back() end })
	self.back:SetPoint("BOTTOMLEFT", left + MARGIN, y)
	self.next = UI:Button(window, { text = "", variant = "primary", size = "lg", width = NEXT_WIDTH,
		onClick = function() owner:Next() end })
	self.next:SetPoint("BOTTOMRIGHT", -MARGIN, y)
	self.alt = UI:Button(window, { text = "", size = "lg", width = ALT_WIDTH, onClick = function() owner:Alt() end })
	self.alt:SetPoint("RIGHT", self.next:GetFrame(), "LEFT", -12, 0)
	-- What the primary action does, or why it can't: between the buttons, in up to two lines.
	self.note = UI:Text(window, { style = "small", wrap = true, lines = 2, justifyV = "MIDDLE" })
	self.note:SetHeight(FOOTER - 2 * y)
end

function Shell:Init(owner, steps)
	local backdrop = CreateFrame("Frame", "UnitFramesOnboarding", UIParent)
	backdrop:SetAllPoints(UIParent)
	backdrop:SetFrameStrata("FULLSCREEN_DIALOG")
	backdrop:EnableMouse(true)
	backdrop:Hide()
	tinsert(UISpecialFrames, "UnitFramesOnboarding")
	self.frame = backdrop
	local dim = backdrop:CreateTexture(nil, "BACKGROUND")
	dim:SetAllPoints()
	dim:SetColorTexture(0, 0, 0, 0.6)
	local fade = backdrop:CreateAnimationGroup()
	local alpha = fade:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0)
	alpha:SetToAlpha(1)
	alpha:SetDuration(0.25)
	alpha:SetSmoothing("OUT")
	self.fade = fade

	self.panel = UI:Panel(backdrop, { width = Shell.WIDTH, height = Shell.HEIGHT, closable = true,
		onClose = function() owner:Close() end })
	local window = self.panel:GetFrame()
	self.window = window
	window:SetPoint("CENTER")
	window:EnableMouse(true)
	self:BuildRail(window, steps, owner)

	local left = Shell.RAIL + MARGIN
	self.title = UI:Heading(window, { style = "title" })
	self.title:SetPoint("TOPLEFT", left, -30)
	self.subtitle = UI:Paragraph(window, { width = Shell.PAGE_WIDTH })
	self.subtitle:SetPoint("TOPLEFT", self.title:GetFrame(), "BOTTOMLEFT", 0, -6)
	-- Controls a page puts beside its title.
	self.titleRow = CreateFrame("Frame", nil, window)
	self.titleRow:SetPoint("TOPRIGHT", -(MARGIN + 24), -24)
	self.titleRow:SetSize(1, 32)
	self.body = CreateFrame("Frame", nil, window)
	self.body:SetSize(Shell.PAGE_WIDTH, Shell.PAGE_HEIGHT)
	self.body:SetPoint("TOPLEFT", left, -HEADER)
	self:BuildFooter(window, owner)
end

function Shell:PlaceNote(step, index, count)
	local back = index > 1 and index < count
	local note = self.note
	note:ClearAllPoints()
	if back then
		note:SetPoint("LEFT", self.back:GetFrame(), "RIGHT", NOTE_GAP, 0)
	else
		note:SetPoint("LEFT", self.window, "BOTTOMLEFT", Shell.RAIL + MARGIN, FOOTER / 2)
	end
	note:SetPoint("RIGHT", (step.altLabel and self.alt or self.next):GetFrame(), "LEFT", -NOTE_GAP, 0)
end

-- visited: the step indices shown so far; skipped ones get no tick.
function Shell:SetStep(index, step, count, visited)
	self.title:SetText(step.title)
	self.subtitle:SetText(step.subtitle)
	self.next:SetText(step.nextLabel)
	self.alt:SetText(step.altLabel or "")
	self.alt:SetShown(step.altLabel ~= nil)
	self.back:SetShown(index > 1 and index < count)
	self:PlaceNote(step, index, count)
	self.noteText, self.messageText = nil, nil
	self:UpdateNote()
	self.skip:SetShown(index < count)
	for nodeIndex, node in ipairs(self.nodes) do
		local done, current = nodeIndex < index and visited[nodeIndex] == true, nodeIndex == index
		local box = node.boxStyle
		if current then
			box:SetColors("selected", "accent")
		elseif done then
			box:SetColors("surface", "border")
		else
			box:SetColors("background", "borderDisabled")
		end
		box:SetGlow(current, "accent")
		box:SetLight(current, "accent")
		node.number:SetShown(not done)
		node.number:SetColor(current and "heading" or "textMuted")
		node.check:SetShown(done)
		node.label:SetColor((done or current) and "heading" or "textMuted")
		node:SetEnabled(done and index < count)
		local link = self.links[nodeIndex]
		if link then link:SetColor(nodeIndex < index and "accent" or "borderDisabled") end
	end
	self.transition = { page = step.page, time = 0 }
	step.page:SetAlpha(0)
end

function Shell:UpdateNote()
	self.note:SetText(self.messageText or self.noteText or "")
	self.note:SetColor(self.messageText and "danger" or nil)
end

-- Why the primary action failed, in place of the note; nil clears it.
function Shell:SetMessage(text)
	self.messageText = text
	self:UpdateNote()
end

-- What the primary action does; a page sets it on every change, which also
-- clears an earlier failure.
function Shell:SetNote(text)
	self.noteText, self.messageText = text, nil
	self:UpdateNote()
end

function Shell:Tick(elapsed)
	local transition = self.transition
	if not transition then return end
	transition.time = transition.time + elapsed
	local eased = Ease(math.min(1, transition.time / TRANSITION))
	transition.page:SetAlpha(eased)
	transition.page:ClearAllPoints()
	transition.page:SetPoint("TOPLEFT", SLIDE * (1 - eased), 0)
	transition.page:SetSize(Shell.PAGE_WIDTH, Shell.PAGE_HEIGHT)
	if eased >= 1 then self.transition = nil end
end

function Shell:Show()
	self.frame:Show()
	self.fade:Play()
end
