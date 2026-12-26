--[[
The wow-ui-testing client mock (wowmock, held to the library's API snapshot),
extended with what UnitFrames needs: its saved variables and the addon handle
are cleared on every Mock.Install(). tests/mock/ouf.lua is the oUF stand-in.
]]
local Mock = require("wowmock")

-- The readers the client closes to addons while auras are secret
-- (RequiresUnitAuraAccess). They raise an error instead of a secret result.
local AURA_READERS = { "GetAuraDataByIndex", "GetBuffDataByIndex", "GetDebuffDataByIndex", "GetUnitAuras",
	"GetAuraDataByAuraInstanceID" }

local function CloseSecretAuras()
	_G.C_Secrets = _G.C_Secrets or {}
	C_Secrets.ShouldAurasBeSecret = function() return Mock.aurasSecret == true end
	for _, name in ipairs(AURA_READERS) do
		local read = C_UnitAuras[name]
		C_UnitAuras[name] = read and function(...)
			if Mock.aurasSecret then
				error(name .. "(): Auras cannot be accessed when secret while tainted by 'UnitFrames'", 2)
			end
			return read(...)
		end
	end
end

Mock.Extend("UnitFrames", {
	globals = { "UnitFrames", "UnitFramesDB", "UnitFramesWorkbenchDB", "UnitFramesPerfDB" },
	-- Mock.plates maps a unit token ("target", "nameplate1") to the nameplate
	-- token showing that mob; a plate's own token maps to itself. Plate frames
	-- carry the token NamePlateBaseMixin:SetUnit stores.
	installUI = CloseSecretAuras,
	install = function()
		CloseSecretAuras()
		-- The execute estimate's reads. Mock.spellTextures[id] (nil: none), Mock.spellUsable[id]
		-- (false: not usable), Mock.powerCosts[id] ({ { type, cost } }), crit chances.
		Mock.spellTextures, Mock.spellUsable, Mock.powerCosts = {}, {}, {}
		Mock.critChance, Mock.spellCritChance = 0, 0
		C_Spell.GetSpellTexture = function(id)
			local texture = Mock.spellTextures[id]
			return texture, texture
		end
		C_Spell.IsSpellUsable = function(id) return Mock.spellUsable[id] ~= false, false end
		C_Spell.GetSpellPowerCost = function(id) return Mock.powerCosts[id] or {} end
		-- Mock.rankedSpells[name] = { rank 1's ID, rank 2's ID, ... }. A name finds the
		-- highest rank not in Mock.unknownSpells, an ID its own; other spells have no
		-- ranks. Mock.unloadedText[id]: the client has not loaded the rank text yet.
		Mock.rankedSpells, Mock.unloadedText = {}, {}
		local function HighestRank(ids)
			for rank = #ids, 1, -1 do
				if not Mock.unknownSpells[ids[rank]] then return ids[rank] end
			end
		end
		local function FindRank(id)
			for name, ids in pairs(Mock.rankedSpells) do
				for rank, rankID in ipairs(ids) do
					if rankID == id then return name, rank, ids end
				end
			end
		end
		local getSpellInfo = C_Spell.GetSpellInfo
		C_Spell.GetSpellInfo = function(spell)
			local ids = Mock.rankedSpells[spell]
			if ids then
				spell = HighestRank(ids)
				if not spell then return nil end
			end
			local info = getSpellInfo(spell)
			if info then info.name = FindRank(info.spellID) or info.name end
			return info
		end
		C_Spell.GetSpellSubtext = function(id)
			local _, rank = FindRank(id)
			return rank and not Mock.unloadedText[id] and "Rank " .. rank or ""
		end
		_G.C_ActionBar = {
			IsHighestSpellRank = function(id)
				local _, _, ids = FindRank(id)
				if ids then return HighestRank(ids) == id end
				return not Mock.unknownSpells[id]
			end,
		}
		_G.GetCritChance = function() return Mock.critChance end
		_G.GetSpellCritChance = function() return Mock.spellCritChance end
		-- The heal over time estimate's healing power.
		Mock.healingPower = 0
		_G.GetSpellBonusHealing = function() return Mock.healingPower end
		-- FramesUI (ClickGrid's group tools) snaps borders to physical pixels and
		-- finds its art through debugstack, which names the calling file the way
		-- the client does.
		_G.GetPhysicalScreenSize = function() return 1920, 1080 end
		_G.GetTickTime = function() return 0.016 end
		_G.debugstack = function(level)
			local info = debug.getinfo((level or 1) + 1, "Sl")
			local source = info and info.source:gsub("^@", "") or "?"
			return string.format('[string "@Interface/AddOns/%s"]:%d: in main chunk', source, info and info.currentline or 0)
		end
		-- The player's pet: Mock.hunterPet and its mood 1 to 3 (nil: none).
		Mock.hunterPet, Mock.petHappiness = false, nil
		_G.HasPetUI = function() return true, Mock.hunterPet end
		C_PetInfo = C_PetInfo or {}
		C_PetInfo.GetPetHappiness = function()
			if Mock.petHappiness then return Mock.petHappiness, 100, 0 end
		end
		Mock.plates = {}
		local frames = {}
		local function Frame(token)
			frames[token] = frames[token] or { unitToken = token }
			return frames[token]
		end
		_G.C_NamePlate = {
			GetNamePlateForUnit = function(unit)
				if unit:find(".target") then error("Compound unit tokens are not allowed for this call", 2) end
				local token = Mock.plates[unit]
				return token and Frame(token) or nil
			end,
			GetNamePlates = function()
				local list = {}
				for unit, token in pairs(Mock.plates) do
					if unit == token then list[#list + 1] = Frame(token) end
				end
				return list
			end,
		}
	end,
})

return Mock
