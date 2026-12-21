local _, ns = ...

--[[
The core's FramesUI context. The core depends on the FramesUI addon
(## Dependencies: FramesUI); its widgets load on demand (FramesUI_Widgets)
the first time a context makes one. LibStub keeps the highest MINOR, so an
older copy another addon embeds loses to it, but an old FramesUI addon or a
broken copy can still be the one in use. The guard runs once at
Initialized: a copy older than REQUIRED_MINOR (the .framesui-version pin),
or one without a method the core calls, is refused. The core then prints
one chat line, logs the winning copy's folder and draws the legacy border
in place of the "FramesUI" style. It writes no setting, so the profile is
intact once the right copy wins again.
]]
local UI = { REQUIRED_MINOR = 53, BORDER = "FramesUI", LEGACY_BORDER = ns.Config.LEGACY_BORDER.borderTexture }
ns.UI = UI

-- Library methods the core calls.
local METHODS = { "New", "Media", "SetMediaPath" }

-- The addon folder that holds the winning copy, from its media path
-- ("Interface\AddOns\<folder>\Art\").
local function Folder(FUI)
	local path = type(FUI.mediaPath) == "string" and FUI.mediaPath or ""
	return path:match("AddOns[\\/](.-)[\\/]Art[\\/]$") or "an unknown folder"
end

-- Why the copy cannot be used, or nil when it can.
local function Problem(FUI)
	if not FUI then return "no FramesUI-1.0 is loaded" end
	if type(FUI.MINOR) ~= "number" or FUI.MINOR < UI.REQUIRED_MINOR then
		return ("MINOR %s is older than %d"):format(tostring(FUI.MINOR), UI.REQUIRED_MINOR)
	end
	for _, method in ipairs(METHODS) do
		if type(FUI[method]) ~= "function" then return "it has no " .. method end
	end
end

-- Logs and counts each refresh FramesUI holds back until combat ends, then
-- passes it on to the handler another addon set before us.
local function HookDeferred(FUI)
	local previous = FUI.OnDeferred
	FUI.OnDeferred = function(context, reason)
		ns.Perf:Count("fuiDeferred")
		ns.Logs:Info("FramesUI", ("%s deferred a %s refresh until combat ends"):format(
			tostring(context and context.name), tostring(reason)))
		if previous then previous(context, reason) end
	end
end

function UI:Check()
	local FUI = LibStub("FramesUI-1.0", true)
	local problem = Problem(FUI)
	if problem then
		self.ready, self.context = false, nil
		local folder = FUI and Folder(FUI) or "none"
		ns:Print(("FramesUI from %s cannot be used (%s); frames use the legacy border."):format(folder, problem))
		ns.Logs:Error("FramesUI", ("refused the copy from %s: %s"):format(folder, problem))
		return false
	end
	self.ready, self.lib = true, FUI
	self.pixelUnit = FUI.Pixel.Unit(UIParent)
	self.context = self.context or FUI:New("UnitFrames", { preset = "bagsmith" })
	if not self.hooked then HookDeferred(FUI) end
	self.hooked = true
	return true
end

-- The border key to draw: the legacy border in place of the "FramesUI"
-- style while the guard refuses the loaded copy.
function UI:BorderKey(key)
	if key == self.BORDER and self.ready == false then return self.LEGACY_BORDER end
	return key
end

--[[
One watcher for UI scale and screen size changes. Borders sit on whole
physical pixels, so only a new pixel unit (UIParent's) asks them to
re-measure; a change that keeps it calls nothing. fn(): registered once
per owner, called in registration order.
]]
local pixelWatchers = {}

function UI:OnPixelChange(fn)
	pixelWatchers[#pixelWatchers + 1] = fn
end

local function PixelChanged()
	if not UI.ready then return end
	local started = ns.Perf:Start()
	local unit = UI.lib.Pixel.Unit(UIParent)
	if unit ~= UI.pixelUnit then
		UI.pixelUnit = unit
		for _, fn in ipairs(pixelWatchers) do fn() end
	end
	ns.Perf:Stop("scale", started)
end

local screenEvents = CreateFrame("Frame")
screenEvents:RegisterEvent("UI_SCALE_CHANGED")
screenEvents:RegisterEvent("DISPLAY_SIZE_CHANGED")
screenEvents:SetScript("OnEvent", PixelChanged)

ns.Events.RegisterCallback(UI, "Initialized", function() UI:Check() end)
