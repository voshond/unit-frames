local _, CG = ...
local UF = CG.UF

-- Every ClickGrid setting change restyles the open ClickGrid preview.
local REFRESH_ON = {
	{ "ClickGridConfigChanged", notifyOnly = true },
	{ "ThemeChanged", notifyOnly = true },
}

local function Report(reason)
	CG:Print(reason)
end

local function SharedMemberPath(path)
	local root = path:match("^[^%.]+")
	return root == "auras" or root == "auraBar" or root == "categoryAuras" or root == "range"
		or root == "readyCheck" or root == "readyCheckIcon" or root == "raidTarget" or root == "pvp" or root == "classification"
		or root == "lowHealth"
end

function CG:RegisterWorkbench()
	local wb = UF.Workbench
	if not wb or not self.started or wb.entries["clickgrid.panel"] then return end
	wb:BeginRegistration()
	local data = {
		schema = {
			{ key = "source", type = "select", label = "Source", default = "static",
				values = { { "static", "Static" }, { "animated", "Animated" }, { "live", "Live group (bars and auras)" } } },
			{ key = "count", type = "range", label = "Sample members", min = 1, max = 40, step = 1, default = 5,
				hidden = function(d) return d.source == "live" end },
			{ key = "readyCheck", type = "select", label = "Ready check", default = "off",
				values = { { "off", "None" }, { "check", "Ready check" } },
				hidden = function(d) return d.source == "live" end,
				tooltip = "Sample ready check with mixed answers: bar tints and the ready check icon. Static holds the answers; Animated lets members answer one after another, then ends the check and fades out. A live check needs a group." },
			{ key = "categoryAuras", type = "toggle", label = "Crowd control & defensives", default = true,
				hidden = function(d) return d.source == "live" end,
				tooltip = "Some sample members show crowd control or a defensive in the centre. Animated rotates them, with gaps." },
			{ key = "lowHealth", type = "toggle", label = "Low health", default = false,
				hidden = function(d) return d.source ~= "static" end,
				tooltip = "Drops every sample member but the first to 20% health, to preview the low health warning. Dead members show none. Animated moves everyone's health by itself." },
		},
		update = function(handle, values) handle:ShowData(values) end,
		tick = function(handle, values, _, elapsed) handle.data = values; handle:Tick(elapsed) end,
	}
	local function Create(stage) return CG.Preview:New(stage) end
	wb:Register({ id = "clickgrid.panel", name = "Panel layout, auras & states", category = "Party & raid (ClickGrid)", autoSize = true, fitToStage = true,
		size = { 500, 500 }, create = Create, data = data, refreshOn = REFRESH_ON,
		scope = "ClickGrid panel",
		settingsTargets = function() return {
			{ id = "style", storeId = "clickgrid.panel", schema = CG.Config.schema, scope = "ClickGrid panel indicators and tracked buffs" },
			{ id = "member", storeId = "clickgrid.member", schema = CG:StyleSchema("member"), include = SharedMemberPath,
				scope = "All ClickGrid members", target = function() return CG.Config.styles.member:Target(Report) end },
		} end,
		styleTarget = function() return CG.Config.settings:Target(Report) end,
		reset = function() CG.Config.settings:Reset() end,
	})
	local names = { member = "Member frames", target = "Member targets", pet = "Pets" }
	local scopes = { member = "All ClickGrid members", target = "Each ClickGrid member's target", pet = "Group pets" }
	for _, kind in ipairs({ "member", "target", "pet" }) do
		local styleKind = kind
		wb:Register({ id = "clickgrid." .. styleKind, name = names[styleKind],
			category = "Party & raid (ClickGrid)", autoSize = true, fitToStage = true, size = { 500, 500 }, create = Create, data = data,
			scope = scopes[styleKind],
			settingsTargets = function() return { { id = "style", schema = CG:StyleSchema(styleKind),
				include = function(path) return styleKind ~= "member" or not SharedMemberPath(path) end } } end,
			links = styleKind == "member" and {
				{ id = "@auras", label = "Buffs & debuffs", entryId = "clickgrid.panel" },
				{ id = "@states", label = "Indicators & states", entryId = "clickgrid.panel" },
			} or nil,
			refreshOn = REFRESH_ON,
			styleTarget = function() return CG.Config.styles[styleKind]:Target(Report) end,
			reset = function() CG.Config.styles[styleKind]:Reset() end,
		})
	end
	self:RegisterBuffPresetEntry(wb)
	self:RegisterBindingEntry(wb)
	wb:EndRegistration()
end

-- Named buff sets instead of spell IDs: the choice is written straight into
-- the member style and the buff markers; the cards show every placement.
function CG:RegisterBuffPresetEntry(wb)
	local Presets = self.BuffPresets
	local selection
	local function Current()
		selection = selection or Presets.Current()
		return selection
	end
	local schema = {
		{ key = "preset", type = "select", label = "Buff set", default = Presets.DEFAULT.preset, values = Presets.Values(),
			tooltip = "My heals & shields: your own HoTs, shields and heal procs, every rank. Externals & defensives and"
				.. " raid buffs: anyone's. Spells come from the buff catalogue, so no spell IDs are needed." },
		{ key = "placement", type = "select", label = "Placement", default = Presets.DEFAULT.placement, values = Presets.PLACEMENTS,
			tooltip = "Where the set shows on every member. The set leaves the other places."
				.. " Inside and Markers replace the buff markers you have; edit the result under Buffs & debuffs." },
		{ key = "side", type = "select", label = "Side", default = Presets.DEFAULT.side, values = Presets.SIDES,
			hidden = function(c) return c.placement ~= "outside" end },
	}
	wb:Register({ id = "clickgrid.buffs", name = "Healing buffs", category = "Party & raid (ClickGrid)",
		autoSize = true, fitToStage = true, size = { 710, 160 },
		scope = "All ClickGrid members: buff set and placement",
		refreshOn = { "ClickGridConfigChanged", "ThemeChanged" },
		settingsTargets = function() return { { id = "style", schema = schema } } end,
		keepStage = true,
		create = function(stage)
			selection = nil
			local handle = CG.BuffShowcase:New(stage, wb.UI)
			handle.selection = Current()
			function handle:Suspend() self.frame:Hide() end
			-- Starts from the saved set again.
			function handle:Resume()
				selection = nil
				self.selection = Current()
				self.frame:Show()
			end
			return handle
		end,
		styleTarget = function(handle)
			return { schema = schema,
				get = function(path) return Current()[path] end,
				set = function(path, value)
					local current = Current()
					current[path] = value or Presets.DEFAULT[path]
					local ok, reason = Presets.Apply(current.preset, current.placement, current.side)
					if not ok then Report(reason) end
					handle:Apply()
					return ok, reason
				end,
				resolved = function() return UF.Util.Copy(Current()) end }
		end,
		reset = function()
			selection = UF.Util.Copy(Presets.DEFAULT)
			Presets.Apply(selection.preset, selection.placement, selection.side)
		end,
	})
end

function CG:RegisterBindingEntry(wb)
	local B = self.Bindings
	local editor = { button = 1, modifier = "none" }
	-- Openers are disabled in combat rather than queueing a window to open later.
	local extras = {}
	if self.Caps.spellBook then
		extras[#extras + 1] = { text = "Spellbook", combatLocked = true,
			tooltip = "Open the spellbook to drag a spell from it. Unavailable in combat.",
			onClick = function() PlayerSpellsUtil.OpenToSpellBookTab() end }
	end
	if self.Caps.macroFrame then
		extras[#extras + 1] = { text = "Macros", combatLocked = true,
			tooltip = "Open the macro window to drag a macro from it. Unavailable in combat.",
			onClick = function() ShowMacroFrame() end }
	end
	-- The editor-only drop slot shows and replaces its whole reaction group;
	-- the action list and typed spell remain the manual alternative.
	local function ReactionSchema(reaction)
		return UF.Schema.Concat({
			{ key = "drop", type = "actionslot", label = reaction == "friendly" and "Friendly action" or "Hostile action",
				tooltip = "Drop a spell or macro from your spellbook, action bars or macro window, or click here while"
					.. " carrying one. It is used on " .. reaction .. " units only, whatever the spell itself does.",
				accept = function() return B:DecodeCursor() end,
				describe = function(choice) return B:Describe(choice) end,
				empty = { action = "none" }, extras = extras },
		}, B.actionSchema)
	end
	local schema = {
		{ key = "button", type = "select", label = "Input", default = 1, values = B.inputValues,
			tooltip = "A mouse button, the mouse wheel or a key. The wheel and keys work while the cursor is over a member,"
				.. " a member's target or a pet of the group panel. Everywhere else they keep their normal job." },
		{ key = "hoverkey", type = "select", label = "Key", default = "none", values = B.keyValues,
			tooltip = "The key this slot uses, with each modifier that has an action below.",
			hidden = function(c) return not B.inputs[c.button].slot end },
		{ key = "modifier", type = "select", label = "Modifiers", default = "none", values = B.modifierValues },
		{ key = "friendly", type = "group", label = "Friendly unit", schema = ReactionSchema("friendly") },
		{ key = "hostile", type = "group", label = "Hostile unit", schema = ReactionSchema("hostile") },
	}
	-- Smart casts are per specialization like the grid, not per grid cell.
	local smart = {}
	for _, feature in ipairs(B.SMART) do
		schema[#schema + 1] = { key = feature.key, type = "group", label = feature.label, schema = feature.schema }
		smart[feature.key] = true
	end
	local function SmartPath(path)
		local feature, field = path:match("^(%w+)%.(.+)$")
		if smart[feature] then return feature, field end
	end
	local function Selected()
		local all = UF.Schema.Resolve(B.schema, CG.Config:GetBindings())
		local selected = UF.Util.Copy(all[B.inputs[editor.button].key][editor.modifier])
		selected.button, selected.modifier = editor.button, editor.modifier
		selected.hoverkey = all.hoverkeys[B.inputs[editor.button].key]
		for key in pairs(smart) do selected[key] = all[key] end
		for _, reaction in ipairs({ "friendly", "hostile" }) do
			local choice = selected[reaction]
			choice.drop = { action = choice.action, spell = choice.action == "spell" and choice.spell or nil,
				rank = choice.action == "spell" and choice.rank or nil,
				macro = choice.action == "macro" and choice.macro or nil }
		end
		return selected
	end
	local REACTIONS = {
		{ key = "friendly", tag = "F", color = "success", label = "Friendly" },
		{ key = "hostile", tag = "H", color = "danger", label = "Hostile" },
	}
	-- The grid fills the stage: column widths and row heights follow it, between
	-- these bounds; the stage scale only zooms the content.
	local SWITCH_HEIGHT, NOTE_HEIGHT, HEADER_HEIGHT, LABEL_WIDTH, GAP, ICON_SIZE, RANK_WIDTH = 30, 66, 16, 84, 3, 12, 26
	local MIN_WIDTH, MIN_HEIGHT, MAX_HEIGHT = 64, 30, 52
	-- The grid shows one group of inputs, the edited one's; its columns are reused.
	local COLUMNS = 0
	for _, inputs in ipairs(B.inputGroups) do COLUMNS = math.max(COLUMNS, inputs.count) end
	wb:Register({ id = "clickgrid.bindings", name = "Click spells", category = "Party & raid (ClickGrid)", fillStage = true,
		scope = "Current ClickGrid specialization; friendly and hostile clicks, wheel and keys",
		settingsTargets = function() return { { id = "style", schema = schema } } end,
		destinations = { { label = "Click-spell binding editor", aliases = "left click mouse wheel key keybind hover heal friendly hostile specialization drag drop spell macro",
			pageId = "@bindings", hint = "Select a grid cell to edit its friendly or hostile action for the current specialization. Clique may own live clicks." } },
		size = { 700, 460 }, refreshOn = { "ClickGridConfigChanged", "ClickGridBindingsCompiled" },
		keepStage = true,
		create = function(stage)
			local UI = wb.UI -- the Workbench window's FramesUI context
			local handle = { frame = CreateFrame("Frame", nil, stage), cells = {}, columns = {}, rows = {} }
			local frame = handle.frame
			frame:SetSize(700, 460)
			local note = UI:Text(frame, { style = "small", wrap = true, justifyV = "TOP" })
			handle.note = note
			note:SetPoint("TOPLEFT")
			note:SetPoint("TOPRIGHT")
			note:SetHeight(NOTE_HEIGHT)
			local groups = {}
			for index, inputs in ipairs(B.inputGroups) do groups[index] = { value = index, label = inputs.label } end
			handle.switch = UI:SegmentButton(frame, { options = groups, value = 1, size = "sm",
				onChange = function(_, group)
					editor.button, handle.message = B.inputGroups[group].first, nil
					wb:RefreshInspector()
					handle:Apply()
				end })
			handle.switch:SetPoint("TOPLEFT", frame, "TOPLEFT", LABEL_WIDTH + GAP, -NOTE_HEIGHT)

			-- Spells dropped onto a line, or a click while carrying one, bind that
			-- line's cell and reaction at once; the line's slot clears the cursor only
			-- after saving. A rejected cursor (value nil) only says why.
			function handle:Receive(line, value, reason)
				if not frame:IsShown() then return false end
				-- Set before saving: a saved change redraws the grid through its config event.
				editor.button, editor.modifier, self.message = line.button, line.modifier, nil
				local ok = false
				if value then ok, reason = CG.Config:SetAction(line.button, line.modifier, line.reaction, value) end
				wb:SelectSection(line.reaction)
				if not ok then
					self.message = reason or "The action could not be saved."
					self:Apply()
				end
				return ok, reason
			end
			-- A click with an empty cursor opens the line's settings page instead.
			function handle:Select(line)
				if not frame:IsShown() then return end
				editor.button, editor.modifier, self.message = line.button, line.modifier, nil
				wb:SelectSection(line.reaction)
				wb:RefreshInspector()
				self:Apply()
			end
			local function ShowTooltip(tooltip, line)
				local info = line.info
				tooltip:SetText(B:InputLabel(line.button, handle.resolved) .. " / " .. line.title, 1, 1, 1)
				tooltip:AddLine(info.name, 1, 1, 1)
				local r, g, b = UI:ColorRGBA(info.inactive and "danger" or "textMuted")
				tooltip:AddLine(info.status, r, g, b)
				tooltip:AddLine("Drop a spell or macro here, or click with one on the cursor. Click to edit this binding.",
					nil, nil, nil, true)
			end
			-- One reaction of a cell: its tag, a compact drop slot, then the rank a
			-- spell casts. The whole row right of the tag takes drops and clicks.
			local function CreateLine(cell, modifier, reaction)
				local line = { modifier = modifier[1], reaction = reaction.key,
					title = modifier[2] .. " / " .. reaction.label }
				line.frame = CreateFrame("Frame", nil, cell)
				line.tag = UI:Text(line.frame, { text = reaction.tag, style = "small", color = reaction.color })
				line.tag:SetPoint("LEFT", line.frame, "LEFT", 4, 0)
				line.slot = UI:ActionSlot(line.frame, { compact = true, size = ICON_SIZE,
					accept = function()
						-- Without cursor access a click only selects, as with an empty cursor.
						if not CG.Caps.cursor then return nil end
						local value, reason = B:DecodeCursor()
						if value == nil and reason then handle:Receive(line, nil, reason) end
						return value, reason
					end,
					describe = function(choice) return B:Describe(choice) end,
					onChange = function(value) return handle:Receive(line, value) end,
					onSelect = function() handle:Select(line) end,
					tooltip = function(tooltip) ShowTooltip(tooltip, line) end,
				})
				line.slot:SetPoint("LEFT", line.frame, "LEFT", 14, 0)
				line.rank = UI:Text(line.frame, { style = "small", color = "textMuted", justify = "RIGHT" })
				line.rank:SetPoint("RIGHT", line.frame, "RIGHT", -3, 0)
				line.rank:SetWidth(RANK_WIDTH)
				return line
			end
			-- The slot gives up its right end only to a rank, but still takes its clicks.
			local function ShowRank(line, rank)
				local width = rank and RANK_WIDTH or 0
				line.rank:SetText(rank or "")
				line.slot:SetPoint("RIGHT", line.frame, "RIGHT", -3 - width, 0)
				line.slot.slot:SetHitRectInsets(0, -width, 0, 0)
			end
			local function Label(justify)
				return UI:Text(frame, { style = "small", justify = justify })
			end
			for column = 1, COLUMNS do handle.columns[column] = Label("CENTER") end
			for row, modifier in ipairs(B.modifiers) do
				handle.rows[row] = Label("RIGHT")
				handle.rows[row]:SetText((modifier[2]:gsub(" %+ ", "+")))
				for column = 1, COLUMNS do
					local cell = CreateFrame("Frame", nil, frame)
					cell.box = UI:Box(cell, { fill = "surface", border = "border" })
					cell.lines = {}
					for _, reaction in ipairs(REACTIONS) do
						cell.lines[reaction.key] = CreateLine(cell, modifier, reaction)
					end
					handle.cells[row .. ":" .. column] = cell
				end
			end

			function handle:Layout()
				local width, height = frame:GetSize()
				local columns, rows = COLUMNS, #B.modifiers
				local cellWidth = math.max(MIN_WIDTH, math.floor((width - LABEL_WIDTH - GAP * columns) / columns))
				local top = NOTE_HEIGHT + SWITCH_HEIGHT + HEADER_HEIGHT
				local cellHeight = math.floor((height - top - GAP * rows) / rows)
				cellHeight = math.min(MAX_HEIGHT, math.max(MIN_HEIGHT, cellHeight))
				local lineHeight = math.floor((cellHeight - 2) / 2)
				for column, label in ipairs(self.columns) do
					local x = LABEL_WIDTH + GAP + (column - 1) * (cellWidth + GAP)
					label:ClearAllPoints()
					label:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", x, -top)
					label:SetWidth(cellWidth)
				end
				for row, label in ipairs(self.rows) do
					local y = top + (row - 1) * (cellHeight + GAP)
					label:ClearAllPoints()
					label:SetPoint("RIGHT", frame, "TOPLEFT", LABEL_WIDTH, -y - cellHeight / 2)
					label:SetWidth(LABEL_WIDTH)
					for column = 1, columns do
						local cell = self.cells[row .. ":" .. column]
						cell:ClearAllPoints()
						cell:SetPoint("TOPLEFT", frame, "TOPLEFT", LABEL_WIDTH + GAP + (column - 1) * (cellWidth + GAP), -y)
						cell:SetSize(cellWidth, cellHeight)
						for index, reaction in ipairs(REACTIONS) do
							local line = cell.lines[reaction.key].frame
							line:ClearAllPoints()
							line:SetPoint("TOPLEFT", cell, "TOPLEFT", 1, -1 - (index - 1) * lineHeight)
							line:SetPoint("RIGHT", cell, "RIGHT", -1, 0)
							line:SetHeight(lineHeight)
						end
					end
				end
			end
			frame:SetScript("OnSizeChanged", function() handle:Layout() end)

			function handle:Apply()
				local owner = B:IsExternal() and "Clique owns live clicks. These saved bindings are inactive while Clique is loaded."
					or "Drop a spell or macro from your spellbook, action bars or macro window onto a friendly (F) or hostile (H)"
						.. " line, or click a line to edit it. Mouse buttons act on release, the wheel and keys on their press."
				local errors = CG.bindingErrors or {}
				local all = UF.Schema.Resolve(B.schema, CG.Config:GetBindings())
				self.resolved = all
				note:SetText(owner .. "\nSpecialization: " .. CG.Config:SpecKey() .. ((CG.pending or CG.pendingBindings) and " — changes pending until combat ends" or "")
					.. "\n" .. B:DescribeSmart(B.SMART[1], all.resurrect) .. " · " .. B:DescribeSmart(B.SMART[2], all.summon)
					.. (#errors > 0 and "\n" .. errors[1] .. (#errors > 1 and " (and " .. (#errors - 1) .. " more inactive bindings)" or "") or "")
					.. (self.message and "\n|cffff5a4d" .. self.message .. "|r" or ""))
				local group = B:InputGroup(editor.button)
				local inputs = B.inputGroups[group]
				self.switch:SetValue(group)
				for column, label in ipairs(self.columns) do
					label:SetText(column <= inputs.count and B:InputLabel(inputs.first + column - 1, all) or "")
				end
				for row, modifier in ipairs(B.modifiers) do
					for column = 1, COLUMNS do self.cells[row .. ":" .. column]:SetShown(column <= inputs.count) end
					for column = 1, inputs.count do
						local cell, button = self.cells[row .. ":" .. column], inputs.first + column - 1
						local selected = editor.button == button and editor.modifier == modifier[1]
						cell.box:SetColors(false, selected and "accent" or "border")
						for _, reaction in ipairs(REACTIONS) do
							local line, choice = cell.lines[reaction.key], all[B.inputs[button].key][modifier[1]][reaction.key]
							line.button = button
							line.info = B:Describe(choice)
							line.slot:SetValue(choice)
							ShowRank(line, line.info.rank)
							-- The compact slot only greys an inactive icon; its name says so too.
							line.slot.name:SetColor(line.info.inactive and "danger" or choice.action == "none" and "textMuted" or nil)
						end
					end
				end
				self:Layout()
			end
			function handle:Suspend()
				self.message = nil
				frame:Hide()
			end
			function handle:Resume() frame:Show() end
			handle:Apply()
			return handle
		end,
		styleTarget = function(handle)
			return { schema = schema,
				get = function(path)
					if path == "button" or path == "modifier" then return editor[path] end
					local key = B.inputs[editor.button].key
					if path == "hoverkey" then return UF.Util.GetPath(CG.Config:GetBindings(), "hoverkeys." .. key) end
					if SmartPath(path) then return UF.Util.GetPath(CG.Config:GetBindings(), path) end
					-- A drop slot is overridden when its whole group is.
					path = path:gsub("%.drop$", "")
					return UF.Util.GetPath(CG.Config:GetBindings(), key .. "." .. editor.modifier .. "." .. path)
				end,
				-- Returns the save result: drop slots clear the cursor only on success
				-- and show their own rejection reason.
				set = function(path, value)
					local ok, reason = true, nil
					if path == "button" or path == "modifier" then editor[path] = value or (path == "button" and 1 or "none")
					elseif path == "hoverkey" then
						ok, reason = CG.Config:SetHoverKey(editor.button, value)
						if not ok then Report(reason) end
					elseif SmartPath(path) then
						ok, reason = CG.Config:SetSmart(SmartPath(path), value)
						if not ok then Report(reason) end
					else
						local reaction, field = path:match("^(%w+)%.(%w+)$")
						if field == "drop" then
							ok, reason = CG.Config:SetAction(editor.button, editor.modifier, reaction, value)
						else
							ok, reason = CG.Config:SetBinding(editor.button, editor.modifier, reaction, field, value)
							if not ok then Report(reason) end
						end
					end
					-- Saved changes redraw the grid through their config event.
					if not ok or path == "button" or path == "modifier" then handle:Apply() end
					return ok, reason
				end,
				resolved = Selected }
		end,
		reset = function() CG.Config.bindings:Reset() end,
	})
end
