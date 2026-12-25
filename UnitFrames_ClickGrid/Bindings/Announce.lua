local _, CG = ...
local UF = CG.UF
local B = CG.Bindings

-- Says in group chat whom a smart cast resurrects or summons. The secure
-- pre-click wrapper reports each smart click; the message waits for the cast
-- to start, so a click that fails says nothing.
local Announce = {}
CG.Announce = Announce

-- A cast starts within WINDOW seconds of its click or not at all. Another cast
-- on the same member within REPEAT seconds stays silent.
local WINDOW, REPEAT = 2, 10

local FEATURES = {}
for _, feature in ipairs(B.SMART) do
	for _, slot in ipairs(feature.slots) do FEATURES[slot.virtual] = feature end
end

local events = CreateFrame("Frame")
local pending
local sent = {}

local function Channel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
	if IsInRaid() then return "RAID" end
	if IsInGroup() then return "PARTY" end
end

-- "|" starts an escape sequence, which chat refuses in a malformed message.
local function Message(feature, text, name)
	text = strtrim((text:gsub("|", "")))
	if text == "" then text = feature.message end
	return (text:gsub("%%t", function() return name end))
end

-- Called by the wrapper (insecurely, as the panel's SmartCast) with the
-- virtual button, its unit and its spell's name.
function Announce:Arm(virtual, unit, spell)
	pending = nil
	local feature = FEATURES[virtual]
	local cfg = UF.Schema.Resolve(feature.schema, CG.Config:GetBindings()[feature.key])
	if not cfg.announce then return end
	local name = UnitName(unit)
	if issecretvalue(name) or not name then return end
	pending = { feature = feature, text = cfg.message, name = name, spell = spell, time = GetTime() }
	events:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
end

events:SetScript("OnEvent", function(_, _, _, _, spellID)
	local cast, now = pending, GetTime()
	if not cast then return end
	if now - cast.time > WINDOW then
		pending = nil
		return
	end
	if issecretvalue(spellID) then return end
	local info = C_Spell.GetSpellInfo(spellID)
	if not info or issecretvalue(info.name) or info.name ~= cast.spell then return end
	pending = nil
	local last, channel = sent[cast.feature.key], Channel()
	if not channel or C_ChatInfo.InChatMessagingLockdown() then return end
	if last and last.name == cast.name and now - last.time < REPEAT then return end
	sent[cast.feature.key] = { name = cast.name, time = now }
	C_ChatInfo.SendChatMessage(Message(cast.feature, cast.text, cast.name), channel)
end)
