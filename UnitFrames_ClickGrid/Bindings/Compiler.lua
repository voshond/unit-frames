local _, CG = ...
local UF = CG.UF
local B = { modifiers = {
	{ "none", "None", "" }, { "shift", "Shift", "shift-" }, { "ctrl", "Ctrl", "ctrl-" },
	{ "alt", "Alt", "alt-" }, { "ctrlshift", "Ctrl + Shift", "ctrl-shift-" },
	{ "altshift", "Alt + Shift", "alt-shift-" }, { "altctrl", "Alt + Ctrl", "alt-ctrl-" },
	{ "altctrlshift", "Alt + Ctrl + Shift", "alt-ctrl-shift-" },
}, buttons = { "Left", "Right", "Middle", "Button 4", "Button 5" } }
CG.Bindings = B
B.actions = {
	{ "none", "Unbound" }, { "spell", "Cast spell" }, { "macro", "Run macro" }, { "target", "Target" },
	{ "assist", "Assist" }, { "focus", "Focus" }, { "togglemenu", "Unit menu" },
}
B.ranks = { { "highest", "Highest rank" }, { "exact", "This rank" } }
-- A binding without a rank is undecided: B:SettleRanks gives it one as soon as
-- its spell is known. Until then it acts as "exact", as bindings saved before
-- the choice existed did.
B.actionSchema = {
	{ key = "action", type = "select", label = "Action", values = B.actions, default = "none" },
	{ key = "spell", type = "text", label = "Spell ID or localized name", default = "",
		hidden = function(c) return c.action ~= "spell" end,
		onSet = function(group, value) group.rank = value and B:DefaultRank(value) or nil end },
	{ key = "rank", type = "select", label = "Spell rank", values = B.ranks, default = "exact",
		tooltip = "Highest rank follows the spell as you learn new ranks. This rank keeps casting the rank the click"
			.. " casts now, for example a lower one to save mana.",
		hidden = function(c) return c.action ~= "spell" end,
		-- "This rank" is the one the click casts now, not the one once dropped.
		onSet = function(group, value, before)
			local info = value == "exact" and B:SpellInfo(before.spell, before.rank)
			if info then group.spell = tostring(info.spellID) end
		end },
	{ key = "macro", type = "text", label = "Macro name", default = "",
		hidden = function(c) return c.action ~= "macro" end },
}

-- Everything that can hold an action, in the order the settings list it. `key`
-- is its saved group and `button` the name its click has. The mouse buttons
-- come first; Bindings/Hover.lua adds the wheel and the keys.
B.MOUSE_BUTTONS = { "LeftButton", "RightButton", "MiddleButton", "Button4", "Button5" }
B.schema, B.inputs, B.inputValues = {}, {}, {}
function B:AddInput(input, defaultAction)
	local modifiers = {}
	for _, modifier in ipairs(self.modifiers) do
		local actions = {}
		for _, reaction in ipairs({ "friendly", "hostile" }) do
			actions[#actions + 1] = { key = reaction, type = "group", label = reaction, schema = self.actionSchema,
				defaults = { action = modifier[1] == "none" and defaultAction or "none" } }
		end
		modifiers[#modifiers + 1] = { key = modifier[1], type = "group", label = modifier[2], schema = actions }
	end
	self.schema[#self.schema + 1] = { key = input.key, type = "group", label = input.label, schema = modifiers }
	local index = #self.inputs + 1
	self.inputs[index], self.inputValues[index] = input, { index, input.label }
end
local DEFAULT_ACTIONS = { "target", "togglemenu" }
for button, name in ipairs(B.buttons) do
	B:AddInput({ key = "button" .. button, label = name, button = B.MOUSE_BUTTONS[button] }, DEFAULT_ACTIONS[button])
end

-- Smart casts: a trigger click on a member in the right state casts a class
-- spell instead of the click's binding. Each slot is one virtual button with
-- its class defaults; an empty spell uses them. A targeted slot's spell
-- ignores the unit attribute and acts on the current target (Ritual of
-- Summoning): the mouse press targets the unit and the release casts.
local buttonValues, modifierValues = {}, {}
for i, name in ipairs(B.buttons) do buttonValues[i] = { i, name } end
for i, modifier in ipairs(B.modifiers) do modifierValues[i] = { modifier[1], modifier[2] } end
B.modifierValues = modifierValues
B.SMART = {
	{ key = "resurrect", label = "Smart resurrect", button = 1, triggers = B.inputValues, message = "Resurrecting %t", slots = {
		{ virtual = "ufcgresooc", toggle = "outOfCombat", spell = "outOfCombatSpell", label = "out of combat",
			defaults = { DRUID = 437138, PALADIN = 7328, PRIEST = 2006, SHAMAN = 2008 } },
		{ virtual = "ufcgrescombat", toggle = "inCombat", spell = "inCombatSpell", label = "in combat",
			defaults = { DRUID = 20484 } },
	}, tooltip = "Clicking a dead friendly member with the trigger click casts a resurrection instead of the click's"
		.. " binding. Released ghosts and living members keep the normal binding. The trigger can also be the mouse"
		.. " wheel or a key." },
	{ key = "summon", label = "Smart summon", button = 3, triggers = buttonValues, message = "Summoning %t, please click the portal", slots = {
		{ virtual = "ufcgport", spell = "spell", label = "", targeted = true, defaults = { WARLOCK = 698 } },
	}, tooltip = "Clicking a living party or raid member with the trigger click casts your summoning spell on them"
		.. " instead of the click's binding. The trigger is always a mouse button: the summon needs its press and its"
		.. " release, which the wheel does not have." },
}
local function SmartOff(c) return not c.enabled end
for _, feature in ipairs(B.SMART) do
	local schema = {
		{ key = "enabled", type = "toggle", label = feature.label, default = true, tooltip = feature.tooltip },
		{ key = "button", type = "select", label = "Trigger button", default = feature.button, values = feature.triggers, hidden = SmartOff },
		{ key = "modifier", type = "select", label = "Trigger modifiers", default = "none", values = modifierValues, hidden = SmartOff },
	}
	for _, slot in ipairs(feature.slots) do
		local toggle = slot.toggle
		if toggle then
			schema[#schema + 1] = { key = toggle, type = "toggle", label = slot.label:gsub("^%l", string.upper), default = true,
				hidden = SmartOff }
		end
		schema[#schema + 1] = { key = slot.spell, type = "text", default = "",
			label = slot.label == "" and "Spell" or "Spell " .. slot.label,
			tooltip = "Spell ID or localized name. Empty uses your class's own.",
			hidden = function(c) return not c.enabled or toggle ~= nil and not c[toggle] end }
	end
	schema[#schema + 1] = { key = "announce", type = "toggle", label = "Announce in group chat", default = false, hidden = SmartOff,
		tooltip = "Say whom you cast on in raid, party or instance chat when the cast starts. Outside a group, or while the"
			.. " game blocks addon chat, nothing is sent." }
	schema[#schema + 1] = { key = "message", type = "text", label = "Message", default = feature.message,
		tooltip = "%t is the member's name. Empty uses the default message.",
		hidden = function(c) return not c.enabled or not c.announce end }
	feature.schema = schema
	B.schema[#B.schema + 1] = { key = feature.key, type = "group", label = feature.label, schema = schema }
end

-- The client's record of the spell a binding names, before overrides. A name
-- finds the highest known rank, an ID exactly its own.
function B:SpellInfo(text, rank)
	text = strtrim(text or "")
	if text == "" or not CG.Caps.spellInfo then return nil end
	local info = C_Spell.GetSpellInfo(tonumber(text) or text)
	if info and rank == "highest" and not issecretvalue(info.name) then
		info = C_Spell.GetSpellInfo(info.name) or info
	end
	if info and not issecretvalue(info.name) and not issecretvalue(info.spellID) then return info end
end

function B:ResolveSpell(text, rank)
	if strtrim(text or "") == "" or not CG.Caps.spellInfo or not CG.Caps.spellKnown then
		return nil, "Unknown or unavailable spell"
	end
	local info = self:SpellInfo(text, rank)
	if not info then return nil, "Spell information unavailable" end
	local id = info.spellID
	if CG.Caps.spellOverride then id = C_Spell.GetOverrideSpell(id) end
	if issecretvalue(id) then return nil, "Spell override unavailable" end
	local known = C_SpellBook.IsSpellKnown(id)
	if issecretvalue(known) or not known then return nil, "Not learned in this specialization" end
	return id
end

-- The rank choice a spell starts with: "highest" for the highest known rank,
-- "exact" for a lower one, nil while the spell is not known.
function B:DefaultRank(text)
	if not CG.Caps.spellRank or not self:ResolveSpell(text) then return nil end
	local highest = C_ActionBar.IsHighestSpellRank(self:SpellInfo(text).spellID)
	if issecretvalue(highest) then return nil end
	return highest and "highest" or "exact"
end

-- Decides every undecided spell binding in a saved loadout, once: bindings of
-- older versions, imported ones and ones whose spell was not known before.
function B:SettleRanks(group)
	if group.action == "spell" then
		if group.rank == nil then group.rank = self:DefaultRank(group.spell) end
		return
	end
	for _, child in pairs(group) do
		if type(child) == "table" then self:SettleRanks(child) end
	end
end

local function SpellName(id)
	local info = C_Spell.GetSpellInfo(id)
	if not info or issecretvalue(info.name) then return nil, "Spell information unavailable" end
	return info.name
end

-- The value of a binding's secure spell attribute. Blizzard casts a name as
-- the highest known rank and a number as that rank.
function B:BoundSpell(choice)
	local id, reason = self:ResolveSpell(choice.spell, choice.rank)
	if not id or choice.rank ~= "highest" then return id, reason end
	return SpellName(id)
end

local function PlayerClass()
	local _, class = UnitClass("player")
	if not issecretvalue(class) then return class end
end

-- The spell a smart slot casts, by name: a name casts the highest known
-- rank, a spell ID only that rank. Off slots and classes without a default
-- return nil without a reason.
function B:SmartSpell(cfg, slot)
	if not cfg.enabled or slot.toggle and not cfg[slot.toggle] then return nil end
	local text = strtrim(cfg[slot.spell] or "")
	if text == "" then
		local default = slot.defaults[PlayerClass()]
		if not default then return nil end
		text = tostring(default)
	end
	local id, reason = self:ResolveSpell(text)
	if not id then return nil, reason end
	return SpellName(id)
end

-- One line per feature for the binding grid: what its trigger click casts.
function B:DescribeSmart(feature, cfg)
	if not cfg.enabled then return feature.label .. ": off" end
	local parts = {}
	for _, slot in ipairs(feature.slots) do
		local name = self:SmartSpell(cfg, slot)
		if name then parts[#parts + 1] = name .. (slot.label ~= "" and " " .. slot.label or "") end
	end
	if #parts == 0 then return feature.label .. ": no spell for your class" end
	local modifier = ""
	for _, entry in ipairs(self.modifiers) do
		if entry[1] == cfg.modifier and entry[1] ~= "none" then modifier = entry[2] .. " + " end
	end
	return feature.label .. " (" .. modifier .. self.inputs[cfg.button].label .. "): " .. table.concat(parts, ", ")
end

-- The secure pre-click wrapper of every grid button. A matching trigger click
-- becomes a smart virtual button: resurrect on a dead, assistable unit that
-- has not released, in the current combat phase; summon on a living party or
-- raid member. The summon's press targets the member, and its release casts
-- only when that press aimed at the same unit; every other press is dropped,
-- because the unit button acts on both. The panel's SmartCast hears of each
-- smart cast, for its announcement. Any other click keeps its binding. Runs
-- in the restricted environment: the unit is the button's own or its cell's.
-- The wheel and the keys act on their press (Bindings/Hover.lua): it counts as
-- the click's release here, and their release is dropped. A press for a button
-- the cursor is not over means the button moved away: it frees the keys.
B.SMART_CLICK = [[
	if self:GetAttribute("ufcg-hover") and string.sub(button, 1, 9) == "ufcghover" then
		if not down then return false end
		if not self:IsUnderMouse() then
			control:SetAttribute("ufcg-hovered", nil)
			control:RunAttribute("ufcg-hover-bind")
			return false
		end
		down = false
	end
	local unit = self:GetAttribute("unit") or self:GetParent():GetAttribute("unit")
	if not unit then
		if down then return false end
		return
	end
	unit = unit .. (self:GetAttribute("unitsuffix") or "")
	local modifiers = (IsAltKeyDown() and "alt-" or "") .. (IsControlKeyDown() and "ctrl-" or "")
		.. (IsShiftKeyDown() and "shift-" or "")
	if not down and button == self:GetAttribute("ufcg-resurrect-button") and modifiers == self:GetAttribute("ufcg-resurrect-modifiers")
		and not UnitIsGhost(unit) and SecureCmdOptionParse("[@" .. unit .. ",help,dead] dead") then
		local virtual = PlayerInCombat() and "ufcgrescombat" or "ufcgresooc"
		local spell = self:GetAttribute("*spell-" .. virtual)
		if spell then
			control:CallMethod("SmartCast", virtual, unit, spell)
			return virtual
		end
	end
	if self:GetAttribute("*type-ufcgport") and button == self:GetAttribute("ufcg-summon-button") and modifiers == self:GetAttribute("ufcg-summon-modifiers")
		and unit ~= "player" and (UnitPlayerOrPetInParty(unit) or UnitPlayerOrPetInRaid(unit))
		and SecureCmdOptionParse("[@" .. unit .. ",help,nodead] alive") then
		if down then
			self:SetAttribute("ufcg-aimed", unit)
			return "ufcgportaim"
		end
		if self:GetAttribute("ufcg-aimed") ~= unit then return false end
		control:CallMethod("SmartCast", "ufcgport", unit, self:GetAttribute("*spell-ufcgport"))
		return "ufcgport"
	end
	if down then
		self:SetAttribute("ufcg-aimed", nil)
		return false
	end
]]

-- Macros are stored by name: indices shift when macros are created or
-- deleted. Account macros come first, then character macros from
-- MAX_ACCOUNT_MACROS + 1, as in Blizzard's macro UI. Same names: first wins.
function B:FindMacro(name)
	name = strtrim(name or "")
	if name == "" or not CG.Caps.macros then return nil end
	local account, character = GetNumMacros()
	local base = Constants.MacroConsts.MAX_ACCOUNT_MACROS
	for index = 1, account do
		if GetMacroInfo(index) == name then return index end
	end
	for index = base + 1, base + character do
		if GetMacroInfo(index) == name then return index end
	end
end

function B:ResolveMacro(name)
	local index = self:FindMacro(name)
	if not index then return nil, "Macro not found" end
	return index
end

-- Spells and macros dropped from the spellbook, action bars or macro window,
-- following Blizzard's click-binding UI (AddFromCursorInfo): the spell ID is
-- the fourth return, the macro index the second. The spell ID is saved as
-- text, the same intent typed IDs have, with the rank choice it starts with;
-- overrides still resolve at compile time. Returns nil, nil when the cursor is empty.
function B:DecodeCursor()
	if not CG.Caps.cursor then return nil, "Dropping actions is unavailable in this client" end
	local kind, info, _, spellID = GetCursorInfo()
	if kind == nil then return nil end
	if kind == "macro" then
		local name = CG.Caps.macros and type(info) == "number" and GetMacroInfo(info)
		if not name then return nil, "Macro information unavailable" end
		return { action = "macro", macro = name }
	end
	if kind ~= "spell" then return nil, "Only spells and macros can be dropped here" end
	if issecretvalue(spellID) or type(spellID) ~= "number" then return nil, "Spell information unavailable" end
	local spell = tostring(spellID)
	return { action = "spell", spell = spell, rank = self:DefaultRank(spell) }
end

-- Spell IDs whose rank text the client had not loaded when asked; false once
-- it has answered, so a spell without a rank is asked for once.
local awaitedText = {}

-- The client's rank text ("Rank 3") and its number, or nil for spells
-- without ranks, whose subtext is empty or a word such as "Racial".
local function RankText(id)
	if not CG.Caps.spellSubtext then return nil end
	local text = C_Spell.GetSpellSubtext(id)
	if text == nil or issecretvalue(text) then return nil end
	if text == "" and awaitedText[id] == nil then awaitedText[id] = true end
	local number = text:match("%d+")
	if number then return text, number end
end

-- SPELL_TEXT_UPDATE: whether a shown binding was waiting for this spell's rank.
function B:SpellTextLoaded(id)
	if issecretvalue(id) or not awaitedText[id] then return false end
	awaitedText[id] = false
	return true
end

local ACTION_NAMES = {}
for _, action in ipairs(B.actions) do ACTION_NAMES[action[1]] = action[2] end

-- Shown metadata for one action group; never stored in the config. `rank` is
-- the short form for the grid: "R3" for this rank only, "R3+" for the highest
-- rank, now 3.
function B:Describe(choice)
	if choice.action == "macro" then
		local name = strtrim(choice.macro or "")
		local index, reason = self:ResolveMacro(name)
		local icon = index and select(2, GetMacroInfo(index))
		return { name = name ~= "" and name or "No macro", icon = icon, inactive = index == nil,
			status = reason or "Macro" }
	end
	if choice.action ~= "spell" then
		return { name = choice.action == "none" and "Unbound" or ACTION_NAMES[choice.action] or choice.action,
			status = choice.action == "none" and "Drop a spell or macro here" or "Unit action" }
	end
	local text = strtrim(choice.spell or "")
	local described = { name = text ~= "" and text or "No spell" }
	local info = self:SpellInfo(text, choice.rank)
	if info and not issecretvalue(info.iconID) then
		described.name, described.icon = info.name, info.iconID
	end
	local id, reason = self:ResolveSpell(text, choice.rank)
	described.inactive = id == nil
	described.status = reason or "Active"
	if id and id ~= info.spellID then
		local override = C_Spell.GetSpellInfo(id)
		if override and not issecretvalue(override.name) then described.status = "Active as " .. override.name end
	end
	local rank, number
	if id then rank, number = RankText(id) end
	if rank then
		local highest = choice.rank == "highest"
		described.rank = "R" .. number .. (highest and "+" or "")
		described.status = described.status .. (highest and ", highest rank (" .. rank .. ")" or ", always " .. rank)
	end
	return described
end

-- What a saved action does now: its type, spell and macro. An action that
-- cannot work is "none", with the reason as the fourth return.
function B:ResolveAction(choice)
	local action, spell, macro, reason = choice.action, nil, nil, nil
	if action == "spell" then
		spell, reason = self:BoundSpell(choice)
	elseif action == "macro" then
		macro, reason = self:ResolveMacro(choice.macro)
	end
	if reason then action = "none" end
	return action, spell, macro, reason
end

-- A complete plan includes nil removals, including wildcard oUF defaults.
-- plan.hover holds the wheel's and the keys' part (Bindings/Hover.lua).
-- Never choose an action from live health, aura, range or cooldown values.
function B:Compile(config)
	local resolved = UF.Schema.Resolve(self.schema, config)
	local plan, errors = {}, {}
	local function Set(key, value) plan[#plan + 1] = { key = key, value = value } end
	Set("*type1", nil)
	Set("*type2", nil)
	Set("checkselfcast", false)
	Set("checkfocuscast", false)
	for button = 1, #self.buttons do
		for _, modifier in ipairs(self.modifiers) do
			local prefix, cfg = modifier[3], resolved["button" .. button][modifier[1]]
			-- helpbutton/harmbutton are always set below: each key appears once.
			for _, name in ipairs({ "type", "spell", "macro", "macrotext", "item" }) do
				Set(prefix .. name .. button, nil)
			end
			for _, reaction in ipairs({ "friendly", "hostile" }) do
				local suffix = (reaction == "friendly" and "heal" or "harm") .. button
				local remap = reaction == "friendly" and "helpbutton" or "harmbutton"
				Set(prefix .. remap .. button, suffix)
				local action, spell, macro, reason = self:ResolveAction(cfg[reaction])
				if reason then
					errors[#errors + 1] = self.buttons[button] .. " / " .. modifier[2] .. " / " .. reaction .. ": " .. reason
				end
				Set(prefix .. "type-" .. suffix, action ~= "none" and action or nil)
				Set(prefix .. "spell-" .. suffix, spell)
				Set(prefix .. "macro-" .. suffix, macro)
			end
		end
	end
	-- A feature's trigger stays unset until one of its slots has a spell.
	local triggers = {}
	for _, feature in ipairs(self.SMART) do
		local cfg, armed = resolved[feature.key], false
		for _, slot in ipairs(feature.slots) do
			local name, reason = self:SmartSpell(cfg, slot)
			if reason then
				errors[#errors + 1] = feature.label .. (slot.label ~= "" and " / " .. slot.label or "") .. ": " .. reason
			end
			armed = armed or name ~= nil
			Set("*type-" .. slot.virtual, name and (slot.targeted and "macro" or "spell") or nil)
			Set("*spell-" .. slot.virtual, name)
			if slot.targeted then
				-- The client ignores a target action set directly on a button
				-- without a click binding, so it is reached through helpbutton,
				-- as the grid's own bindings are.
				Set("*macrotext-" .. slot.virtual, name and "/cast " .. name or nil)
				Set("*helpbutton-" .. slot.virtual .. "aim", name and slot.virtual .. "target" or nil)
				Set("*type-" .. slot.virtual .. "target", name and "target" or nil)
			end
		end
		local prefix
		for _, modifier in ipairs(self.modifiers) do
			if modifier[1] == cfg.modifier then prefix = modifier[3] end
		end
		Set("ufcg-" .. feature.key .. "-button", armed and self.inputs[cfg.button].button or nil)
		Set("ufcg-" .. feature.key .. "-modifiers", armed and prefix or nil)
		if armed then triggers[self.inputs[cfg.button].key .. "." .. cfg.modifier] = true end
	end
	plan.hover = self.Hover:Compile(resolved, triggers, errors)
	return plan, errors
end

function B.SamePlan(a, b)
	if not a or #a ~= #b then return false end
	for index, attribute in ipairs(a) do
		local other = b[index]
		if attribute.key ~= other.key or attribute.value ~= other.value then return false end
	end
	return UF.Util.Equals(a.hover, b.hover)
end

-- What each frame was last given, kept off the secure frames. A plan sets
-- several hundred attributes, most of them removals; only changed ones are
-- written, so one edit does not rewrite every binding on every frame. A
-- removal the frame has never had is recorded without a write.
local applied = setmetatable({}, { __mode = "k" })
local plans = setmetatable({}, { __mode = "k" })
local presses = setmetatable({}, { __mode = "k" })
local NIL = {}

function B:Apply(frame, plan)
	assert(not InCombatLockdown(), "Click bindings must be applied outside combat")
	if plans[frame] == plan then return end
	plans[frame] = plan
	UF.Perf:Count("clickgridBindingsApply")
	local last = applied[frame]
	if not last then
		last = {}
		applied[frame] = last
		frame:RegisterForClicks("AnyUp")
		SecureHandlerWrapScript(frame, "OnClick", CG.panel, self.SMART_CLICK)
	end
	for _, attribute in ipairs(plan) do
		local value = attribute.value
		if value == nil then value = NIL end
		local previous = last[attribute.key]
		if previous == nil and value == NIL and frame:GetAttribute(attribute.key) == nil then
			last[attribute.key] = NIL
		elseif previous ~= value then
			frame:SetAttribute(attribute.key, attribute.value)
			last[attribute.key] = value
		end
	end
	self.Hover:Apply(frame, plan.hover)
	-- Mouse clicks act on release; only an armed summon also needs its button's
	-- press. The wheel and the keys act on their press.
	local button = frame:GetAttribute("ufcg-summon-button")
	local press = plan.hover.bind and "AnyDown" or button and button .. "Down"
	if presses[frame] ~= press then
		if press then frame:RegisterForClicks("AnyUp", press) else frame:RegisterForClicks("AnyUp") end
		presses[frame] = press
	end
end

function B:IsExternal()
	-- oUF integrates Clique at secure-header creation. Respect that ownership
	-- rather than fighting its registrations or changing a shared global.
	return Clique ~= nil
end
