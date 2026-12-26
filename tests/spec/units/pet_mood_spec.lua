local Helpers = require("helpers")
local Mock = Helpers.Mock

-- A hunter with a pet out, in this mood.
local function SummonPet(mood)
	UnitExists = function(unit) return unit == "player" or unit == "pet" end
	Mock.hunterPet, Mock.petHappiness = true, mood
end

local FACES = { "UI-PetMad", "UI-PetNeutral", "UI-PetHappiness" }

describe("Pet mood icon", function()
	local ns, frame, icon, element
	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Mock.InstallUI()
		frame = ns.Units.frames.pet
		icon = frame.uf:GetPart("happiness")
		element = ns.oUF.elements.UF_Happiness
		SummonPet(3)
	end)

	local function Update() element.update(frame, "UNIT_HAPPINESS", "pet") end
	local function Shown() return icon:GetWidget():IsShown() end

	it("is offered and bound on the pet frame only", function()
		for _, unit in ipairs(ns.Units.order) do
			local live = ns.Units.frames[unit]
			local offered = unit == "pet"
			assert.equals(offered, live.uf:GetPart("happiness") ~= nil, unit)
			assert.equals(offered, live:IsElementEnabled("UF_Happiness"), unit)
		end
		assert.is_false(Shown(), "hidden until the mood is known")
	end)

	it("shows Blizzard's face for each of the three moods", function()
		for mood, atlas in ipairs(FACES) do
			Mock.petHappiness = mood
			Update()
			assert.is_true(Shown(), atlas)
			assert.equals(atlas, icon:GetWidget().__state.atlas)
		end
	end)

	it("shows nothing for a pet without a mood", function()
		Update()
		assert.is_true(Shown())
		Mock.petHappiness = nil
		Update()
		assert.is_false(Shown(), "no mood")
		Mock.hunterPet, Mock.petHappiness = false, 3
		Update()
		assert.is_false(Shown(), "a warlock's demon")
		Mock.hunterPet = true
		UnitExists = function(unit) return unit ~= "pet" end
		Update()
		assert.is_false(Shown(), "no pet")
	end)

	it("follows the mood event whichever token it names, and stops when disabled", function()
		local handlers, unitless = {}, {}
		frame.RegisterEvent = function(_, event, handler, shared) handlers[event], unitless[event] = handler, shared end
		frame.UnregisterEvent = function(_, event) handlers[event] = nil end
		assert.is_true(element.enable(frame, "pet"))
		assert.is_true(unitless.UNIT_HAPPINESS)
		Mock.petHappiness = 1
		handlers.UNIT_HAPPINESS(frame, "UNIT_HAPPINESS", "raidpet4")
		assert.equals(FACES[1], icon:GetWidget().__state.atlas)
		Mock.petHappiness = 3
		handlers.UNIT_HAPPINESS(frame, "UNIT_HAPPINESS", "pet")
		assert.equals(FACES[3], icon:GetWidget().__state.atlas, "fed")
		element.disable(frame)
		assert.is_nil(handlers.UNIT_HAPPINESS)
		assert.is_false(Shown())
	end)

	it("can hide the happy face", function()
		Update()
		ns.Config:SetUnitValue("pet", "happiness.onlyUnhappy", true)
		for mood, shown in ipairs({ true, true, false }) do
			Mock.petHappiness = mood
			Update()
			assert.equals(shown, Shown(), "mood " .. mood)
		end
		ns.Config:SetUnitValue("pet", "happiness.onlyUnhappy", false)
		assert.is_true(Shown(), "applies to the mood already known")
	end)

	it("can be moved, resized and switched off", function()
		Update()
		ns.Config:SetUnitValue("pet", "happiness.anchor", "LEFT")
		ns.Config:SetUnitValue("pet", "happiness.size", 30)
		assert.same({ "CENTER", frame, "LEFT", 0, 0 }, icon:GetFrame():GetAnchor("CENTER"))
		assert.equals(30, icon:GetFrame():GetWidth())
		ns.Config:SetUnitValue("pet", "happiness.enabled", false)
		assert.is_false(frame:IsElementEnabled("UF_Happiness"))
		assert.is_false(icon:GetFrame():IsShown())
	end)

	it("keeps its settings when the pet copies the player's style", function()
		ns.Config:SetUnitValue("pet", "happiness.size", 26)
		assert.is_true(ns.Units:CopyPlayerSettings("pet"))
		assert.equals(26, frame.uf.resolved.happiness.size)
	end)
end)

describe("Pet mood on the group panel #clickgrid", function()
	local UF, CG
	before_each(function()
		UF, CG = Helpers.LoadClickGrid()
		SummonPet(1)
	end)

	local function Update(pet)
		UF.oUF.elements.UF_Happiness.update(pet, "UNIT_HAPPINESS", "pet")
		return pet.uf:GetPart("happiness"):GetWidget():IsShown()
	end

	it("shows on the player's own pet in a party, not on another member's", function()
		local header = CG.headers.party
		header:Assign(1, "player")
		local pet = header:GetAttribute("child1").Pet
		assert.equals("pet", pet.__unit)
		assert.is_true(pet:IsElementEnabled("UF_Happiness"))
		assert.is_true(Update(pet))
		header:Assign(1, "party1")
		assert.is_false(Update(pet))
	end)

	it("finds the player's own pet behind its raid token", function()
		local pet = CG.headers.party:GetAttribute("child1").Pet
		_G.UnitInRaid = function(unit) return unit == "player" and 7 or nil end
		pet.__unit = "raidpet7"
		assert.is_true(Update(pet))
		pet.__unit = "raidpet8"
		assert.is_false(Update(pet))
		pet.__unit = nil
		assert.is_false(Update(pet))
	end)

	it("offers the settings on pets, not on members or targets", function()
		for _, kind in ipairs({ "member", "target", "pet" }) do
			assert.equals(kind == "pet", UF.Schema.Find(CG:StyleSchema(kind), "happiness") ~= nil, kind)
		end
		local cfg = CG.Config.styles.pet:Resolved().happiness
		assert.same({ true, "CENTER", 12, false }, { cfg.enabled, cfg.anchor, cfg.size, cfg.onlyUnhappy })
	end)
end)

describe("Pet mood previews", function()
	it("shows each sample mood and none", function()
		local _, wb = Helpers.LoadWorkbench()
		wb:Toggle()
		wb:Select("unit.pet")
		local texture = wb.handle.parts.uf:GetPart("happiness"):GetWidget()
		for mood, atlas in ipairs(FACES) do
			wb.dataTarget.set("happiness", mood)
			assert.is_true(texture:IsShown(), atlas)
			assert.equals(atlas, texture.__state.atlas)
		end
		wb.dataTarget.set("happiness", "off")
		assert.is_false(texture:IsShown())
		wb:Select("unit.target")
		assert.is_nil(wb.handle.parts.uf:GetPart("happiness"))
	end)
end)
