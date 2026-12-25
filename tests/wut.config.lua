-- wow-ui-testing runner config (see the library's README, "Configuring wowtest").
return {
	specs = { { dir = "tests/spec/" } },
	path = { "./tests/?.lua" },
	proof = {
		setup = "tests/proof/setup.lua",
		scenarios = { "tests/proof/units.lua", "tests/proof/workbench.lua", "tests/proof/onboarding.lua" },
	},
	syntax = {
		include = { "UnitFrames", "UnitFrames_Workbench", "UnitFrames_ClickGrid", "UnitFrames_Onboarding", "UnitFrames_Perf" },
		exclude = { "*/Libs/*" },
	},
}
