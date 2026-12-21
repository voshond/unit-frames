local Helpers = require("helpers")

describe("unit frame startup cost", function()
	local UF
	before_each(function() UF = Helpers.LoadAddon(true) end)

	local function Startup()
		UF.Perf.counters = {}
		UF.oUF:RunFactories()
		local counters = UF.Perf.counters
		UF.Perf.counters = nil
		return counters
	end

	local function Equivalent(component)
		assert.same(UF.Schema.Resolve(component:GetSchema(), component.config, UF.Config:GetTheme()), component.resolved)
		for _, child in ipairs(component.children) do Equivalent(child) end
	end

	-- Every option of `own` is in `group` with the same key, type,
	-- inheritance and defaults (the group may hold more).
	local function Holds(group, own, path)
		local byKey = {}
		for _, opt in ipairs(group) do byKey[opt.key] = opt end
		for _, opt in ipairs(own) do
			local other = byKey[opt.key]
			local where = path .. opt.key
			assert.is_not_nil(other, where)
			assert.equals(opt.type, other.type, where)
			assert.equals(opt.inherit, other.inherit, where)
			assert.same(opt.default, other.default, where)
			assert.same(opt.defaults, other.defaults, where)
			if opt.type == "group" then Holds(other.schema, opt.schema, where .. ".") end
		end
	end

	local function GroupSchemas(component, path)
		for _, child in ipairs(component.children) do
			local own = UF.Component.SchemaFor(getmetatable(child), child.spec)
			if own ~= child:GetSchema() then Holds(child:GetSchema(), own, path .. child.className .. ".") end
			GroupSchemas(child, path .. child.className .. ".")
		end
	end

	it("resolves and builds schemas within budget", function()
		local counters = Startup()
		assert.is_true(counters.resolveOptions < 6000, "resolveOptions " .. counters.resolveOptions)
		assert.is_true(counters.schemaBuild <= #UF.Units.order, "schemaBuild " .. counters.schemaBuild)
		assert.is_true(counters.resolveReuse > 0)
	end)

	it("matches ordinary resolution after the shared startup", function()
		Startup()
		for _, unit in ipairs(UF.Units.order) do Equivalent(UF.Units.frames[unit].uf) end
		UF.Config:SetThemeValue("fontSize", 15)
		for _, unit in ipairs(UF.Units.order) do Equivalent(UF.Units.frames[unit].uf) end
	end)

	it("matches ordinary resolution with text slots and colours set by hand", function()
		UF.Config:UnitStore("target"):Replace({
			health = { left = { size = 17 }, bar = { color = { 0.2, 0.3, 0.4 } } },
			power = { enabled = false },
		})
		Startup()
		for _, unit in ipairs(UF.Units.order) do Equivalent(UF.Units.frames[unit].uf) end
		assert.equals(17, UF.Units.frames.target.uf:GetRow("health"):GetText("left").resolved.size)
		assert.is_false(UF.Units.frames.target.uf:GetRow("power").resolved.enabled)
	end)

	it("hands children group schemas that hold every option of their own", function()
		Startup()
		for _, unit in ipairs(UF.Units.order) do GroupSchemas(UF.Units.frames[unit].uf, unit .. ".") end
		local timers = UF.Components.CastbarFrame:New(UIParent, {}, { standalone = true })
		GroupSchemas(timers, "timers.")
	end)

	it("reads shown without resolving the unit", function()
		UF.Config:UnitStore("pet"):Set("shown", false)
		Startup()
		assert.is_false(UF.Units.frames.pet:IsEnabled())
		assert.is_false(UF.Config:UnitStore("pet"):Value("shown"))
		assert.is_true(UF.Config:UnitStore("player"):Value("shown"))
		local store = UF.Config:UnitStore("target")
		for _, path in ipairs({ "width", "castbar.height", "health.left.size", "border.enabled" }) do
			assert.same(UF.Util.GetPath(store:Resolved(), path), store:Value(path), path)
		end
	end)
end)
