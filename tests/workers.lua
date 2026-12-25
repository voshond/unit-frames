--[[
Picks where the specs run. The host arch takes the workers when it answers,
with one worker here; without it the run stays here with LOCAL_JOBS workers,
because more run i9arch out of memory. An explicit -j N, --remote or
WOWTEST_REMOTE wins (WOWTEST_REMOTE= keeps a run here). CI and arch itself run
the arguments as given.
]]
local Workers = {}

Workers.HOST = "arch"
Workers.REMOTE = "arch:16"
Workers.LOCAL_JOBS = 2

local function Hostname()
	local file = io.open("/etc/hostname")
	if not file then return nil end
	local name = file:read("*l")
	file:close()
	return name
end

local function Answers(host)
	local status = os.execute("ssh -n -o BatchMode=yes -o ConnectTimeout=3 " .. host
		.. " 'command -v luajit && command -v rsync' >/dev/null 2>&1")
	return status == 0 or status == true
end

-- The runner arguments for `list`. `env` replaces the machine's answers in the
-- specs: ci, remote (WOWTEST_REMOTE), hostname, answers(host) and print.
function Workers.Arguments(list, env)
	env = env or { ci = os.getenv("CI"), remote = os.getenv("WOWTEST_REMOTE"), hostname = Hostname(),
		answers = Answers, print = print }
	if env.ci or env.hostname == Workers.HOST then return list end
	local arguments, jobs, remote, i = {}, nil, env.remote ~= nil, 1
	while list[i] do
		local value = list[i]
		if value == "-h" or value == "--help" or value == "--lint" then return list end
		if value == "-j" or value == "--jobs" then
			if (list[i + 1] or ""):match("^%d+$") then
				i = i + 1
				jobs = list[i]
			end
		else
			remote = remote or value == "--remote"
			arguments[#arguments + 1] = value
		end
		i = i + 1
	end
	local offload = not remote and env.answers(Workers.HOST)
	if offload then
		arguments[#arguments + 1] = "--remote"
		arguments[#arguments + 1] = Workers.REMOTE
	elseif not remote then
		env.print(Workers.HOST .. " does not answer: running here with " .. (jobs or Workers.LOCAL_JOBS) .. " workers")
	end
	arguments[#arguments + 1] = "-j"
	arguments[#arguments + 1] = jobs or tostring(offload and 1 or Workers.LOCAL_JOBS)
	return arguments
end

return Workers
