local ns = UnitFrames

--[[
The owner's in-game check in one command: /uf check. It walks the plan's
client checks in order and keeps its place in UnitFramesPerfDB.inGameCheck
across reloads; UnitFramesDB.global.inGameCheckOpen (a flag) tells the core
that a check goes on, so other logins never load this addon.

- reload: arms the startup measurement; the owner's Reload click measures it.
- auto: the /uf perf snapshot.
- raid40: /uf perf raid40 with the theme's border style (borderTexture, which
  frames and aura icons inherit) on Blizzard Tooltip, then on FramesUI. The
  profile's own border style goes back afterwards.
- eye: what to look at in the game; the owner answers OK, Problem (with a
  note) or Skip, also in combat.

After every measured step the perf reports (text and counters) written since
it started, and the suite report, are copied into the run: the next raid40 writes the same titles.
At the end the answers go to perfText["in-game check"] and the report box
(Copy, Reload). /uf check reset starts again.
]]
local Check = {}
ns.InGameCheck = Check

local BORDER_STYLE = "borderTexture"

Check.STEPS = {
	{ id = "startup", kind = "reload", task = "FUM-31", title = "Startup cost",
		text = "Click Reload. The addon measures its startup while the frames load, then the check goes on." },
	{ id = "snapshot", kind = "auto", task = "FUM-31", title = "Memory snapshot",
		text = "Click Start, out of combat. This is /uf perf: addon memory and CPU now." },
	{ id = "raid40-legacy", kind = "raid40", border = "legacy", task = "criterion 3, FUM-42, FUM-43, FUM-45",
		title = "40-raid suite, border style Blizzard Tooltip",
		text = "Click Start, out of combat and solo. This is /uf perf raid40 with frames and aura icons on the Blizzard Tooltip border. Keep still until it finishes (about a minute)." },
	{ id = "raid40-framesui", kind = "raid40", border = "framesui", task = "criterion 3, FUM-43, FUM-45",
		title = "40-raid suite, border style FramesUI",
		text = "Click Start again, out of combat. The same suite on the FramesUI border. Your border style comes back afterwards." },
	{ id = "profiles", kind = "eye", task = "FUM-44", title = "Profile border",
		text = "Your current profile still shows its old border. In /uf wb, make a new profile: its frames and aura icons show the FramesUI border. Switch back to your profile." },
	{ id = "threat", kind = "eye", task = "FUM-39", title = "Threat glow",
		text = "Target a mob that fights back. The target's threat glow climbs through its colour stages as you gain threat." },
	{ id = "chrome", kind = "eye", task = "FUM-35", title = "Hover, combat resize, UI scale",
		text = "In combat, hover a frame: the wash shows. In combat, change a frame size in /uf wb: it applies after combat, with no error. Out of combat, change the UI scale: borders stay crisp." },
	{ id = "auras", kind = "eye", task = "FUM-40, FUM-41", title = "Debuff borders and halo",
		text = "Turn on Aura icons > Debuff glow. In combat, debuff corners and halos take the debuff type colour. An untyped debuff shows a border and no glow. The cooldown swipe stays under the lines. Buffs keep the border colour." },
	{ id = "legacy-glows", kind = "eye", task = "UNIT-65", title = "Glows on a LibSharedMedia border",
		text = "Set the target border to Blizzard Tooltip. The threat glow and the debuff halo still draw, with FramesUI glow art. Set it back." },
	{ id = "clickgrid", kind = "eye", task = "criterion 4, FUM-42", title = "ClickGrid panel in combat",
		text = "In a party or raid: set the ClickGrid member border to FramesUI, Threat on with Soft glow, and Dispellable debuff glow on. In combat, members join or leave: the panel resizes and the cell glows draw. Then try a Blizzard Tooltip member border: the glows still draw." },
	{ id = "bindings", kind = "eye", task = "FUM-32", title = "Click spells",
		text = "In /uf wb > Click spells, drag a spell onto a grid line and onto the Friendly action slot. Clear works, and the tooltips show." },
	{ id = "hover-keys", kind = "eye", task = "UNIT-121", title = "Wheel and keys over a cell",
		text = "In /uf wb > Click spells, give Wheel up and Key 1 (Q) a heal. Over your own cell, one wheel step and one press of Q cast once each, in and out of combat. Off the cell, the wheel zooms and Q does its normal job." },
	{ id = "lab", kind = "eye", task = "FUL-17", title = "Secret glow colour",
		text = "Type /fui lab, target an enemy and pull it. The lab runs 1 second into combat and saves its answers. Swatch A matches swatch B; C is twice as strong." },
	{ id = "copies", kind = "eye", task = "FUM-30", title = "Other FramesUI copies (optional)",
		text = "With AccountManager and MagicMap enabled, /reload shows no FramesUI chat line and /uf logs has no FramesUI error. Skip it if you do not use them." },
}

local function State()
	return ns.Perf:Saved().inGameCheck
end

local function Add(line)
	local lines = State().lines
	lines[#lines + 1] = line
end

local function Label(step)
	return ("[%s] %s"):format(step.task, step.title)
end

-- Copies the perf reports written since `since`, and the suite report, into
-- the run: the next raid40 writes the same titles.
local function Keep(step, since)
	local global = ns.Perf:Saved()
	local kept = { text = {}, measurements = {} }
	for title, text in pairs(global.perfText or {}) do
		if (text.time or 0) >= since then kept.text[title] = ns.Util.Copy(text) end
	end
	for title, report in pairs(global.perfMeasurements or {}) do
		if (report.timestamp or 0) >= since then kept.measurements[title] = ns.Util.Copy(report) end
	end
	if step.kind == "raid40" and global.perfSuiteReport then kept.suite = ns.Util.Copy(global.perfSuiteReport) end
	State().runs[step.id] = kept
	return kept
end

function Check:Step()
	local state = State()
	return state and Check.STEPS[state.step]
end

function Check:Advance()
	local state = State()
	state.step = state.step + 1
	if state.step > #Check.STEPS then self:Finish() else self:Show() end
end

-- The answer to the current step: "ok", "problem" (with the note) or "skip".
function Check:Answer(answer, note)
	local step = self:Step()
	if not step then return end
	local suffix = answer == "problem" and note and note ~= "" and (": " .. note) or ""
	Add(("%s: %s%s"):format(Label(step), answer, suffix))
	self:Advance()
end

-- Arms the startup measurement; the owner's click reloads (never a timer).
function Check:ArmReload()
	local state = State()
	ns.Perf:ArmStartup()
	state.reloadArmed, state.stepStarted = true, GetServerTime()
end

-- After a reload: the armed startup step keeps its reports and goes on.
function Check:Resume()
	local state = State()
	local step = self:Step()
	if not (state and step) or state.done then return end
	if step.kind == "reload" and state.reloadArmed then
		state.reloadArmed = nil
		local kept = Keep(step, state.stepStarted)
		local titles = {}
		for title in pairs(kept.text) do titles[#titles + 1] = title end
		table.sort(titles)
		Add(("%s: measured (%s)"):format(Label(step), #titles > 0 and table.concat(titles, ", ") or "no report"))
		state.step = state.step + 1
	end
	self:Show()
end

local function SetBorderStyle(key)
	ns.Config:SetThemeValue(BORDER_STYLE, key)
end

-- The suite's end: keep its reports, put the border style back after the
-- last run, and go on.
function Check:SuiteFinished(report)
	local state, step = State(), self:Step()
	ns.Perf.onSuiteFinished = nil
	if not (state and step and step.kind == "raid40") then return end
	Keep(step, state.stepStarted)
	Add(("%s: %s%s"):format(Label(step), report.status, report.reason and (" (" .. report.reason .. ")") or ""))
	if step.border == "framesui" then
		SetBorderStyle(state.borderStyle)
		state.borderStyle = nil
	end
	state.running = nil
	self:Advance()
end

function Check:Start()
	local step, state = self:Step(), State()
	if not step or state.running then return end
	if InCombatLockdown() then ns:Print("start this step outside combat"); return end
	state.stepStarted = GetServerTime()
	if step.kind == "reload" then
		self:ArmReload()
		ReloadUI()
	elseif step.kind == "auto" then
		ns.Perf:Report(ns.Perf:Snapshot())
		Keep(step, state.stepStarted)
		Add(Label(step) .. ": measured (snapshot)")
		self:Advance()
	elseif step.kind == "raid40" then
		if step.border == "legacy" then
			state.borderStyle = ns.Util.Copy(ns.Util.GetPath(ns.Config:GetTheme(), BORDER_STYLE))
			SetBorderStyle(ns.UI.LEGACY_BORDER)
		else
			SetBorderStyle(ns.UI.BORDER)
		end
		ns.Perf.onSuiteFinished = function(report) self:SuiteFinished(report) end
		ns.Perf:Raid40()
		if not ns.Perf.suite then
			ns.Perf.onSuiteFinished = nil
			ns:Print("the suite did not start; see the lines above, then click Start again")
			return
		end
		state.running = true
		self:Show()
	end
end

-- The answers and run summaries in the report box (Copy, Reload), kept as
-- perfText["in-game check"].
function Check:Finish()
	local state = State()
	state.done = true
	ns.Config.db.global.inGameCheckOpen = nil
	if self.window then self.window:Hide() end
	ns.Perf:Divider("in-game check")
	ns.Perf:AddLine(("%d steps, started %s"):format(#Check.STEPS, date("!%Y-%m-%d %H:%M:%S UTC", state.started)))
	for _, line in ipairs(state.lines) do ns.Perf:AddLine(line) end
	ns.Perf:AddLine("Click Reload to write the results to SavedVariables.")
	ns:Print("in-game check done; click Reload in the report box to save the results")
end

-- The step card: FramesUI widgets on a plain movable frame, usable in
-- combat (nothing on it is protected).
local WIDTH, HEIGHT, PAD = 440, 250, 14

local function Window()
	local UI = ns.UI.context
	local frame = CreateFrame("Frame", "UnitFramesInGameCheck", UIParent)
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetPoint("TOP", UIParent, "TOP", 0, -120)
	frame:SetFrameStrata("DIALOG")
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame.box = UI:Box(frame, { fill = "panel", border = "border", shadow = "outer" })
	frame.progress = UI:Text(frame, { style = "small" })
	frame.progress:SetPoint("TOPLEFT", PAD, -PAD)
	frame.title = UI:Text(frame, { style = "h3" })
	frame.title:SetPoint("TOPLEFT", frame.progress:GetFrame(), "BOTTOMLEFT", 0, -4)
	frame.text = UI:Text(frame, { style = "body", wrap = true, justifyV = "TOP", width = WIDTH - 2 * PAD })
	frame.text:SetPoint("TOPLEFT", frame.title:GetFrame(), "BOTTOMLEFT", 0, -8)
	frame.text:SetHeight(96)
	frame.note = UI:Input(frame, { width = WIDTH - 2 * PAD, placeholder = "What looked wrong (for Problem)" })
	frame.note:SetPoint("BOTTOMLEFT", PAD, PAD + 34)
	local function Button(text, variant, onClick)
		return UI:Button(frame, { text = text, variant = variant, size = "sm", width = 96, onClick = onClick })
	end
	frame.ok = Button("OK", "primary", function() Check:Answer("ok") end)
	frame.problem = Button("Problem", "default", function() Check:Answer("problem", frame.note:GetText()) end)
	frame.skip = Button("Skip", "ghost", function() Check:Answer("skip") end)
	frame.start = Button("Start", "primary", function() Check:Start() end)
	frame.close = Button("Close", "ghost", function() frame:Hide() end)
	frame.ok:SetPoint("BOTTOMLEFT", PAD, PAD)
	frame.problem:SetPoint("LEFT", frame.ok:GetFrame(), "RIGHT", 8, 0)
	frame.skip:SetPoint("LEFT", frame.problem:GetFrame(), "RIGHT", 8, 0)
	frame.start:SetPoint("BOTTOMLEFT", PAD, PAD)
	frame.close:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	table.insert(UISpecialFrames, frame:GetName())
	return frame
end

function Check:Show()
	local state, step = State(), self:Step()
	if not step then return end
	if not ns.UI.ready then
		ns:Print("the in-game check needs FramesUI; see /uf logs")
		return
	end
	-- A perf report box would cover the card's buttons; its text is saved.
	-- Reports open their box on the next frame, so hide it then too.
	local function HideReport()
		if ns.Perf.textFrame and self.window and self.window:IsShown() then ns.Perf.textFrame:Hide() end
	end
	if ns.Perf.textFrame then ns.Perf.textFrame:Hide() end
	C_Timer.After(0, HideReport)
	self.window = self.window or Window()
	local window = self.window
	window.progress:SetText(("In-game check: step %d of %d · %s"):format(state.step, #Check.STEPS, step.task))
	window.title:SetText(step.title)
	window.text:SetText(state.running and "Running. Keep still and stay out of combat until it finishes." or step.text)
	local eye = step.kind == "eye"
	for _, widget in ipairs({ window.ok, window.problem, window.skip, window.note }) do widget:SetShown(eye) end
	window.note:SetText("")
	window.start:SetShown(not eye and not state.running)
	window.start:SetText(step.kind == "reload" and "Reload" or "Start")
	window:Show()
end

-- /uf check [reset]
function Check:Command(argument)
	local saved = ns.Perf:Saved()
	if argument == "reset" or not saved.inGameCheck then
		local borderStyle = saved.inGameCheck and saved.inGameCheck.borderStyle
		if borderStyle ~= nil then SetBorderStyle(borderStyle) end
		local version, build = GetBuildInfo()
		saved.inGameCheck = { step = 1, lines = {}, runs = {}, started = GetServerTime(),
			build = version .. " " .. build, addon = ns.version }
	end
	ns.Config.db.global.inGameCheckOpen = true
	if saved.inGameCheck.done then self:Finish() else self:Show() end
end

-- At a login with an open check, goes on after the frames have loaded (and
-- the armed startup measured them).
function Check:Continue()
	local global = ns.Config.db.global
	if not global.inGameCheckOpen then return end
	local state = State()
	if not state or state.done then
		global.inGameCheckOpen = nil
		return
	end
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
	watcher:SetScript("OnEvent", function(frame)
		frame:UnregisterAllEvents()
		C_Timer.After(2, function() Check:Resume() end)
	end)
end
