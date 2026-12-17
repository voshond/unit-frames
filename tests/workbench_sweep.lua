--[[
Operates every inspector control in every section of Workbench entries.
One entry builds tens of thousands of widgets (every page of every section,
cached per page), so tests/spec/workbench/sweep/ runs one heavy entry per
spec file: each file is its own worker process under wowtest -j.

  require("workbench_sweep").Describe({ "unit.player" })
]]
local Helpers = require("helpers")
local Mock = Helpers.Mock

local Sweep = {}

-- Simulates a user changing an inspector row.
local function Operate(inspector)
	for _, row in ipairs(inspector.page.rows) do
		local opt, control = row.opt, row.control
		if control then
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
end

local function Tick(workbench, seconds)
	local step = 0.1
	for _ = 1, math.floor(seconds / step) do
		Mock.time = Mock.time + step
		workbench:OnUpdate(step)
	end
end

-- Operates every section of the entry; returns how many it operated.
function Sweep.Entry(workbench, entryId)
	local sections = 0
	workbench:Select(entryId)
	for _, item in ipairs(workbench.sections) do
		if not item.header then
			assert.has_no_error(function()
				workbench:SelectSection(item.id)
				local page = workbench.pageModel and workbench.pageModel.byId[item.id]
				if page then
					for _, section in ipairs(page.sections) do
						workbench:SelectFeaturePage(page.id, section.id)
						Operate(workbench.inspector)
						sections = sections + 1
					end
				else Operate(workbench.inspector) end
				Tick(workbench, 0.2)
			end, entryId .. " / " .. item.id)
			sections = sections + 1
		end
	end
	return sections
end

-- The Workbench's entries no sweep file names: the light ones.
function Sweep.Rest(workbench, heavy)
	local skip, rest = {}, {}
	for _, id in ipairs(heavy) do skip[id] = true end
	for _, entry in ipairs(workbench.order) do
		if not skip[entry.id] then rest[#rest + 1] = entry.id end
	end
	return rest
end

Sweep.HEAVY = { "unit.player", "unit.pet", "unit.target", "unit.targettarget", "unit.focus", "unit.focustarget" }

-- One test per entry id; `ids` may be a function of the loaded Workbench.
function Sweep.Describe(ids)
	describe("Workbench sweep", function()
		local workbench
		before_each(function()
			_, workbench = Helpers.LoadWorkbench()
			workbench:Toggle()
			workbench:Open("unit.player")
		end)

		it("handles every control in every section of " .. (type(ids) == "table" and table.concat(ids, ", ") or "the other entries"), function()
			local list = type(ids) == "function" and ids(workbench) or ids
			assert.is_true(#list > 0)
			for _, id in ipairs(list) do
				local sections = Sweep.Entry(workbench, id)
				assert.is_true(sections > 0, id .. " has no sections")
			end
		end)
	end)
end

return Sweep
