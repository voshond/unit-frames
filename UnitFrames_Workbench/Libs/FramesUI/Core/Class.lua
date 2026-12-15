local FUI = LibStub("FramesUI-1.0")
if not FUI.__building then return end

-- Single inheritance: Class:Extend(name) returns a subclass whose instances
-- use it as their metatable.
local Class = { className = "Class" }
Class.__index = Class
FUI.Class = Class

function Class:Extend(className)
	local class = setmetatable({ className = className, super = self }, self)
	class.__index = class
	return class
end

function Class:IsA(class)
	local current = getmetatable(self)
	while current do
		if current == class then return true end
		current = current.super
	end
	return false
end
