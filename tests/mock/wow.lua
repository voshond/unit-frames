--[[
The wow-ui-testing client mock (wowmock, held to the library's API snapshot),
extended with what UnitFrames needs: its saved variables and the addon handle
are cleared on every Mock.Install(). tests/mock/ouf.lua is the oUF stand-in.
]]
local Mock = require("wowmock")

Mock.Extend("UnitFrames", {
	globals = { "UnitFrames", "UnitFramesDB", "UnitFramesWorkbenchDB" },
	-- Mock.plates maps a unit token ("target", "nameplate1") to the nameplate
	-- token showing that mob; a plate's own token maps to itself. Plate frames
	-- carry the token NamePlateBaseMixin:SetUnit stores.
	install = function()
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
		_G.GetCritChance = function() return Mock.critChance end
		_G.GetSpellCritChance = function() return Mock.spellCritChance end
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
