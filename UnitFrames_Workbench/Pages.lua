local _, wb = ...
local UF = UnitFrames
local Pages = {}
wb.Pages = Pages

local FEATURES = {
	{ "layout", "Layout & border" }, { "health", "Health & shields" }, { "power", "Power" },
	{ "castbar", "Integrated cast bar" }, { "portrait", "Portrait" }, { "auras", "Buffs & debuffs" },
	{ "states", "Indicators & states" }, { "comboPoints", "Combo points" }, { "totems", "Totems" }, { "experience", "Experience" },
}
local AURAS = { auras = "External icons", auraBar = "Embedded row", categoryAuras = "Priority icons", slots = "Buff markers", privateAuras = "Private auras",
	missingBuffs = "Missing raid buffs",
	blizzardAuras = "Blizzard buffs & debuffs" }
local STATES = { range = true, hover = true, dead = true, offline = true, resting = true, restingIcon = true, readyCheck = true, readyCheckIcon = true,
	raidTarget = true, pvp = true, classification = true, eliteBorder = true, executeIcon = true, happiness = true, lowHealth = true, indicators = true }
local LABELS = { spark = "Fill-edge highlight", range = "Fade out-of-range frames", hover = "Mouseover highlight", segments = "Shields and healing overlays",
	castbar = "Integrated cast bar", copyPlayerSettings = "Copy player style" }

function Pages.Walk(schema, visit, prefix, ancestors)
	for _, opt in ipairs(schema) do
		local path = (prefix or "") .. opt.key
		local labels = UF.Util.Copy(ancestors or {})
		labels[#labels + 1] = opt.label or opt.key
		if opt.type == "group" then Pages.Walk(opt.schema, visit, path .. ".", labels)
		else visit(opt, path, labels) end
	end
end

local function Location(entry, path)
	local root = path:match("^[^%.]+")
	if path:match("^indicators%.private") then return "auras", "Buffs & debuffs", "private", "Private auras" end
	if entry.id == "profiles" then return "profiles", "Profiles & sharing", "profiles", "Profile management" end
	if entry.id == "quick" then return "quick", "Quick settings", "quick", "Common settings" end
	if entry.id == "clickgrid.bindings" then
		return "bindings", "Click spells", root == "friendly" and "friendly" or root == "hostile" and "hostile" or "selection",
			root == "friendly" and "Friendly unit" or root == "hostile" and "Hostile unit" or "Binding selection"
	end
	if entry.id == "timers" then
		local timers = { castbar = "Player cast bar", mainHand = "Main hand", offHand = "Off hand", ranged = "Ranged" }
		if timers[root] then return root, timers[root], "bar", "Bar & text" end
	end
	if entry.id == "theme" then
		if root == "minimapIcon" then return "general", "General", "minimap", "Minimap icon" end
		if root == "colors" then return "colours", "Colours", "colours", "Colours" end
		if root == "auras" then
			local group = path:match("^auras%.([^%.]+)")
			if group == "buffs" then return "auraIcons", "Aura icons", "auraBuffs", "Buffs" end
			if group == "debuffs" then return "auraIcons", "Aura icons", "auraDebuffs", "Debuffs" end
			if group == "spacing" or group == "sharedSide" or group == "stackFirst" then
				return "auraIcons", "Aura icons", "auraLayout", "Spacing & shared side"
			end
			if group == "border" then return "auraIcons", "Aura icons", "auraFrame", "Icon frame" end
			if group:find("^dispel") then return "auraIcons", "Aura icons", "auraDispel", "Debuff colours & glow" end
			return "auraIcons", "Aura icons", "auraText", "Time & stacks"
		end
		if root:find("font") then return "fonts", "Fonts", "fonts", "Fonts" end
		return "artwork", "Bars, borders & backgrounds", "artwork", "Bars, borders & backgrounds"
	end
	if entry.id == "clickgrid.panel" then
		if root == "panel" then return "layout", "Panel layout", "layout", "Panel behaviour & layout" end
		if root == "titles" then return "layout", "Panel layout", "titles", "Group titles" end
		if root == "border" then return "layout", "Panel layout", "border", "Panel border" end
	end
	if root == "slots" then
		local index = path:match("^slots%.slot(%d+)%.")
		if not index then return "auras", "Buffs & debuffs", "slots", AURAS.slots end
		return "auras", "Buffs & debuffs", "slots.slot" .. index, "Buff marker " .. index, "slots.slot" .. index
	end
	if AURAS[root] then return "auras", "Buffs & debuffs", root, AURAS[root] end
	if root == "indicators" then
		local key = path:match("^indicators%.([^%.]+)")
		local events = { { "ready", "readyCheck", "Ready check icon" }, { "role", "role", "Group role" },
			{ "leader", "leader", "Leader & assistant" }, { "death", "death", "Dead & ghost" },
			{ "resurrection", "resurrection", "Incoming resurrection" }, { "summon", "summon", "Summon" },
			{ "target", "target", "Current target" }, { "threat", "threat", "Threat" }, { "dispel", "dispel", "Dispellable debuffs" } }
		for _, event in ipairs(events) do
			if key:sub(1, #event[1]) == event[1] then return "states", "Indicators & states", event[2], event[3] end
		end
		return "states", "Indicators & states", "other", "Other status icons"
	end
	if STATES[root] then
		local section = root == "readyCheckIcon" and "readyCheck" or root == "restingIcon" and "resting"
			or root == "eliteBorder" and "classification" or root
		local names = { dead = "Dead & ghost", offline = "Offline", readyCheck = "Ready check tints & icon", resting = "Resting border & icon", raidTarget = "Raid marker", pvp = "PvP flag", classification = "Elite & rare border & icon", executeIcon = "Execute icon", happiness = "Pet mood icon", lowHealth = "Low health warning" }
		return "states", "Indicators & states", section, names[section] or LABELS[section] or section
	end
	for _, feature in ipairs(FEATURES) do
		if root == feature[1] and root ~= "layout" then
			local slot = path:match("^[^%.]+%.([^%.]+)")
			if path:find("%.bar%.segments%.") then return root, feature[2], "shields", "Shields" end
			if path:find("%.bar%.pendingDamage%.") then return root, feature[2], "dots", "DoT damage" end
			if path:find("%.bar%.fiveSecondRule%.") then return root, feature[2], "fiveSecondRule", "Five-second rule" end
			if path:find("%.bar%.pendingHealing%.") then return root, feature[2], "hots", "Heals over time" end
			local opt = slot and UF.Schema.Find(entry.primarySchema, root .. "." .. slot)
			if opt and opt.textSlot then return root, feature[2], "text." .. slot, opt.label end
			if slot == "textLayout" or slot == "lineGap" then return root, feature[2], "text", "Text layout" end
			return root, feature[2], "bar", root == "portrait" and "portrait" or root == "totems" and "Icons" or "Bar"
		end
	end
	return "layout", entry.id == "clickgrid.panel" and "Panel layout" or "Layout & border", root == "border" and "border" or "layout",
		root == "border" and "Outer border" or "Layout & frame actions"
end

function Pages.Build(entry, targets)
	local model = { pages = {}, byId = {}, records = {}, owners = {}, exclusions = {} }
	local context = { id = entry.id, primarySchema = targets[1].schema }
	for _, target in ipairs(targets) do
		Pages.Walk(target.schema, function(opt, path, labels)
			if target.include and not target.include(path) then return end
			local exclusion = opt.internal or (entry.id == "timers" and path == "castbar.portraitLayout" and "Standalone timers do not cover a portrait")
			if exclusion then model.exclusions[target.id .. "|" .. path] = exclusion; return end
			local pageKey, pageLabel, sectionKey, sectionLabel, group = Location(context, path)
			local pageId = "@" .. pageKey
			local page = model.byId[pageId]
			if not page then
				page = { id = pageId, label = pageLabel, sections = {}, byId = {} }
				model.pages[#model.pages + 1], model.byId[pageId] = page, page
			end
			local sectionId = target.id .. ":" .. sectionKey
			local section = page.byId[sectionId]
			if not section then
				section = { id = sectionId, label = sectionLabel, targetId = target.id, paths = {}, scope = target.scope, group = group }
				page.sections[#page.sections + 1], page.byId[sectionId] = section, section
			end
			section.paths[#section.paths + 1] = path
			local label = LABELS[opt.key] or opt.label or opt.key
			if opt.key == "enabled" and (not opt.label or opt.label == "Enabled") then label = "Show " .. (labels[#labels - 1] or entry.name) end
			if opt.key == "format" then label = labels[1] .. " text content — " .. (labels[#labels - 1] or "Text") end
			if path == "castbar.enabled" then label = "Show cast bar" end
			if path == "range.enabled" then label = "Fade out-of-range frames" end
			if path == "hover.enabled" then label = "Mouseover highlight" end
			if path == "auras.enabled" then label = "Show external aura icons" end
			if path == "auraBar.enabled" then label = "Show embedded icon row" end
			if path == "categoryAuras.enabled" then label = "Show priority icons" end
			if opt.key == "spark" then label = "Fill-edge highlight" end
			if path:find("%.segments%.absorb%.") then
				if opt.key == "placement" then label = "Shield placement" end
				if opt.key == "color" then label = "Shield colour" end
			end
			local groups = {}
			for index = 2, #labels - 1 do
				if labels[index]:lower() == sectionLabel:lower() then groups = {}
				elseif labels[index]:lower() ~= pageLabel:lower() then groups[#groups + 1] = labels[index] end
			end
			local record = { entryId = entry.id, targetId = target.id, path = path, pageId = pageId, sectionId = sectionId,
				label = label, scope = target.scope or entry.scope or entry.name, opt = opt,
				ancestry = table.concat(labels, " ") }
			record.storeId = target.storeId or entry.id
			if entry.id == "theme" then
				record.breadcrumb = "Global Settings > " .. wb.Presentation.NavLabel(table.concat({ pageLabel, unpack(groups) }, " > "))
				record.aliases = "shared appearance theme defaults"
			else
				record.breadcrumb = wb.Presentation.CategoryLabel(entry.category) .. " > "
					.. wb.Presentation.NavLabel(table.concat({ entry.name, pageLabel, sectionLabel, unpack(groups) }, " > "))
			end
			record.prerequisite = opt.prerequisite or wb.Presentation.Prerequisite(path, entry.id)
			if path:match("^slots%.") then
				record.hint = "Buff markers share the on/off state of the member's external aura icons, and icon markers their artwork."
				record.aliases = "my hots heal over time tracked friendly buffs slots indicators"
				-- All markers have the same settings: search lists the first one's.
				local index = tonumber(path:match("^slots%.slot(%d+)%."))
				record.unlisted = index ~= nil and index > 1
			end
			local key = target.id .. "|" .. path
			assert(not model.owners[key], "Duplicate settings destination " .. key)
			model.owners[key] = record
			model.records[#model.records + 1] = record
		end)
	end
	local order = {}
	for index, feature in ipairs(FEATURES) do order["@" .. feature[1]] = index end
	table.sort(model.pages, function(a, b)
		if entry.id == "theme" then
			local themeOrder = { ["@fonts"] = 1, ["@artwork"] = 2, ["@colours"] = 3, ["@auraIcons"] = 4, ["@general"] = 5 }
			return themeOrder[a.id] < themeOrder[b.id]
		end
		local left, right = order[a.id] or 50, order[b.id] or 50
		if left ~= right then return left < right end
		return a.id < b.id
	end)
	for _, page in ipairs(model.pages) do
		if page.id == "@auras" then
			local first = page.sections[1]
			local overview = { id = "@overview", label = "Overview", targetId = first.targetId, scope = first.scope, paths = {} }
			table.insert(page.sections, 1, overview)
			page.byId[overview.id] = overview
		end
		if entry.id == "clickgrid.panel" and page.id == "@states" then
			table.sort(page.sections, function(a, b)
				local left = a.id:match(":(.+)$")
				local right = b.id:match(":(.+)$")
				if left ~= right then return left < right end
				return a.targetId < b.targetId
			end)
		end
	end
	return model
end

function Pages.Validate(entries, index)
	local owners, expected = {}, {}
	for _, entry in ipairs(entries) do
		if entry.settingsTargets then
			local model = assert(index.models[entry.id], "Missing settings model " .. entry.id)
			for _, target in ipairs(entry.settingsTargets()) do
				local storeId = target.storeId or entry.id
				Pages.Walk(target.schema, function(opt, path)
					local key = storeId .. "|" .. path
					expected[key] = true
					if model.exclusions[target.id .. "|" .. path] then owners[key] = owners[key] or "excluded" end
				end)
			end
			for _, record in ipairs(model.records) do
				local key = record.storeId .. "|" .. record.path
				assert(not owners[key], "Duplicate canonical setting " .. key)
				assert(model.byId[record.pageId].byId[record.sectionId], "Missing local section " .. key)
				owners[key] = record
			end
		end
	end
	for key in pairs(expected) do assert(owners[key], "Orphaned setting " .. key) end
	return true
end
