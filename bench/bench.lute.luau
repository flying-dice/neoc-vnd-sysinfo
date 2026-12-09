-- sysinfo's Lute reference: the same readings as bench.lua, through Lute's own `@lute/system` (libuv). Lute hands a
-- script its arguments through @lute/process, so the script passes them to the harness (the kit's runtime=lute among
-- them).
local harness = require("./harness")
local workloads = require("./workloads")
local process = require("@lute/process")
local system = require("@lute/system")

harness.run({
	{
		name = "memory",
		fn = function()
			return { total = system.totalMemory() * 1048576, free = system.freeMemory() * 1048576 }
		end,
		check = function(memory)
			return workloads.megabytes(memory.total)
		end,
	},
	{
		name = "host",
		fn = function()
			return { name = system.hostName(), uptime = system.uptime() }
		end,
		check = function(host)
			return host.name
		end,
	},
	{
		name = "cpu",
		fn = function()
			return system.cpus()
		end,
		check = function(cpus)
			return #cpus
		end,
	},
}, process.args)
