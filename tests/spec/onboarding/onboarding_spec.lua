local Helpers = require("helpers")
local Mock = Helpers.Mock

local function Messages()
	local lines = {}
	for _, message in ipairs(Mock.messages) do lines[#lines + 1] = table.concat(message, " ") end
	return table.concat(lines, "\n")
end

local function As(class, level)
	UnitClass = function() return class, class, 1 end
	UnitLevel = function() return level end
end

describe("Getting started looks #onboarding", function()
	it("keeps the shipped ids and adds Square and Micro", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local ids = {}
		for index, preset in ipairs(ob.Presets.list) do ids[index] = preset.id end
		assert.same({ "default", "classic", "healer", "minimal", "square", "micro" }, ids)
	end)

	-- FUM-44: a look never follows the theme's border default.
	it("sets the border style of every look explicitly, FramesUI for Default and Healer", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local borders = {}
		for _, preset in ipairs(ob.Presets.list) do
			borders[preset.id] = ob.Presets.Compose(preset, preset.density).theme.borderTexture
		end
		assert.same({ default = "FramesUI", classic = "Blizzard Dialog Gold", healer = "FramesUI",
			minimal = "UnitFrames Pixel", square = "UnitFrames Pixel", micro = "UnitFrames Pixel" }, borders)
	end)

	it("composes every look, density, tweak, size and extra into a style that imports without dropping anything", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local function Check(label)
			local apply, dropped = ns.Profiles:Prepare("style", pending:Style())
			assert.is_not_nil(apply, label)
			assert.same({}, dropped, label)
		end
		for _, preset in ipairs(ob.Presets.list) do
			pending:Reset()
			pending:SelectPreset(preset.id)
			Check(preset.id)
			for _, tweak in ipairs(ob.Presets.tweaks) do
				for _, choice in ipairs(ob.Presets.Choices(tweak)) do
					pending:SetTweak(tweak.key, choice[1])
					Check(preset.id .. " " .. tweak.key .. "=" .. tostring(choice[1]))
					if not pending:IncompatibleReason(tweak.key) then
						assert.equals(choice[1], pending:GetTweak(tweak.key), preset.id .. " " .. tweak.key)
					end
				end
			end
			for _, extra in ipairs(ob.Presets.extras) do
				for _, enabled in ipairs({ true, false }) do
					pending:SetExtra(extra.key, enabled)
					Check(preset.id .. " " .. extra.key)
					if ob.Presets.Available(extra, pending) then assert.equals(enabled, pending:GetExtra(extra.key)) end
				end
			end
		end
	end)

	it("gives Square, Minimal and Micro their own compact layouts", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local function Player(id)
			pending:Reset()
			pending:SelectPreset(id)
			return pending:Resolved().units.player
		end
		local default, healer = Player("default"), Player("healer")
		assert.is_true(healer.health.height > default.health.height, "Healer has the larger health")
		assert.equals("append", healer.health.bar.segments.absorb.placement)
		local square = Player("square")
		assert.same({ 50, 44, 3 }, { square.width, square.health.height, square.power.height }, "health fills the square")
		assert.equals("centred", square.health.textLayout)
		assert.same({ "name", "health:percent" }, { square.health.left.format, square.health.belowLeft.format })
		assert.equals("class", square.health.colorMode)
		local minimal = Player("minimal")
		assert.same({ 220, 20, 4 }, { minimal.width, minimal.health.height, minimal.power.height })
		assert.same({ "name", "health:percent" }, { minimal.health.left.format, minimal.health.right.format })
		local micro = Player("micro")
		assert.same({ 150, 14 }, { micro.width, micro.health.height })
		assert.is_false(micro.power.enabled, "power is optional")
		for _, look in ipairs({ square, minimal, micro }) do
			assert.is_false(look.portrait.enabled)
			assert.is_false(look.experience.enabled)
		end
		pending:SetTweak("density", "detailed")
		assert.is_true(pending:Resolved().units.player.power.enabled, "Detailed adds Micro's power strip")
		local small = pending:Resolved().units.targettarget
		assert.is_true(small.width < micro.width, "secondary frames have sizes of their own")
	end)

	it("keeps aura icon borders thin on pixel looks so small icons stay visible", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local function AuraBorder()
			local border = pending:Resolved().units.player.auras.border
			return { border.size, border.padding }
		end
		pending:Reset()
		for _, id in ipairs({ "square", "minimal", "micro" }) do
			pending:SelectPreset(id)
			assert.same({ 1, 1 }, AuraBorder(), id .. " draws a one-pixel icon frame")
		end
		pending:SetTweak("border", "tooltip")
		assert.same({ 8, 2 }, AuraBorder(), "art borders bring the default icon frame back")
		pending:SelectPreset("default")
		pending:SetTweak("border", "pixel")
		assert.same({ 1, 1 }, AuraBorder(), "the Pixel border tweak thins it too")
	end)

	it("writes the densities' texts on the main frames", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		pending:Reset()
		pending:SelectPreset("minimal")
		assert.equals("essential", pending:GetTweak("density"))
		pending:SetTweak("density", "balanced")
		local health = pending:Resolved().units.target.health
		assert.same({ "level:name", "health:current:percent" }, { health.left.format, health.right.format })
		pending:SelectPreset("default")
		pending:SetTweak("density", "essential")
		local units = pending:Resolved().units
		assert.is_false(units.player.health.belowLeft.enabled)
		assert.is_false(units.focus.power.right.enabled)
	end)

	it("scales sizes and text once from the look, however often looks change", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		pending:Reset()
		pending:SelectPreset("healer")
		local normal = pending:Resolved()
		pending:SetTweak("size", "large")
		pending:SetTweak("textSize", "large")
		for _, id in ipairs({ "minimal", "micro", "healer", "square", "healer" }) do pending:SelectPreset(id) end
		local large = pending:Resolved()
		assert.equals(math.floor(normal.units.player.width * 1.2 + 0.5), large.units.player.width)
		assert.equals(math.floor(normal.units.player.health.height * 1.2 + 0.5), large.units.player.health.height)
		assert.equals(math.floor(normal.theme.fontSize * 1.25 + 0.5), large.theme.fontSize)
		assert.equals(math.floor(normal.units.player.health.left.size * 1.25 + 0.5), large.units.player.health.left.size)
		pending:SetTweak("size", "compact")
		pending:SelectPreset("micro")
		local schema = ns.Units:GetSchema("pet")
		local floor = ns.Schema.Find(schema, "width").min
		assert.is_true(pending:Resolved().units.pet.width >= floor, "never below the schema's limits")
	end)

	it("keeps compatible choices across looks and brings back the ones a look ignored", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		pending:Reset()
		pending:SetTweak("portrait", "2D")
		pending:SetTweak("healthColor", "gradient")
		pending:SelectPreset("square")
		assert.equals("gradient", pending:GetTweak("healthColor"))
		assert.equals("off", pending:GetTweak("portrait"))
		local incompatible = pending:Incompatible()
		assert.equals(1, #incompatible)
		assert.equals("portrait", incompatible[1].key)
		assert.is_not_nil(incompatible[1].reason)
		pending:SelectPreset("classic")
		assert.equals("2D", pending:GetTweak("portrait"))
		assert.same({}, pending:Incompatible())

		pending:ResetToPreset()
		assert.is_false(pending:IsCustomised())
		assert.equals("theme", pending:GetTweak("healthColor"), "back to Classic as shipped")
		local shipped = ob.Pending.Resolve(ob.Pending.PresetStyle(ob.Presets.byId.classic))
		assert.equals(shipped.units.player.width, pending:Resolved().units.player.width)
	end)
end)

describe("Getting started Square #onboarding", function()
	-- Every unit of the pending style, built as the previews and live frames build it.
	local function Frames(ob, each)
		local parent = CreateFrame("Frame", nil, UIParent)
		for _, unit in ipairs(UnitFrames.Units.order) do
			local preview = ob.Preview:New(parent, { { unit = unit, point = { "CENTER" } } }, { sample = "combat" })
			preview:Show(ob.Pending:Style(), ob.Pending:Resolved().theme)
			each(unit, preview.frames[1])
			preview:Release()
		end
	end

	it("measures every frame as tall as it is wide, border and power included, at every size and density", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		for _, size in ipairs({ "compact", "normal", "large" }) do
			for _, density in ipairs({ "essential", "balanced", "detailed" }) do
				pending:Reset()
				pending:SelectPreset("square")
				pending:SetTweak("size", size)
				pending:SetTweak("density", density)
				for _, key in ipairs({ "playerCast", "targetCast", "focusCast", "playerXP" }) do pending:SetExtra(key, true) end
				Frames(ob, function(unit, uf)
					local label = ("%s %s %s"):format(size, density, unit)
					local frame = uf:GetFrame()
					assert.equals(frame:GetWidth(), frame:GetHeight(), label)
					assert.is_true(uf.resolved.health.enabled and uf.resolved.power.enabled, label .. " has health and power")
					local limit = ns.Schema.Find(ns.Units:GetSchema(unit), "health.height").max
					assert.is_true(uf.resolved.health.height <= limit, label .. " stays inside the schema")
				end)
			end
		end
	end)

	it("keeps castbars and auras below the square, and squares the gallery card too", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		ob.Pending:Reset()
		ob.Pending:SelectPreset("square")
		ob.Pending:SetExtra("targetCast", true)
		Frames(ob, function(unit, uf)
			if unit ~= "target" then return end
			assert.equals("below", uf.layout.castbarPlacement)
			assert.is_true(uf:GetPart("castbar"):IsEnabled())
			assert.equals(uf:GetFrame():GetWidth(), uf:GetFrame():GetHeight())
			assert.is_true(uf:GetPart("auras").bottomClearance > 0, "auras sit under the castbar")
		end)
		onboarding:Open()
		local card = ob.Steps.Look.gallery:GetControl("square")
		local layout = card.preview.frames[1].layout
		assert.equals(layout.width, layout.height)
		assert.equals(50, layout.width)
		assert.equals(1, card.previewHolder:GetScale(), "the fitted card keeps Square at true size")
	end)

	it("halves the frames at normal size and leaves the other looks' sizes alone", function()
		local _, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local function Widths(size)
			pending:Reset()
			pending:SelectPreset("square")
			pending:SetTweak("size", size)
			local units = pending:Resolved().units
			return { units.player.width, units.target.width, units.focus.width, units.pet.width }
		end
		assert.same({ 50, 50, 45, 38 }, Widths("normal"))
		assert.same({ 43, 43, 38, 32 }, Widths("compact"), "under the old minimum width of 60")
		assert.same({ 60, 60, 54, 46 }, Widths("large"))
		pending:Reset()
		pending:SelectPreset("healer")
		assert.equals(260, pending:Resolved().units.player.width)
	end)

	it("counts the sample aura rows under the castbar from settings", function()
		local _, _, ob = Helpers.LoadOnboarding()
		ob.Pending:Reset()
		ob.Pending:SelectPreset("square")
		ob.Pending:SetExtra("targetCast", true)
		Frames(ob, function(unit, uf)
			if unit ~= "target" then return end
			-- Combat: one buff and four debuffs, three 15-wide icons to a 50-wide row.
			local auras = uf:GetPart("auras")
			assert.equals(1, #auras.previewContainers.buffs.ufElements)
			assert.equals(4, #auras.previewContainers.debuffs.ufElements)
			local under = auras.resolved.buffs.gap + uf.resolved.castbar.height + uf.CASTBAR_GAP
			assert.equals(under + 15 + 2 + 15, auras:SampleDepth("bottom"))
			assert.equals(0, auras:SampleDepth("top"))
			assert.same({ 0, under + 32 }, { uf:SampleOverhang() })
		end)
	end)

	it("shows a health row on every companion frame a look sizes", function()
		local _, _, ob = Helpers.LoadOnboarding()
		for _, id in ipairs({ "healer", "minimal", "square", "micro" }) do
			ob.Pending:Reset()
			ob.Pending:SelectPreset(id)
			assert.is_true(ob.Pending:Resolved().units.pet.health.enabled, id)
		end
	end)
end)

describe("Getting started applying #onboarding", function()
	it("saves the look as a new profile, switched to, keeping frame positions", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local before = ns.Profiles:GetCurrent()
		ns.Config:SetPositions({ Default = { player = { "CENTER", 10, 20 } } })
		local positions = ns.Config:GetPositions()
		pending:Reset()
		pending:SelectPreset("minimal")
		pending:SetExtra("targetCast", true)
		local ok, profile = pending:Apply()
		assert.is_true(ok)
		assert.equals("Minimal look", profile)
		assert.equals("Minimal look", ns.Profiles:GetCurrent())
		assert.same(positions.Default, ns.Config:GetPositions().Default)
		assert.equals("UnitFrames Pixel", ns.Config:GetTheme().borderTexture)
		assert.is_false(ns.Config:UnitStore("player"):Resolved().portrait.enabled)
		assert.is_true(ns.Config:UnitStore("target"):Resolved().castbar.enabled)
		assert.is_true(ns.FirstRun:IsDone())
		ns.Profiles:Switch(before)
		assert.equals("FramesUI", ns.Config:GetTheme().borderTexture)
	end)

	it("numbers further profiles of the same look", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local names = {}
		for index = 1, 3 do
			pending:Reset()
			pending:SelectPreset("classic")
			local _, profile = pending:Apply()
			names[index] = profile
		end
		assert.same({ "Classic look", "Classic look 2", "Classic look 3" }, names)
		ns.Profiles:Switch("Classic look 2")
		pending:Reset()
		pending:SelectPreset("classic")
		assert.equals("Classic look 4", pending:ProfileName())
	end)

	it("replaces the active profile's style when no new profile is wanted", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local current, count = ns.Profiles:GetCurrent(), #ns.Profiles:List()
		pending:Reset()
		pending:SelectPreset("classic")
		pending:SetNewProfile(false)
		local ok, profile = pending:Apply()
		assert.is_true(ok)
		assert.equals(current, profile)
		assert.equals(count, #ns.Profiles:List())
		assert.equals("Friz Quadrata TT", ns.Config:GetTheme().font)
	end)

	it("writes nothing when the style does not validate", function()
		local ns, _, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local count, exported = #ns.Profiles:List(), ns.Profiles:Export("style")
		pending:Reset()
		pending.style = "damaged"
		local ok, reason = pending:Apply()
		assert.is_false(ok)
		assert.is_not_nil(reason)
		assert.equals(count, #ns.Profiles:List())
		assert.equals(exported, ns.Profiles:Export("style"))
		assert.is_false(ns.FirstRun:IsDone())
	end)

	it("writes nothing in combat, where restyling the unit frames is protected", function()
		local ns, onboarding, ob = Helpers.LoadOnboarding()
		local count, exported = #ns.Profiles:List(), ns.Profiles:Export("style")
		onboarding:Open()
		ob.Pending:SelectPreset("square")
		Mock.inCombat = true
		onboarding:Next()
		assert.equals(1, onboarding.index)
		assert.is_not_nil(onboarding.shell.note:GetText():find("combat", 1, true))
		assert.equals(count, #ns.Profiles:List())
		assert.equals(exported, ns.Profiles:Export("style"))
		Mock.inCombat = false
	end)

	it("applies the previewed style on both paths", function()
		local function Saved(ns)
			local units = {}
			for _, unit in ipairs(ns.Units.order) do units[unit] = ns.Config:UnitStore(unit):Resolved() end
			return units
		end
		for _, customise in ipairs({ false, true }) do
			local ns, onboarding, ob = Helpers.LoadOnboarding()
			local pending = ob.Pending
			onboarding:Open()
			pending:SelectPreset("square")
			if customise then
				onboarding:Alt()
				assert.equals(2, onboarding.index)
				pending:SetTweak("textSize", "large")
				pending:SetTweak("size", "compact")
				onboarding:Next()
				assert.equals(3, onboarding.index)
			end
			local previewed = pending:Resolved()
			local theme = previewed.theme
			onboarding:Next()
			assert.equals(4, onboarding.index)
			local saved = Saved(ns)
			for _, unit in ipairs(ns.Units.order) do
				for _, path in ipairs({ "width", "health.height", "power.height", "health.left.size", "health.left.format" }) do
					assert.equals(ns.Util.GetPath(previewed.units[unit], path), ns.Util.GetPath(saved[unit], path), unit .. " " .. path)
				end
			end
			assert.equals(theme.fontSize, ns.Config:GetTheme().fontSize)
			assert.equals("Square look", ns.Profiles:GetCurrent())
		end
	end)
end)

describe("Getting started previews #onboarding", function()
	it("never changes the saved style or the live theme while browsing", function()
		local ns, onboarding, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		local theme, revision, exported = ns.Config:GetTheme(), ns.Config.themeRevision, ns.Profiles:Export("style")
		onboarding:Open()
		for _, id in ipairs({ "minimal", "classic", "healer", "square", "micro" }) do pending:SelectPreset(id) end
		onboarding:Alt()
		pending:SetTweak("border", "gold")
		pending:SetTweak("textSize", "large")
		onboarding:OnUpdate(0.5)
		onboarding:Next()
		pending:SetExtra("swing", true)
		assert.equals(theme, ns.Config:GetTheme())
		assert.equals(revision, ns.Config.themeRevision)
		assert.equals(exported, ns.Profiles:Export("style"))
	end)

	it("renders a preview with its own theme, and restores the live one even after an error", function()
		local ns = Helpers.LoadOnboarding()
		local preview = { borderTexture = "Blizzard Dialog Gold" }
		local seen
		ns.Config:WithTheme(preview, function() seen = ns.Config:GetTheme() end)
		assert.equals(preview, seen)
		assert.has_error(function() ns.Config:WithTheme(preview, function() error("boom") end) end)
		assert.equals("FramesUI", ns.Config:GetTheme().borderTexture)
		assert.is_nil(ns.Config.previewTheme)
	end)

	it("shows every look in a three-column gallery and picks one from its card", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		local look = ob.Steps.Look
		local cards = look.gallery:GetControls()
		assert.equals(#ob.Presets.list, #cards)
		local _, _, _, x2, y2 = cards[2]:GetFrame():GetPoint(1)
		local _, _, _, x4, y4 = cards[4]:GetFrame():GetPoint(1)
		assert.is_true(x2 > 0 and y2 == 0, "second card beside the first")
		assert.is_true(x4 == 0 and y4 < 0, "fourth card starts the second row")
		for index, card in ipairs(cards) do
			local preset = ob.Presets.list[index]
			local width = ob.Pending.Resolve(ob.Pending.PresetStyle(preset)).units.player.width
			assert.equals(width, card.preview.frames[1].resolved.width, preset.id)
		end
		cards[5]:GetFrame():RunScript("OnClick", "LeftButton")
		assert.equals("square", ob.Pending.preset.id)
		assert.is_true(look.gallery:IsSelected("square"))
		assert.equals(50, look.preview.frames[1].resolved.width, "the stage follows")
		assert.is_not_nil(onboarding.shell.note:GetText():find("Square look", 1, true), "says what the action does")
	end)

	it("fits each card's preview to its card, and shows them at true size on request", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		local look = ob.Steps.Look
		for _, card in ipairs(look.gallery:GetControls()) do
			local content, layout = card:GetContent(), card.preview.frames[1].layout
			local scale = card.previewHolder:GetScale()
			local width, height = layout.width * scale, layout.height * scale
			local id = card.preset.id
			local max = card.preset.maxCardScale or look.MAX_SCALE
			assert.is_true(scale > 0.55, id .. " is larger than the old fixed scale")
			assert.is_true(width <= content:GetWidth() + 0.01 and height <= content:GetHeight() + 0.01, id .. " fits")
			assert.is_true(scale == max or width > content:GetWidth() - 0.01 or height > content:GetHeight() - 0.01,
				id .. " fills the card one way")
		end
		Helpers.PickSegment(look.cardSize, "true")
		assert.equals("true", ob.cardSize)
		for _, card in ipairs(look.gallery:GetControls()) do assert.equals(1, card.previewHolder:GetScale(), card.preset.id) end
		onboarding:Alt()
		onboarding:Back()
		assert.equals("true", look.cardSize:GetValue(), "the choice stays")
		assert.equals(1, look.gallery:GetControl("micro").previewHolder:GetScale())
	end)

	it("keeps every look's frames, castbars and aura rows inside the stage in every sample state", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		local look, Preview = ob.Steps.Look, ob.Preview
		local fit = look.preview.opts.fit
		for _, preset in ipairs(ob.Presets.list) do
			for _, size in ipairs({ "normal", "large" }) do
				ob.Pending:Reset()
				ob.Pending:SelectPreset(preset.id)
				ob.Pending:SetTweak("size", size)
				for _, key in ipairs({ "playerCast", "targetCast" }) do ob.Pending:SetExtra(key, true) end
				look:Refresh()
				local preview = look.preview
				local scale = preview.holder:GetScale()
				assert.is_true(scale <= 1, preset.id)
				for _, sample in ipairs(Preview.SAMPLES) do
					preview:SetSample(sample[1])
					for _, frame in ipairs(preview.frames) do
						local label = ("%s %s %s %s"):format(preset.id, size, sample[1], frame.unit or "")
						local _, _, _, _, y = frame:GetFrame():GetPoint(1)
						local above, below = frame:SampleOverhang()
						local top = (-y - above - Preview.DECORATION_ROOM) * scale
						local bottom = (-y + frame.layout.height + below) * scale
						assert.is_true(top >= fit.top - 0.01, label .. " clears the note")
						assert.is_true(bottom <= fit.height - fit.bottom + 0.01, label .. " clears the gallery")
					end
				end
			end
		end
	end)

	it("switches the stages between idle, combat and healing samples", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		local look = ob.Steps.Look
		Helpers.PickSegment(look.switch, "healing")
		assert.equals("healing", ob.sample)
		assert.equals("healing", look.preview.sample)
		onboarding:Alt()
		assert.equals("healing", ob.Steps.Tweaks.preview.sample, "the next stage keeps the state")
	end)

	it("releases every preview frame when the guide closes", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		local steps = ob.Steps
		onboarding:Open()
		assert.equals(2, #steps.Look.preview.frames)
		onboarding:Alt()
		assert.equals(0, #steps.Look.preview.frames)
		assert.equals(2, #steps.Tweaks.preview.frames)
		onboarding:Next()
		assert.equals(3, #steps.Extras.preview.frames)
		onboarding:Close()
		assert.equals(0, #steps.Extras.preview.frames)
		for _, card in ipairs(steps.Look.gallery:GetControls()) do assert.equals(0, #card.preview.frames) end
	end)
end)

describe("Getting started customise #onboarding", function()
	it("explains a choice the look ignores in place of its buttons, and resets to the look", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		onboarding:Open()
		onboarding:Alt()
		local tweaks = ob.Steps.Tweaks
		local portrait
		for _, row in ipairs(tweaks.rows) do
			if row.tweak.key == "portrait" then portrait = row end
		end
		Helpers.PickSegment(portrait.group, "2D")
		assert.equals("2D", pending.choices.portrait)
		assert.is_true(tweaks.reset:IsEnabled())
		pending:SelectPreset("micro")
		assert.is_true(portrait.note:IsShown())
		assert.is_false(portrait.group:IsShown())
		assert.is_not_nil(portrait.note:GetText():find("Painted", 1, true))
		pending:SelectPreset("default")
		assert.is_false(portrait.note:IsShown())
		assert.equals("2D", portrait.group:GetValue())
		tweaks.reset:GetFrame():RunScript("OnClick", "LeftButton")
		assert.equals("3D", portrait.group:GetValue())
		assert.is_false(tweaks.reset:IsEnabled())
	end)

	it("keeps font, texture and border under More appearance settings", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		onboarding:Alt()
		local tweaks = ob.Steps.Tweaks
		local main = {}
		for index, row in ipairs(tweaks.rows) do main[index] = row.tweak.key end
		assert.same({ "size", "textSize", "healthColor", "portrait", "density" }, main)
		for _, row in ipairs(tweaks.moreRows) do assert.is_false(row.group:IsShown()) end
		tweaks.moreButton:GetFrame():RunScript("OnClick", "LeftButton")
		for _, row in ipairs(tweaks.moreRows) do assert.is_true(row.group:IsShown(), row.tweak.key) end
	end)
end)

describe("Getting started extras #onboarding", function()
	it("switches on, once, what suits the class and level, and keeps it editable", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		As("WARRIOR", 20)
		local pending = ob.Pending
		onboarding:Open()
		pending:SelectPreset("minimal")
		onboarding:Alt()
		onboarding:Next()
		assert.is_true(pending:GetExtra("playerXP"), "levelling")
		assert.is_true(pending:GetExtra("swing"), "melee")
		assert.is_false(pending:GetExtra("playerCast"), "not a caster")
		local extras = ob.Steps.Extras
		assert.is_not_nil(extras.suggestion:GetText():find("Experience", 1, true))
		extras.toggles.swing:GetFrame():RunScript("OnClick")
		assert.is_false(pending:GetExtra("swing"))
		onboarding:Back()
		onboarding:Next()
		assert.is_false(pending:GetExtra("swing"), "a recommendation switched off stays off")
	end)

	it("groups the extras by topic and hides what this class or setup can't use", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		As("WARRIOR", 60)
		onboarding:Open()
		onboarding:Alt()
		onboarding:Next()
		local extras = ob.Steps.Extras
		for _, extra in ipairs(ob.Presets.extras) do
			assert.is_not_nil(extras.headers[extra.group], extra.key)
		end
		assert.is_false(extras.toggles.comboPoints:IsShown())
		assert.is_false(extras.toggles.groupHeals:IsShown(), "no ClickGrid")
		local suggestion = extras.suggestion:GetText()
		assert.is_not_nil(suggestion:find("Swing timer", 1, true))
		assert.is_nil(suggestion:find("Experience", 1, true), "no XP at the level cap")
	end)
end)

describe("Getting started flow #onboarding", function()
	it("applies a look straight from the first step and finishes", function()
		local ns, onboarding = Helpers.LoadOnboarding()
		local before = ns.Profiles:GetCurrent()
		ns.Config:SetPositions({ Default = { player = { "CENTER", 10, 20 } } })
		local positions = ns.Config:GetPositions()
		onboarding:Open()
		local shell = onboarding.shell
		assert.equals("Use this preset", shell.next.text:GetText())
		assert.is_true(shell.alt:IsShown())
		assert.is_false(shell.back:IsShown())
		onboarding:Next()
		assert.equals(4, onboarding.index)
		assert.equals("Finish", shell.next.text:GetText())
		assert.equals("Default look", ns.Profiles:GetCurrent())
		assert.is_true(ns.Profiles:Exists(before))
		assert.same(positions.Default, ns.Config:GetPositions().Default)
		assert.is_false(shell.nodes[2].check:IsShown(), "skipped steps get no tick")
		assert.is_true(shell.nodes[1].check:IsShown())
		onboarding:Jump(1)
		assert.equals(4, onboarding.index)
		onboarding:Next()
		assert.is_false(onboarding:IsShown())
	end)

	it("walks Customise and Extras and applies from the third step", function()
		local ns, onboarding = Helpers.LoadOnboarding()
		onboarding:Open()
		onboarding:Alt()
		assert.equals(2, onboarding.index)
		assert.is_true(onboarding.shell.back:IsShown())
		onboarding:Next()
		assert.equals(3, onboarding.index)
		assert.equals("Apply and finish", onboarding.shell.next.text:GetText())
		onboarding:Next()
		assert.equals(4, onboarding.index)
		assert.equals("Default look", ns.Profiles:GetCurrent())
	end)

	it("commits nothing on Back, Skip, Escape or the close button", function()
		local ns, onboarding, ob = Helpers.LoadOnboarding()
		local count, exported = #ns.Profiles:List(), ns.Profiles:Export("style")
		onboarding:Open()
		ob.Pending:SelectPreset("micro")
		onboarding:Alt()
		ob.Pending:SetTweak("textSize", "large")
		onboarding:Back()
		assert.equals(1, onboarding.index)
		onboarding.shell.frame:Hide()
		assert.is_true(ns.FirstRun:IsDone())
		assert.equals(count, #ns.Profiles:List())
		assert.equals(exported, ns.Profiles:Export("style"))
		onboarding:Open()
		assert.equals("default", ob.Pending.preset.id, "a new visit starts afresh")
		assert.is_false(ob.Pending:IsCustomised())
	end)

	it("hides in combat with the choices kept and comes back afterwards", function()
		local ns, onboarding, ob = Helpers.LoadOnboarding()
		local pending = ob.Pending
		onboarding:Open()
		pending:SelectPreset("square")
		onboarding:Alt()
		pending:SetTweak("font", "Morpheus")
		pending:SetTweak("size", "large")
		Mock.inCombat = true
		Mock.FireEvent("PLAYER_REGEN_DISABLED")
		assert.is_false(onboarding:IsShown())
		assert.is_false(ns.FirstRun:IsDone())
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(onboarding:IsShown())
		assert.equals(2, onboarding.index)
		assert.equals("square", pending.preset.id)
		assert.equals("Morpheus", pending:GetTweak("font"))
		assert.equals("large", pending:GetTweak("size"))
	end)
end)

describe("Getting started window #onboarding", function()
	local FUI = function() return LibStub("FramesUI-1.0") end

	local function Is(widget, class)
		return getmetatable(widget) == FUI().Widgets[class]
	end

	it("draws every page's controls with FramesUI", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		onboarding:Alt()
		onboarding:Next()
		onboarding:Next()
		local shell, steps = onboarding.shell, ob.Steps
		assert.is_nil(ob.Widgets, "the old chips and cards are gone")
		for _, button in ipairs({ shell.back, shell.next, shell.alt, shell.skip, steps.Tweaks.moreButton, steps.Tweaks.reset,
			steps.Ready.editMode }) do
			assert.is_true(Is(button, "Button"))
			assert.equals(ob.UI, button.context)
		end
		assert.is_true(Is(shell.panel, "Modal"))
		for _, switch in ipairs({ steps.Look.switch, steps.Look.cardSize, steps.Tweaks.switch, steps.Extras.switch }) do
			assert.is_true(Is(switch, "SegmentButton"))
		end
		for _, row in ipairs(steps.Tweaks.rows) do assert.is_true(Is(row.group, "SegmentButton"), row.tweak.key) end
		for key, toggle in pairs(steps.Extras.toggles) do assert.is_true(Is(toggle, "Toggle"), key) end
		assert.is_true(Is(steps.Extras.newProfile, "Toggle"))
		for _, card in ipairs(steps.Ready.cards) do assert.is_true(Is(card, "Button")) end
	end)

	it("dims the screen with the Modal scrim, which closes with the window", function()
		local _, onboarding = Helpers.LoadOnboarding()
		onboarding:Open()
		local shell = onboarding.shell
		assert.is_true(shell.panel.scrim:IsShown())
		assert.equals("FULLSCREEN_DIALOG", shell.panel.scrim:GetFrameStrata())
		assert.equals("FULLSCREEN_DIALOG", shell.window:GetFrameStrata())
		assert.is_true(shell.window:GetFrameLevel() > shell.panel.scrim:GetFrameLevel())
		-- Combat hides the window at once; the scrim goes with it.
		shell.frame:Hide()
		assert.is_false(shell.panel.scrim:IsShown())
		assert.is_false(onboarding:IsShown())
		onboarding:Open()
		assert.is_true(shell.panel.scrim:IsShown())
		shell.panel:Close()
		assert.is_false(shell.panel.scrim:IsShown())
		assert.is_false(shell.window:IsShown())
	end)

	it("fits every choice's longest label in its segment", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		onboarding:Alt()
		local tweaks = ob.Steps.Tweaks
		tweaks.moreButton:GetFrame():RunScript("OnClick")
		local rows = {}
		for _, row in ipairs(tweaks.rows) do rows[#rows + 1] = row end
		for _, row in ipairs(tweaks.moreRows) do rows[#rows + 1] = row end
		for _, row in ipairs(rows) do
			for _, segment in ipairs(row.group.segments) do
				if segment:IsShown() then
					assert.is_true(FUI().Widget.TextWidth(segment.text) <= segment.width, segment.option.label)
				end
			end
		end
	end)

	it("keeps the footer note between the buttons and shows why an action failed there", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		onboarding:Open()
		local shell = onboarding.shell
		local function Anchors()
			local found = {}
			for index = 1, shell.note:GetFrame():GetNumPoints() do
				local point, relative = shell.note:GetFrame():GetPoint(index)
				found[point] = relative
			end
			return found
		end
		assert.equals(shell.alt:GetFrame(), Anchors().RIGHT, "ends before Customise")
		onboarding:Alt()
		local anchors = Anchors()
		assert.equals(shell.back:GetFrame(), anchors.LEFT, "starts after Back")
		assert.equals(shell.next:GetFrame(), anchors.RIGHT, "ends before the primary action")
		onboarding:Back()
		Mock.inCombat = true
		onboarding:Next()
		assert.equals("You can't change your frames in combat.", shell.note:GetText())
		Mock.inCombat = false
		ob.Pending:SelectPreset("square")
		assert.is_not_nil(shell.note:GetText():find("Square look", 1, true), "the note comes back with the next change")
	end)
end)

describe("Getting started first run #onboarding", function()
	it("opens once after the first login of a fresh install", function()
		local ns, onboarding = Helpers.LoadOnboarding()
		Mock.FireEvent("PLAYER_ENTERING_WORLD", true, false)
		assert.is_false(onboarding:IsShown())
		Mock.RunTimers()
		assert.is_true(onboarding:IsShown())
		onboarding:Close()
		Mock.FireEvent("PLAYER_ENTERING_WORLD", true, false)
		Mock.RunTimers()
		assert.is_false(onboarding:IsShown())
		assert.is_true(ns.FirstRun:IsDone())
	end)

	it("waits for combat to end before opening", function()
		local _, onboarding = Helpers.LoadOnboarding()
		Mock.FireEvent("PLAYER_ENTERING_WORLD", true, false)
		Mock.inCombat = true
		Mock.RunTimers()
		assert.is_false(onboarding:IsShown())
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(onboarding:IsShown())
	end)

	it("leaves existing installs alone with a one-line hint", function()
		local ns, onboarding = Helpers.LoadOnboarding({})
		Mock.FireEvent("PLAYER_ENTERING_WORLD", true, false)
		Mock.RunTimers()
		assert.is_false(onboarding:IsShown())
		assert.is_true(ns.FirstRun:IsDone())
		assert.is_not_nil(Messages():find("/uf welcome", 1, true))
	end)

	it("stays silent at login and hints on request when the addon is turned off", function()
		local ns = Helpers.LoadAddon(true, true)
		C_AddOns.LoadAddOn = function() return false, "DISABLED" end
		assert.is_false(ns:OpenOnboarding(true))
		assert.is_nil(Messages():find("turned off", 1, true))
		assert.is_false(ns:OpenOnboarding())
		assert.is_not_nil(Messages():find("turned off", 1, true))
	end)

	it("opens on the core's FramesUI, without the Workbench or ClickGrid", function()
		local _, onboarding = Helpers.LoadOnboarding()
		assert.is_nil(UnitFrames.Workbench)
		assert.is_nil(UnitFrames.ClickGrid)
		local file = assert(io.open("UnitFrames/Libs/FramesUI/Core/Init.lua"))
		local pinned = tonumber(file:read("*a"):match('"FramesUI%-1%.0", (%d+)'))
		file:close()
		assert.equals(pinned, LibStub("FramesUI-1.0").MINOR)
		onboarding:Open()
		assert.is_true(onboarding:IsShown())
	end)
end)

describe("Getting started hand-off #onboarding", function()
	it("offers Move my frames on the last step only when the client allows it", function()
		local _, onboarding, ob = Helpers.LoadOnboarding()
		local shown = {}
		_G.ShowUIPanel = function(frame) shown[#shown + 1] = frame end
		_G.EditModeManagerFrame = { CanEnterEditMode = function() return true end }
		onboarding:Open()
		onboarding:Next()
		local button = ob.Steps.Ready.editMode
		assert.is_true(button:IsShown())
		button:GetFrame():RunScript("OnClick")
		assert.is_false(onboarding:IsShown())
		assert.same({ EditModeManagerFrame }, shown)
		_G.ShowUIPanel, _G.EditModeManagerFrame = nil, nil
	end)

	it("opens the Workbench at the settings page holding a path", function()
		local ns, wb = Helpers.LoadWorkbench()
		C_AddOns.LoadAddOn = function() return true end
		ns:OpenWorkbench("unit.player", "auras")
		local expected
		for _, record in ipairs(wb.pageModel.records) do
			if record.path == "auras.enabled" then expected = record.pageId end
		end
		assert.is_not_nil(expected)
		assert.equals("unit.player", wb.entry.id)
		assert.equals(expected, wb.state.section)
	end)
end)
