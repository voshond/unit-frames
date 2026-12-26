local Helpers = require("helpers")

describe("Getting started group panel #onboarding", function()
	local ns, cg, ob, pending

	local function Load(saved)
		ns, cg = Helpers.LoadClickGrid(false, saved)
		ob = Helpers.LoadToc("UnitFrames_Onboarding/UnitFrames_Onboarding.toc", "UnitFrames_Onboarding")
		Helpers.StubLoadAddOn(function(name) return name == "UnitFrames_Onboarding" end)
		LibStub("FramesUI-1.0").motion = false
		UnitClass = function() return "Warrior", "WARRIOR", 1 end
		pending = ob.Pending
		pending:Reset()
	end

	local function Panel() return cg.Config:Resolved().panel end

	it("is hidden without ClickGrid", function()
		local _, _, guide = Helpers.LoadOnboarding()
		for _, key in ipairs({ "groupPanel", "hideBlizzardGroups" }) do
			assert.is_false(guide.Presets.Available(guide.Presets.extrasByKey[key], guide.Pending))
		end
	end)

	it("shows both switches on for every class and a sample party while pointing at one", function()
		Load()
		ns.Onboarding:Open()
		ns.Onboarding:Go(3)
		local extras = ob.Steps.Extras
		for _, key in ipairs({ "groupPanel", "hideBlizzardGroups" }) do
			assert.is_true(extras.toggles[key]:IsShown(), key)
			assert.is_true(extras.toggles[key]:GetValue(), key)
		end
		assert.is_true(extras.holder:IsShown())
		extras.toggles.groupPanel:GetFrame():RunScript("OnEnter")
		assert.is_false(extras.holder:IsShown())
		assert.is_true(extras.panel.frame:IsShown())
		assert.equals(5, #extras.panel.cells)
		assert.equals(1, extras.panel.frame:GetAlpha())
		extras.toggles.groupPanel:GetFrame():RunScript("OnClick")
		assert.is_true(extras.panel.frame:GetAlpha() < 1, "dimmed while the panel is off")
		extras.toggles.groupPanel:GetFrame():RunScript("OnLeave")
		assert.is_true(extras.holder:IsShown())
		assert.is_false(extras.panel.frame:IsShown())
		local panel = extras.panel
		ns.Onboarding:Close()
		assert.is_true(panel.released)
		assert.is_nil(extras.panel)
	end)

	it("turns the panel off or keeps Blizzard's frames in the profile it applies", function()
		Load()
		pending:SetExtra("groupPanel", false)
		assert.is_true(Panel().enabled, "nothing is saved before Apply")
		assert.is_true(pending:Apply())
		assert.is_false(Panel().enabled)

		Load()
		pending:SetExtra("hideBlizzardGroups", false)
		assert.is_true(pending:Apply())
		assert.is_true(Panel().enabled)
		assert.is_false(Panel().hideBlizzardFrames)
	end)

	it("keeps both choices beside the heals placement", function()
		Load()
		UnitClass = function() return "Druid", "DRUID", 11 end
		pending:SetExtra("hideBlizzardGroups", false)
		pending:SetExtraChoice("groupHeals", "bar")
		assert.is_true(pending:Apply())
		assert.is_false(Panel().hideBlizzardFrames)
		assert.is_true(cg.Config.styles.member:Resolved().auraBar.enabled)
	end)

	it("writes nothing when untouched, and shows what Apply will leave behind", function()
		Load({ settings = { panel = { columns = 2 } } })
		assert.is_nil(pending:Style().clickgrid)
		-- An older profile kept Blizzard's frames; a new one starts without them.
		assert.is_true(pending:GetExtra("hideBlizzardGroups"))
		pending:SetNewProfile(false)
		assert.is_false(pending:GetExtra("hideBlizzardGroups"))
		pending:SetExtra("groupPanel", false)
		assert.is_false(pending:GetExtra("hideBlizzardGroups"))
		assert.is_true(pending:Apply())
		assert.equals(2, Panel().columns, "other ClickGrid settings stay")
	end)
end)
