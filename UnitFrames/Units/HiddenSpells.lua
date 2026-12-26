local _, ns = ...
local Units, AuraSpells, AuraPointer = ns.Units, ns.AuraSpells, ns.AuraPointer

--[[
Hiding a spell from a unit's Buffs & debuffs with a click on its icon
(Components/AuraPointer.lua), and taking the last one back (/uf unhide).
]]
local HiddenSpells = {}
Units.HiddenSpells = HiddenSpells

-- What clicks hid this session, latest last: { unit, kind, spellID, before,
-- after }; before is the frame's own list (nil: inherited), after the new one.
local history = {}

local function Path(kind)
	return "auras." .. kind .. ".hideSpells"
end

local function RowName(unit, kind)
	return Units:GetDefinition(unit).label .. " " .. kind
end

function HiddenSpells:Hide(unit, kind, spellID)
	local store, path, name = ns.Config:UnitStore(unit), Path(kind), AuraSpells.Describe(spellID)
	local list, reason = AuraSpells.Add(store:Value(path), spellID)
	if not list then
		ns:Print(name .. " stays shown. " .. reason)
		return false
	end
	history[#history + 1] = { unit = unit, kind = kind, spellID = spellID, before = store:Get(path), after = list }
	store:Set(path, list)
	ns:Print(name .. " is now hidden in " .. RowName(unit, kind) .. ". /uf unhide shows it again.")
	return true
end

-- Shows the spell hidden last again. Entries whose spell has left the list
-- since (removed in the settings, another profile) are skipped.
function HiddenSpells:Undo()
	while #history > 0 do
		local entry = table.remove(history)
		local store, path = ns.Config:UnitStore(entry.unit), Path(entry.kind)
		local list = store:Value(path)
		if AuraSpells.Contains(list, entry.spellID) then
			if store:Get(path) == entry.after then
				store:Set(path, entry.before)
			else
				store:Set(path, AuraSpells.Remove(list, entry.spellID))
			end
			ns:Print(AuraSpells.Describe(entry.spellID) .. " is shown again in " .. RowName(entry.unit, entry.kind) .. ".")
			return true
		end
	end
	ns:Print("no spell hidden by a click to show again. The lists are in /uf wb, under Buffs & debuffs.")
	return false
end

-- Aura buttons run no addon scripts: every click in the game comes by here.
local listener = CreateFrame("Frame")
listener:RegisterEvent("GLOBAL_MOUSE_DOWN")
listener:SetScript("OnEvent", function(_, _, button)
	if button ~= "LeftButton" or not IsShiftKeyDown() or InCombatLockdown() or C_Secrets.ShouldAurasBeSecret() then return end
	for unit, frame in pairs(Units.frames) do
		local auras = frame.uf:GetPart("auras")
		local kind, aura
		if auras then kind, aura = AuraPointer.Find(auras) end
		if kind and AuraPointer.ListsApply(auras.unit, aura) then
			HiddenSpells:Hide(unit, kind, aura.spellId)
		elseif kind then
			ns:Print("the game does not let addons hide " .. AuraSpells.Describe(aura.spellId) .. " on this unit.")
		end
		if kind then return end
	end
end)
