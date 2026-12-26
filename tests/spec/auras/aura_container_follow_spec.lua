local Helpers = require("helpers")

-- UNIT-105: SetUnit ignores the token a container already has, so a new
-- player or mob behind that token needs a full update.
describe("Aura containers follow the unit behind a token #auras", function()
	local ns, calls, container

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		calls = {}
		container = CreateFrame("AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
		for _, name in ipairs({ "SetUnit", "UpdateAllAuras" }) do
			local method = container[name]
			container[name] = function(self, ...)
				calls[#calls + 1] = name
				return method(self, ...)
			end
		end
	end)

	it("sets a new token and refreshes a token it already has", function()
		ns.AuraContainers.Follow(container, "raid5")
		assert.equals("raid5", container:GetUnit())
		assert.same({ "SetUnit" }, calls)
		ns.AuraContainers.Follow(container, "raid5")
		assert.same({ "SetUnit", "UpdateAllAuras" }, calls)
		ns.AuraContainers.Follow(container, "raid4")
		assert.equals("raid4", container:GetUnit())
		assert.same({ "SetUnit", "UpdateAllAuras", "SetUnit" }, calls)
	end)
end)
