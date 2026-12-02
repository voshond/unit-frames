local _, ns = ...
local StackIcon = ns.Components.StackIcon

--[[
The player's execute ability icon in the decoration stack, shown while its
estimated hit (ns.ExecuteEstimate) would kill the unit. Health is secret, so
this is the kill icon's trick (PendingDamage): the artwork rides the end of
a very long probe ranged 0..current health and filled with the hit, inside
a clipping gate the size of the icon. It only reaches the gate when the
probe is full. Its slot stays reserved while an estimate is known, because
whether the hit is lethal is secret.

Live frames drive it with the UF_ExecuteIcon element (Units/Elements.lua);
previews call ShowSample or ShowLive.
]]
local ExecuteIcon = StackIcon:Extend("ExecuteIcon")

ExecuteIcon.stackKey = "executeIcon"
ExecuteIcon.FALLBACK_ICON = [[Interface\Icons\INV_Sword_48]]

ExecuteIcon.schema = ns.Schema.Override(StackIcon.BuildIconSchema({ enabled = false, anchor = "TOP", size = 20, order = 9 }),
	"enabled", { tooltip = "Your Execute, Hammer of Wrath, Shadow Word: Death, Shadowburn, Ferocious Bite or Eviscerate, shown while its hit would kill the target. The hit is estimated low from the tooltip and learned from the damage meter after each fight. Hidden while the ability can't be cast." })

function ExecuteIcon:OnCreate(parent, spec)
	self.frame = CreateFrame("Frame", nil, parent, spec.nativeLayout and "DisableUntrustedLayoutScriptsTemplate" or nil)
	local lethal = ns.PendingDamage.Lethal(self.frame)
	lethal.gate:SetAllPoints(self.frame)
	self.gate, self.probe, self.texture = lethal.gate, lethal.probe, lethal.texture
	self.texture:SetTexture(ExecuteIcon.FALLBACK_ICON)
end

function ExecuteIcon:GetStackWidgets()
	return { self.gate }
end

function ExecuteIcon:OnApply(cfg)
	StackIcon.OnApply(self, cfg)
	self:FitArtwork()
end

function ExecuteIcon:Layout(context)
	StackIcon.Layout(self, context)
	self:FitArtwork()
end

-- The artwork is as wide as the stack makes the icon (portraits shrink it).
function ExecuteIcon:FitArtwork()
	local cfg, context = self.resolved, self.layoutContext
	local size = cfg.size
	if context and cfg.anchor:match("^PORTRAIT_") and context.portrait then
		size = math.min(size, context.portrait.width, context.portrait.height)
	end
	self.texture:SetWidth(size)
end

function ExecuteIcon:SetEnabled(enabled)
	StackIcon.SetEnabled(self, enabled)
	self:UpdateShown()
end

-- texture: a file ID or path, nil for the fallback.
function ExecuteIcon:SetIcon(texture)
	self.texture:SetTexture(texture or ExecuteIcon.FALLBACK_ICON)
end

-- Current health, possibly secret: the probe's scale.
function ExecuteIcon:SetHealth(current)
	self.probe:SetMinMaxValues(0, current)
	self.hasHealth = current ~= nil
	self:UpdateShown()
end

-- The estimated hit (plain), or nil to hide the icon.
function ExecuteIcon:SetHit(hit)
	self.hit = hit
	if hit then self.probe:SetValue(hit) end
	self:UpdateShown()
end

-- Shown only with a health scale: an unscaled probe would read as lethal.
function ExecuteIcon:UpdateShown()
	local shown = self.enabled == true and self.hit ~= nil and self.hasHealth == true
	if self.gate:IsShown() == shown then return end
	self.gate:SetShown(shown)
	self:Reflow()
end

-- Samples: plain values.health and values.executeHit (nil hides it).
function ExecuteIcon:ShowSample(values)
	if not self.enabled then return self:SetHit(nil) end
	local ability = ns.ExecuteEstimate:GetAbility()
	self:SetIcon(ability and ability.icon)
	self:SetHealth(values.health)
	self:SetHit(values.executeHit)
end

function ExecuteIcon:ShowLive(unit)
	if not self.enabled then return self:SetHit(nil) end
	local estimate = ns.ExecuteEstimate
	local ability = estimate:GetAbility()
	self:SetIcon(ability and ability.icon)
	if UnitExists(unit) then self:SetHealth(UnitHealth(unit)) end
	self:SetHit(estimate:HitOn(unit))
end
