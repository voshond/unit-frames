-- UNIT-86 offline probe: engine calls per threat and scale event under the mock.
-- Run from a repository root: luajit scripts/threat-probe.lua
-- Deterministic mock counts, not WoW CPU. Compare with the same file on a baseline checkout.
local print = print
dofile("tests/wut.lua")
package.path = "tests/?.lua;" .. package.path
local Helpers = require("helpers")
local Mock = Helpers.Mock

local WRITES = { SetVertexColor = true, SetAlpha = true, SetShown = true, Show = true, Hide = true }

local function Calls()
	local total = 0
	for _, object in ipairs(Mock.objects) do
		for _, call in ipairs(object.__calls or {}) do
			if WRITES[call[1]] then total = total + 1 end
		end
	end
	return total
end

local function Delta(fn)
	local before = Calls()
	fn()
	return Calls() - before
end

local UF, CG = Helpers.LoadClickGrid(false)
CG.Config:Set("indicators.threat", true)
local members = {}
for index, frame in ipairs(CG.frames) do
	local member = frame.Member or frame
	if member.ThreatIndicator then
		member.__unit = "raid" .. index
		members[#members + 1] = member
	end
end

local function GridEvents(style, events)
	CG.Config:Set("indicators.threatStyle", style)
	UnitThreatSituation = function() return 2 end
	for _, member in ipairs(members) do member.ThreatIndicator.Override(member) end
	return Delta(function()
		for _ = 1, events do
			for _, member in ipairs(members) do member.ThreatIndicator.Override(member) end
		end
	end)
end

local EVENTS = 10
print(string.format("ClickGrid cells with threat: %d; %d unchanged threat events each", #members, EVENTS))
print("grid highlight style engine writes:", GridEvents("highlight", EVENTS))
print("grid glow style engine writes:", GridEvents("glow", EVENTS))

local frame = UF.Units.frames.target
UnitDetailedThreatSituation = function() return false, 2, 80, 80, 1000 end
local update = UF.oUF.elements.UF_Threat.update
update(frame)
print("target frame engine writes:", Delta(function() for _ = 1, EVENTS do update(frame) end end))

print("scale event, pixel unit kept, engine writes:", Delta(function()
	Mock.FireEvent("UI_SCALE_CHANGED")
	Mock.FireEvent("DISPLAY_SIZE_CHANGED")
end))
