local Helpers = require("helpers")
local Mock = Helpers.Mock

local REJUVENATION, REGROWTH = 774, 8936

describe("Heals over time on the health bar #hots", function()
	local ns, element, class, casts

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		element, class, casts = ns.oUF.elements.UF_PendingHealing, "DRUID", 0
		_G.UnitClass = function() return class, class, 11 end
		_G.UnitExists = function() return true end
		_G.UnitIsPlayer = function() return true end
		_G.UnitName = function(unit) return unit == "player" and "Mendwell" or "Tankard" end
	end)

	local function Bar(unit) return ns.Units.frames[unit or "target"].uf:GetRow("health"):GetBar() end
	local function Healing(unit) return Bar(unit).pendingHealing end
	local function Set(path, value) ns.Config:SetUnitValue("target", "health.bar." .. path, value) end
	local function Clips(frame)
		for _, call in ipairs(frame.__calls) do
			if call[1] == "SetClipsChildren" then return call[2] end
		end
	end
	local function Slots() return Healing().container.__state.slots end
	local function Live()
		Set("pendingHealing.enabled", true)
		local frame = ns.Units.frames.target
		element.enable(frame, "target")
		element.update(frame, "UnitFramesRefresh")
		return frame
	end
	local function Cast(spellID, target)
		casts = casts + 1
		Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", target or "Tankard", "cast-" .. casts, spellID)
		Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. casts, spellID)
	end
	local function Advance(seconds)
		Mock.time = Mock.time + seconds
		ns.HotTracker.driver:RunScript("OnUpdate", seconds)
	end
	local function Values()
		local values = {}
		for index, lane in ipairs(Healing().lanes) do values[index] = lane.scale:GetValue() end
		return values
	end
	local function Sample(overrides)
		local values = ns.Units:GetSample("target")
		for key, value in pairs(overrides) do values[key] = value end
		ns.Units:ShowSample(ns.Units.frames.target.uf, values)
	end

	it("is offered on health rows only, off by default, and builds nothing until switched on", function()
		assert.is_false(ns.Schema.Find(Bar():GetSchema(), "pendingHealing.enabled").default)
		assert.is_nil(ns.Schema.Find(ns.Units.frames.target.uf:GetRow("power"):GetBar():GetSchema(), "pendingHealing"))
		assert.is_nil(Bar():GetPendingHealing())
		assert.same({}, Healing().lanes)
		assert.is_nil(ns.Units.frames.target.Health.ufHealthHooks.healing)
	end)

	it("binds to the health update and its element, and lets go when switched off", function()
		local frame = Live()
		assert.equals(Healing(), frame.UF_PendingHealing)
		assert.equals(Healing(), frame.Health.ufHealthHooks.healing)
		assert.is_true(ns.HotTracker:IsActive())
		Set("pendingHealing.enabled", false)
		assert.is_nil(rawget(frame, "UF_PendingHealing"))
		assert.is_nil(frame.Health.ufHealthHooks.healing)
		assert.is_false(Healing().holder:IsShown())
		assert.is_false(Healing().container:IsEnabled())
	end)

	it("covers each lane with the player's native aura slot of that heal", function()
		Live()
		for index, root in ipairs({ REGROWTH, REJUVENATION }) do
			local slot, lane = Slots()["hot" .. root], Healing().lanes[index]
			assert.equals("HELPFUL|PLAYER", slot.filter)
			assert.is_true(slot.options.candidateFilters.includeSpellIDs[root])
			local button = slot.frames[1]
			assert.same({ "ALL", lane.scale:GetStatusBarTexture() }, button.__state.points[1])
			assert.is_false(button.__state.mouseClickEnabled)
			assert.equals(button, lane.live.clip:GetParent(), "the game hides the colour with the aura")
			assert.is_nil(lane.sample)
		end
		assert.equals("target", Healing().container:GetUnit())
		assert.is_true(Healing().container:IsEnabled())
	end)

	it("shows one heal, then two, shrinks with each tick and empties at the end", function()
		Live()
		Cast(REJUVENATION)
		assert.same({ 0, 32 }, Values())
		Cast(REGROWTH)
		assert.same({ 91, 32 }, Values())
		Advance(3)
		assert.same({ 78, 24 }, Values())
		Advance(9)
		assert.same({ 39, 0 }, Values())
		Advance(9)
		assert.same({ 0, 0 }, Values())
	end)

	it("ignores heals on another member", function()
		Live()
		Cast(REJUVENATION, "Mendwell")
		assert.same({ 0, 0 }, Values())
	end)

	it("takes the secret health scale without reading it", function()
		local frame, max = Live(), Mock.Secret(1000)
		frame.Health:PostUpdate("target", Mock.Secret(500), max)
		for _, lane in ipairs(Healing().lanes) do assert.equals(max, lane.scale.__state.max) end
	end)

	it("starts after the incoming heals, or at the health fill without them", function()
		Live()
		local lanes = Healing().lanes
		local heal = Bar():GetSegmentBar("heal")
		assert.equals(heal:GetStatusBarTexture(), lanes[1].scale:GetAnchor("TOPLEFT")[2])
		assert.equals("TOPRIGHT", lanes[1].scale:GetAnchor("TOPLEFT")[3])
		assert.equals(lanes[1].scale:GetStatusBarTexture(), lanes[2].scale:GetAnchor("TOPLEFT")[2])
		Set("segments.heal.enabled", false)
		assert.equals(Bar().bar:GetStatusBarTexture(), lanes[1].scale:GetAnchor("TOPLEFT")[2])
		Set("reverseFill", true)
		assert.equals("TOPLEFT", lanes[1].scale:GetAnchor("TOPRIGHT")[3])
		Set("orientation", "VERTICAL")
		assert.equals("BOTTOMLEFT", lanes[1].scale:GetAnchor("TOPLEFT")[3])
	end)

	it("prepares the slots after combat when switched on during it", function()
		Mock.inCombat = true
		Live()
		assert.is_nil(Healing().container)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(Healing().container:IsEnabled())
	end)

	it("uses its own colour", function()
		Live()
		Set("pendingHealing.color", { 1, 0, 0, 0.5 })
		assert.same({ 1, 0, 0, 0.5 }, { Healing().lanes[1].live.texture:GetVertexColor() })
	end)

	it("makes no slots for a class without these heals", function()
		class = "WARRIOR"
		Live()
		assert.is_nil(Healing().container)
		assert.is_false(ns.HotTracker:IsActive())
	end)

	describe("samples", function()
		before_each(function() Set("pendingHealing.enabled", true) end)

		it("draw one and two heals on plain frames, never on native slots", function()
			Sample({ pendingHealing = { 2400 } })
			assert.same({ 2400 }, Values())
			assert.is_true(Healing().lanes[1].sample.frame:IsShown())
			Sample({ pendingHealing = { 1800, 900 } })
			assert.same({ 1800, 900 }, Values())
			assert.is_true(Healing().lanes[2].sample.frame:IsShown())
			Sample({ pendingHealing = { 1800 } })
			assert.is_false(Healing().lanes[2].sample.frame:IsShown())
			assert.is_nil(Healing().container)
		end)

		it("stay inside the bar at full health", function()
			Sample({ health = 24000, healthMax = 24000, heal = 0, pendingHealing = { 1800, 900 } })
			for _, lane in ipairs(Healing().lanes) do
				assert.is_true(Clips(lane.sample.clip))
				assert.same({ "ALL", Bar().bar }, lane.sample.clip.__state.points[1])
			end
		end)
	end)
end)
