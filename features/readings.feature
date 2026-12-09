Feature: Read what the machine is doing
  As a script author
  I want to read the memory, disks, network, processor and host of the machine
  So that I can show or act on how the machine is doing, and know which readings are measurements and which are not there yet

  Scenario: Memory and swap are there from the first measurement
    Given a new system
    When I run
      """
      local memory, swap = system:memory(), system:swap()
      return memory.total > 0 and memory.used <= memory.total and memory.available <= memory.total
        and memory.free <= memory.total and swap.used <= swap.total and swap.free <= swap.total
      """
    Then I get the value true

  Scenario: The host is described
    Given a new system
    When I run
      """
      local host = system:host()
      return host.arch ~= "" and host.uptime_secs > 0 and host.boot_time > 0
        and host.name ~= "" and host.os_name ~= nil
      """
    Then I get the value true

  Scenario: Disks have space but no rate until they have been measured twice
    Given a new system
    When I run
      """
      for _, disk in system:disks() do
        if disk.mount_point == "" or disk.available_bytes > disk.total_bytes then return false end
        if disk.read_rate ~= nil or disk.write_rate ~= nil then return false end
      end
      return true
      """
    Then I get the value true

  Scenario: Network interfaces have counters but no rate until they have been measured twice
    Given a new system
    When I run
      """
      for _, interface in system:networks() do
        if interface.name == "" then return false end
        if interface.receive_rate ~= nil or interface.transmit_rate ~= nil then return false end
      end
      return true
      """
    Then I get the value true

  Scenario: Rates are real or absent once the network and the disks have been measured again
    Given a new system
    When I run
      """
      wait(150)
      assert(system:refresh_networks())
      assert(system:refresh_disks())
      for _, interface in system:networks() do
        if interface.receive_rate ~= nil and interface.receive_rate < 0 then return false end
        if interface.transmit_rate ~= nil and interface.transmit_rate < 0 then return false end
      end
      for _, disk in system:disks() do
        if disk.read_rate ~= nil and disk.read_rate < 0 then return false end
        if disk.write_rate ~= nil and disk.write_rate < 0 then return false end
      end
      return true
      """
    Then I get the value true

  Scenario: A first reading of the processor has no load, and reading again does not measure
    Given a new system
    When I run
      """
      local cpu = system:cpu()
      if cpu.sampled or cpu.usage ~= nil then return false end
      if cpu.logical_cores < 1 or #cpu.cores ~= cpu.logical_cores or cpu.arch == "" then return false end
      for _, core in cpu.cores do
        if core.usage ~= nil then return false end
      end
      return system:cpu().usage == nil and system:cpu().sampled == false
      """
    Then I get the value true

  Scenario: A second refresh gives the processor a load between 0 and 100
    Given a new system
    When I run
      """
      wait(300)
      assert(system:refresh_processes())
      local cpu = system:cpu()
      if not cpu.sampled or cpu.usage == nil or cpu.usage < 0 or cpu.usage > 100 then return false end
      for _, core in cpu.cores do
        if core.usage == nil or core.usage < 0 or core.usage > 100 then return false end
      end
      return true
      """
    Then I get the value true

  Scenario: A refresh that comes too soon is refused, and says how long to wait
    Given a new system
    When I run
      """
      local ok, err = system:refresh_processes()
      return ok == nil and err ~= nil and err.kind == "too_soon"
        and err.retry_after_ms > 0 and err.retry_after_ms <= sysinfo.MIN_CPU_INTERVAL_MS + 1
        and err.message ~= nil
      """
    Then I get the value true

  Scenario: Refreshing everything measures the processor too, so it can be too soon as well
    Given a new system
    When I get the error kind of system:refresh()
    Then I get the value "too_soon"

  Scenario: A refresh that was refused measured nothing, and one that has no processor clock is never refused
    Given a new system
    When I run
      """
      assert(system:refresh_processes() == nil)
      assert(system:refresh_memory())
      assert(system:refresh_disks())
      assert(system:refresh_networks())
      return system:cpu().sampled == false
      """
    Then I get the value true

  Scenario: Once the interval has passed everything can be refreshed
    Given a new system
    When I run
      """
      wait(sysinfo.MIN_CPU_INTERVAL_MS + 100)
      assert(system:refresh())
      return system:cpu().sampled == true
      """
    Then I get the value true

  Scenario: The shortest time between two measurements of the load is published
    When I evaluate sysinfo.MIN_CPU_INTERVAL_MS
    Then I get the value 200

  Scenario: What a platform has no reading for is listed by name
    Given a new system
    When I evaluate type(system:unsupported())
    Then I get the value "table"
