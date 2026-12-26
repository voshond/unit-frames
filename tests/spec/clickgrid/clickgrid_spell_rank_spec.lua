local Helpers = require("helpers")
local Mock = Helpers.Mock

-- Renew's first three ranks; rank 3 is learned during some of the specs.
local RANK1, RANK2, RANK3 = 139, 6074, 6075

describe("ClickGrid spell ranks #bindings", function()
	local UF, CG, B, wb, frame

	local function Setup(workbench)
		UF, CG, wb = Helpers.LoadClickGrid(workbench)
		B = CG.Bindings
		frame = CG.headers.party:GetAttribute("child1").Member
		Mock.rankedSpells.Renew = { RANK1, RANK2, RANK3 }
		Mock.unknownSpells[RANK3] = true
	end

	local function Learn(id)
		Mock.unknownSpells[id] = nil
		Mock.FireEvent("SPELLS_CHANGED")
	end

	local function Binding() return CG.Config:GetBindings().button1.none.friendly end

	-- A loadout saved before the rank choice existed.
	local function SaveOld(spell)
		CG.Config:GetBindings().button1 = { none = { friendly = { action = "spell", spell = spell } } }
	end

	before_each(function() Setup() end)

	it("starts a drop with the highest rank, or with a lower rank as it is", function()
		Mock.cursorInfo = { "spell", 1, "spell", RANK2 }
		assert.same({ action = "spell", spell = "6074", rank = "highest" }, B:DecodeCursor())
		Mock.cursorInfo = { "spell", 1, "spell", RANK1 }
		assert.same({ action = "spell", spell = "139", rank = "exact" }, B:DecodeCursor())
		Mock.cursorInfo = { "spell", 1, "spell", 2061 }
		assert.equals("highest", B:DecodeCursor().rank, "a spell without ranks")
	end)

	it("casts the highest rank by name and this rank by ID", function()
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "139", rank = "highest" })
		assert.equals("Renew", frame:GetAttribute("spell-heal1"))
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "139", rank = "exact" })
		assert.equals(RANK1, frame:GetAttribute("spell-heal1"))
	end)

	it("keeps the rank a click casts now when switched to this rank", function()
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "6074", rank = "highest" })
		Learn(RANK3)
		assert.is_true(CG.Config:SetBinding(1, "none", "friendly", "rank", "exact"))
		assert.same({ action = "spell", spell = "6075", rank = "exact" }, Binding())
		assert.equals(RANK3, frame:GetAttribute("spell-heal1"))
		assert.is_true(CG.Config:SetBinding(1, "none", "friendly", "rank", "highest"))
		assert.equals("Renew", frame:GetAttribute("spell-heal1"))
	end)

	it("gives a typed spell the rank choice a drop would get", function()
		CG.Config:SetBinding(1, "none", "friendly", "action", "spell")
		CG.Config:SetBinding(1, "none", "friendly", "spell", "139")
		assert.equals("exact", Binding().rank)
		CG.Config:SetBinding(1, "none", "friendly", "spell", "Renew")
		assert.equals("highest", Binding().rank)
	end)

	it("turns an old binding of the highest known rank into highest rank, once", function()
		SaveOld("6074")
		Mock.FireEvent("SPELLS_CHANGED")
		assert.equals("highest", Binding().rank)
		assert.equals("Renew", frame:GetAttribute("spell-heal1"))
		CG.Config:SetBinding(1, "none", "friendly", "rank", "exact")
		Mock.FireEvent("SPELLS_CHANGED")
		assert.equals("exact", Binding().rank, "a later choice is not migrated again")
		assert.equals(RANK2, frame:GetAttribute("spell-heal1"))
	end)

	it("keeps an old binding of a lower rank on its rank", function()
		SaveOld("139")
		Mock.FireEvent("SPELLS_CHANGED")
		assert.equals("exact", Binding().rank)
		Learn(RANK3)
		assert.same({ action = "spell", spell = "139", rank = "exact" }, Binding())
		assert.equals(RANK1, frame:GetAttribute("spell-heal1"))
	end)

	it("decides an old binding only when its spell is known, and leaves other actions alone", function()
		SaveOld("6075")
		CG.Config:GetBindings().button1.shift = { friendly = { action = "macro", macro = "Heal" } }
		Mock.FireEvent("SPELLS_CHANGED")
		assert.is_nil(Binding().rank)
		assert.is_nil(frame:GetAttribute("type-heal1"))
		Learn(RANK3)
		assert.equals("highest", Binding().rank)
		assert.equals("Renew", frame:GetAttribute("spell-heal1"))
		assert.same({ action = "macro", macro = "Heal" }, CG.Config:GetBindings().button1.shift.friendly)
	end)

	it("decides imported bindings without a rank", function()
		local text = UF.Profiles:Export("clickgrid.bindings")
		local payload = UF.Profiles:Decode(text)
		payload.data.bindings = { button1 = { none = { friendly = { action = "spell", spell = "139" } } } }
		local E = C_EncodingUtil
		assert.is_true(UF.Profiles:Import("!UF1!" .. E.EncodeBase64(E.CompressString(E.SerializeCBOR(payload)))))
		assert.equals("exact", Binding().rank)
	end)

	it("brings a newly learned spell to the buttons, in combat once it ends", function()
		Mock.unknownSpells[RANK1], Mock.unknownSpells[RANK2] = true, true
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "139", rank = "highest" })
		assert.is_nil(frame:GetAttribute("spell-heal1"))
		Mock.inCombat = true
		Learn(RANK1)
		assert.is_nil(frame:GetAttribute("spell-heal1"))
		Mock.inCombat = false
		Mock.FireEvent("PLAYER_REGEN_ENABLED")
		assert.equals("Renew", frame:GetAttribute("spell-heal1"))
	end)

	it("describes the rank a binding casts and follows a learned one", function()
		local highest = { action = "spell", spell = "6074", rank = "highest" }
		local exact = { action = "spell", spell = "139", rank = "exact" }
		assert.equals("R2+", B:Describe(highest).rank)
		assert.equals("Active, highest rank (Rank 2)", B:Describe(highest).status)
		assert.equals("R1", B:Describe(exact).rank)
		assert.equals("Active, always Rank 1", B:Describe(exact).status)
		Learn(RANK3)
		assert.equals("R3+", B:Describe(highest).rank)
		assert.equals("R1", B:Describe(exact).rank)
		local plain = B:Describe({ action = "spell", spell = "2061", rank = "highest" })
		assert.is_nil(plain.rank)
		assert.equals("Active", plain.status)
	end)

	it("shows each line's rank in the grid and updates it for a learned rank", function()
		Setup(true)
		wb:Select("clickgrid.bindings")
		local lines = wb.handle.cells["1:1"].lines
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "6074", rank = "highest" })
		CG.Config:SetAction(1, "none", "hostile", { action = "spell", spell = "139", rank = "exact" })
		assert.equals("R2+", lines.friendly.rank:GetText())
		assert.equals("R1", lines.hostile.rank:GetText())
		Learn(RANK3)
		assert.equals("R3+", lines.friendly.rank:GetText())
		assert.equals("R1", lines.hostile.rank:GetText())
		CG.Config:SetAction(1, "none", "friendly", { action = "target" })
		assert.equals("", lines.friendly.rank:GetText())
	end)

	it("fills in a rank whose text loads late, and redraws for no other spell", function()
		Setup(true)
		Mock.unloadedText[RANK2] = true
		wb:Select("clickgrid.bindings")
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "6074", rank = "highest" })
		local rank = wb.handle.cells["1:1"].lines.friendly.rank
		assert.equals("", rank:GetText())
		local redraws = 0
		UF.Events.RegisterCallback({}, "ClickGridBindingsCompiled", function() redraws = redraws + 1 end)
		Mock.FireEvent("SPELL_TEXT_UPDATE", 99999)
		assert.equals(0, redraws)
		Mock.unloadedText[RANK2] = nil
		Mock.FireEvent("SPELL_TEXT_UPDATE", RANK2)
		Mock.FireEvent("SPELL_TEXT_UPDATE", RANK2)
		assert.equals(1, redraws)
		assert.equals("R2+", rank:GetText())
	end)

	it("edits the rank on the binding's settings page", function()
		Setup(true)
		wb:Select("clickgrid.bindings")
		CG.Config:SetAction(1, "none", "friendly", { action = "spell", spell = "139", rank = "exact" })
		assert.equals("exact", wb.styleTarget.resolved().friendly.drop.rank)
		assert.is_true(wb.styleTarget.set("friendly.rank", "highest"))
		assert.equals("Renew", frame:GetAttribute("spell-heal1"))
		local option = UF.Schema.Find(B.schema, "button1.none.friendly.rank")
		assert.is_true(option.hidden({ action = "macro" }))
		assert.is_false(option.hidden({ action = "spell" }))
	end)
end)
