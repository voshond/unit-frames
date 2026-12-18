local addonName, ns = ...

-- Public handle so companion addons (Workbench, Options) can reach the core.
UnitFrames = ns

ns.name = addonName
ns.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "dev"
ns.isDevelopment = C_AddOns.GetAddOnMetadata(addonName, "X-Build-Channel") ~= "release"
ns.commit = C_AddOns.GetAddOnMetadata(addonName, "X-Build-Commit")

ns.Components = {} -- component classes by name, filled by Component:Extend
ns.Widgets = {}    -- widget classes by name, filled by Widget:Extend

-- Client capabilities, probed once at load. Code branches on these instead of
-- wrapping calls in pcall (docs/02 §4.4).
do
	local probe = CreateFrame("StatusBar")
	ns.Caps = {
		smoothBars = Enum ~= nil and Enum.StatusBarInterpolation ~= nil,
		timerBars = probe.SetTimerDuration ~= nil and Enum ~= nil and Enum.StatusBarTimerDirection ~= nil,
		durations = C_DurationUtil ~= nil and C_DurationUtil.CreateDuration ~= nil,
		swings = Enum ~= nil and Enum.PlayerSwingType ~= nil and UnitAttackSpeed ~= nil,
		curves = C_CurveUtil ~= nil and C_CurveUtil.CreateColorCurve ~= nil,
		secrets = issecretvalue ~= nil,
		booleanAlpha = probe.SetAlphaFromBoolean ~= nil,
		groupRange = UnitInRange ~= nil,
		spellRange = C_Spell ~= nil and C_Spell.IsSpellInRange ~= nil,
		-- Divine Shield: without buff classification data, defensive and important filters pass every buff.
		auraClassification = C_UnitAuras ~= nil and C_UnitAuras.AuraIsBigDefensive ~= nil
			and C_UnitAuras.AuraIsBigDefensive(642),
		profiler = C_AddOnProfiler ~= nil and C_AddOnProfiler.IsEnabled ~= nil
			and C_AddOnProfiler.GetAddOnMetric ~= nil and C_AddOnProfiler.GetOverallMetric ~= nil
			and C_AddOnProfiler.MeasureCall ~= nil and Enum ~= nil and Enum.AddOnProfilerMetric ~= nil,
		addonMemory = UpdateAddOnMemoryUsage ~= nil and GetAddOnMemoryUsage ~= nil,
		encoding = C_EncodingUtil ~= nil and C_EncodingUtil.SerializeCBOR ~= nil and C_EncodingUtil.DeserializeCBOR ~= nil
			and C_EncodingUtil.CompressString ~= nil and C_EncodingUtil.DecompressString ~= nil
			and C_EncodingUtil.EncodeBase64 ~= nil and C_EncodingUtil.DecodeBase64 ~= nil
			and Enum ~= nil and Enum.CompressionMethod ~= nil and Enum.CompressionLevel ~= nil,
	}
	probe:Hide()
end

function ns:Print(...)
	print("|cff4fa3ffUnitFrames|r:", ...)
	if self.Perf and self.Perf.text then self.Perf:AddLine(...) end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
	if name ~= addonName then
		return
	end
	self:UnregisterEvent("ADDON_LOADED")
	ns.Config:Initialize()
	ns.Media:Initialize()
	ns.Events:Fire("Initialized")
	ns:Print("|cff00ff00" .. ns.version .. "|r loaded. Use /uf for a list of commands.")
end)
