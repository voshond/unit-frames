-- Shared helpers for specs: a fresh mocked client with the addon loaded.
local Mock = dofile("tests/mock/wow.lua")
local NewStubOUF = dofile("tests/mock/ouf.lua")
local Loader = require("wowmock.loader")

local Helpers = { Mock = Mock }

-- The wow-ui-testing library folder, and the Blizzard UI source its pin names
-- (present after bash .wut/scripts/update-client-source.sh --sync).
Helpers.WutDir = package.searchpath("wowmock.loader", package.path):match("^(.*)/wowmock/loader%.lua$")
Helpers.ClientSource = Helpers.WutDir .. "/.client-source/forever"

-- Libraries that need the real client; tests use stand-ins instead.
Loader.Skip({
	"Libs/oUF/",         -- replaced by tests/mock/ouf.lua
	"Libs/LibEditMode/", -- optional at runtime (LibStub(..., true))
})

-- Loads every file listed in a TOC, in order, passing (addonName, ns) as the
-- chunk varargs exactly like the client does.
--
-- Helpers.UseLegacyBorder(true) makes every later core load default to the
-- border profiles drew before FramesUI became the default, as a stamped
-- profile does: for specs about the legacy Backdrop art.
local legacyBorder = false
function Helpers.UseLegacyBorder(enabled)
	legacyBorder = enabled == true
end

-- Helpers.UseEagerAuras(true) makes every later core load build each aura
-- part's groups (ten buttons each) when the part is enabled, as before
-- UNIT-84, instead of on the unit's first aura: for specs about the styling
-- of live buttons, which the mock has no auras for.
local eagerAuras = false
function Helpers.UseEagerAuras(enabled)
	eagerAuras = enabled == true
end

-- Helpers.UseLegacyGroups(true) makes every later ClickGrid load default to
-- the group panel of v1.9.0, as a stamped profile looks (Config.LEGACY_GROUPS):
-- for specs that switch single indicators, debuffs or range on themselves or
-- count the work of a refresh.
local legacyGroups = false
function Helpers.UseLegacyGroups(enabled)
	legacyGroups = enabled == true
end

local function ApplyLegacyGroups(ns, cg)
	local legacy = ns.Config.LEGACY_GROUPS
	for group, values in pairs(legacy.settings) do
		for key, value in pairs(values) do ns.Schema.Find(cg.Config.schema, group .. "." .. key).default = value end
	end
	local member = cg.definitions.member
	member.rangeDefaults = ns.Util.Copy(legacy.member.range)
	member.lowHealth.defaults.enabled = legacy.member.lowHealth.enabled
	local debuffs = ns.Util.Merge(member.auras.defaults.debuffs, legacy.member.auras.debuffs)
	for key in pairs(ns.Config.LEGACY_GROUP_DEBUFFS) do debuffs[key] = nil end
end

-- The FramesUI addons from .framesui (bash scripts/fetch-framesui.sh).
Helpers.FRAMESUI_TOC = ".framesui/FramesUI/FramesUI.toc"
Helpers.WIDGETS_TOC = ".framesui/FramesUI_Widgets/FramesUI_Widgets.toc"

-- The MINOR of the pinned FramesUI, read from its source.
function Helpers.FramesUIMinor()
	local file = assert(io.open(".framesui/FramesUI/Core/Init.lua"))
	local minor = tonumber(file:read("*a"):match('"FramesUI%-1%.0", (%d+)'))
	file:close()
	return minor
end

-- True once FramesUI_Widgets is loaded.
function Helpers.WidgetsLoaded()
	return Mock.loadedAddons.FramesUI_Widgets ~= nil
end

-- Addons that load on demand for real in every spec.
local ON_DEMAND = { FramesUI_Widgets = Helpers.WIDGETS_TOC, UnitFrames_Perf = "UnitFrames_Perf/UnitFrames_Perf.toc" }

-- Loads one as the client's C_AddOns.LoadAddOn does: the first call loads its
-- files and fires ADDON_LOADED before it returns, later calls return true at once.
function Helpers.LoadOnDemand(name)
	if not Mock.loadedAddons[name] then
		Loader.LoadToc(ON_DEMAND[name], name)
		Mock.FireEvent("ADDON_LOADED", name)
	end
	return true
end

-- C_AddOns.LoadAddOn with a spec's stub load(name) for every other name (by
-- default they load). The stub sees UnitFrames_Perf too, first: it loads for
-- real unless the stub returns false.
function Helpers.StubLoadAddOn(load)
	C_AddOns.LoadAddOn = function(name)
		if name == "FramesUI_Widgets" then return Helpers.LoadOnDemand(name) end
		if load then
			local loaded, reason = load(name)
			if name ~= "UnitFrames_Perf" or loaded == false then return loaded, reason end
		end
		return not ON_DEMAND[name] or Helpers.LoadOnDemand(name)
	end
end

-- FramesUI, the core's dependency, loaded as the client does before the core.
local function LoadFramesUI()
	if Mock.loadedAddons.FramesUI then return end
	Helpers.StubLoadAddOn()
	Loader.LoadToc(Helpers.FRAMESUI_TOC, "FramesUI")
	Mock.FireEvent("ADDON_LOADED", "FramesUI")
end

function Helpers.LoadToc(toc, name, ns, ...)
	if name == "UnitFrames" then LoadFramesUI() end
	local result = Loader.LoadToc(toc, name, ns, ...)
	if legacyBorder and name == "UnitFrames" then
		for key, value in pairs(ns.Config.LEGACY_BORDER) do ns.Schema.Find(ns.Theme.schema, key).default = value end
	end
	if eagerAuras and name == "UnitFrames" then ns.Components.Auras.lazy = false end
	return result
end

-- Fresh mock client + freshly loaded UnitFrames (with the stub oUF as ns.oUF).
-- initialize = true also runs the ADDON_LOADED setup (AceDB, media);
-- login = true also runs the oUF factories (spawns the unit frames).
-- saved/logs/perf: the UnitFramesDB/UnitFramesLogs/UnitFramesPerfDB saved
-- variables found at load. beforeLoad() may change the mocked client first.
function Helpers.LoadAddon(initialize, login, saved, logs, perf, beforeLoad)
	Mock.Install()
	if beforeLoad then beforeLoad() end
	_G.UnitFramesLogs = logs
	_G.UnitFramesDB = saved
	_G.UnitFramesPerfDB = perf
	local ns = { oUF = NewStubOUF(Mock) }
	Helpers.LoadToc("UnitFrames/UnitFrames.toc", "UnitFrames", ns)
	if initialize or login then
		Mock.FireEvent("ADDON_LOADED", "UnitFrames")
	end
	if login then
		ns.oUF:RunFactories()
	end
	return ns
end

-- Loads the performance tools (UnitFrames_Perf) into a loaded addon and passes
-- its values on: UF, CG = Helpers.WithPerf(Helpers.LoadClickGrid()).
function Helpers.WithPerf(ns, ...)
	assert(ns.Perf:Load())
	return ns, ...
end

-- Blizzard's aura button code (library README, Aura buttons): native
-- containers then give their buttons the unit's auras from Mock.State.
-- Call it after a load, before any aura group exists.
function Helpers.LoadAuraButtons()
	-- The client's checks of aura button options; they return the options.
	_G.C_AuraContainerUtil = setmetatable({}, { __index = function() return function(options) return options end end })
	local Blizzard = require("wowmock.blizzard")
	Blizzard.Load("Blizzard_PrivateAurasUI", { files = { "Shared/PrivateAurasTooltip.lua" } })
	Blizzard.Load("Blizzard_SharedXMLGame", { files = { "Tooltip/TooltipDataHandler.lua" } })
	Blizzard.Load("Blizzard_GameTooltip", { files = { "GameTooltip.lua" } })
	Blizzard.Load("Blizzard_AuraContainer", { files = {
		"Blizzard_AuraContainerShared.lua", "Blizzard_AuraContainerUtil.lua",
		"Blizzard_AuraButton.lua", "Blizzard_AuraButton.xml", "Blizzard_AuraButtonTooltip.xml",
		"Blizzard_CustomAuraButton.lua", "Blizzard_CustomAuraButton.xml",
	} })
end

-- Core + Workbench, with the extra UI mocks and the player frame spawned.
-- Returns core ns and the Workbench.
function Helpers.LoadWorkbench(build)
	Mock.Install()
	if build then
		local metadata = C_AddOns.GetAddOnMetadata
		C_AddOns.GetAddOnMetadata = function(name, key)
			if build[key] ~= nil then return build[key] end
			return metadata(name, key)
		end
	end
	_G.UnitFramesLogs = nil
	Mock.InstallUI()
	local ns = { oUF = NewStubOUF(Mock) }
	Helpers.LoadToc("UnitFrames/UnitFrames.toc", "UnitFrames", ns)
	Mock.FireEvent("ADDON_LOADED", "UnitFrames")
	ns.oUF:RunFactories()
	Helpers.LoadToc("UnitFrames_Workbench/UnitFrames_Workbench.toc", "UnitFrames_Workbench")
	return ns, ns.Workbench
end

-- Changes an inspector control as the user does: FramesUI widgets call
-- onChange(widget, value) (a field submits), UnitFrames widgets onChange(value).
function Helpers.Change(control, value)
	local opts = control.opts
	if not control.context then return opts.onChange(value) end
	if opts.onSubmit then return opts.onSubmit(control, value) end
	return opts.onChange(control, value)
end

-- Clicks the segment of a FramesUI SegmentButton showing `value`, as the user does.
function Helpers.PickSegment(control, value)
	for _, segment in ipairs(control.segments) do
		if segment:IsShown() and segment.option.value == value then return segment:RunScript("OnClick", "LeftButton") end
	end
	error("no segment " .. tostring(value))
end

-- A Select's options as { value, label } pairs.
function Helpers.Values(select)
	local values = {}
	for _, option in ipairs(select.options) do values[#values + 1] = { option.value, option.label } end
	return values
end

-- A client layout pass down a frame tree, parents first: each frame takes the
-- size its anchors give it, then runs OnSizeChanged, changed or not. Proofs
-- use it to lay out a tree at once; specs take a frame step (Mock.Advance).
function Helpers.LayoutPass(frame)
	local state = rawget(frame, "__state")
	if state and frame.GetRect and frame:GetNumPoints() > 1 then
		local _, _, width, height = frame:GetRect()
		if width and height then state.width, state.height = width, height end
	end
	local run = frame.GetScript and frame:GetScript("OnSizeChanged")
	if run then run(frame, frame:GetWidth(), frame:GetHeight()) end
	if not frame.GetChildren then return end
	for _, child in ipairs({ frame:GetChildren() }) do Helpers.LayoutPass(child) end
end

-- Clicks the Workbench nav row with this id, as the user does.
function Helpers.PickNav(workbench, id)
	for _, item in ipairs(workbench.list.items) do
		if item.id == id then
			workbench.list:Pick(item)
			return item
		end
	end
	error("no nav row " .. tostring(id))
end

-- Core (initialized, frames spawned) + Getting started, loaded the way
-- UF:OpenOnboarding loads it. saved: the UnitFramesDB found at load.
-- Returns core ns, the guide and its private namespace.
function Helpers.LoadOnboarding(saved)
	local ns = Helpers.LoadAddon(true, true, saved)
	Mock.InstallUI()
	local ob = Helpers.LoadToc("UnitFrames_Onboarding/UnitFrames_Onboarding.toc", "UnitFrames_Onboarding")
	Helpers.StubLoadAddOn(function(name) return name == "UnitFrames_Onboarding" end)
	-- The guide is a FramesUI modal: open and close it at once, since no frames tick its fades.
	LibStub("FramesUI-1.0").motion = false
	return ns, ns.Onboarding, ob
end

-- Documented group and marker API the mock does not install yet (group
-- tools). Returns the state the stubs read and the calls they record.
function Helpers.InstallGroupAPI()
	local api = { calls = {}, leader = false, assistant = false }
	local function Record(...) api.calls[#api.calls + 1] = { ... } end
	_G.UnitIsGroupLeader = function() return api.leader end
	_G.UnitIsGroupAssistant = function() return api.assistant end
	_G.CanBeRaidTarget = function() return true end
	_G.IsRaidMarkerSystemEnabled = function() return true end
	_G.InitiateRolePoll = function() Record("InitiateRolePoll") return true end
	_G.C_Ping = { IsPingSystemEnabled = function() return true end }
	_G.C_PartyInfo = {
		ConvertToRaid = function() Record("ConvertToRaid") end,
		ConvertToParty = function() Record("ConvertToParty") end,
	}
	Helpers.groupAPI = api
	return api
end

-- saved: the ClickGrid profile found at load ({ settings, member, target, pet }),
-- or a whole UnitFramesDB (a table with `profiles`).
-- beforeLogin() may set up the group the player logs in with.
function Helpers.LoadClickGrid(workbench, saved, beforeLogin)
	local db = saved and saved.profiles and saved or saved and { namespaces = { ClickGrid = { profiles = { Default = saved } } } }
	local ns = Helpers.LoadAddon(true, true, db)
	Mock.InstallUI()
	Helpers.InstallGroupAPI()
	local cg = Helpers.LoadToc("UnitFrames_ClickGrid/UnitFrames_ClickGrid.toc", "UnitFrames_ClickGrid")
	if legacyGroups then ApplyLegacyGroups(ns, cg) end
	Mock.FireEvent("ADDON_LOADED", "UnitFrames_ClickGrid")
	if beforeLogin then beforeLogin() end
	Mock.FireEvent("PLAYER_LOGIN")
	if workbench then
		Helpers.LoadToc("UnitFrames_Workbench/UnitFrames_Workbench.toc", "UnitFrames_Workbench")
		Mock.FireEvent("ADDON_LOADED", "UnitFrames_Workbench")
	end
	return ns, cg, ns.Workbench
end

-- The restricted environment the smart click snippet uses and the mock lacks:
-- modifier, combat and group state, the help/dead conditionals, and the
-- handle's CallMethod, which runs its method as addon code. Returns the held
-- modifier keys and the units in the group, both for specs to change.
function Helpers.InstallSmartClicks(cg)
	local keys, grouped = {}, { party1 = true, party1target = true }
	_G.IsAltKeyDown = function() return keys.alt == true end
	_G.IsControlKeyDown = function() return keys.ctrl == true end
	_G.IsShiftKeyDown = function() return keys.shift == true end
	_G.PlayerInCombat = function() return Mock.inCombat == true end
	_G.UnitPlayerOrPetInParty = function(unit) return grouped[unit] == true end
	_G.UnitPlayerOrPetInRaid = function() return false end
	_G.SecureCmdOptionParse = function(text)
		local unit, state, result = text:match("^%[@([^,]+),help,(%a+)%] (%a+)$")
		if unit and (state == "dead") == (UnitIsDead(unit) == true) then return result end
	end
	cg.panel.CallMethod = function(self, name, ...) Mock.RunTainted(self[name], self, ...) end
	return keys, grouped
end

-- A party for the missing raid buffs: the player's class, the first ranks they
-- know and the other members' classes. Everyone is in range and plain (the
-- client hides nothing out of combat), and the cells show the party. Returns
-- the state the stubs read: known[id], reagents[spell name], range[unit].
function Helpers.InstallRaidBuffs(cg, class, known, members)
	local State = require("wowmock.state")
	local api = { known = {}, reagents = {}, range = {} }
	for _, id in ipairs(known) do api.known[id] = true end
	State.Clear()
	State.SetUnit("player", { class = class })
	local group = {}
	for index, member in ipairs(members) do group[index] = { name = "Member" .. index, class = member } end
	State.SetGroup({ members = group })
	_G.UnitClass = function(unit)
		local record = State.Get(unit)
		if record then return record.class, record.class end
	end
	_G.UnitIsUnit = function(a, b) return State.Get(a) == State.Get(b) end
	_G.UnitName = function(unit)
		local record = State.Get(unit)
		return record and record.name
	end
	_G.CheckInteractDistance = function(unit) return api.range[unit] ~= false end
	_G.PlayerInCombat = function() return Mock.inCombat == true end
	_G.SPELL_FAILED_LINE_OF_SIGHT = "Target not in line of sight"
	_G.GetBindingText = function(key) return key end
	C_SpellBook.IsSpellKnown = function(id) return api.known[id] == true end
	C_Spell.IsSpellInRange = function(_, unit) return api.range[unit] ~= false end
	C_Spell.IsConsumableSpell = function(name) return api.reagents[name] ~= nil end
	C_Spell.GetSpellCastCount = function(name) return api.reagents[name] or 0 end
	cg.headers.party:Assign(1, "player")
	for index = 1, #members do cg.headers.party:Assign(index + 1, "party" .. index) end
	return api
end

-- Gives the Workbench stage, sized by its anchors, a size of its own, then
-- lets a frame step resize what those anchors hold.
function Helpers.SizeStage(wb, width, height)
	wb.stage:ClearAllPoints()
	wb.stage:SetPoint("TOPLEFT")
	wb.stage:SetSize(width, height)
	Mock.Advance(0.1)
end

-- A party cell to render: the stub headers place none, so it gets the middle
-- of the screen.
function Helpers.ProofCell(cg)
	local header = cg.headers.party
	header:Show()
	local cell = header:GetAttribute("child1")
	cell:ClearAllPoints()
	cell:SetPoint("CENTER", UIParent)
	cell:Show()
	return cell
end

-- One click of the smart wrapper as the client runs it (OnClick's pre-body).
function Helpers.SmartClick(cg, frame, button, down)
	return Mock.RunRestrictedSnippet(cg.panel, "local button, down = ...\n" .. cg.Bindings.SMART_CLICK, frame, button, down == true)
end

-- The frame handle methods the hover keys use and the mock lacks: the panel's
-- key bindings (they land in Mock.overrideBindings) and the hit test of the
-- grid buttons made so far. Returns the mouse: Enter and Leave move the cursor
-- onto and off a button, and `over` is the button under it.
function Helpers.InstallHoverKeys(cg)
	local mouse = {}
	cg.panel.ClearBindings = function(self) ClearOverrideBindings(self) end
	cg.panel.SetBindingClick = function(self, ...) SetOverrideBindingClick(self, ...) end
	for _, frame in ipairs(cg.frames) do
		frame.IsUnderMouse = function(self) return mouse.over == self end
	end
	function mouse.Enter(frame)
		mouse.over = frame
		frame:RunScript("OnEnter", true)
	end
	function mouse.Leave(frame)
		if mouse.over == frame then mouse.over = nil end
		frame:RunScript("OnLeave", true)
	end
	return mouse
end

-- Runs the frames ClickGrid needs to build the raid cells still missing.
-- Returns how many there were.
function Helpers.BuildRaid()
	local builder, frames = UnitFrames.ClickGrid.raidBuilder, 0
	while builder:IsShown() do
		frames = frames + 1
		assert(frames < 100, "The raid build does not end")
		builder:RunScript("OnUpdate", 0.016)
	end
	return frames
end

-- Puts the player in a raid: subgroups[i] is member i's subgroup. ClickGrid
-- starts to build its raid cells on the roster update this fires.
function Helpers.JoinRaid(subgroups)
	Mock.inRaid, Mock.groupSize, Mock.raidSubgroups = true, #subgroups, subgroups
	Mock.FireEvent("GROUP_ROSTER_UPDATE")
	Helpers.BuildRaid()
end

-- Gives a unit button oUF's event methods. Returns fire(event, unit, ...),
-- which calls the handlers the client would: an event registered with a unit
-- arrives only for the frame's unit. `events` lists the registered events
-- ({ [event] = { unitless = , handlers } }).
function Helpers.RecordUnitEvents(frame)
	local events = {}
	frame.RegisterEvent = function(_, event, handler, unitless)
		local entry = events[event] or {}
		events[event] = entry
		entry.unitless = entry.unitless or unitless or false
		for _, known in ipairs(entry) do if known == handler then return end end
		entry[#entry + 1] = handler
	end
	frame.UnregisterEvent = function(_, event, handler)
		local entry = events[event]
		if not entry then return end
		for index, known in ipairs(entry) do
			if known == handler then table.remove(entry, index) break end
		end
		if #entry == 0 then events[event] = nil end
	end
	return function(event, unit, ...)
		local entry = events[event]
		if not entry or not entry.unitless and unit ~= frame.__unit then return end
		for _, handler in ipairs(entry) do handler(frame, event, unit, ...) end
	end, events
end

local proof
function Helpers.Snapshot(name, region, options)
	if os.getenv("UF_PROOF") ~= "1" then return nil end
	proof = proof or dofile("tests/proof/setup.lua").Proof()
	return proof:Snapshot(region, "spec-" .. name, options)
end

-- A texture's alpha as drawn: its own times every parent frame's.
function Helpers.DrawnAlpha(texture)
	local alpha = texture:GetAlpha()
	local parent = texture:GetParent()
	while parent do
		alpha = alpha * parent:GetAlpha()
		parent = parent:GetParent()
	end
	return alpha
end

return Helpers
