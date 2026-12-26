local _, ob = ...
local UF = UnitFrames

--[[
Sample unit frames in a style that isn't saved. They are built, applied and
filled inside Config:WithTheme with that style's own theme, so neither the
live frames nor the saved style are read or changed.

  layout: array of { unit, point = { SetPoint arguments }, values = { sample overrides } }
  opts:   animated, sample (a Preview.SAMPLES key, "idle" by default), fit

Fitted previews (opts.fit = { height, top, bottom }: the parent's height and
the insets of a free band in it) stand the frames in that band with their
tops level. The band holds the tallest frame with what hangs off it (a
castbar below, aura rows) in any sample state, scaled down together when it
doesn't fit. A slot then gives `x`, its centre's offset from the parent's
centre, instead of a point. Heights come from settings and sample counts.
]]
local Preview = UF.Object:Extend("OnboardingPreview")
ob.Preview = Preview

local FRAME_INTERVAL = 1 / 30
-- Room above a fitted frame for decorations past its top edge (an elite dragon).
Preview.DECORATION_ROOM = 12

Preview.SAMPLES = { { "idle", "Idle" }, { "combat", "Combat" }, { "healing", "Healing" } }

local DOTS = { { name = "Corruption", school = 32, share = 0.1 }, { name = "Immolate", school = 4, share = 0.08 } }

local function Slice(list, count)
	local out = {}
	for index = 1, math.min(count or 0, #list) do out[index] = list[index] end
	return out
end

-- Buffs that are heals over time and shields, from the sample list.
local HEALING_BUFFS = { 3, 4, 6, 7 }

local function Pick(list, indices)
	local out = {}
	for index, at in ipairs(indices) do out[index] = list[at] end
	return out
end

--[[
Sample values per state; `wave` (0..1) drifts health in combat, `time`
loops casts and the global cooldown when animated.
  idle     out of combat: full health and power, your buffs, no casts
  combat   damage on both, your cast and the target's, DoTs and debuffs
  healing  a hurt friendly target with incoming heals, shields and HoTs
]]
local STATES = {
	idle = function(v, unit)
		v.health, v.power, v.heal, v.absorb, v.healAbsorb = v.healthMax * (unit == "player" and 1 or 0.92), v.powerMax, 0, 0, 0
		v.buffs = unit == "player" and Slice(v.buffs, 4) or {}
		v.debuffs = {}
	end,
	combat = function(v, unit, wave)
		v.health = v.healthMax * ((unit == "player" and 0.72 or 0.48) - 0.18 * wave)
		v.power = v.powerMax * (0.75 - 0.35 * wave)
		v.heal, v.absorb, v.healAbsorb = 0, unit == "player" and v.healthMax * 0.1 or 0, 0
		v.showCast = unit ~= "pet"
		v.buffs = unit == "player" and Slice(v.buffs, 3) or Slice(v.buffs, 1)
		v.debuffs = unit == "player" and Slice(v.debuffs, 1) or Slice(v.debuffs, 4)
		if unit == "target" then
			v.pendingDamage = {}
			for index, dot in ipairs(DOTS) do
				v.pendingDamage[index] = { name = dot.name, school = dot.school, damage = v.healthMax * dot.share }
			end
		end
	end,
	healing = function(v, unit)
		if unit == "target" then
			v.name, v.lastname, v.isPlayer, v.class, v.className, v.reaction = "Anduin", "Wrynn", true, "PRIEST", "Priest", "friendly"
			v.classification, v.powerType = "normal", "MANA"
		end
		v.health = v.healthMax * (unit == "player" and 0.62 or 0.38)
		v.heal, v.absorb, v.healAbsorb = v.healthMax * 0.22, v.healthMax * 0.16, 0
		v.power = v.powerMax * 0.55
		v.showCast = unit == "player"
		v.buffs = Pick(v.buffs, HEALING_BUFFS)
		v.debuffs = unit == "target" and Slice(v.debuffs, 1) or {}
	end,
}

local function Values(slot, sample, time)
	local v = UF.Units:GetSample(slot.unit)
	local wave = time and 0.5 + 0.5 * math.sin(time * 0.8) or 0.4
	v.pendingDamage, v.categoryAuras, v.totems, v.showCast = {}, {}, {}, false
	STATES[sample](v, slot.unit, wave)
	-- Whole numbers, as the game shows them.
	for _, key in ipairs({ "health", "power", "heal", "absorb" }) do v[key] = math.floor(v[key] + 0.5) end
	v.castProgress = time and time % 2.4 / 2.4 or 0.6
	if time then v.gcdProgress = time % 1.5 / 1.5 end
	v.xp = v.xpMax * 0.42
	v.animateAuras = time ~= nil
	-- Overrides replace whole values: `buffs = {}` means none.
	for key, value in pairs(slot.values or {}) do v[key] = UF.Util.Copy(value) end
	return v
end

function Preview:Init(parent, layout, opts)
	self.parent, self.layout, self.opts = parent, layout, opts or {}
	self.sample = self.opts.sample or "idle"
	self.frames, self.time, self.elapsed = {}, 0, 0
	if self.opts.fit then
		self.holder = CreateFrame("Frame", nil, parent)
		self.holder:SetAllPoints()
	end
end

local function Build(self, style)
	for index, slot in ipairs(self.layout) do
		local config = style.units[slot.unit]
		local frame = self.frames[index]
		if not frame then
			frame = UF.Units:CreateFromDefinition(UF.Units:GetDefinition(slot.unit), self.holder or self.parent, config)
			if slot.point then frame:SetPoint(unpack(slot.point)) end
			self.frames[index] = frame
		end
		frame:Apply(config)
	end
end

local function Fill(self, time, sample)
	for index, slot in ipairs(self.layout) do
		UF.Units:ShowSample(self.frames[index], Values(slot, sample or self.sample, time))
	end
end

-- The most each frame shows above and below itself over every sample state.
local function Overhangs(self)
	local above, below = {}, {}
	for _, sample in ipairs(Preview.SAMPLES) do
		UF.Config:WithTheme(self.theme, Fill, self, nil, sample[1])
		for index, frame in ipairs(self.frames) do
			local top, bottom = frame:SampleOverhang()
			above[index] = math.max(above[index] or 0, top)
			below[index] = math.max(below[index] or 0, bottom)
		end
	end
	return above, below
end

local function Fit(self)
	local fit = self.opts.fit
	local above, below = Overhangs(self)
	local top, rest = 0, 0
	for index, frame in ipairs(self.frames) do
		top = math.max(top, above[index] + Preview.DECORATION_ROOM)
		rest = math.max(rest, frame.layout.height + below[index])
	end
	local band = fit.height - fit.top - fit.bottom
	local scale = math.min(1, band / (top + rest))
	self.holder:SetScale(scale)
	local y = (fit.top + (band - (top + rest) * scale) / 2) / scale + top
	for index, slot in ipairs(self.layout) do
		local frame = self.frames[index]
		frame:ClearAllPoints()
		frame:SetPoint("TOP", self.holder, "TOP", slot.x / scale, -y)
	end
	self.scale = scale
end

-- Shows `style` (Pending:Style()) with its resolved theme.
function Preview:Show(style, theme)
	self.style, self.theme = style, theme
	UF.Config:WithTheme(theme, Build, self, style)
	if self.opts.fit then Fit(self) end
	self:Update()
end

-- Idle, combat or healing sample values.
function Preview:SetSample(sample)
	self.sample = sample
	self:Update()
end

function Preview:Update()
	if not self.theme then return end
	UF.Config:WithTheme(self.theme, Fill, self, self.opts.animated and self.time or nil)
end

function Preview:Tick(elapsed)
	if not self.opts.animated or not self.theme then return end
	self.time, self.elapsed = self.time + elapsed, self.elapsed + elapsed
	if self.elapsed < FRAME_INTERVAL then return end
	self.elapsed = 0
	self:Update()
end

function Preview:Release()
	for _, frame in ipairs(self.frames) do frame:Release() end
	self.frames, self.style, self.theme = {}, nil, nil
end
