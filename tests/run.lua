--[[
Runs the specs with the wow-ui-testing runner (wowtest), configured by
tests/wut.config.lua. Run from the repository root:

  luajit tests/run.lua                  all specs
  luajit tests/run.lua units            spec paths containing "units" (folder or file)
  luajit tests/run.lua units/           exactly the tests/spec/units/ folder
  luajit tests/run.lua shields_spec.lua exactly that spec file
  luajit tests/run.lua -t "full health" only tests whose full name contains the text
  luajit tests/run.lua --tag shields    only tests tagged #shields (in a describe or it name)
  luajit tests/run.lua -j 4             four workers on this machine
  luajit tests/run.lua --times          also report how long each spec file took

The host arch runs most spec files when it answers; without it the run stays
here with two workers (tests/workers.lua).

Path filters are combined with "or"; -t and --tag narrow further. Every run
also syntax-checks every addon Lua file. A run that selects no tests fails.
Every run first stops when .framesui (the FramesUI addons the specs load)
differs from .framesui-version.
]]
local check = io.popen("bash scripts/fetch-framesui.sh --check 2>&1; echo $?")
local output = check:read("*a")
check:close()
if output:match("(%d+)%s*$") ~= "0" then
	io.stderr:write((output:gsub("%d+%s*$", "")), "The specs need the pinned FramesUI addons in .framesui. Run bash scripts/fetch-framesui.sh\n")
	os.exit(1)
end

local wutDir = dofile("tests/wut.lua")
local arguments = dofile("tests/workers.lua").Arguments(arg)
for i = 1, math.max(#arg, #arguments) do arg[i] = arguments[i] end
arg[0] = wutDir .. "/wowtest/cli.lua"
dofile(arg[0])
