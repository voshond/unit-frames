local _, CG = ...
local UF = CG.UF
local AuraIcon, Media, Util = UF.AuraIcon, UF.Media, UF.Util

--[[
What a buff marker's button draws. The game shows the button while its aura is
on the unit and drives the widgets bound to it, so Lua never reads the aura.

Each look has
  Create(button)                 builds its art and binds it (live buttons only); returns the frame holding it
  Bind(button), Unbind(button)   optional; hand its timers to the engine again, or take them back
  Apply(button, marker, art, sublevel)   styles it; art is the member's aura artwork config
  Sample(button, aura)           optional; draws plain sample times
Buttons keep the art of every look they had, hidden: frames can't be freed.
]]
local Looks = {}
CG.Looks = Looks

local WHITE = [[Interface\Buttons\WHITE8X8]]
-- Art on a button that follows the health fill has secret geometry.
local TEMPLATE = "DisableUntrustedLayoutScriptsTemplate"
local EDGE = 1

local function Host(button)
	button:EnableMouse(false)
	local host = CreateFrame("Frame", nil, button, TEMPLATE)
	host:SetAllPoints(button)
	return host
end

local function Edged(host, alpha)
	host.edge = host:CreateTexture(nil, "BACKGROUND")
	host.edge:SetAllPoints(host)
	host.edge:SetColorTexture(0, 0, 0, alpha)
end

local function InsideEdge(region, host)
	region:SetPoint("TOPLEFT", host, "TOPLEFT", EDGE, -EDGE)
	region:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -EDGE, EDGE)
end

local icon = { Bind = AuraIcon.Bind, Unbind = AuraIcon.Unbind }

function icon.Create(button)
	AuraIcon.Create(button, button.ufKind, button.ufPreview, { clickThrough = true })
	button:SetMouseClickEnabled(false)
	button:SetMouseMotionEnabled(false)
	return button.ufIconFrame
end

function icon.Apply(button, marker, art)
	AuraIcon.Apply(button, art, marker.size, marker.size)
end

icon.Sample = AuraIcon.DrawSample

local square = {}

function square.Create(button)
	local host = Host(button)
	Edged(host, 1)
	host.fill = host:CreateTexture(nil, "ARTWORK")
	InsideEdge(host.fill, host)
	button.ufSquare = host
	return host
end

function square.Apply(button, marker)
	button:SetSize(marker.size, marker.size)
	button.ufSquare.fill:SetColorTexture(Util.UnpackColor(marker.color))
end

local bar = {}

function bar.Create(button)
	local host = Host(button)
	Edged(host, 0.7)
	host.timer = CreateFrame("StatusBar", nil, host, TEMPLATE)
	host.timer:SetStatusBarTexture(WHITE)
	InsideEdge(host.timer, host)
	button.ufBar = host
	if not button.ufPreview then bar.Bind(button) end
	return host
end

function bar.Bind(button)
	button:SetDurationBar(button.ufBar.timer, { direction = Enum.StatusBarTimerDirection.RemainingTime })
end

function bar.Unbind(button)
	button:ClearDurationBar()
end

function bar.Apply(button, marker)
	button:SetSize(marker.width, marker.height)
	local timer = button.ufBar.timer
	timer:SetOrientation(marker.height > marker.width and "VERTICAL" or "HORIZONTAL")
	timer:SetStatusBarColor(Util.UnpackColor(marker.color))
end

function bar.Sample(button, aura)
	local timer = button.ufBar.timer
	local duration = aura.duration or 0
	timer:SetMinMaxValues(0, math.max(duration, 1))
	timer:SetValue(duration > 0 and (aura.remaining or duration) or 0)
end

local number = {}

function number.Create(button)
	local host = Host(button)
	host.text = host:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	button.ufNumber = host
	if not button.ufPreview then number.Bind(button) end
	return host
end

function number.Bind(button)
	button:SetDurationText(button.ufNumber.text, { textFormatter = AuraIcon.DurationFormatter() })
end

function number.Unbind(button)
	button:ClearDurationText()
end

-- The text grows away from its corner, whatever the length of the time.
function number.Apply(button, marker, art)
	button:SetSize(marker.size, marker.size)
	local host = button.ufNumber
	Media:ApplyFont(host.text, art.font, marker.size, art.fontOutline)
	host.text:SetTextColor(Util.UnpackColor(marker.color))
	host.text:ClearAllPoints()
	host.text:SetPoint(marker.anchor, host, marker.anchor)
end

function number.Sample(button, aura)
	local duration = aura.duration or 0
	button.ufNumber.text:SetText(duration > 0 and AuraIcon.DurationFormatter():Format(aura.remaining or duration) or "")
end

-- Over the health fill, under the shields and texts. The owner places the button.
local health = {}

function health.Create(button)
	local host = Host(button)
	host.fill = host:CreateTexture(nil, "ARTWORK")
	host.fill:SetAllPoints(host)
	button.ufHealth = host
	return host
end

-- Markers over the health bar share one frame level; the draw layer orders them.
function health.Apply(button, marker, _, sublevel)
	local host = button.ufHealth
	host:SetFrameLevel(button:GetFrameLevel())
	host.fill:SetDrawLayer("ARTWORK", sublevel)
	local r, g, b = Util.UnpackColor(marker.color)
	host.fill:SetColorTexture(r, g, b, marker.opacity)
end

local LOOKS = { icon = icon, square = square, bar = bar, number = number, health = health }

-- Switches the button to a look. Repeating a switch that was denied halfway is safe.
function Looks.Use(button, key)
	if button.ufLook == key then return end
	button.ufLooks = button.ufLooks or {}
	local frames, previous = button.ufLooks, LOOKS[button.ufLook]
	if previous then
		if previous.Unbind and not button.ufPreview then previous.Unbind(button) end
		frames[button.ufLook]:Hide()
	end
	if not frames[key] then
		frames[key] = LOOKS[key].Create(button)
	elseif LOOKS[key].Bind and not button.ufPreview then
		LOOKS[key].Bind(button)
	end
	frames[key]:Show()
	button.ufLook = key
end

function Looks.Apply(button, marker, art, sublevel)
	LOOKS[marker.look].Apply(button, marker, art, sublevel)
end

function Looks.Sample(button, look, aura)
	if LOOKS[look].Sample then LOOKS[look].Sample(button, aura) end
end
