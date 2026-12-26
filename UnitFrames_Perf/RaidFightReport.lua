local ns = UnitFrames
local Perf = ns.Perf

--[[
The fake fight's events per second, for all 40 members together (RaidFight.lua).
UNIT_AURA is a published count: 36,360 events in 338 s with 20 players
(Danders Frames 4.2.8), which is 5.38 per member. The other rates are our
assumptions. A change of any rate makes older results incomparable.
]]
Perf.RAID_FIGHT_EVENTS = {
	{ name = "UNIT_AURA", perSecond = 215 },
	{ name = "UNIT_HEALTH", perSecond = 120 },
	{ name = "UNIT_POWER_UPDATE", perSecond = 60 },
	{ name = "UNIT_POWER_FREQUENT", perSecond = 60 },
	{ name = "UNIT_HEAL_PREDICTION", perSecond = 40 },
	{ name = "UNIT_ABSORB_AMOUNT_CHANGED", perSecond = 20 },
	{ name = "UNIT_IN_RANGE_UPDATE", perSecond = 10 },
	{ name = "UNIT_THREAT_SITUATION_UPDATE", perSecond = 8 },
	{ name = "UNIT_FLAGS", perSecond = 4 },
}

-- scripts/read-perf.lua prints saved runs with this too: no client API here.
function Perf:ReportRaidFight(report)
	self:Divider("raid fight")
	ns:Print("raid fight", report.status, report.reason or "")
	if report.status ~= "completed" then
		ns:Print("no result; the group panel is back on your own roster")
		return
	end
	local context, seconds = report.context, report.duration
	ns:Print("client", context.client.version, context.client.build, "addon", context.version,
		"commit", context.commit or "unavailable", "profile", context.profile)
	ns:Print(string.format("%d cells (%s), %.1f s, %d frames (%.0f per second)", report.cells,
		context.config.clickgrid.panel.mode, seconds, report.frames, report.frames / seconds))
	local msPerSecond = report.ms / seconds
	ns:Print(string.format("CPU: %.2f ms per second; average frame %.3f ms; longest frame %.3f ms",
		msPerSecond, report.ms / report.frames, report.longestFrameMS))
	ns:Print(string.format("memory: %.1f KB per second", report.bytes / 1024 / seconds))
	local handlerMS, native = 0, 0
	for _, event in ipairs(report.events) do
		handlerMS = handlerMS + event.ms
		native = math.max(native, event.native)
		ns:Print(string.format("  %s: %d calls (%d per second), %.2f ms, %.4f ms per call, %.1f KB, %d shared listeners",
			event.name, event.calls, event.perSecond, event.ms, event.ms / event.calls, event.bytes / 1024, event.shared))
	end
	ns:Print(string.format("event handlers: %.2f ms per second; the rest is delayed text, polling and timers",
		handlerMS / seconds))
	ns:Print(string.format("not included: Blizzard's own work in %d aura containers, garbage collection, drawing", native))
	local previous = report.previous
	if previous then
		ns:Print(string.format("previous run (addon %s, commit %s): %.2f ms per second; this run %+.1f%%",
			tostring(previous.version), tostring(previous.commit), previous.msPerSecond,
			100 * (msPerSecond / previous.msPerSecond - 1)))
	end
	ns:Print("structured report: UnitFramesPerfDB.raidFights[1]; /reload writes it to SavedVariables and frees the raid cells")
end
