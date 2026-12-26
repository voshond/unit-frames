local Helpers = require("helpers")
local Mock = Helpers.Mock

describe("Aura row spell lists #spelllists", function()
	local ns, Auras, AuraSpells

	before_each(function()
		ns = Helpers.LoadAddon(true, true)
		Auras, AuraSpells = ns.Components.Auras, ns.AuraSpells
		Mock.spells[139] = { name = "Renew" }
		Mock.spells[17] = { name = "Power Word: Shield" }
		Mock.spells[2050] = { name = "Lesser Heal" }
	end)

	local function Group(fields)
		return ns.Util.Merge({ filter = "HELPFUL", maxDuration = 0, hideSpells = "", showSpells = "" }, fields)
	end

	describe("entries", function()
		it("cover every rank, whichever rank was added", function()
			for _, list in ipairs({ "139", "25315" }) do
				local set = AuraSpells.Expand(list)
				assert.is_true(set[139] and set[6074] and set[25315] and set[425277])
				assert.is_nil(set[774])
			end
		end)

		it("match whole IDs only", function()
			assert.is_nil(AuraSpells.Expand("17")[170])
			assert.same({ [999999999] = true }, AuraSpells.Expand("999999999"))
		end)

		it("resolve names in any case, IDs and several at once", function()
			assert.equals(139, AuraSpells.Resolve(" renew "))
			assert.equals(17, AuraSpells.Resolve("17"))
			assert.equals("139,17", AuraSpells.AddText("", "Renew, power word: shield"))
		end)

		it("give a reason for unknown spells and add nothing", function()
			local list, reason = AuraSpells.AddText("17", "Renew, Bogus")
			assert.is_nil(list)
			assert.is_not_nil(reason:find("Bogus", 1, true))
			assert.is_nil((AuraSpells.Resolve("999999999")))
		end)

		it("add a spell once and remove it by any rank", function()
			assert.equals("139", AuraSpells.Add("139", 25315))
			assert.equals("17", AuraSpells.Remove("139,17", 6074))
		end)

		it("take a dropped spell and refuse anything else", function()
			Mock.cursorInfo = { "spell", 3, "spell", 139 }
			assert.equals(139, AuraSpells.FromCursor())
			Mock.cursorInfo = { "item", 6948, "item:6948" }
			local id, reason = AuraSpells.FromCursor()
			assert.is_nil(id)
			assert.equals("Only spells can be dropped here.", reason)
			Mock.cursorInfo = nil
			assert.is_nil((AuraSpells.FromCursor()))
		end)
	end)

	describe("native filters", function()
		it("gets none from empty lists, so the container adds no events", function()
			assert.is_nil(Auras.CandidateFilters(Group({})))
			local timed = Auras.CandidateFilters(Group({ maxDuration = 30 }))
			assert.same({ maxDuration = 30 }, timed)
		end)

		it("hides and shows by ID sets", function()
			local filters = Auras.CandidateFilters(Group({ hideSpells = "139", showSpells = "17" }))
			assert.is_true(filters.excludeSpellIDs[25315])
			assert.is_true(filters.includeSpellIDs[10901])
			assert.is_nil(filters.includeSpellIDs[139])
		end)

		it("keeps a show list within a catalogue filter", function()
			local filters = Auras.CandidateFilters(Group({ filter = Auras.RAID_BUFFS, showSpells = "1243,139" }))
			assert.is_true(filters.includeSpellIDs[1243])
			assert.is_nil(filters.includeSpellIDs[139])
		end)

		it("reaches the live containers and leaves with the last entry", function()
			local uf = ns.Units:CreateFromDefinition(ns.Units:GetDefinition("target"), UIParent, {})
			local bar = uf:GetPart("auraBar")
			bar:SetUnit("target")
			uf:Apply({ auraBar = { enabled = true, buffs = { hideSpells = "139" } } })
			local group = bar:GetContainer("buffs").__state.groups.buffs
			assert.is_true(group.candidateFilters.excludeSpellIDs[139])
			uf:Apply({ auraBar = { enabled = true } })
			assert.is_nil(group.candidateFilters)
		end)
	end)

	it("previews a hidden spell, a shown spell and empty lists", function()
		local preview = ns.Units:CreateFrame("target", CreateFrame("Frame"))
		local function Shown(buffs)
			preview:Apply({ auras = { buffs = buffs } })
			ns.Units:ShowSample(preview, ns.Units.SAMPLE)
			return preview:GetPart("auras").previewContainers.buffs.ufElements
		end
		local all = #ns.Units.SAMPLE.buffs
		assert.equals(all, #Shown({}))
		assert.equals(all - 1, #Shown({ hideSpells = "139" }))
		local only = Shown({ showSpells = "139" })
		assert.equals(1, #only)
		assert.equals([[Interface\Icons\Spell_Holy_Renew]], only[1].ufIcon:GetTexture())
	end)

	it("travels in profile strings and drops malformed lists", function()
		ns.Config:SetUnitValue("player", "auras.buffs.hideSpells", "139,17")
		ns.Config:SetUnitValue("target", "auras.debuffs.showSpells", "116")
		local text = assert(ns.Profiles:Export())
		ns.Profiles:Reset()
		assert.is_true((ns:ImportProfile(text)))
		assert.equals("139,17", ns.Config:GetUnitConfig("player").auras.buffs.hideSpells)
		assert.equals("116", ns.Config:GetUnitConfig("target").auras.debuffs.showSpells)
		for _, list in ipairs({ "139,", ",139", "1,,2", "Renew", "0", "139; 17" }) do assert.is_false(AuraSpells.IsList(list), list) end
		local _, dropped = ns.Schema.Sanitize(ns.Units:GetSchema("player"), { auras = { buffs = { hideSpells = "Renew" } } })
		assert.same({ "auras.buffs.hideSpells" }, dropped)
	end)

	it("says in the settings where the client ignores a list", function()
		for _, path in ipairs({ "auras.buffs", "auras.debuffs", "auraBar.buffs", "auraBar.debuffs" }) do
			local opt = ns.Schema.Find(ns.Units:GetSchema("target"), path .. ".showSpells")
			assert.is_not_nil(opt.hint:find("the game ignores Hide", 1, true), path)
		end
	end)

	describe("click on an icon", function()
		local auras, left, top, shift, friendly

		before_each(function()
			Helpers.LoadAuraButtons()
			shift, friendly = true, true
			IsShiftKeyDown = function() return shift end
			GetMouseFoci = function() return { WorldFrame } end
			UnitIsPlayerControlledOrGroupMember = function(unit) return unit == "player" end
			UnitCanAssist = function() return friendly end
			Enum.SecrecyLevel = { NeverSecret = 0, AlwaysSecret = 1, ContextuallySecret = 2 }
			C_Secrets = { ShouldAurasBeSecret = function() return Mock.aurasSecret == true end,
				GetSpellAuraSecrecy = function() return 2 end }
			AuraUtil.ExpirationOnlyAuraCompare = function(a, b)
				local first = a.expirationTime > 0 and a.expirationTime or math.huge
				local second = b.expirationTime > 0 and b.expirationTime or math.huge
				if first ~= second then return first < second end
				return a.auraInstanceID < b.auraInstanceID
			end
			ns.Config:UnitStore("player"):Edit("auras", function(group)
				group.enabled, group.spacing = true, 2
				for kind, side in pairs({ buffs = "top", debuffs = "bottom" }) do
					group[kind] = { enabled = true, position = side, alignment = "start", growth = "forward", gap = 2,
						size = 20, lineSize = 0, offsetX = 0, offsetY = 0, sort = "expiration" }
				end
			end)
			local frame = ns.Units.frames.player
			for unit, other in pairs(ns.Units.frames) do if unit ~= "player" then other:Hide() end end
			frame:ClearAllPoints()
			frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 300, 300)
			frame:Show()
			Mock.State.ClearAuras("player")
			-- Shown by time left: Renew first.
			Mock.State.AddAura("player", { name = "Power Word: Shield", spellId = 10901, duration = 30 })
			Mock.State.AddAura("player", { name = "Renew", spellId = 25315, duration = 15 })
			Mock.State.AddAura("player", { name = "Frostbolt", spellId = 116, duration = 9, isHarmful = true })
			auras = frame.uf:GetPart("auras")
			auras:SetUnit("player")
			local x, y, _, height = auras.frame:GetParent():GetRect()
			left, top = x, y + height
		end)

		-- The middle of the buff icon at `index` above the frame.
		local function Click(index, button)
			local scale = auras.frame:GetParent():GetEffectiveScale()
			Mock.cursor.x, Mock.cursor.y = (left + (index - 1) * 22 + 10) * scale, (top + 2 + 10) * scale
			Mock.cursor.offscreen = false
			Mock.FireEvent("GLOBAL_MOUSE_DOWN", button or "LeftButton")
		end

		local function Hidden()
			return ns.Config:UnitStore("player"):Get("auras.buffs.hideSpells")
		end

		it("hides the spell under the cursor, and /uf unhide brings it back", function()
			Click(1)
			assert.equals("25315", Hidden())
			-- The row closed up: its first icon is the shield now.
			Click(1)
			assert.equals("25315,10901", Hidden())
			SlashCmdList.UNITFRAMES("unhide")
			assert.equals("25315", Hidden())
			SlashCmdList.UNITFRAMES("unhide")
			assert.is_nil(Hidden(), "back to the inherited list")
			SlashCmdList.UNITFRAMES("unhide")
			assert.is_nil(Hidden())
		end)

		it("keeps later changes of the list when it takes a spell back", function()
			Click(1)
			ns.Config:SetUnitValue("player", "auras.buffs.hideSpells", "25315,774")
			SlashCmdList.UNITFRAMES("unhide")
			assert.equals("774", Hidden())
		end)

		it("does nothing without Shift, with another button, beside the icons or in combat", function()
			Click(3)
			Click(1, "RightButton")
			shift = false
			Click(1)
			shift = true
			Mock.inCombat = true
			Click(1)
			Mock.inCombat = false
			assert.is_nil(Hidden())
		end)

		it("does nothing while auras are secret, under another window or without tooltips", function()
			Mock.aurasSecret = true
			Click(1)
			Mock.aurasSecret = false
			local window = CreateFrame("Frame")
			GetMouseFoci = function() return { window } end
			Click(1)
			GetMouseFoci = function() return { WorldFrame } end
			ns.Config:SetUnitValue("player", "auras.tooltips", false)
			Click(1)
			assert.is_nil(Hidden())
		end)

		it("follows the client's rule for where lists apply", function()
			local Applies = ns.AuraPointer.ListsApply
			local buff, debuff = { isHelpful = true, spellId = 139 }, { isHarmful = true, spellId = 116 }
			assert.is_true(Applies("player", buff))
			assert.is_true(Applies("target", buff))
			assert.is_false(Applies("target", debuff))
			friendly = false
			assert.is_false(Applies("target", buff))
			assert.is_true(Applies("target", debuff))
			friendly = true
			C_Secrets.GetSpellAuraSecrecy = function() return 0 end
			assert.is_true(Applies("target", debuff))
		end)
	end)
end)
