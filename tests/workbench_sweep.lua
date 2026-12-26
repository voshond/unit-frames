--[[
Opens every section of Workbench entries and operates their inspector
controls. Operating is the slow part: a unit has about 850 settings, and each
one restyles its frame. The units share their components and all but a few
dozen settings, so only the player's are all operated. On the other units
the settings that differ from the player's are (Sweep.Different).

Each file in tests/spec/workbench/sweep/ is its own worker process, so the
heavy entries run in several:

  Sweep.Describe({ "unit.player" }, { part = 1, parts = 3 })   every third control
  Sweep.Describe({ "unit.pet" }, { different = true })
]]
local Helpers = require("helpers")
local Mock = Helpers.Mock

local Sweep = {}

-- Simulates a user changing the inspector rows `wanted(path)` accepts (all
-- of them without it). Returns how many it changed.
local function Operate(inspector, wanted)
	local operated = 0
	for _, row in ipairs(inspector.page.rows) do
		local opt, control = row.opt, row.control
		if control and (not wanted or wanted(row.path)) then
			operated = operated + 1
			local function onChange(value) Helpers.Change(control, value) end
			if opt.type == "toggle" then
				onChange(not control:GetValue())
			elseif opt.type == "range" then
				onChange(opt.min or 0)
			elseif opt.type == "select" then
				local values = Helpers.Values(control)
				onChange(values[#values][1])
			elseif opt.type == "color" then
				onChange({ 0.1, 0.2, 0.3, 0.4 })
			elseif opt.type == "text" then
				onChange("changed")
			elseif opt.type == "spells" then
				onChange("139")
			elseif opt.type == "action" then
				control.opts.onClick(control)
			else -- media
				local values = Helpers.Values(control)
				onChange(values[1][1])
			end
			if row.reset and row.reset:IsShown() then
				row.reset:RunScript("OnClick")
			end
		end
	end
	return operated
end

local function Tick(workbench, seconds)
	local step = 0.1
	for _ = 1, math.floor(seconds / step) do
		Mock.time = Mock.time + step
		workbench:OnUpdate(step)
	end
end

local FIELDS = { "type", "min", "max", "step", "inherit", "prerequisite" }

-- Whether a unit's setting is not simply the player's: the player has none
-- at that path, or its control or default is another.
function Sweep.Different(ns, unit)
	local Schema, Equals = ns.Schema, ns.Util.Equals
	local own, players = ns.Units:GetSchema(unit), ns.Units:GetSchema("player")
	local theme = ns.Config:GetTheme()
	return function(path)
		local opt, other = Schema.Find(own, path), Schema.Find(players, path)
		if not opt or not other then return true end
		for _, field in ipairs(FIELDS) do
			if not Equals(opt[field], other[field]) then return true end
		end
		local _, value = Schema.Source(own, nil, theme, path)
		local _, playerValue = Schema.Source(players, nil, theme, path)
		return not Equals(value, playerValue) or not Equals(Schema.GetValues(opt), Schema.GetValues(other))
	end
end

-- Accepts every parts-th control it is asked about, starting at `part`.
function Sweep.Part(part, parts)
	local index = 0
	return function()
		index = index + 1
		return index % parts == part % parts
	end
end

-- Opens every section of the entry and operates its wanted controls.
-- Returns the sections opened and the controls operated.
function Sweep.Entry(workbench, entryId, wanted)
	local sections, operated = 0, 0
	workbench:Select(entryId)
	for _, item in ipairs(workbench.sections) do
		if not item.header then
			assert.has_no_error(function()
				workbench:SelectSection(item.id)
				local page = workbench.pageModel and workbench.pageModel.byId[item.id]
				if page then
					for _, section in ipairs(page.sections) do
						workbench:SelectFeaturePage(page.id, section.id)
						operated = operated + Operate(workbench.inspector, wanted)
						sections = sections + 1
					end
				else operated = operated + Operate(workbench.inspector, wanted) end
				Tick(workbench, 0.2)
			end, entryId .. " / " .. item.id)
			sections = sections + 1
		end
	end
	return sections, operated
end

-- The entries without a sweep file of their own.
function Sweep.IsOther(id) return id ~= "theme" and id ~= "timers" and not id:match("^unit%.") end

-- One test per entry. ids: a list, or a function that picks from every entry
-- id of the loaded Workbench. options: part and parts, different (above).
function Sweep.Describe(ids, options)
	options = options or {}
	describe("Workbench sweep", function()
		local ns, workbench
		before_each(function()
			ns, workbench = Helpers.LoadWorkbench()
			workbench:Toggle()
			workbench:Open("unit.player")
		end)

		local function Check(id)
			local wanted = options.different and Sweep.Different(ns, id:match("^unit%.(.+)$"))
				or options.parts and Sweep.Part(options.part, options.parts) or nil
			local sections, operated = Sweep.Entry(workbench, id, wanted)
			assert.is_true(sections > 0, id .. " has no sections")
			assert.is_true(operated > 0, id .. " operated no control")
		end

		if type(ids) == "function" then
			it("handles every control in every section of the picked entries", function()
				local all, picked = {}, 0
				for _, entry in ipairs(workbench.order) do all[#all + 1] = entry.id end
				for _, id in ipairs(all) do
					if ids(id) then
						picked = picked + 1
						Check(id)
					end
				end
				assert.is_true(picked > 0)
			end)
		else
			for _, id in ipairs(ids) do
				it("handles the controls of " .. id .. (options.parts and (", part " .. options.part) or ""), function() Check(id) end)
			end
		end
	end)
end

return Sweep
