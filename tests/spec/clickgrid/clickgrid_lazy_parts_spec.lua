local Helpers = require("helpers")
local Mock = Helpers.Mock

-- UNIT-116: a group cell creates a part or text the first time it is on.
describe("ClickGrid cell parts on first use", function()
	local UF, CG
	before_each(function() UF, CG = Helpers.LoadClickGrid() end)

	local KINDS = { "member", "target", "pet" }
	local OFF_PARTS = { "portrait", "castbar", "auraBar" }

	local function Cell() return CG.headers.party:GetAttribute("child1") end
	local function Member() return Cell().Member end

	local function Build(definition, config)
		return UF.Units:CreateFromDefinition(definition, UIParent, config)
	end

	local function CountObjects(build)
		local before = #Mock.objects
		build()
		return #Mock.objects - before
	end

	-- Exactly the parts and texts that are on, or were once.
	local function AssertPresence(uf, label)
		for _, part in ipairs(UF.Components.UnitFrame.PARTS) do
			local offered = uf.spec[part.key] ~= nil
			local on = offered and uf.resolved[part.key].enabled
			assert.equals(on or false, uf:GetPart(part.key) ~= nil, label .. " " .. part.key)
		end
		for key, row, cfg in uf:Rows() do
			local fontStrings, texts = 0, 0
			for _, object in ipairs(Mock.objects) do
				if object.__type == "FontString" and object:GetParent() == row:GetBar():GetTextParent() then
					fontStrings = fontStrings + 1
				end
			end
			for _, slot in ipairs(UF.Components.TextBar.SLOTS) do
				local on = cfg.enabled and cfg[slot.key].enabled
				assert.equals(on, row:GetText(slot.key) ~= nil, label .. " " .. key .. "." .. slot.key)
				if on then texts = texts + 1 end
			end
			assert.equals(texts, fontStrings, label .. " " .. key .. " font strings")
		end
	end

	it("creates only the parts and texts a default bar shows", function()
		for _, kind in ipairs(KINDS) do
			AssertPresence(Build(CG.definitions[kind], CG.Config:GetStyle(kind)), kind)
		end
		AssertPresence(Member().uf, "live member")
		AssertPresence(Cell().Target.uf, "live target")
		for _, key in ipairs(OFF_PARTS) do assert.is_nil(Member().uf:GetPart(key), key) end
	end)

	it("creates no frame or texture for a part that is off", function()
		local style = CG.Config:GetStyle("member")
		-- A bar that does not even offer the parts costs the same.
		local bare = UF.Units:Derive(CG.definitions.member)
		bare.portrait, bare.castbar = nil, nil
		local eager = UF.Units:Derive(CG.definitions.member)
		eager.lazyParts = nil
		-- The first of each warms schemas and shared drivers.
		for _, def in ipairs({ CG.definitions.member, bare, eager }) do Build(def, style) end
		local default = CountObjects(function() Build(CG.definitions.member, style) end)
		assert.equals(CountObjects(function() Build(bare, style) end), default)
		assert.is_true(default < CountObjects(function() Build(eager, style) end))
		for _, key in ipairs(OFF_PARTS) do
			local on = CountObjects(function() Build(CG.definitions.member, { [key] = { enabled = true } }) end)
			assert.is_true(on > default, key)
		end
	end)

	it("applies each late component once per pass", function()
		local counts = {}
		for _, class in pairs(UF.Components) do
			local apply = rawget(class, "Apply") or UF.Component.Apply
			class.Apply = function(self, ...)
				counts[self] = (counts[self] or 0) + 1
				return apply(self, ...)
			end
		end
		local uf = Build(CG.definitions.member, { castbar = { enabled = true }, health = { center = { enabled = true } } })
		local function Check(component)
			assert.is_not_nil(component.resolved, component.className)
			assert.equals(1, counts[component], component.className)
			for _, child in ipairs(component.children) do Check(child) end
		end
		Check(uf:GetPart("castbar"))
		Check(uf:GetRow("health"):GetText("center"))
	end)

	it("shows a part at once when it is switched on and reuses it afterwards", function()
		local frame = Member()
		local elements = { portrait = "Portrait", castbar = "UF_Castbar", auraBar = "UF_AuraBar" }
		for _, key in ipairs(OFF_PARTS) do
			CG.Config:SetStyle("member", key .. ".enabled", true)
			local part = frame.uf:GetPart(key)
			assert.is_not_nil(part, key)
			assert.is_true(part:IsEnabled(), key)
			assert.is_true(part.deferInCombat, key)
			assert.is_true(frame:IsElementEnabled(elements[key]), key)
			CG.Config:SetStyle("member", key .. ".enabled", false)
			assert.is_false(part:IsEnabled(), key)
			assert.is_false(frame:IsElementEnabled(elements[key]), key)
			CG.Config:SetStyle("member", key .. ".enabled", true)
			assert.equals(part, frame.uf:GetPart(key))
			assert.is_true(part:IsEnabled(), key)
		end
		-- Late parts still iterate in declaration order.
		local index = 0
		for key in frame.uf:Parts() do
			local position
			for i, part in ipairs(UF.Components.UnitFrame.PARTS) do if part.key == key then position = i end end
			assert.is_true(position > index, key)
			index = position
		end
	end)

	it("shows a text at once when it is switched on, laid out and tagged", function()
		local frame = Member()
		local row = frame.uf:GetRow("health")
		assert.is_nil(row:GetText("center"))
		CG.Config:SetStyle("member", "health.center", { enabled = true, format = "health:percent" })
		local text = row:GetText("center")
		assert.is_not_nil(text)
		assert.equals(row.textWidth, text.hostWidth)
		assert.equals(row.textHeight, text.hostHeight)
		assert.is_not_nil(frame.tags[text:GetFrame()])
		CG.Config:SetStyle("member", "health.center.enabled", false)
		assert.is_false(text:IsEnabled())
		assert.is_nil(frame.tags[text:GetFrame()])
	end)

	it("creates the texts of a row with the row", function()
		CG.Config:SetStyle("member", "power.enabled", false)
		local uf = Build(CG.definitions.member, CG.Config:GetStyle("member"))
		assert.is_nil(next(uf:GetRow("power").texts))
		uf:Apply({ power = { enabled = true } })
		assert.is_not_nil(uf:GetRow("power"):GetText("right"))
	end)

	it("keeps the unit state look on a text and portrait switched on later", function()
		local uf = Build(CG.definitions.member, {})
		uf:SetUnitState("dead")
		uf:Apply({ portrait = { enabled = true, mode = "2D" }, health = { center = { enabled = true } } })
		assert.is_not_nil(uf:GetRow("health"):GetText("center").tint)
		assert.is_not_nil(uf:GetPart("portrait"))
	end)

	it("waits for the end of combat to create a part or text", function()
		local frame = Member()
		Mock.inCombat = true
		local objects = CountObjects(function()
			CG.Config:SetStyle("member", "castbar.enabled", true)
			CG.Config:SetStyle("member", "health.center.enabled", true)
		end)
		assert.equals(0, objects)
		assert.is_nil(frame.uf:GetPart("castbar"))
		assert.is_nil(frame.uf:GetRow("health"):GetText("center"))
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(frame.uf:GetPart("castbar"):IsEnabled())
		assert.is_true(frame:IsElementEnabled("UF_Castbar"))
		assert.is_true(frame.uf:GetRow("health"):GetText("center"):IsEnabled())
	end)

	it("creates the parts of a switched, copied or reset profile", function()
		local uf, original = Member().uf, UF.Profiles:GetCurrent()
		assert.is_true(UF.Profiles:Create("Everything"))
		for _, key in ipairs(OFF_PARTS) do CG.Config:SetStyle("member", key .. ".enabled", true) end
		assert.is_true(UF.Profiles:Switch(original))
		for _, key in ipairs(OFF_PARTS) do assert.is_false(uf:GetPart(key):IsEnabled(), key) end
		assert.is_true(UF.Profiles:Copy("Everything"))
		for _, key in ipairs(OFF_PARTS) do assert.is_true(uf:GetPart(key):IsEnabled(), key) end
	end)

	it("shows every part in the panel preview, also those switched on while it is open", function()
		local preview = CG.Preview:New(UIParent)
		preview:ShowData({ source = "static", count = 2 })
		local member = preview.cells[1].member
		for _, key in ipairs(OFF_PARTS) do
			assert.is_nil(member:GetPart(key), key)
			CG.Config:SetStyle("member", key .. ".enabled", true)
			assert.is_true(member:GetPart(key):IsEnabled(), key)
		end
		CG.Config:SetStyle("member", "health.center", { enabled = true, format = "health:percent" })
		local shown = member:GetRow("health"):GetText("center"):GetFrame():GetText()
		assert.is_true(shown ~= nil and shown ~= "")
		preview:Release()
	end)

	it("keeps every offered part on the unit frames themselves", function()
		for _, unit in ipairs(UF.Units.order) do
			local uf = UF.Units.frames[unit].uf
			for _, part in ipairs(UF.Components.UnitFrame.PARTS) do
				local offered = uf.spec[part.key] and not (part.omit and part.omit(uf.spec[part.key]))
				if offered then assert.is_not_nil(uf:GetPart(part.key), unit .. " " .. part.key) end
			end
		end
	end)
end)
