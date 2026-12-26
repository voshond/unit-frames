local _, ns = ...

-- Shared by every owner of a native AuraContainer (auras, aura bar, category
-- icons, proc strip, ClickGrid's buff slots and dispel glow).
local AuraContainers = {}
ns.AuraContainers = AuraContainers

-- Shows the auras of whoever is behind `unit` now. SetUnit ignores the token it
-- already has, but raid5 or target can be another player or mob: the owner has
-- to ask for the rebuild then. Call it on unit changes and full updates only;
-- the container follows UNIT_AURA itself.
function AuraContainers.Follow(container, unit)
	if container:GetUnit() ~= unit then
		container:SetUnit(unit)
	else
		container:UpdateAllAuras()
	end
end
