#!/usr/bin/env python3
"""Load clock: time every file load and the login timeline in the game client.

Run it on the client machine against the INSTALLED addons, never the repo:
  scripts/load-clock.py <Interface/AddOns dir> apply    # then /reload twice in the game
  scripts/load-clock.py <Interface/AddOns dir> restore  # then /reload once more

apply keeps a copy of each folder it changes in /tmp/uf-loadclock-backup and
puts one mark line in front of every Lua file of the UnitFrames addons, of the
FramesUI and FramesUI_Widgets addons and of every FramesUI copy another addon
still embeds (*/Libs/FramesUI). The files are already in the
TOCs, so a /reload picks the marks up without a client restart. 20 seconds
after PLAYER_ENTERING_WORLD the marks, the ADDON_LOADED timeline and each
addon's profiler metrics go to UnitFramesDB.global.loadClockRuns (the last 8
loads). A /reload writes that load to SavedVariables; read it with
scripts/read-load-clock.lua. The marks cost nothing worth measuring, but
restore before you play: errors report line numbers of the marked files.
Clear the saved runs with /run UnitFramesDB.global.loadClockRuns=nil"""
import os, shutil, sys

addons, mode = sys.argv[1], sys.argv[2]
backup = "/tmp/uf-loadclock-backup"
targets = sorted(name for name in os.listdir(addons) if name.startswith("UnitFrames"))
targets += [name for name in ("FramesUI", "FramesUI_Widgets") if os.path.isdir(os.path.join(addons, name))]
targets += sorted(os.path.join(name, "Libs", "FramesUI") for name in os.listdir(addons)
	if not name.startswith("UnitFrames") and os.path.isdir(os.path.join(addons, name, "Libs", "FramesUI")))
BOOT = ('if not UFLCF then UFLC=UFLC or {} UFLCF=CreateFrame("Frame") local f,n=UFLCF,0 '
	'local function m(l) UFLC[#UFLC+1]=l UFLC[#UFLC+1]=debugprofilestop() end UFLCMark=m '
	'f:RegisterEvent("ADDON_LOADED") f:RegisterEvent("PLAYER_LOGIN") f:RegisterEvent("PLAYER_ENTERING_WORLD") '
	'f:SetScript("OnEvent",function(_,e,a) if e=="ADDON_LOADED" then m("@"..tostring(a)) else m("!"..e) end '
	'if e=="PLAYER_ENTERING_WORLD" then f:SetScript("OnUpdate",function() n=n+1 m("!frame"..n) '
	'if n>=5 then f:SetScript("OnUpdate",nil) f:UnregisterAllEvents() C_Timer.After(20,function() if UFLCDump then UFLCDump() end end) end end) end end) end ')
DUMP = r'''
function UFLCDump()
	local g = UnitFramesDB and UnitFramesDB.global
	if not g then return end
	local run = { marks = UFLC, time = GetServerTime(), addons = {}, overall = {} }
	UpdateAddOnMemoryUsage()
	local M = Enum.AddOnProfilerMetric
	local keys = { "PeakTime", "SessionAverageTime", "RecentAverageTime", "LastTime", "CountTimeOver5Ms", "CountTimeOver50Ms", "CountTimeOver500Ms" }
	for i = 1, C_AddOns.GetNumAddOns() do
		local name = C_AddOns.GetAddOnInfo(i)
		if C_AddOns.IsAddOnLoaded(i) then
			local entry = { mem = GetAddOnMemoryUsage(i) }
			for _, key in ipairs(keys) do
				if M[key] then entry[key] = C_AddOnProfiler.GetAddOnMetric(name, M[key]) end
			end
			run.addons[name] = entry
		end
	end
	for _, key in ipairs(keys) do
		if M[key] then
			run.overall[key] = C_AddOnProfiler.GetOverallMetric(M[key])
			if C_AddOnProfiler.GetApplicationMetric then run.overall["app" .. key] = C_AddOnProfiler.GetApplicationMetric(M[key]) end
		end
	end
	run.profiler = C_AddOnProfiler.IsEnabled()
	run.border = ns.Config and ns.Config.GetTheme and ns.Config:GetTheme() and ns.Config:GetTheme().borderTexture
	g.loadClockRuns = g.loadClockRuns or {}
	table.insert(g.loadClockRuns, run)
	while #g.loadClockRuns > 8 do table.remove(g.loadClockRuns, 1) end
	print("UFLC: load clock saved, run " .. #g.loadClockRuns)
end
'''
STARTUP = r'''
do
	local original = Perf.Startup
	local function done(label, ...) if UFLCMark then UFLCMark("<startup " .. label) end return ... end
	function Perf:Startup(label, fn, ...)
		if UFLCMark then UFLCMark(">startup " .. label) end
		return done(label, original(self, label, fn, ...))
	end
end
'''
# The event watcher starts in the first LibStub that loads, whichever addon owns it.
def boots(label): return label.endswith("LibStub/LibStub.lua")

if mode == "restore":
	for target in targets:
		src, dst = os.path.join(backup, target), os.path.join(addons, target)
		if os.path.isdir(src):
			shutil.rmtree(dst); shutil.copytree(src, dst, symlinks=True)
	shutil.rmtree(backup, ignore_errors=True)
	print("restored"); sys.exit()

assert not os.path.exists(backup), "already instrumented; restore first"
count = 0
for target in targets:
	src = os.path.join(addons, target)
	if not os.path.isdir(src): print("missing", target); continue
	shutil.copytree(src, os.path.join(backup, target), symlinks=True)
	for root, _, files in os.walk(src):
		for name in files:
			if not name.endswith(".lua"): continue
			path = os.path.join(root, name)
			label = os.path.relpath(path, addons)
			with open(path, "rb") as handle: body = handle.read()
			assert not body.startswith(b"\xef\xbb\xbf"), path
			prefix = ""
			if boots(label): prefix += BOOT
			prefix += 'UFLC=UFLC or {} UFLC[#UFLC+1]="%s" UFLC[#UFLC+1]=debugprofilestop() ' % label
			suffix = ""
			if label == "UnitFrames/Core/Init.lua": suffix = DUMP
			if label == "UnitFrames/Core/Perf.lua": suffix = STARTUP
			with open(path, "wb") as handle: handle.write(prefix.encode() + body + suffix.encode())
			count += 1
print("instrumented", count, "files")
