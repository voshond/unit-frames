local _, CG = ...
local B = CG.Bindings

--[[
The mouse wheel and keys as inputs, while the cursor is over a grid button.

They are no clicks, so they need key bindings, which only secure code can
change in combat. Secure wrappers of a button's OnEnter, OnLeave and OnHide
write its name on the panel ("ufcg-hovered") and run the panel's
"ufcg-hover-bind" snippet. The snippet clears the panel's override bindings,
then binds every used key to a click on the named button. The panel owns them
all, so one clear frees every key, also those of a button that never heard
OnLeave.

A bound key clicks with its input's own button name ("ufcghoverkey1"), which
the attributes below give an action the way Compiler.lua does for the mouse.
Only used combinations are bound: the others keep their normal job.
]]
local Hover = {}
B.Hover = Hover

local KEY_SLOTS = 10

B:AddInput({ key = "wheelup", label = "Wheel up", button = "ufcghoverwheelup", binding = "MOUSEWHEELUP" })
B:AddInput({ key = "wheeldown", label = "Wheel down", button = "ufcghoverwheeldown", binding = "MOUSEWHEELDOWN" })

-- The keys a slot can have, by binding name. Escape and the modifiers are left out.
local keyValues, keyLabels = { { "none", "No key" } }, {}
local function AddKey(key, label)
	keyValues[#keyValues + 1] = { key, label or key }
	keyLabels[key] = label or key
end
for letter in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890"):gmatch(".") do AddKey(letter) end
for number = 1, 12 do AddKey("F" .. number) end
for symbol in ("`-=[];',./\\"):gmatch(".") do AddKey(symbol) end
for _, key in ipairs({ { "SPACE", "Space" }, { "TAB", "Tab" }, { "INSERT", "Insert" }, { "DELETE", "Delete" },
	{ "HOME", "Home" }, { "END", "End" }, { "PAGEUP", "Page up" }, { "PAGEDOWN", "Page down" },
	{ "UP", "Arrow up" }, { "DOWN", "Arrow down" }, { "LEFT", "Arrow left" }, { "RIGHT", "Arrow right" } }) do
	AddKey(key[1], key[2])
end
for number = 0, 9 do AddKey("NUMPAD" .. number, "Numpad " .. number) end
B.keyValues = keyValues

local slots = {}
for slot = 1, KEY_SLOTS do
	local key, label = "key" .. slot, "Key " .. slot
	B:AddInput({ key = key, label = label, button = "ufcghover" .. key, slot = true })
	slots[slot] = { key = key, type = "select", label = label, values = keyValues, default = "none" }
end
B.schema[#B.schema + 1] = { key = "hoverkeys", type = "group", label = "Keys", schema = slots }

-- The parts of B.inputs the binding grid shows at a time.
B.inputGroups = {
	{ label = "Mouse", first = 1, count = #B.buttons },
	{ label = "Wheel", first = #B.buttons + 1, count = 2 },
	{ label = "Keys 1-5", first = #B.buttons + 3, count = 5 },
	{ label = "Keys 6-10", first = #B.buttons + 8, count = 5 },
}

function B:InputGroup(index)
	for group, inputs in ipairs(self.inputGroups) do
		if index < inputs.first + inputs.count then return group end
	end
end

-- An input's name in the settings; a key slot's with the key it has.
function B:InputLabel(index, resolved)
	local input = self.inputs[index]
	if not input.slot then return input.label end
	return input.label .. " (" .. (keyLabels[resolved.hoverkeys[input.key]] or "no key") .. ")"
end

-- Secure bodies: `self` is the grid button and `control` the panel.
Hover.ENTER = [[
	control:SetAttribute("ufcg-hovered", self:GetName())
	control:RunAttribute("ufcg-hover-bind")
]]
-- Hiding a frame under the cursor gives no OnLeave with motion, which is all
-- the client's wrapper listens to, so OnHide runs this too.
Hover.LEAVE = [[
	if control:GetAttribute("ufcg-hovered") == self:GetName() then
		control:SetAttribute("ufcg-hovered", nil)
		control:RunAttribute("ufcg-hover-bind")
	end
]]

local BIND_HEAD = [[
	self:ClearBindings()
	local name = self:GetAttribute("ufcg-hovered")
	if not name then return end
]]

local REACTIONS = {
	{ key = "friendly", remap = "helpbutton-", prefix = "heal" },
	{ key = "hostile", remap = "harmbutton-", prefix = "harm" },
}

-- The hover part of a plan: `attributes` for every grid button, only those
-- that are set, and `bind`, the panel's snippet, nil when no input is used.
-- `triggers` holds the smart casts' armed triggers ("key1.shift"), which need
-- their key also without an action of their own.
function Hover:Compile(resolved, triggers, errors)
	local attributes, binds, owners = {}, {}, {}
	for _, input in ipairs(B.inputs) do
		local binding = input.binding
		if input.slot then
			binding = resolved.hoverkeys[input.key]
			if binding == "none" then binding = nil end
		end
		if binding or input.slot then
			local used = {}
			for _, modifier in ipairs(B.modifiers) do
				local prefix, bound = modifier[3], triggers[input.key .. "." .. modifier[1]]
				for _, reaction in ipairs(REACTIONS) do
					local action, spell, macro, reason = B:ResolveAction(resolved[input.key][modifier[1]][reaction.key])
					if reason then
						errors[#errors + 1] = input.label .. " / " .. modifier[2] .. " / " .. reaction.key .. ": " .. reason
					end
					if action ~= "none" then
						local virtual = reaction.prefix .. input.key
						attributes[prefix .. reaction.remap .. input.button] = virtual
						attributes[prefix .. "type-" .. virtual] = action
						attributes[prefix .. "spell-" .. virtual] = spell
						attributes[prefix .. "macro-" .. virtual] = macro
						bound = true
					end
				end
				if bound then used[#used + 1] = prefix:upper() end
			end
			if #used > 0 then
				if not binding then
					errors[#errors + 1] = input.label .. ": no key chosen"
				elseif owners[binding] then
					errors[#errors + 1] = input.label .. ": " .. owners[binding] .. " already has " .. keyLabels[binding]
				else
					owners[binding] = input.label
					for _, prefix in ipairs(used) do
						binds[#binds + 1] = ("self:SetBindingClick(true, %q, name, %q)"):format(prefix .. binding, input.button)
					end
				end
			end
		end
	end
	if #binds == 0 then return { attributes = {} } end
	attributes["ufcg-hover"] = true
	return { attributes = attributes, bind = BIND_HEAD .. table.concat(binds, "\n") }
end

-- The attributes each button has now, and thereby which are wrapped.
local applied = setmetatable({}, { __mode = "k" })

-- Outside combat only, from B:Apply. Buttons stay untouched until an input is used.
function Hover:Apply(frame, hover)
	local last = applied[frame]
	if not last then
		if not hover.bind then return end
		last = {}
		SecureHandlerWrapScript(frame, "OnEnter", CG.panel, self.ENTER)
		SecureHandlerWrapScript(frame, "OnLeave", CG.panel, self.LEAVE)
		SecureHandlerWrapScript(frame, "OnHide", CG.panel, self.LEAVE)
	end
	for key in pairs(last) do
		if hover.attributes[key] == nil then frame:SetAttribute(key, nil) end
	end
	for key, value in pairs(hover.attributes) do
		if last[key] ~= value then frame:SetAttribute(key, value) end
	end
	applied[frame] = hover.attributes
end

-- Gives the panel its bind snippet, outside combat. It runs at once, so a
-- change also reaches the button under the cursor.
function Hover:Arm(panel, bind)
	-- Wrapped buttons run the snippet, so without inputs it still clears.
	if not bind and panel:GetAttribute("ufcg-hover-bind") then bind = BIND_HEAD end
	if bind == panel:GetAttribute("ufcg-hover-bind") then return end
	panel:SetAttribute("ufcg-hover-bind", bind)
	SecureHandlerExecute(panel, [[ self:RunAttribute("ufcg-hover-bind") ]])
end
