local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

--[[
Interaction state of a control: hover, pressed, focused, selected,
disabled. A widget keeps the flags in self.state and restyles in
ApplyState() whenever one changes. Name() picks the one state its theme
colours follow.
]]
local State = {}
FUI.State = State

local PRECEDENCE = { "disabled", "pressed", "selected", "focused", "hover" }

-- The state that decides a control's colours. checked counts as selected
-- unless the theme table has a "checked" entry of its own.
function State.Name(state, styles)
	for _, name in ipairs(PRECEDENCE) do
		if state[name] then
			if name == "selected" and styles and not styles.selected and styles.checked then return "checked" end
			return name
		end
	end
	if state.checked and styles and styles.checked then return "checked" end
	return "normal"
end

-- Turns the frame's mouse events into hover and pressed. The widget's
-- SetState runs ApplyState.
function State.Track(widget, frame)
	frame:HookScript("OnEnter", function() widget:SetState("hover", true) end)
	frame:HookScript("OnLeave", function()
		widget:SetState("hover", false)
		widget:SetState("pressed", false)
	end)
	frame:HookScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then widget:SetState("pressed", true) end
	end)
	frame:HookScript("OnMouseUp", function() widget:SetState("pressed", false) end)
end
