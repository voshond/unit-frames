local _, ns = ...
local oUF = ns.oUF

--[[
Full updates for many frames whose units get no events (ClickGrid's member
targets). oUF updates all frames of one interval in the same rendered frame.
Here they take turns, spread over ROUND_SECONDS: 40 frames at 60 frames per
second are one or two updates each time.

  ns.PollTurns:Add(frame)  takes the frame over from oUF's timer

A round holds the frames visible when it starts. oUF updates a frame that
shows later on its own.
]]
local PollTurns = { ROUND_SECONDS = 0.5 }
ns.PollTurns = PollTurns

-- After a slow frame at most this part of a round catches up at once.
local MAX_SHARE = 1 / 4

local frames, round = {}, {}
local taken, elapsed = 0, 0

local function StartRound()
	wipe(round)
	for _, frame in ipairs(frames) do
		if frame:IsVisible() then round[#round + 1] = frame end
	end
	taken, elapsed = 0, 0
end

local driver = CreateFrame("Frame")
PollTurns.driver = driver
driver:Hide()
driver:SetScript("OnUpdate", function(_, sinceLast)
	elapsed = elapsed + sinceLast
	local count = #round
	if taken == count then
		if elapsed >= PollTurns.ROUND_SECONDS then StartRound() end
		return
	end
	local due = math.ceil(count * elapsed / PollTurns.ROUND_SECONDS)
	due = math.min(due, taken + math.ceil(count * MAX_SHARE), count)
	while taken < due do
		taken = taken + 1
		local frame = round[taken]
		if frame:IsVisible() then frame:UpdateAllElements("OnUpdate") end
	end
end)

function PollTurns:Add(frame)
	-- oUF cannot drop a polled frame, but an endless interval never comes.
	frame.onUpdateFrequency = math.huge
	oUF:HandleEventlessUnit(frame)
	frames[#frames + 1] = frame
	driver:Show()
end
