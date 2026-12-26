local Helpers = require("helpers")
local Mock = Helpers.Mock

-- What one event costs the raid cells: calls, not time.
describe("ClickGrid event cost", function()
	local UF, CG, cells
	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		Helpers.JoinRaid({ 1, 1, 1 })
		cells = {}
		for index = 1, 3 do
			local unit = "raid" .. index
			CG.headers.group1:Assign(index, unit)
			cells[index] = CG.headers.group1:GetAttribute("child" .. index).Member
		end
	end)
	after_each(function() UF.Perf.counters = nil end)

	-- Binds a cell's texts again with recorded events and counts their updates.
	local function WatchTexts(frame)
		UF.Units:ClearTags(frame)
		local fire, events = Helpers.RecordUnitEvents(frame)
		UF.Units:Bind(frame)
		local watch = { fire = fire, events = events, updates = 0 }
		for fs in pairs(frame.tags) do
			fs.IsVisible = function() return true end
			fs.UpdateTag = function() watch.updates = watch.updates + 1 end
		end
		return watch
	end

	local function TextsOn(frame, event)
		local count = 0
		for _, tag in pairs(frame.tags) do
			local events = UF.TextEvents.Events[tag:match("^%[(.+)%]$")] or ""
			if (" " .. events .. " "):find(" " .. event .. " ", 1, true) then count = count + 1 end
		end
		return count
	end

	it("touches only the texts of the member a health or power event names", function()
		CG.Config:SetStyle("member", "power.right.enabled", true)
		local watches = {}
		for index, frame in ipairs(cells) do watches[index] = WatchTexts(frame) end
		for _, event in ipairs({ "UNIT_HEALTH", "UNIT_POWER_UPDATE" }) do
			local expected = TextsOn(cells[2], event)
			assert.is_true(expected > 0, event)
			UF.Perf.counters = {}
			for _, watch in ipairs(watches) do watch.updates = 0; watch.fire(event, "raid2") end
			assert.equals(expected, UF.Perf.counters.textEvent, event)
			Mock.Advance(0.1)
			assert.equals(0, watches[1].updates)
			assert.equals(expected, watches[2].updates)
			assert.equals(0, watches[3].updates)
		end
	end)

	it("updates a text once per rendered frame, however many events came", function()
		local watch = WatchTexts(cells[1])
		local expected = TextsOn(cells[1], "UNIT_HEALTH")
		for _ = 1, 20 do watch.fire("UNIT_HEALTH", "raid1") end
		assert.equals(0, watch.updates, "not inside the event")
		Mock.Advance(0.1)
		assert.equals(expected, watch.updates)
		Mock.Advance(0.5)
		assert.equals(expected, watch.updates, "an idle frame updates nothing")
	end)

	it("ignores another unit when an element registered the same event without one", function()
		local watch = WatchTexts(cells[1])
		cells[1]:RegisterEvent("UNIT_HEALTH", function() end, true)
		watch.fire("UNIT_HEALTH", "raid2")
		Mock.Advance(0.1)
		assert.equals(0, watch.updates)
	end)

	it("drops the events and the queued update of a cleared text", function()
		local watch = WatchTexts(cells[1])
		watch.fire("UNIT_HEALTH", "raid1")
		UF.Units:ClearTags(cells[1])
		Mock.Advance(0.1)
		assert.equals(0, watch.updates)
		assert.same({}, watch.events)
	end)

	it("sorts no icon row on a roster event without a change", function()
		local frame = cells[1]
		local leader, assistant, role = frame.LeaderIndicator, frame.AssistantIndicator, frame.GroupRoleIndicator
		-- As oUF does: show or hide the icon, then PostUpdate.
		local function Roster(isLeader, isAssistant)
			leader:SetShown(isLeader)
			leader:PostUpdate(isLeader)
			assistant:SetShown(isAssistant)
			assistant:PostUpdate(isAssistant)
			role:PostUpdate()
		end
		Mock.assignedRole = Enum.LFGRole.Healer
		Roster(true, false)
		local counters = {}
		UF.Perf.counters = counters
		for _ = 1, 10 do Roster(true, false) end
		assert.is_nil(counters.decorationReflow)
		assert.equals(30, counters.decorationReflowSkip)
		Mock.assignedRole = Enum.LFGRole.Tank
		Roster(true, false)
		assert.is_nil(counters.decorationReflow, "another role takes the same place")
		Mock.assignedRole = nil
		role:PostUpdate()
		assert.equals(1, counters.decorationReflow)
		leader:Hide()
		leader:PostUpdate(false)
		assert.equals(2, counters.decorationReflow)
	end)
end)
