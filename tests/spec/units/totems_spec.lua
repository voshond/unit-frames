local Helpers = require("helpers")
local Mock = Helpers.Mock

local EARTH, FIRE, WATER, AIR = 2, 1, 3, 4

-- Spawns the frames with the player as `class` (combo_points_spec).
local function LoadAs(class)
	local ns = Helpers.LoadAddon(true)
	Mock.InstallUI()
	UnitClass = function() return class, class, 1 end
	ns.oUF:RunFactories()
	return ns
end

local function Watch(frame, handlers)
	frame.RegisterEvent = function(_, event, handler, unitless)
		handlers[event] = { handler = handler, unitless = unitless }
	end
	frame.UnregisterEvent = function(_, event) handlers[event] = nil end
end

local function Duration(start, length)
	local duration = C_DurationUtil.CreateDuration()
	duration:SetTimeFromStart(start, length)
	return duration
end

-- Mock-only engine oracle: production Lua must never read a secret alpha.
local function Alpha(icon)
	local alpha = icon:GetAlpha()
	if Mock.IsSecret(alpha) then return alpha.secretValue end
	return alpha
end

describe("Totems", function()
	local ns, frame, uf, totems, element, handlers, standing
	before_each(function()
		ns = LoadAs("SHAMAN")
		frame = ns.Units.frames.player
		uf = frame.uf
		totems = uf:GetPart("totems")
		element = ns.oUF.elements.UF_Totems
		handlers, standing = {}, {}
		Watch(frame, handlers)
		-- standing[slot] = { icon, start, length }: secret, as in restricted content.
		GetTotemInfo = function(slot)
			local totem = standing[slot]
			if not totem then return Secret(false), Secret(""), Secret(0), Secret(0), Secret(0) end
			return Secret(true), Secret("Totem"), Secret(totem[2]), Secret(totem[3]), Secret(totem[1])
		end
		GetTotemDuration = function(slot)
			local totem = standing[slot]
			return totem and Duration(totem[2], totem[3]) or Duration(0, 0)
		end
	end)

	local function Fire(slot)
		handlers.PLAYER_TOTEM_UPDATE.handler(frame, "PLAYER_TOTEM_UPDATE", slot)
	end

	local function Shown()
		local shown = {}
		for _, slot in ipairs(totems.ORDER) do
			if Alpha(totems.icons[slot]) == 1 then shown[#shown + 1] = slot end
		end
		return shown
	end

	it("are a part of the player frame only, on by default", function()
		assert.equals(totems, frame.UF_Totems)
		assert.is_true(totems:IsEnabled())
		assert.is_true(frame:IsElementEnabled("UF_Totems"))
		for _, unit in ipairs(ns.Units.order) do
			if unit ~= "player" then
				assert.is_nil(ns.Units.frames[unit].uf:GetPart("totems"), unit)
				assert.is_nil(ns.Schema.Find(ns.Units:GetSchema(unit), "totems"), unit)
			end
		end
		assert.is_true(element.enable(frame, "player"))
		assert.is_true(handlers.PLAYER_TOTEM_UPDATE.unitless)
		assert.is_nil(element.enable(ns.Units.frames.target, "target"))
	end)

	it("show nothing, one and four totems from secret values", function()
		element.enable(frame, "player")
		element.update(frame, "ForceUpdate")
		assert.same({}, Shown())

		standing[FIRE] = { 135825, 10, 55 }
		Fire(FIRE)
		assert.same({ FIRE }, Shown())
		local icon = totems.icons[FIRE]
		assert.equals(10, icon.ufCooldown.__state.cooldown.start)
		assert.equals(55, icon.ufCooldown.__state.cooldown.duration)
		assert.is_not_nil(icon.ufTimeBinding, "the client counts the text down")

		standing[EARTH], standing[WATER], standing[AIR] = { 1, 10, 120 }, { 2, 10, 60 }, { 3, 10, 120 }
		Fire(EARTH)
		assert.same({ EARTH, FIRE, WATER, AIR }, Shown())
	end)

	it("follow a totem that runs out and one that replaces another", function()
		element.enable(frame, "player")
		standing[FIRE] = { 1, 10, 55 }
		Fire(FIRE)
		standing[FIRE] = { 2, 30, 20 }
		Fire(FIRE)
		assert.same({ FIRE }, Shown())
		assert.equals(30, totems.icons[FIRE].ufCooldown.__state.cooldown.start)
		assert.equals(20, totems.icons[FIRE].ufCooldown.__state.cooldown.duration)
		standing[FIRE] = nil
		Fire(FIRE)
		assert.same({}, Shown())
		assert.is_nil(totems.icons[FIRE].ufCooldown.__state.cooldown)
	end)

	it("hide a slot the client calls filled with no time, or returns nothing for", function()
		element.enable(frame, "player")
		standing[AIR] = { 1, 0, 0 }
		Fire(AIR)
		assert.same({}, Shown())
		GetTotemInfo = function() end
		GetTotemDuration = function() error("an empty slot has no duration") end
		assert.has_no_error(function() Fire(AIR) end)
		assert.same({}, Shown())
	end)

	it("dismiss a totem through a secure button per slot", function()
		assert.is_nil(totems.buttons, "none before the element is on")
		element.enable(frame, "player")
		for _, slot in ipairs(totems.ORDER) do
			local button = totems.buttons[slot]
			assert.is_true(button:IsProtected())
			assert.is_true(button:IsShown())
			assert.equals("destroytotem", button:GetAttribute("type"))
			assert.equals(slot, button:GetAttribute("totem-slot"))
			assert.is_false(button:GetAttribute("useOnKeyDown"))
			assert.same({ totems.icons[slot]:GetPoint() }, { button:GetPoint() }, "over its icon")
			assert.is_false((totems.icons[slot]:IsProtected()), "the icon stays free in combat")
		end
		assert.is_false((totems:GetFrame():IsProtected()))
	end)

	it("update in combat and leave the buttons for its end", function()
		element.enable(frame, "player")
		Mock.raiseBlockedCalls = true
		Mock.inCombat = true
		standing[WATER] = { 1, 10, 60 }
		Fire(WATER)
		assert.same({ WATER }, Shown())
		totems:Apply({ offsetX = 40, enabled = true })
		totems:SetEnabled(false)
		assert.is_false(totems:GetFrame():IsShown())
		assert.is_true(totems.buttons[WATER]:IsShown(), "protected until combat ends")
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_false(totems.buttons[WATER]:IsShown())
		assert.same({ totems.icons[WATER]:GetPoint() }, { totems.buttons[WATER]:GetPoint() })
		Mock.raiseBlockedCalls = false
	end)

	it("wait for the end of combat to make their buttons", function()
		Mock.inCombat = true
		element.enable(frame, "player")
		assert.is_nil(totems.buttons)
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(totems.buttons[FIRE]:IsShown())
	end)

	it("take their place, size and side from the settings", function()
		local function At(slot) return { totems.icons[slot]:GetPoint() } end
		-- 24 wide and 2 apart, 2 below the frame.
		assert.same({ "TOPLEFT", frame, "BOTTOMLEFT", 0, -2 }, At(EARTH))
		assert.same({ "TOPLEFT", frame, "BOTTOMLEFT", 26, -2 }, At(FIRE))
		assert.same({ "TOPLEFT", frame, "BOTTOMLEFT", 78, -2 }, At(AIR))
		ns.Config:SetUnitValue("player", "totems.alignment", "end")
		assert.same({ "TOPRIGHT", frame, "BOTTOMRIGHT", -78, -2 }, At(EARTH))
		assert.same({ "TOPRIGHT", frame, "BOTTOMRIGHT", 0, -2 }, At(AIR))
		ns.Config:SetUnitValue("player", "totems.alignment", "center")
		ns.Config:SetUnitValue("player", "totems.position", "top")
		ns.Config:SetUnitValue("player", "totems.size", 30)
		assert.same({ "BOTTOM", frame, "TOP", -48, 2 }, At(EARTH))
		assert.same({ "BOTTOM", frame, "TOP", 48, 2 }, At(AIR))
		ns.Config:SetUnitValue("player", "totems.position", "right")
		ns.Config:SetUnitValue("player", "totems.alignment", "start")
		ns.Config:SetUnitValue("player", "totems.offsetX", 5)
		assert.same({ "TOPLEFT", frame, "TOPRIGHT", 7, 0 }, At(EARTH))
		assert.same({ "TOPLEFT", frame, "TOPRIGHT", 7, -32 }, At(FIRE))
		ns.Config:SetUnitValue("player", "totems.enabled", false)
		assert.is_false(frame:IsElementEnabled("UF_Totems"))
		assert.is_false(totems:GetFrame():IsShown())
	end)

	it("sit under a castbar below the frame and above auras on that side", function()
		local auras = uf:GetPart("auras")
		assert.equals(26, auras.bottomClearance)
		ns.Config:SetUnitValue("player", "castbar.enabled", true)
		ns.Config:SetUnitValue("player", "castbar.placement", "below")
		local room = uf:CastbarBelowRoom()
		assert.equals(-2 - room, (select(5, totems.icons[EARTH]:GetPoint())))
		assert.equals(room + 26, auras.bottomClearance)
		ns.Config:SetUnitValue("player", "totems.position", "top")
		assert.equals(room, auras.bottomClearance)
	end)

	it("cost other classes no component, but keep the settings", function()
		ns = LoadAs("WARRIOR")
		local player = ns.Units.frames.player
		assert.is_nil(player.uf:GetPart("totems"))
		assert.is_nil(player.UF_Totems)
		assert.is_false(player:IsElementEnabled("UF_Totems"))
		assert.is_not_nil(ns.Schema.Find(ns.Units:GetSchema("player"), "totems.position"), "for shared profiles")
		assert.has_no_error(function() ns.Config:SetUnitValue("player", "totems.position", "top") end)
	end)

	it("stop their updates when they are switched off", function()
		element.enable(frame, "player")
		standing[FIRE] = { 1, 10, 55 }
		Fire(FIRE)
		element.disable(frame)
		assert.same({}, handlers)
		assert.same({}, Shown())
		assert.is_false(totems.buttons[FIRE]:IsShown())
	end)

	it("draw samples in previews without a dismiss button", function()
		local preview = ns.Units:CreateFrame("player", UIParent)
		local part = preview:GetPart("totems")
		local values = ns.Units:GetSample("player")
		for count = 0, 4 do
			values.totems = {}
			for index = 1, count do values.totems[index] = ns.Units.SAMPLE.totems[index] end
			ns.Units:ShowSample(preview, values)
			for index, slot in ipairs(part.ORDER) do
				assert.equals(index <= count and 1 or 0, part.icons[slot]:GetAlpha(), count .. ": " .. index)
			end
		end
		assert.is_nil(part.buttons)
		preview:Release()
		assert.is_false(part:GetFrame():IsShown())
	end)
end)

describe("Totem Workbench previews", function()
	local function OpenAs(name, class, id)
		local _, wb = Helpers.LoadWorkbench()
		UnitClass = function() return name, class, id end
		wb:Toggle()
		wb:Select("unit.player")
		return wb, wb.handle.parts.uf:GetPart("totems")
	end

	it("show the chosen number of sample totems to shamans", function()
		local wb, totems = OpenAs("Shaman", "SHAMAN", 7)
		assert.is_false(UnitFrames.Schema.Find(wb.dataTarget.schema, "totems").hidden())
		assert.equals(1, totems.icons[AIR]:GetAlpha(), "all four at first")
		wb.dataTarget.set("totems", 1)
		assert.equals(1, totems.icons[EARTH]:GetAlpha())
		assert.equals(0, totems.icons[FIRE]:GetAlpha())
		assert.is_nil(totems.buttons)
	end)

	it("hide the sample control for other classes", function()
		local wb, totems = OpenAs("Warrior", "WARRIOR", 1)
		assert.is_nil(totems)
		assert.is_true(UnitFrames.Schema.Find(wb.dataTarget.schema, "totems").hidden())
	end)
end)
