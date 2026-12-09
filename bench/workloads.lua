-- What sysinfo is benched and specified with, defined once. Plain Luau that runs unchanged under neoc and Lute:
-- bench.lua and bench.lute.luau read the same machine, and both turn what they read into the value the kit compares.
local workloads = {}

-- Memory in whole mebibytes. sysinfo counts bytes and Lute's `totalMemory` counts mebibytes (as a fraction), so the
-- two are compared where they agree: the whole mebibytes of the machine's total memory.
function workloads.megabytes(bytes)
    return math.floor(bytes / 1048576 + 0.5)
end

return workloads
