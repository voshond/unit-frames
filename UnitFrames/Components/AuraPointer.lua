local _, ns = ...
local Auras = ns.Components.Auras

--[[
Which aura of a live Auras part lies under the cursor.

The client runs no addon scripts on aura buttons and keeps their position,
texture and aura from addon code, even outside combat. So the icon is found by
laying the unit's auras out again: outside combat they are plain data, and the
order, sizes and flow of a row follow from its settings. Never call it while
auras are secret.
]]
local AuraPointer = {}
ns.AuraPointer = AuraPointer

local KINDS = { "buffs", "debuffs" }
-- Blizzard's comparators (AuraUtil) behind the row's Order setting.
local COMPARATORS = { expiration = "ExpirationOnlyAuraCompare", default = "DefaultAuraCompare", unitDebuff = "UnitFrameDebuffComparator" }

-- Whether the client applies spell lists to `aura` on `unit`: Blizzard's
-- CanApplyIdentityCandidateFilters, which addons cannot call.
function AuraPointer.ListsApply(unit, aura)
	if C_Secrets.GetSpellAuraSecrecy(aura.spellId) == Enum.SecrecyLevel.NeverSecret then return true end
	if aura.isHelpful and UnitIsPlayerControlledOrGroupMember(unit) then return true end
	local assist = UnitCanAssist("player", unit, true, true)
	if aura.isHarmful then return not assist end
	return assist
end

local function Passes(unit, aura, candidates)
	local maxDuration = candidates.maxDuration
	if maxDuration and (aura.duration == 0 or aura.duration > maxDuration) then return false end
	local include, exclude = candidates.includeSpellIDs, candidates.excludeSpellIDs
	if not (include or exclude) then return true end
	if not AuraPointer.ListsApply(unit, aura) then return include == nil end
	return not (exclude and exclude[aura.spellId]) and (include == nil or include[aura.spellId] == true)
end

-- The auras a row shows, in its order, as flow elements.
local function Elements(auras, kind)
	local group, elements = auras.resolved[kind], {}
	if not group.enabled then return elements end
	local candidates = Auras.CandidateFilters(group) or {}
	local list = {}
	for _, aura in ipairs(C_UnitAuras.GetUnitAuras(auras.unit, Auras.GroupFilter(kind, group.filter))) do
		if Passes(auras.unit, aura, candidates) then list[#list + 1] = aura end
	end
	table.sort(list, AuraUtil[COMPARATORS[group.sort]])
	local width, height = Auras.IconSize(group)
	height = height + ns.AuraIcon.TextRoom(auras:GetArtworkConfig())
	for index = 1, math.min(#list, group.max) do
		elements[index] = { kind = kind, aura = list[index], width = width, height = height }
	end
	return elements
end

-- Blizzard's flow layout, keeping plain offsets instead of placing frames.
local flow
local function Flow()
	if not flow then
		flow = AnchorUtil.CreateFlowLayout()
		function flow:GetElementSize(_, element) return element.width, element.height end
		function flow:ApplyElementLayout(_, element, _, x, y) element.x, element.y = x, y end
		function flow:OnLayoutComplete(box, width, height) box.width, box.height = width, height end
	end
	return flow
end

-- How far `point` lies from the bottom left corner of a width x height area.
local function PointOffset(point, width, height)
	local x = point:find("LEFT") and 0 or point:find("RIGHT") and width or width / 2
	local y = point:find("BOTTOM") and 0 or point:find("TOP") and height or height / 2
	return x, y
end

-- The element of the row hosted by `kind` at x, y, measured from the bottom
-- left corner of the host, which is hostWidth x hostHeight.
local function ElementAt(auras, kind, x, y, hostWidth, hostHeight)
	local firstKind = auras:CombinedFirstKind()
	local placement = auras:Placement(kind, auras:StackedOuterKind(), firstKind)
	local groups, spacing, box = {}, auras.resolved.spacing, {}
	for index, flowKind in ipairs(auras:FlowKinds(kind)) do
		groups[index] = { elements = Elements(auras, flowKind), elementSpacing = spacing, lineSpacing = spacing }
	end
	Auras.ConfigureFlow(Flow(), placement)
	flow:Apply(box, groups)
	local hostX, hostY = PointOffset(placement.framePoint, hostWidth, hostHeight)
	local pointX, pointY = PointOffset(placement.point, box.width, box.height)
	local anchorX, anchorY = PointOffset(placement.anchor, box.width, box.height)
	-- From the cell the icons start in, to each icon's own bottom left corner.
	local startX = hostX + placement.x - pointX + anchorX
	local startY = hostY + placement.y - pointY + anchorY
	for _, group in ipairs(groups) do
		for _, element in ipairs(group.elements) do
			local cornerX, cornerY = PointOffset(placement.anchor, element.width, element.height)
			local left, bottom = startX + element.x - cornerX, startY + element.y - cornerY
			if x >= left and x < left + element.width and y >= bottom and y < bottom + element.height then return element end
		end
	end
end

local function AuraAt(auras, cursorX, cursorY)
	local host = auras.frame:GetParent()
	local left, bottom, width, height = host:GetRect()
	if not left then return nil end
	local scale = host:GetEffectiveScale()
	for _, kind in ipairs(KINDS) do
		if auras:GroupHost(kind) == kind then
			local element = ElementAt(auras, kind, cursorX / scale - left, cursorY / scale - bottom, width, height)
			if element then return element.kind, element.aura end
		end
	end
end

-- Whether another window covers the icons: the mouse is over neither the
-- world, nor a unit frame, nor an aura button.
local function Covered()
	for _, region in ipairs(GetMouseFoci()) do
		if region ~= WorldFrame and (region:IsForbidden() or region.ufKind == nil and region.uf == nil) then return true end
	end
	return false
end

-- Rows whose icons take the mouse: live, shown, with tooltips.
local function TakesMouse(auras)
	return auras.enabled and auras.unit and not auras.previewData and auras.resolved.tooltips ~= false
		and not auras.spec.clickThrough and auras.frame:IsVisible() and UnitExists(auras.unit)
end

-- The kind ("buffs", "debuffs") and data of the aura under the cursor, or nil.
function AuraPointer.Find(auras)
	if not TakesMouse(auras) or Covered() then return nil end
	return AuraAt(auras, GetCursorPosition())
end
