local _, ns = ...
local oUF = ns.oUF

--[[
The events of text tags, by frame. oUF's own tag code keeps one list per event
with the texts of every frame and walks all of it for each event of any unit.
Here a text's events go to its unit button through frame:RegisterEvent, so the
game sends a unit's events only to the frames of that unit, and the frame
looks up only its own texts.

The event queues the text. Each queued text updates once on the next rendered
frame, however many events it got.

  TextEvents.Events[name] = "UNIT_HEALTH ..."  a tag's events, set before Tag.
                          oUF.Tags.Events stays empty for our tags, else oUF
                          would register the text in its own list as well.
  oUF.Tags.SharedEvents[event] = true          the event carries no unit
  TextEvents.Tag(frame, fs, name)              shows [name] in fs
  TextEvents.Untag(frame, fs)

oUF still owns the tag functions, frame:UpdateTags() and frames without events
(target of target), which it polls: their RegisterEvent does nothing.
]]
local TextEvents = { Events = {} }
ns.TextEvents = TextEvents

local textsByFrame = setmetatable({}, { __mode = "k" }) -- frame -> event -> set of FontStrings
local eventsByText = setmetatable({}, { __mode = "k" }) -- FontString -> its events, space separated

local queue = {}
local updater = CreateFrame("Frame")
updater:Hide()
updater:SetScript("OnUpdate", function()
	for fs in pairs(queue) do
		-- Off the queue first: an error in one text must not repeat every frame.
		queue[fs] = nil
		if fs:IsVisible() then
			ns.Perf:Count("textUpdate")
			fs:UpdateTag()
		end
	end
	updater:Hide()
end)

-- One handler for every text event. Another element can register the same
-- event without a unit on this frame, so the unit is checked here too.
local function OnTextEvent(frame, event, unit)
	if unit ~= frame.__unit and not oUF.Tags.SharedEvents[event] then return end
	for fs in pairs(textsByFrame[frame][event]) do
		ns.Perf:Count("textEvent")
		if not queue[fs] and fs:IsVisible() then
			queue[fs] = true
			updater:Show()
		end
	end
end

local function Unregister(frame, fs)
	queue[fs] = nil
	local events = eventsByText[fs]
	if not events then return end
	eventsByText[fs] = nil
	local byEvent = textsByFrame[frame]
	for event in events:gmatch("%S+") do
		local texts = byEvent[event]
		texts[fs] = nil
		if not next(texts) then
			byEvent[event] = nil
			frame:UnregisterEvent(event, OnTextEvent)
		end
	end
end

local function Register(frame, fs, events)
	if not events then return end
	eventsByText[fs] = events
	local byEvent = textsByFrame[frame] or {}
	textsByFrame[frame] = byEvent
	for event in events:gmatch("%S+") do
		if not byEvent[event] then
			byEvent[event] = {}
			frame:RegisterEvent(event, OnTextEvent, oUF.Tags.SharedEvents[event])
		end
		byEvent[event][fs] = true
	end
end

function TextEvents.Tag(frame, fs, name)
	Unregister(frame, fs)
	frame:Tag(fs, "[" .. name .. "]")
	Register(frame, fs, TextEvents.Events[name])
end

function TextEvents.Untag(frame, fs)
	Unregister(frame, fs)
	frame:Untag(fs)
end
