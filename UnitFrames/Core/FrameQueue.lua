local _, ns = ...

--[[
Work that runs at most once per rendered frame for each owner, however many
events ask for it. Blizzard's raid cells do the same (CompactUnitFrame_SetHealthDirty).

  local queue = ns.FrameQueue:New(work)  work(owner) does one update
  queue:Add(owner)                       work(owner) in the next OnUpdate
  queue:Remove(owner)                    drops it: the owner has just been updated

Owners are oUF frames or their font strings. One hidden by then is skipped: oUF
updates every element and text of a frame it shows. The client sends events before OnUpdate, so the
work still lands in the frame its events arrived in. Queues run in creation
order. Work must not add to a queue. After an error the rest runs a frame later.
]]
local FrameQueue = ns.Object:Extend("FrameQueue")
ns.FrameQueue = FrameQueue

local queues = {}

-- Shown only while something waits: a hidden frame gets no OnUpdate.
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
	for _, queue in ipairs(queues) do queue:Run() end
	self:Hide()
end)
FrameQueue.driver = driver

function FrameQueue:Init(work)
	self.work = work
	self.waiting = {}
	queues[#queues + 1] = self
end

function FrameQueue:Add(owner)
	self.waiting[owner] = true
	driver:Show()
end

function FrameQueue:Remove(owner)
	self.waiting[owner] = nil
end

function FrameQueue:Run()
	local waiting = self.waiting
	for owner in next, waiting do
		waiting[owner] = nil
		if owner:IsVisible() then self.work(owner) end
	end
end
