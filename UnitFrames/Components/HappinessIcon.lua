local _, ns = ...
local StackIcon = ns.Components.StackIcon

--[[
A hunter pet's mood in the decoration stack, with Blizzard's faces from its
own pet frame (PetHappiness.lua). Live frames drive it with the UF_Happiness
element (Units/Elements.lua); previews pass a sample mood.
]]
local HappinessIcon = StackIcon:Extend("HappinessIcon")

HappinessIcon.stackKey = "happiness"

-- C_PetInfo.GetPetHappiness() values.
HappinessIcon.UNHAPPY, HappinessIcon.CONTENT, HappinessIcon.HAPPY = 1, 2, 3

HappinessIcon.ATLASES = {
	[HappinessIcon.UNHAPPY] = "UI-PetMad",
	[HappinessIcon.CONTENT] = "UI-PetNeutral",
	[HappinessIcon.HAPPY] = "UI-PetHappiness",
}

HappinessIcon.schema = ns.Schema.Insert(
	ns.Schema.Override(StackIcon.BuildIconSchema({ anchor = "TOPRIGHT", order = 2, size = 18 }), "enabled", {
		tooltip = "The mood of your hunter pet: happy, content or unhappy. An unhappy pet deals less damage. Pets without a mood, such as a warlock's demons, show nothing." }),
	"enabled", {
		{ key = "onlyUnhappy", type = "toggle", label = "Only when the pet is not happy", default = false,
			tooltip = "Hides the happy face, so the icon appears only when the pet needs food." },
	})

function HappinessIcon:OnApply(cfg)
	StackIcon.OnApply(self, cfg)
	self:SetMood(self.mood)
end

-- mood: a plain GetPetHappiness value, or nil for a pet without a mood.
function HappinessIcon:SetMood(mood)
	self.mood = mood
	local atlas = HappinessIcon.ATLASES[mood or 0]
	if atlas and self.atlas ~= atlas then
		self.texture:SetAtlas(atlas)
		self.atlas = atlas
	end
	self.texture:SetShown(atlas ~= nil and not (self.resolved.onlyUnhappy and mood == HappinessIcon.HAPPY))
	self:Reflow()
end
