local _, ns = ...

local HELP = {
	"/uf help - show this list of commands",
	"/uf wb - open settings and previews",
	"/uf welcome - walk through presets and the first setup again",
	"/uf unhide - show the spell again that you hid last with Shift + left-click on its icon",
	"/uf minimap - show or hide the minimap icon",
	"/uf logs [clear] - show or clear saved diagnostic entries",
	"/uf dots [reset] - toggle DoT tracking with its trace in chat, or forget learned tick sizes",
}
-- From UnitFrames_Perf, which releases leave out.
if ns.isDevelopment then
	HELP[#HELP + 1] = "/uf perf help - show developer performance commands"
	HELP[#HELP + 1] = "/uf check [reset] - walk through the in-game checks and save the results"
end

-- Loads the Workbench on demand and shows it, optionally at an entry and the
-- settings page holding `path` (e.g. "auras").
function ns:OpenWorkbench(entryId, path)
	local loaded, reason = C_AddOns.LoadAddOn("UnitFrames_Workbench")
	if not loaded then
		self:Print("could not load UnitFrames_Workbench:", reason or "unknown reason")
		return
	end
	if entryId then
		self.Workbench:Open(entryId, path)
	else
		self.Workbench:Toggle()
	end
end

-- Loads Getting started on demand and shows it. Players who turned the addon
-- off in the AddOns list only get a hint, and none when `quiet` (first login).
function ns:OpenOnboarding(quiet)
	local loaded, reason = C_AddOns.LoadAddOn("UnitFrames_Onboarding")
	if not loaded then
		if quiet then return false end
		if reason == "DISABLED" then
			self:Print("Getting started is turned off. Enable UnitFrames Getting started in the AddOns list to use it.")
		else
			self:Print("could not load UnitFrames_Onboarding:", reason or "unknown reason")
		end
		return false
	end
	self.Onboarding:Open()
	return true
end

local commands = {}

function commands.help()
	ns:Print("version", ns.version)
	for _, line in ipairs(HELP) do
		ns:Print(line)
	end
end

function commands.wb()
	ns:OpenWorkbench()
end
commands.workbench = commands.wb

function commands.welcome()
	ns:OpenOnboarding()
end
commands.onboarding = commands.welcome

function commands.unhide()
	ns.Units.HiddenSpells:Undo()
end

function commands.minimap()
	ns.Launcher:ToggleMinimap()
	ns:Print(ns.Launcher:IsMinimapShown() and "minimap icon shown" or "minimap icon hidden")
end

-- Tracking (and its trace) in chat, to check estimates before any frame shows them.
local function DotsCommand(argument)
	local tracker = ns.DotTracker
	if argument == "reset" then
		tracker:ResetLearned()
		ns:Print("learned DoT tick sizes cleared")
	elseif tracker.owners.command then
		tracker:SetTrace(nil)
		tracker:Release("command")
		ns:Print("DoT trace off")
	else
		tracker:SetTrace(function(message) ns:Print("|cff888888" .. message .. "|r") end)
		tracker:Acquire("command")
		ns:Print("DoT trace on")
	end
end

SLASH_UNITFRAMES1 = "/uf"
SLASH_UNITFRAMES2 = "/unitframes"
SlashCmdList.UNITFRAMES = function(msg)
	local command = strtrim(msg or ""):lower()
	local arguments = command:match("^perf%s*(.*)$")
	if command == "perf" or command:match("^perf%s") then
		if ns.Perf:Load() then ns.Perf:Command(arguments) end
		return
	end
	if command == "logs" or command:match("^logs%s") then
		ns.Logs:Command(command:match("^logs%s*(.*)$"))
		return
	end
	if command == "dots" or command:match("^dots%s") then DotsCommand(command:match("^dots%s*(.*)$")); return end
	if command == "check" or command:match("^check%s") then
		if ns.Perf:Load() then ns.InGameCheck:Command(command:match("^check%s*(.*)$")) end
		return
	end
	local handler = commands[command]
	if handler then
		handler()
	else
		commands.help()
	end
end
