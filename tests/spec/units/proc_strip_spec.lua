local Helpers = require("helpers")
local Mock = Helpers.Mock

local POISON_AURAS = { [2818] = true, [2819] = true, [11353] = true, [11354] = true, [25349] = true }
local POISON_CASTS = { 2823, 2824, 11355, 11356, 25351 }

describe("Procs and poisons after the DoT marker #dots #procs", function()
	local ns, element, class

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		element = ns.oUF.elements.UF_PendingDamage
		class = "ROGUE"
		_G.UnitClass = function() return class, class, 4 end
		Mock.guids.target = "mob"
	end)

	local function Bar(unit) return ns.Units.frames[unit].uf:GetRow("health"):GetBar() end
	local function Pending(unit) return Bar(unit).pendingDamage end
	local function Set(key, value) ns.Config:SetUnitValue("target", "health.bar.pendingDamage." .. key, value) end
	local function Strip() return Pending("target").procs end
	local function Slot() return Strip().container.__state.slots.procs end
	local function Call(obj, name)
		for _, call in ipairs(obj.__calls) do
			if call[1] == name then return call end
		end
	end
	local function Descends(region, ancestor)
		while region do
			if region == ancestor then return true end
			region = region:GetParent()
		end
		return false
	end
	local function Coat(id) Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. id, id) end
	local function Live()
		Set("procs", true)
		local frame = ns.Units.frames.target
		element.enable(frame, "target")
		element.update(frame, "UnitFramesRefresh")
		return frame
	end

	it("is off by default and builds nothing until switched on", function()
		assert.is_false(ns.Schema.Find(Bar("target"):GetSchema(), "pendingDamage.procs").default)
		assert.is_true(Pending("target").cfg.enabled)
		assert.is_nil(Strip())
	end)

	it("adds one native HARMFUL|PLAYER slot for the class's proc, covering the scale's fill", function()
		Live()
		local slot, strip = Slot(), Strip()
		assert.equals("HARMFUL|PLAYER", slot.filter)
		assert.same(POISON_AURAS, slot.options.candidateFilters.includeSpellIDs)
		assert.equals("target", strip.container:GetUnit())
		assert.is_true(strip.container:IsEnabled())
		local button = slot.frames[1]
		assert.same({ "ALL", strip.scale:GetStatusBarTexture() }, button.__state.points[1])
		assert.is_false(button.__state.mouseClickEnabled)
		assert.is_false(button.__state.mouseMotionEnabled)
		-- The marker's end starts the strip: the scale chains after the offset's fill.
		local fill = Bar("target").bar:GetStatusBarTexture()
		assert.equals(fill, strip.offset:GetAnchor("TOPRIGHT")[2])
		assert.equals(strip.offset:GetStatusBarTexture(), strip.scale:GetAnchor("TOPRIGHT")[2])
		assert.equals("TOPLEFT", strip.scale:GetAnchor("TOPRIGHT")[3])
	end)

	-- Blizzard_CustomAuraButton: both bars must be StatusBars below the button;
	-- the application bar's options need maxApplications (minApplications defaults to 0).
	it("binds a duration and a stack bar the way CustomAuraButtonSharedMixin requires", function()
		Live()
		local button, host = Slot().frames[1], Strip().live
		local duration, stacks = Call(button, "SetDurationBar"), Call(button, "SetApplicationBar")
		assert.equals(host.timer, duration[2])
		assert.is_true(duration[2]:IsObjectType("StatusBar"))
		assert.is_true(Descends(duration[2], button))
		assert.same({ direction = Enum.StatusBarTimerDirection.RemainingTime }, duration[3])
		assert.equals(host.stacks, stacks[2])
		assert.is_true(stacks[2]:IsObjectType("StatusBar"))
		assert.is_true(Descends(stacks[2], button))
		assert.same({ minApplications = 0, maxApplications = 5 }, stacks[3])
	end)

	it("sizes stacking Deadly Poison by the coated rank times its stack cap, and the stacks scale it", function()
		for _, id in ipairs(POISON_CASTS) do Mock.unknownSpells[id] = true end
		Live()
		local strip = Strip()
		assert.equals(0, strip.scale:GetValue(), "an item spell: no size before the first coating")
		Coat(11355)
		assert.equals(76 * 5, strip.scale:GetValue())
		assert.equals(11355, ns.Config.db.char.procRanks.deadlyPoison)

		-- The engine's ApplyApplicationBar for three applications, then the timer at 60%.
		local host = strip.live
		Mock.RunUntainted(function()
			host.stacks:SetMinMaxValues(0, math.max(5, 1))
			host.stacks:SetValue(3)
			host.stacks:SetShown(3 >= 0)
		end)
		assert.same({ "ALL", host.stacks:GetStatusBarTexture() }, host.timer.__state.points[1])
		local _, cap = host.stacks:GetMinMaxValues()
		assert.equals(76 * 3, strip.scale:GetValue() * host.stacks:GetValue() / cap)

		Coat(25351)
		assert.equals(124 * 5, strip.scale:GetValue())
	end)

	it("starts at the marker's total and steps a tracked Devouring Plague aside", function()
		class = "PRIEST"
		Live()
		local strip, pending = Strip(), Pending("target")
		assert.same({ [2944] = true, [19276] = true, [19277] = true, [19278] = true, [19279] = true, [19280] = true },
			Slot().options.candidateFilters.includeSpellIDs)
		assert.is_nil(Call(Slot().frames[1], "SetApplicationBar"))
		pending:SetDots({ { name = "Shadow Word: Pain", spellID = 589, school = 32, damage = 300 } }, 1, 300)
		assert.equals(300, strip.offset:GetValue())
		assert.equals(848, strip.scale:GetValue())
		pending:SetDots({ { name = "Devouring Plague", spellID = 19280, school = 32, damage = 400 } }, 1, 400)
		assert.equals(0, strip.scale:GetValue())
		pending:SetDots(nil, 0, 0)
		assert.equals(848, strip.scale:GetValue())
	end)

	it("draws nothing for a class without a proc", function()
		class = "WARRIOR"
		Live()
		assert.is_nil(Strip().container)
		assert.equals(0, Strip().scale:GetValue())
	end)

	it("prepares the slot after combat when switched on during it, and disables it when switched off", function()
		Mock.inCombat = true
		Live()
		assert.is_nil(Strip().container)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.equals("HARMFUL|PLAYER", Slot().filter)
		Set("procs", false)
		assert.is_false(Strip().container:IsEnabled())
		assert.is_false(Strip().container:IsShown())
	end)

	-- UNIT-105: the token stays "target", so the container has to be told.
	it("refreshes the slot for each new target", function()
		local frame = Live()
		local container = Strip().container
		local updates = container.__state.updates
		Mock.guids.target = "other"
		Mock.FireEvent("PLAYER_TARGET_CHANGED")
		element.update(frame, "PLAYER_TARGET_CHANGED")
		assert.equals("target", container:GetUnit())
		assert.equals(updates + 1, container.__state.updates)
	end)

	it("does no full refresh on health, power, aura and DoT changes", function()
		Live()
		local strip = Strip()
		local updates, draws, draw = strip.container.__state.updates, 0, strip.Draw
		strip.Draw = function(self)
			draws = draws + 1
			return draw(self)
		end
		for _, event in ipairs({ "UNIT_HEALTH", "UNIT_POWER_UPDATE", "UNIT_AURA" }) do Mock.FireEvent(event, "target") end
		ns.Events:Fire("DotsChanged", "mob")
		assert.is_true(draws > 0, "the DoT change redraws the marker and the strip")
		assert.equals(updates, strip.container.__state.updates)
	end)

	it("gates the kill icon past the bar's start edge, following reversed and vertical bars", function()
		Live()
		local host, bar = Strip().live, Bar("target").bar
		assert.equals([[Interface\TargetingFrame\UI-TargetingFrame-Skull]], host.icon:GetTexture())
		assert.same({ "TOPRIGHT", bar, "TOPLEFT", 0, 16 }, host.gate:GetAnchor("TOPRIGHT"))
		assert.same({ "CENTER", host.timer:GetStatusBarTexture(), "LEFT" }, { unpack(host.icon:GetAnchor("CENTER"), 1, 3) })
		assert.is_true(host.gate:IsShown())
		ns.Config:SetUnitValue("target", "health.bar.reverseFill", true)
		assert.same({ "TOPLEFT", bar, "TOPRIGHT", 0, 16 }, host.gate:GetAnchor("TOPLEFT"))
		assert.equals("RIGHT", host.icon:GetAnchor("CENTER")[3])
		Set("lethalIcon", false)
		assert.is_false(host.gate:IsShown())
	end)

	it("draws a sample strip in previews without touching the native slot", function()
		Set("procs", true)
		local frame = ns.Units.frames.target
		local values = ns.Units:GetSample("target")
		values.pendingDamage = { { name = "Corruption", school = 32, damage = 3000 } }
		values.procs = { name = "Deadly Poison", school = 8, damage = 400, stacks = 5, applications = 3, remaining = 0.5 }
		ns.Units:ShowSample(frame.uf, values)
		local strip = Strip()
		assert.is_nil(strip.container)
		assert.is_true(strip.sampleHost.frame:IsShown())
		assert.equals(3000, strip.offset:GetValue())
		assert.equals(2000, strip.scale:GetValue())
		assert.equals(3, strip.sampleHost.stacks:GetValue())
		assert.equals(0.5, strip.sampleHost.timer:GetValue())
		assert.same({ 0.35, 1, 0.35, 0.75 }, strip.sampleHost.timer.__state.color)
		values.procs = nil
		ns.Units:ShowSample(frame.uf, values)
		assert.is_false(strip.sampleHost.frame:IsShown())
	end)
end)
