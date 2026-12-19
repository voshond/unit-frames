local _, ns = ...

--[[
FUM-27 spike, developer only: does the engine's dispel tint work on FramesUI
rail pieces? `/uf perf dispel on` (then a client restart or /reload) dresses
every live harmful aura button with the chamfered corners of a compact
FramesUI icon, as textures on ufIconFrame, and registers them with the
engine in place of the backdrop border. `8` adds the four edges, `4` keeps
the corners only. Four additive glow pieces from the glow tier are
registered too, for typed debuffs only.

The report (`/uf perf dispel report`) answers the spike's questions as far
as the client can tell; the rest are LOOK lines for the owner. It goes to
UnitFramesDB.global.perfText["dispel tint spike"] and a box with a Copy
button, like every /uf perf report.

FramesUI comes from the Workbench copy until the core addon embeds its own
(FUM-26), so the switch loads the Workbench.
]]
local Spike = { buttons = setmetatable({}, { __mode = "k" }), combat = {}, engine = {} }
ns.DispelSpike = Spike

local TEXELS, NOMINAL = 14, 12
local CORNERS = {
	{ "chamfer.tl", "TOPLEFT" },
	{ "chamfer.tr", "TOPRIGHT", true },
	{ "chamfer.bl", "BOTTOMLEFT", false, true },
	{ "chamfer.br", "BOTTOMRIGHT", true, true },
}
-- Between the corners: strip, first point and its offsets in parts, second
-- point and its offsets in parts. Present even on icons under two cells,
-- so 8 registrations can be measured on every aura size.
local EDGES = {
	{ "top", "TOPLEFT", 1, 0, "TOPRIGHT", -1, -1 },
	{ "bottom", "BOTTOMLEFT", 1, 1, "BOTTOMRIGHT", -1, 0 },
	{ "left", "TOPLEFT", 0, -1, "BOTTOMLEFT", 1, 1 },
	{ "right", "TOPRIGHT", -1, -1, "BOTTOMRIGHT", 0, 1 },
}
-- Methods whose calls from outside this file (the engine) are counted.
local WATCHED = { "SetTexture", "SetTexCoord", "SetVertexColor", "SetBlendMode", "SetAlpha", "Show", "Hide", "SetShown",
	"SetDesaturated", "SetAtlas" }

local function Settings()
	local db = ns.Config.db
	return db and db.global.dispelSpike
end

function Spike:Enabled()
	return Settings() ~= nil
end

local function Library()
	local fui = LibStub("FramesUI-1.0", true)
	if not (fui and fui.Pieces) then
		C_AddOns.LoadAddOn("UnitFrames_Workbench")
		fui = LibStub("FramesUI-1.0", true)
	end
	return fui and fui.Pieces and fui or nil
end

-- Our own calls on the pieces, which the method hooks do not count.
local ours = 0
local function Ours(fn, ...)
	ours = ours + 1
	local ok, err = pcall(fn, ...)
	ours = ours - 1
	if not ok then error(err, 0) end
end

local function Watch(texture)
	for _, method in ipairs(WATCHED) do
		if texture[method] then
			hooksecurefunc(texture, method, function()
				if ours > 0 then return end
				Spike.engine[method] = (Spike.engine[method] or 0) + 1
			end)
		end
	end
end

local function Piece(host, layer)
	local texture = host:CreateTexture(nil, layer, nil, 7)
	Watch(texture)
	return texture
end

local function Secret(value)
	return issecretvalue and issecretvalue(value) or false
end

-- A pcall's result as plain text, or "secret", "forbidden" (an object
-- tainted code may not touch, as aura buttons in combat) or the error.
local function Outcome(ok, ...)
	if not ok then
		local err = tostring((...))
		return err:find("forbidden", 1, true) and "forbidden" or err:find("secret", 1, true) and "secret"
			or ("error: " .. err)
	end
	local parts = {}
	for index = 1, select("#", ...) do
		local value = select(index, ...)
		if Secret(value) then return "secret" end
		parts[#parts + 1] = type(value) == "number" and string.format("%.4f", value) or tostring(value)
	end
	return table.concat(parts, ",")
end

-- A getter of a button or its pieces; every such read goes through here.
local function Read(object, method)
	local ok, fn = pcall(function() return object[method] end)
	if not ok then return "forbidden" end
	if not fn then return "n/a" end
	return Outcome(pcall(fn, object))
end

-- What a piece showed right after we set it up.
local function Snapshot(texture)
	return { coords = Read(texture, "GetTexCoord"), file = Read(texture, "GetTexture"),
		blend = Read(texture, "GetBlendMode") }
end

local function Options(curve, typedOnly)
	return {
		style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
		showWhenHarmful = true, showWhenHelpful = false, showWithoutDispelType = not typedOnly,
		customDispelColorCurve = curve,
	}
end

local function Unregister(button, state)
	for _, texture in ipairs(state.registered) do button:RemoveDispelTypeTexture(texture) end
	state.registered = {}
end

local function Register(button, state, textures, curve, typedOnly, kind)
	local start = debugprofilestop()
	ns.Perf:Begin("dispel registration")
	for _, texture in ipairs(textures) do
		button:AddDispelTypeTexture(texture, Options(curve, typedOnly))
		ns.Perf:Count("auraDispelRegister")
		state.registered[#state.registered + 1] = texture
	end
	ns.Perf:End("dispel registration")
	local stats = Spike[kind] or { calls = 0, ms = 0 }
	stats.calls, stats.ms = stats.calls + #textures, stats.ms + debugprofilestop() - start
	Spike[kind] = stats
end

local function Create(button)
	local host = button.ufIconFrame
	local state = { corners = {}, edges = {}, glows = {}, registered = {}, snapshots = {} }
	for index = 1, 4 do
		state.corners[index] = Piece(host, "OVERLAY")
		state.edges[index] = Piece(host, "OVERLAY")
		state.glows[index] = Piece(host, "BACKGROUND")
	end
	Spike.buttons[button] = state
	return state
end

local function Layout(fui, state, host, width, height, edges)
	local cell, texel = fui.Pieces.Metrics(host, NOMINAL)
	local part = math.min(math.min(width, height) / 2, cell)
	local texels = part / cell * TEXELS
	state.cell, state.part = cell, part
	for index, corner in ipairs(CORNERS) do
		local texture = state.corners[index]
		local left = corner[3] and TEXELS - texels or 0
		local top = corner[4] and TEXELS - texels or 0
		fui.Pieces.SetRailPart(texture, corner[1], left, left + texels, top, top + texels)
		texture:ClearAllPoints()
		texture:SetPoint(corner[2])
		texture:SetSize(part, part)
		texture:Show()
		local glow = state.glows[index]
		fui.Pieces.SetShadow(glow, "glow", corner[1])
		fui.Pieces.PlaceShadow(glow, texture, texel)
		glow:SetBlendMode("ADD")
		glow:Show()
	end
	for index, edge in ipairs(EDGES) do
		local texture = state.edges[index]
		fui.Pieces.SetStrip(texture, edge[1])
		texture:ClearAllPoints()
		texture:SetPoint("TOPLEFT", host, edge[2], edge[3] * part, edge[4] * part)
		texture:SetPoint("BOTTOMRIGHT", host, edge[5], edge[6] * part, edge[7] * part)
		texture:SetShown(edges)
	end
end

-- Dresses `button` instead of the backdrop dispel border. Re-registers only
-- when the size, colours or piece count change, as ApplyDispelBorder does.
function Spike:Dress(button, width, height, dispelColors)
	ns.Components.Backdrop.SetBorderColor(button.ufIconFrame, 0, 0, 0, 0)
	local fui = Library()
	if not fui then return end
	local pieces = Settings().pieces == 8 and 8 or 4
	local state = self.buttons[button] or Create(button)
	if state.width == width and state.height == height and state.colors == dispelColors and state.pieces == pieces then
		return
	end
	state.width, state.height, state.colors, state.pieces = width, height, dispelColors, pieces
	Unregister(button, state)
	Ours(Layout, fui, state, button.ufIconFrame, width, height, pieces == 8)
	local border = {}
	for index = 1, 4 do border[#border + 1] = state.corners[index] end
	if pieces == 8 then
		for index = 1, 4 do border[#border + 1] = state.edges[index] end
	end
	for _, texture in ipairs(border) do state.snapshots[texture] = Snapshot(texture) end
	for _, texture in ipairs(state.glows) do state.snapshots[texture] = Snapshot(texture) end
	state.border = border
	local curve = ns.AuraIcon.DispelCurve(dispelColors)
	Register(button, state, border, curve, false, "border" .. pieces)
	Register(button, state, state.glows, curve, true, "glow")
end

-- Hides every registered piece ourselves; the next report counts how many
-- the engine showed again.
function Spike:HideAll()
	local count = 0
	for _, state in pairs(self.buttons) do
		for _, texture in ipairs(state.registered) do
			Ours(texture.Hide, texture)
			count = count + 1
		end
	end
	self.hidden = { count = count, time = GetTime() }
	return count
end

-- Effective scale, size and FramesUI metrics of aura descendants, read in
-- combat (one second after it starts). Every outcome is kept: a read may be
-- secret or the object forbidden to tainted code.
function Spike:SampleCombat()
	local fui = LibStub("FramesUI-1.0", true)
	local tally = { lockdown = tostring(InCombatLockdown()) }
	for button, state in pairs(self.buttons) do
		local visible = Read(button, "IsVisible")
		tally[visible] = (tally[visible] or 0) + 1
		if visible ~= "false" and #self.combat < 8 then
			local sample = {
				visible = visible,
				button = Read(button, "GetEffectiveScale"), icon = Read(button.ufIconFrame, "GetEffectiveScale"),
				cooldown = Read(button.ufCooldown, "GetEffectiveScale"), piece = Read(state.corners[1], "GetEffectiveScale"),
				width = Read(button.ufIconFrame, "GetWidth"),
			}
			sample.metrics = Outcome(pcall(function()
				return (fui.Pieces.Metrics(button.ufIconFrame, NOMINAL))
			end))
			self.combat[#self.combat + 1] = sample
		end
	end
	self.combatTally = tally
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:SetScript("OnEvent", function()
	if Spike:Enabled() then C_Timer.After(1, function() Spike:SampleCombat() end) end
end)

-- Average client time of adding and removing `count` pieces, `runs` times.
local function Bench(button, textures, curve, runs)
	local add, remove = 0, 0
	for _ = 1, runs do
		local start = debugprofilestop()
		for _, texture in ipairs(textures) do button:AddDispelTypeTexture(texture, Options(curve, false)) end
		add = add + debugprofilestop() - start
		start = debugprofilestop()
		for _, texture in ipairs(textures) do button:RemoveDispelTypeTexture(texture) end
		remove = remove + debugprofilestop() - start
	end
	return add / runs, remove / runs
end

local function Line(...) ns:Print(...) end

function Spike:Report()
	ns.Perf:Divider("dispel tint spike")
	local settings = Settings()
	Line("switch", settings and ("on, " .. (settings.pieces or 4) .. " border pieces") or "off")
	local dressed, sample = 0, nil
	for button, state in pairs(self.buttons) do
		dressed = dressed + 1
		if not sample or Read(button, "IsVisible") == "true" then sample = { button = button, state = state } end
	end
	Line("dressed aura buttons", dressed)
	local fui = LibStub("FramesUI-1.0", true)
	Line("FramesUI MINOR", fui and fui.MINOR, "art", fui and fui.mediaPath)
	if not sample then
		Line("no dressed buttons: turn the switch on, restart the client and get a debuff")
		return
	end
	local button, state = sample.button, sample.state
	Line(string.format("sample icon %sx%s, cell %.2f, part %.2f", tostring(state.width), tostring(state.height),
		state.cell or 0, state.part or 0))

	Line("Q1 PreserveAsset keeps cropped coordinates and NEAREST")
	local kept, changed = 0, 0
	for texture, before in pairs(state.snapshots) do
		local now = Snapshot(texture)
		if now.coords == before.coords and now.file == before.file then kept = kept + 1 else
			changed = changed + 1
			Line("  changed: coords", before.coords, "->", now.coords, "file", before.file, "->", now.file)
		end
	end
	Line("  pieces with coordinates and file unchanged:", kept, "changed:", changed)
	Line("  engine calls seen: SetTexture", self.engine.SetTexture or 0, "SetTexCoord", self.engine.SetTexCoord or 0,
		"SetAtlas", self.engine.SetAtlas or 0, "SetVertexColor", self.engine.SetVertexColor or 0)
	Line("  corner vertex colour now:", Read(state.corners[1], "GetVertexColor"))
	Line("  LOOK: are the corners crisp (single pixel steps) and in the debuff's colour?")

	Line("Q2 engine show and hide against ours")
	Line("  engine calls seen: Show", self.engine.Show or 0, "Hide", self.engine.Hide or 0, "SetShown",
		self.engine.SetShown or 0, "SetAlpha", self.engine.SetAlpha or 0)
	local shown = 0
	for _, texture in ipairs(state.registered) do
		local value = Read(texture, "IsShown")
		if value ~= "true" and value ~= "false" then shown = value; break end
		if value == "true" then shown = shown + 1 end
	end
	Line("  sample button pieces shown now:", shown, "of", #state.registered)
	if self.hidden then
		local again = 0
		for _, other in pairs(self.buttons) do
			for _, texture in ipairs(other.registered) do
				if Read(texture, "IsShown") == "true" then again = again + 1 end
			end
		end
		Line(string.format("  after /uf perf dispel hide (%d pieces, %.0fs ago): %d shown again", self.hidden.count,
			GetTime() - self.hidden.time, again))
	else
		Line("  run /uf perf dispel hide, wait for a debuff to refresh, then report again")
	end
	Line("  LOOK: an untyped debuff shows the border but no glow; a typed one shows both")

	Line("Q3 additive glow pieces")
	Line("  glow blend now:", Read(state.glows[1], "GetBlendMode"), "vertex colour:", Read(state.glows[1], "GetVertexColor"),
		"engine SetBlendMode calls:", self.engine.SetBlendMode or 0)
	Line("  LOOK: is the glow around a typed debuff in its debuff colour?")

	Line("Q4 pieces on ufIconFrame against the cooldown swipe")
	Line("  levels: iconFrame", Read(button.ufIconFrame, "GetFrameLevel"), "cooldown", Read(button.ufCooldown, "GetFrameLevel"),
		"cover", Read(button.ufCover, "GetFrameLevel"), "corner layer", Read(state.corners[1], "GetDrawLayer"))
	Line("  LOOK: on a debuff with a duration, does the swipe darken the corners?")

	Line("Q5 GetEffectiveScale on aura descendants in combat")
	if not self.combatTally then Line("  no samples yet: enter combat with a debuff shown, then report again") end
	if self.combatTally then
		local parts = {}
		for key, value in pairs(self.combatTally) do parts[#parts + 1] = key .. "=" .. tostring(value) end
		table.sort(parts)
		Line("  button IsVisible outcomes:", table.concat(parts, " "))
	end
	for index, entry in ipairs(self.combat) do
		Line(string.format("  #%d visible %s: button %s icon %s cooldown %s piece %s width %s metrics %s", index,
			entry.visible, entry.button, entry.icon, entry.cooldown, entry.piece, entry.width, entry.metrics))
	end

	Line("Q6 cost of 4 against 8 registrations")
	for _, kind in ipairs({ "border4", "border8", "glow" }) do
		local stats = self[kind]
		if stats then
			Line(string.format("  live %s: %d registrations, %.3f ms total, %.4f ms each", kind, stats.calls, stats.ms,
				stats.ms / math.max(1, stats.calls)))
		end
	end
	if InCombatLockdown() then
		Line("  bench skipped in combat")
	else
		local curve = ns.AuraIcon.DispelCurve(state.colors)
		local corners, all = {}, {}
		for index = 1, 4 do corners[index] = state.corners[index] end
		for index = 1, 4 do all[index], all[index + 4] = state.corners[index], state.edges[index] end
		local ok, err = pcall(function()
			Unregister(button, state)
			for _, set in ipairs({ { "4", corners }, { "8", all } }) do
				local add, remove = Bench(button, set[2], curve, 25)
				Line(string.format("  bench %s pieces: add %.4f ms, remove %.4f ms per button (25 runs)", set[1], add, remove))
			end
		end)
		if not ok then Line("  bench error:", err) end
		-- Register the live pieces again.
		local width, height = state.width, state.height
		state.width = nil
		ok, err = pcall(self.Dress, self, button, width, height, state.colors)
		if not ok then Line("  re-register error:", err) end
	end
end

function Spike:Command(value)
	local db = ns.Config.db
	local command = value:match("^(%S*)")
	if command == "on" or command == "4" or command == "8" then
		db.global.dispelSpike = { pieces = command == "8" and 8 or 4 }
		Library()
		ns:Print("dispel spike on; /reload to dress the aura buttons")
	elseif command == "off" then
		db.global.dispelSpike = nil
		ns:Print("dispel spike off; /reload to restore the backdrop border")
	elseif command == "hide" then
		ns:Print("dispel spike hid", self:HideAll(), "registered pieces")
	elseif command == "report" then
		self:Report()
	else
		ns:Print("/uf perf dispel on | 4 | 8 | off | hide | report - FUM-27 dispel tint spike")
	end
end
