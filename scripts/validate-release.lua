-- Validate the staged installable bundle without loading client APIs.
local root, version = assert(arg[1], "bundle directory required"), assert(arg[2], "version required")
local channel, commit = arg[3] or "release", arg[4]
local addons = { "UnitFrames", "UnitFrames_Workbench", "UnitFrames_Media", "UnitFrames_ClickGrid", "UnitFrames_Onboarding" }
local checked = {}

local function Read(path)
	local file = assert(io.open(root .. "/" .. path, "rb"), "missing bundle file: " .. path)
	local content = file:read("*a")
	file:close()
	return content
end

local function Check(path)
	assert(not path:find("..", 1, true) and not path:match("^/"), "unsafe bundle reference: " .. path)
	if checked[path] then return end
	checked[path] = true
	local content = Read(path)
	if path:match("%.lua$") then
		assert(loadstring(content, "@" .. path))
	elseif path:match("%.xml$") then
		local directory = path:match("^(.*)/[^/]+$")
		content = content:gsub("<!%-%-.-%-%->", "")
		for file in content:gmatch('<%a+%s+file%s*=%s*["\']([^"\']+)["\']') do
			Check(directory .. "/" .. file:gsub("\\", "/"))
		end
	end
end

-- Checks every file the addon's TOC lists. Returns the TOC's text.
local function CheckToc(addon)
	local toc = Read(addon .. "/" .. addon .. ".toc")
	assert(toc:match("## Interface:%s*(%d+)") == "16001", "unexpected client interface in " .. addon)
	for line in toc:gmatch("[^\r\n]+") do
		line = line:match("^%s*(.-)%s*$")
		if line ~= "" and not line:match("^#") then Check(addon .. "/" .. line:gsub("\\", "/")) end
	end
	return toc
end

local function Exists(path)
	local file = io.open(root .. "/" .. path, "rb")
	if file then file:close() end
	return file ~= nil
end

for _, addon in ipairs(addons) do
	assert(Read(addon .. "/LICENSE") == Read("LICENSE"), "outdated license in " .. addon)
	-- FramesUI ships as its own addon: no other addon carries a copy.
	assert(not Exists(addon .. "/Libs/FramesUI/Core/Init.lua"), "embedded FramesUI copy in " .. addon)
	Read(addon .. "/NOTICE.txt")
	local toc = CheckToc(addon)
	assert(toc:match("## Version:%s*([^\r\n]+)") == version, "wrong version in " .. addon)
	assert(toc:match("## X%-Build%-Channel:%s*([^\r\n]+)") == channel, "wrong build channel in " .. addon)
	local builtCommit = toc:match("## X%-Build%-Commit:%s*([^\r\n]+)")
	assert(builtCommit and builtCommit:match("^[0-9a-f]+$") and #builtCommit == 40, "invalid build commit in " .. addon)
	if commit then assert(builtCommit == commit, "wrong build commit in " .. addon) end
	if addon == "UnitFrames" then
		local depends = toc:match("## Dependencies:%s*([^\r\n]+)") or ""
		assert(depends:find("FramesUI", 1, true), "UnitFrames does not depend on the FramesUI addon")
	end
end

-- The FramesUI addons beside them, new enough for the core.
CheckToc("FramesUI")
CheckToc("FramesUI_Widgets")
local minor = tonumber(Read("FramesUI/Core/Init.lua"):match('"FramesUI%-1%.0", (%d+)'))
local required = tonumber(Read("UnitFrames/Core/UI.lua"):match("REQUIRED_MINOR = (%d+)"))
assert(minor and required and minor >= required, "bundled FramesUI is older than UnitFrames requires")
for _, license in ipairs({ "Art/Lucide-LICENSE.txt", "Fonts/RobotoCondensed-OFL.txt", "Libs/Polymorph/LICENSE" }) do
	Read("FramesUI/" .. license)
end

for _, addon in ipairs({ "UnitFrames", "UnitFrames_Media" }) do
	for _, license in ipairs({ "Ace3.txt", "LGPL-2.1.txt", "GPL-2.0.txt" }) do
		Read(addon .. "/Licenses/" .. license)
	end
end
Read("UnitFrames/Libs/oUF/LICENSE.txt")
Read("UnitFrames/Libs/LibEditMode/LICENSE.txt")
Read("UnitFrames_Media/Fonts/RobotoCondensed-OFL.txt")
for _, weight in ipairs({ "Light", "Regular", "Medium", "Bold" }) do
	Read("UnitFrames_Media/Fonts/RobotoCondensed-" .. weight .. ".ttf")
end
Read("UnitFrames/Media/Stripes.tga")
print("Release bundle references, versions, fonts, media and licenses verified.")
