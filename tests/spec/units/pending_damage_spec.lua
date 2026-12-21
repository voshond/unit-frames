local Helpers = require("helpers")
local Mock = Helpers.Mock

local SPELLS = {
	[1] = { "Corruption", "Corrupts the target, causing 40 Shadow damage over 12 sec." },
	[2] = { "Immolate", "Burns the enemy for 11 Fire damage and then an additional 30 Fire damage over 15 sec." },
}

describe("Pending DoT damage on health bars #dots", function()
	local ns, element

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		element = ns.oUF.elements.UF_PendingDamage
		for id, spell in pairs(SPELLS) do Mock.spells[id] = { name = spell[1], description = spell[2] } end
		ns.DotCatalog.spells[1] = { family = 1, school = 32, basePoints = 10, durationMs = 12000,
			maxDurationMs = 12000, durationPerResourceMs = 0, pointsPerResource = 0, periodMs = 3000 }
		ns.DotCatalog.spells[2] = { family = 2, school = 4, basePoints = 6, durationMs = 15000,
			maxDurationMs = 15000, durationPerResourceMs = 0, pointsPerResource = 0, periodMs = 3000 }
		Mock.guids.target = "mob"
	end)

	local function LastCall(obj, name)
		for i = #obj.__calls, 1, -1 do
			if obj.__calls[i][1] == name then return obj.__calls[i][2] end
		end
	end
	local function Bar(unit) return ns.Units.frames[unit].uf:GetRow("health"):GetBar() end
	local function Pending(unit) return Bar(unit).pendingDamage end
	local function Set(unit, key, value) ns.Config:SetUnitValue(unit, "health.bar.pendingDamage." .. key, value) end
	local function Values(pending)
		local values = {}
		for i, segment in ipairs(pending.segments) do values[i] = segment.bar.__state.value end
		return values
	end
	local function Cast(id)
		Mock.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "cast-" .. id, id)
		Mock.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. id, id)
	end
	local function Sample(unit, values)
		ns.Units:ShowSample(ns.Units.frames[unit].uf, ns.Util.Merge(ns.Units:GetSample(unit), values))
	end

	it("is offered on health bars, on for player, target and focus only, and builds nothing until enabled", function()
		assert.is_nil(ns.Schema.Find(ns.Units.frames.target.uf:GetRow("power"):GetBar():GetSchema(), "pendingDamage"))
		for _, unit in ipairs({ "pet", "targettarget", "focustarget" }) do
			assert.is_nil(Bar(unit):GetPendingDamage(), unit)
			assert.is_nil(Pending(unit).segments, unit)
			assert.is_false(Pending(unit).holder:IsShown(), unit)
		end
		for _, unit in ipairs({ "player", "target", "focus" }) do
			assert.equals(Pending(unit), Bar(unit):GetPendingDamage(), unit)
			assert.equals(ns.PendingDamage.MAX_SEGMENTS, #Pending(unit).segments)
		end
		assert.is_nil(ns.Config:GetUnitConfig("target").health)
	end)

	it("binds its element and feeds health only where enabled, and unbinds when switched off", function()
		local target, player = ns.Units.frames.target, ns.Units.frames.targettarget
		assert.equals(Pending("target"), target.UF_PendingDamage)
		assert.is_true(target:IsElementEnabled("UF_PendingDamage"))
		assert.is_nil(rawget(player, "UF_PendingDamage"))
		assert.equals(Pending("target"), target.Health.ufHealthHooks.pending)
		assert.is_nil(player.Health.ufHealthHooks.pending)

		Set("target", "enabled", false)
		assert.is_nil(rawget(target, "UF_PendingDamage"))
		assert.is_false(target:IsElementEnabled("UF_PendingDamage"))
		assert.is_nil(target.Health.ufHealthHooks.pending)
		assert.is_false(Pending("target").holder:IsShown())
		Set("targettarget", "enabled", true)
		assert.equals(Pending("targettarget"), player.UF_PendingDamage)
		assert.equals("function", type(player.Health.PostUpdate))
	end)

	it("draws each tracked DoT on the frame's mob, chained back from the end of the health fill", function()
		local frame, pending = ns.Units.frames.target, Pending("target")
		assert.is_true(element.enable(frame, "target"))
		assert.is_true(ns.DotTracker:IsActive())
		ns.DotTracker.ticks[1], ns.DotTracker.ticks[2] = 10, 6
		Cast(1)
		Mock.time = Mock.time + 0.5
		Cast(2)
		assert.same({ 40, 30, 0, 0, 0, 0 }, Values(pending))

		local fill, segments = Bar("target").bar:GetStatusBarTexture(), pending.segments
		assert.equals(fill, segments[1].bar:GetAnchor("TOPRIGHT")[2])
		assert.equals("TOPRIGHT", segments[1].bar:GetAnchor("TOPRIGHT")[3])
		assert.equals(segments[1].bar:GetStatusBarTexture(), segments[2].bar:GetAnchor("TOPRIGHT")[2])
		assert.equals("TOPLEFT", segments[2].bar:GetAnchor("TOPRIGHT")[3])
		assert.is_true(segments[1].bar.__state.reverseFill)
		assert.same({ 0.7, 0.35, 1, 0.75 }, segments[1].bar.__state.color)
		assert.same({ 1, 0.55, 0.15, 0.75 }, segments[2].bar.__state.color)
		assert.is_true(segments[1].divider:IsShown())
		assert.is_false(segments[2].divider:IsShown())
		assert.is_true(pending.edge:IsShown())
		assert.equals(segments[2].bar:GetStatusBarTexture(), pending.edge:GetAnchor("TOPLEFT")[2])

		Mock.guids.target = "other"
		element.update(frame, "UnitFramesRefresh")
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(pending))
		assert.is_false(pending.edge:IsShown())
		Mock.guids.target = "mob"
		element.update(frame, "UnitFramesRefresh")
		element.disable(frame)
		assert.is_false(ns.DotTracker:IsActive())
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(pending))
		Cast(1)
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(pending), "no longer listening")
	end)

	it("restores pending damage after off-target ticks and keeps it through housekeeping", function()
		local frame, pending = ns.Units.frames.target, Pending("target")
		element.enable(frame)
		ns.DotTracker.ticks[1] = 10
		Cast(1)
		assert.same({ 40, 0, 0, 0, 0, 0 }, Values(pending))
		Mock.guids.target = "other"
		Mock.FireEvent("PLAYER_TARGET_CHANGED")
		element.update(frame, "UnitFramesRefresh")
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(pending))

		Mock.time = Mock.time + 7
		Mock.guids.target = "mob"
		Mock.FireEvent("PLAYER_TARGET_CHANGED")
		element.update(frame, "UnitFramesRefresh")
		ns.DotTracker.driver:RunScript("OnUpdate", 7)
		assert.same({ 20, 0, 0, 0, 0, 0 }, Values(pending))
		assert.is_true(pending.edge:IsShown())

		Mock.time = Mock.time + 2
		Mock.FireEvent("UNIT_COMBAT", "target", "WOUND", "", 10, 32)
		assert.same({ 10, 0, 0, 0, 0, 0 }, Values(pending))
	end)

	it("takes the secret health scale and current health from the health update without reading them", function()
		local frame, pending = ns.Units.frames.target, Pending("target")
		element.enable(frame, "target")
		ns.DotTracker.ticks[1] = 10
		Cast(1)
		local current, max = Mock.Secret(500), Mock.Secret(1000)
		frame.Health:PostUpdate("target", current, max)
		for _, segment in ipairs(pending.segments) do assert.equals(max, segment.bar.__state.max) end
		assert.equals(current, pending.icon.probe.__state.max)
		assert.equals(current, pending.tint.probe.__state.max)
		assert.equals(40, pending.icon.probe.__state.value)
		assert.is_true(pending.icon.gate:IsShown())
		assert.is_true(pending.tint.gate:IsShown(), "the target tints a lethal estimate")
		Set("target", "lethalTint", false)
		assert.is_false(pending.tint.gate:IsShown())
		element.disable(frame)
		assert.is_false(pending.icon.gate:IsShown())
	end)

	-- UNIT-86: every health update redraws the probes; only a change of the
	-- kill icon's gate moves the decoration stack.
	it("reflows the decoration stack only when the kill icon shows or hides", function()
		local frame, pending = ns.Units.frames.target, Pending("target")
		element.enable(frame, "target")
		local stack = frame.uf:GetDecorations()
		local reflows = 0
		local reflow = stack.Reflow
		stack.Reflow = function(...)
			reflows = reflows + 1
			return reflow(...)
		end
		ns.DotTracker.ticks[1] = 10
		Cast(1)
		frame.Health:PostUpdate("target", Mock.Secret(500), Mock.Secret(1000))
		assert.is_true(pending.icon.gate:IsShown())
		local before = reflows
		assert.is_true(before > 0, "the icon showing reflows")
		for _ = 1, 5 do frame.Health:PostUpdate("target", Mock.Secret(500), Mock.Secret(1000)) end
		assert.equals(before, reflows, "health updates keep the stack")
		element.disable(frame)
		assert.is_false(pending.icon.gate:IsShown())
		assert.equals(before + 1, reflows, "the icon hiding reflows once")
	end)

	it("only lets the kill icon into view through a clipped gate at the end of a long probe", function()
		local pending = Pending("target")
		local icon = pending.icon
		assert.is_true(LastCall(icon.gate, "SetClipsChildren"))
		assert.equals(50000, icon.probe.__state.width)
		assert.equals(icon.gate, icon.probe:GetAnchor("TOPRIGHT")[2])
		assert.equals(icon.probe:GetStatusBarTexture(), icon.texture:GetAnchor("TOPRIGHT")[2])
		assert.equals("Interface\\TargetingFrame\\UI-TargetingFrame-Skull", icon.texture:GetTexture())
		assert.is_nil(icon.texture.__state.raidTargetIndex)
		assert.equals(16, icon.texture.__state.width)
		Set("target", "lethalIconSize", 24)
		Set("target", "lethalIconPosition", "LEFT")
		local uf = ns.Units.frames.target.uf
		assert.equals(24, Pending("target").iconHost.__state.width)
		assert.equals(uf:GetFrame(), Pending("target").iconHost:GetAnchor("CENTER")[2])
		assert.equals("LEFT", Pending("target").iconHost:GetAnchor("CENTER")[3])
		assert.equals(Pending("target").iconHost, uf:GetDecorations().members.pendingDamage.host)
		Set("target", "lethalTint", true)
		Sample("target", { health = 300, pendingDamage = { { name = "Corruption", school = 32, damage = 40 } } })
		assert.is_true(Pending("target").tint.gate:IsShown())
		assert.same({ 1, 0.1, 0.1, 0.35 }, Pending("target").tint.texture.__state.vertexColor)
	end)

	it("shows sample DoTs in one colour or per spell, with the sample health as the lethal scale", function()
		Sample("target", { health = 15600, pendingDamage = {
			{ name = "Corruption", school = 32, damage = 3000 }, { name = "Immolate", school = 4, damage = 2000 } } })
		local pending = Pending("target")
		assert.same({ 3000, 2000, 0, 0, 0, 0 }, Values(pending))
		assert.equals(15600, pending.icon.probe.__state.max)
		assert.equals(5000, pending.icon.probe.__state.value)
		assert.equals(24000, pending.segments[1].bar.__state.max)

		Set("target", "colorMode", "single")
		pending = Pending("target")
		assert.same({ 5000, 0, 0, 0, 0, 0 }, Values(pending))
		assert.same({ 0.7, 0.3, 1, 0.75 }, pending.segments[1].bar.__state.color)
		assert.is_false(pending.segments[1].divider:IsShown())

		Set("target", "colorMode", "spell")
		local first = ns.Util.Copy(Pending("target").segments[1].bar.__state.color)
		Sample("target", { pendingDamage = { { name = "Corruption", school = 32, damage = 10 } } })
		assert.same(first, Pending("target").segments[1].bar.__state.color, "a spell keeps its colour")
		Sample("target", { pendingDamage = nil })
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(Pending("target")))
		assert.is_false(Pending("target").icon.gate:IsShown())
	end)

	it("groups the kill icon with decorations and removes its slot when disabled or empty", function()
		local uf, pending = ns.Units.frames.target.uf, Pending("target")
		Set("target", "lethalIconPosition", "CENTER")
		ns.Config:SetUnitValue("target", "raidTarget.anchor", "CENTER")
		ns.Config:SetUnitValue("target", "raidTarget.size", 16)
		Sample("target", { pendingDamage = { { name = "Corruption", school = 32, damage = 3000 } } })
		uf:GetPart("raidTarget"):SetIndex(1)
		local stack = uf:GetDecorations()
		assert.equals(2, #stack.groups.CENTER)
		assert.equals("raidTarget", stack.groups.CENTER[1].key)
		assert.equals("pendingDamage", stack.groups.CENTER[2].key)
		Set("target", "lethalIconOrder", 1)
		ns.Config:SetUnitValue("target", "raidTarget.order", 2)
		assert.equals("pendingDamage", stack.groups.CENTER[1].key)
		Set("target", "lethalIconOffsetX", 7)
		assert.equals(7, stack.members.pendingDamage.x)
		Set("target", "lethalIcon", false)
		uf:GetPart("raidTarget"):SetIndex(1)
		assert.equals(1, #stack.groups.CENTER)
		assert.is_false(pending.iconHost:IsShown())
		Set("target", "lethalIcon", true)
		uf:GetPart("raidTarget"):SetIndex(1)
		assert.equals(2, #stack.groups.CENTER)
		Sample("target", { pendingDamage = {} })
		uf:GetPart("raidTarget"):SetIndex(1)
		assert.equals(1, #stack.groups.CENTER)
		Set("target", "enabled", false)
		assert.is_false(pending.iconHost:IsShown())
	end)

	it("hides with its health row, fits portrait anchors and releases its decoration host", function()
		local uf = ns.Units:CreateFromDefinition(ns.Units:GetDefinition("target"), UIParent, {})
		local pending = uf:GetRow("health"):GetBar():GetPendingDamage()
		ns.Units:ShowSample(uf, ns.Units:GetSample("target"))
		uf:Apply({ health = { enabled = false } })
		assert.is_false(pending.iconHost:IsShown())
		uf:Apply({ portrait = { enabled = true, size = 12 },
			health = { bar = { pendingDamage = { lethalIconPosition = "PORTRAIT_CENTER", lethalIconSize = 32 } } } })
		local portrait = uf:GetLayoutContext().portrait
		assert.equals(math.min(32, portrait.width, portrait.height), pending.icon.texture.__state.width)
		assert.equals(portrait.frame, pending.iconHost:GetAnchor("CENTER")[2])
		uf:Release()
		assert.is_false(pending.iconHost:IsShown())
		assert.is_nil(uf:GetDecorations().members.pendingDamage)
	end)

	it("hatches each DoT with a repeating stripes texture over its fill, in any toggle order", function()
		local segment = Pending("target").segments[2]
		local pattern = segment.pattern
		assert.equals("Interface\\AddOns\\UnitFrames\\Media\\Stripes", pattern:GetTexture())
		assert.is_true(LastCall(pattern, "SetHorizTile"))
		assert.is_true(LastCall(pattern, "SetVertTile"))
		assert.equals(segment.bar:GetStatusBarTexture(), pattern:GetAnchor("TOPLEFT")[2])
		assert.equals(segment.bar:GetStatusBarTexture(), pattern:GetAnchor("BOTTOMRIGHT")[2])
		assert.is_true(pattern:IsShown())
		assert.same({ 0, 0, 0, 0.35 }, pattern.__state.vertexColor)
		Set("target", "pattern", "none")
		assert.is_false(Pending("target").segments[2].pattern:IsShown())
		Set("target", "patternColor", { 1, 1, 1 })
		Set("target", "patternOpacity", 0.2)
		Set("target", "pattern", "stripes")
		pattern = Pending("target").segments[2].pattern
		assert.is_true(pattern:IsShown())
		assert.same({ 1, 1, 1, 0.2 }, pattern.__state.vertexColor)
		Set("target", "patternOpacity", 0)
		assert.same({ 1, 1, 1, 0 }, Pending("target").segments[2].pattern.__state.vertexColor)
	end)

	it("colours and sizes the dividers and the health end line from settings, in any toggle order", function()
		local pending = Pending("target")
		assert.same({ 0, 0, 0, 0.85 }, pending.segments[1].divider.__state.colorTexture)
		assert.same({ 1, 0, 0.035, 0.9 }, pending.edge.__state.colorTexture)
		Set("target", "dividers", false)
		Set("target", "edge", false)
		Set("target", "dividerColor", { 1, 0, 0, 0.5 })
		Set("target", "edgeColor", { 0, 1, 0, 1 })
		Set("target", "dividers", true)
		Set("target", "edge", true)
		pending = Pending("target")
		for _, segment in ipairs(pending.segments) do
			assert.same({ 1, 0, 0, 0.5 }, segment.divider.__state.colorTexture)
		end
		assert.same({ 0, 1, 0, 1 }, pending.edge.__state.colorTexture)

		Sample("target", { pendingDamage = { { name = "A", school = 32, damage = 10 }, { name = "B", school = 4, damage = 5 } } })
		assert.equals(1, pending.segments[1].divider.__state.width)
		assert.equals(1, pending.edge.__state.width)
		Set("target", "dividerThickness", 3)
		Set("target", "edgeThickness", 5)
		pending = Pending("target")
		assert.equals(3, pending.segments[1].divider.__state.width)
		assert.equals(5, pending.edge.__state.width)
	end)

	it("folds DoTs beyond the last segment into it", function()
		local entries, expected = {}, 0
		for i = 1, 8 do
			entries[i] = { name = "Dot" .. i, school = 32, damage = i }
			if i >= 6 then expected = expected + i end
		end
		Sample("target", { pendingDamage = entries })
		assert.same({ 1, 2, 3, 4, 5, expected }, Values(Pending("target")))
	end)

	it("polls the tracker for an explicit unit in previews and honours the wait mode", function()
		local uf = ns.Units:CreateFromDefinition(ns.Units:GetDefinition("target"), UIParent,
			{ health = { bar = { pendingDamage = { waitMode = "always" } } } })
		local pending = uf:GetRow("health"):GetBar():GetPendingDamage()
		ns.Units:ShowLive(uf, "target", {})
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(pending), "tracker idle")
		ns.DotTracker:Acquire("spec")
		ns.DotTracker.ticks[1] = 10
		Cast(1)
		ns.Units:ShowLive(uf, "target", {})
		assert.same({ 0, 0, 0, 0, 0, 0 }, Values(pending), "waits for a real tick")
		uf:Apply({ health = { bar = { pendingDamage = { waitMode = "off" } } } })
		ns.Units:ShowLive(uf, "target", {})
		assert.same({ 40, 0, 0, 0, 0, 0 }, Values(pending))
		assert.is_true(Mock.IsSecret(pending.icon.probe.__state.max), "live current health from the calculator")
		ns.DotTracker:Release("spec")
	end)

	it("follows vertical and reversed bars", function()
		ns.Config:SetUnitValue("target", "health.bar.orientation", "VERTICAL")
		ns.Config:SetUnitValue("target", "health.bar.reverseFill", true)
		local pending = Pending("target")
		local fill = Bar("target").bar:GetStatusBarTexture()
		assert.equals(fill, pending.segments[1].bar:GetAnchor("BOTTOMLEFT")[2])
		assert.equals("BOTTOMLEFT", pending.segments[1].bar:GetAnchor("BOTTOMLEFT")[3])
		assert.equals("TOPLEFT", pending.segments[2].bar:GetAnchor("BOTTOMLEFT")[3])
		assert.is_false(pending.segments[1].bar.__state.reverseFill)
		assert.equals("VERTICAL", pending.segments[1].bar:GetOrientation())
	end)
end)

describe("Pending DoT damage in the Workbench #dots", function()
	it("keeps the health end line colour and thickness after logout and reload", function()
		local ns, wb = Helpers.LoadWorkbench()
		wb:Open("unit.target")
		wb:SelectFeaturePage("@health", "style:dots")
		local color = { 1, 0, 0.25, 0.8 }
		for _, row in ipairs(wb.inspector.page.rows) do
			if row.path == "health.bar.pendingDamage.edgeColor" then Helpers.Change(row.control, color) end
			if row.path == "health.bar.pendingDamage.edgeThickness" then Helpers.Change(row.control, 5) end
		end
		Mock.FireEvent("PLAYER_LOGOUT")
		local saved = ns.Util.Copy(UnitFramesDB)
		ns = Helpers.LoadAddon(true, true, saved)
		Mock.InstallUI()
		Helpers.LoadToc("UnitFrames_Workbench/UnitFrames_Workbench.toc", "UnitFrames_Workbench")
		wb = ns.Workbench
		wb:Open("unit.target")
		wb:SelectFeaturePage("@health", "style:dots")
		assert.same(color, wb.styleTarget.get("health.bar.pendingDamage.edgeColor"))
		assert.equals(5, wb.styleTarget.get("health.bar.pendingDamage.edgeThickness"))
		for _, row in ipairs(wb.inspector.page.rows) do
			if row.path == "health.bar.pendingDamage.edgeColor" then assert.same(color, row.control:GetColor()) end
			if row.path == "health.bar.pendingDamage.edgeThickness" then assert.equals(5, row.control:GetValue()) end
		end
		for _, uf in ipairs({ ns.Units.frames.target.uf, wb.handle.parts.uf }) do
			local values = ns.Units:GetSample("target")
			values.pendingDamage = { { name = "Corruption", school = 32, damage = 3000 } }
			ns.Units:ShowSample(uf, values)
			local pending = uf:GetRow("health"):GetBar():GetPendingDamage()
			assert.same(color, pending.cfg.edgeColor)
			assert.equals(5, pending.cfg.edgeThickness)
			assert.same(color, pending.edge.__state.colorTexture)
			assert.equals(5, pending.edge.__state.width)
		end
	end)

	it("saves and reapplies edits after repeatedly switching profiles", function()
		local ns, wb = Helpers.LoadWorkbench()
		local original = ns.Profiles:GetCurrent()
		wb:Open("unit.target")
		wb:SelectFeaturePage("@health", "style:dots")
		local path = "health.bar.pendingDamage."
		wb.styleTarget.set(path .. "colorMode", "single")
		wb.styleTarget.set(path .. "patternOpacity", 0.2)
		wb.styleTarget.set(path .. "enabled", false)
		assert.is_true(ns.Profiles:Create("Other dots"))
		wb.styleTarget.set(path .. "colorMode", "spell")
		wb.styleTarget.set(path .. "patternOpacity", 0.6)
		for _ = 1, 3 do
			for _, profile in ipairs({ original, "Other dots" }) do
				assert.is_true(ns.Profiles:Switch(profile))
				local mode = profile == original and "single" or "spell"
				local opacity = profile == original and 0.2 or 0.6
				assert.equals(mode, wb.styleTarget.get(path .. "colorMode"))
				for _, uf in ipairs({ ns.Units.frames.target.uf, wb.handle.parts.uf }) do
					local pending = uf:GetRow("health"):GetBar().pendingDamage
					assert.equals(profile ~= original, pending.enabled)
					assert.equals(mode, pending.cfg.colorMode)
					assert.equals(opacity, pending.cfg.patternOpacity)
				end
				wb.styleTarget.set(path .. "lethalIconSize", 24)
				assert.equals(24, wb.handle.parts.uf:GetRow("health"):GetBar().pendingDamage.cfg.lethalIconSize)
			end
		end
	end)

	it("has its own section under Health & shields and a sample in the unit preview", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Open("unit.target")
		wb:SelectFeaturePage("@health", "style:dots")
		local found, stripeOpacity, iconOrder
		for _, row in ipairs(wb.inspector.page.rows) do
			if row.path == "health.bar.pendingDamage.enabled" then found = row end
			if row.path == "health.bar.pendingDamage.patternOpacity" then stripeOpacity = row end
			if row.path == "health.bar.pendingDamage.lethalIconOrder" then iconOrder = row end
		end
		assert.is_not_nil(found)
		assert.is_not_nil(stripeOpacity)
		assert.is_not_nil(iconOrder)
		local pending = wb.handle.parts.uf:GetRow("health"):GetBar():GetPendingDamage()
		local total = 0
		for _, segment in ipairs(pending.segments) do total = total + segment.bar.__state.value end
		assert.equals(24000 * 0.3, math.floor(total + 0.5))
		wb.dataTarget.set("dots", 80)
		assert.equals(24000 * 0.65, pending.icon.probe.__state.max)
		assert.equals(24000 * 0.8, pending.icon.probe.__state.value)
	end)
end)
