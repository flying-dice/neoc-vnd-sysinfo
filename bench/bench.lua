-- sysinfo's operations for the kit's bench: this module under neoc, Lute's own `@lute/system` under Lute
-- (bench.lute.luau). Lute reads the machine on every call; a `System` reads what it last measured, so each operation
-- here is a measurement and then the reading of it: the work the two sides do is the same. Lute offers a few readings
-- of the machine and none of processes, disks, networks or signals, so those have no reference and are not benched
-- against one (the unit benches count their instructions instead).
local harness = require("harness")
local sysinfo = require("sysinfo")
local workloads = require("workloads")

local system = assert(sysinfo.system())

harness.run({
    -- total and free memory, as of now
    {
        name = "memory",
        fn = function()
            assert(system:refresh_memory())
            return system:memory()
        end,
        check = function(memory)
            return workloads.megabytes(memory.total)
        end,
    },
    -- the machine's name, as of now (`host()` also reads its OS, kernel, architecture, uptime and boot time)
    {
        name = "host",
        fn = function()
            return system:host()
        end,
        check = function(host)
            return host.name
        end,
    },
    -- the processor's cores (`cpu()` also reads its name, its physical core count and the load average)
    {
        name = "cpu",
        fn = function()
            return system:cpu()
        end,
        check = function(cpu)
            return cpu.logical_cores
        end,
    },
})
