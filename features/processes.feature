Feature: Look at the processes on the machine
  As a script author
  I want a handle on each process that names the process I saw, not just its PID
  So that what I read, and what I do to it later, is about that process and no other that is given its PID

  Scenario: Reading does not measure, so a process that has gone is still there until the next refresh
    Given a new system
    And a child process "child" that exits by itself when asked to stop
    When I run
      """
      assert(system:process(child) ~= nil, "the first measurement found it")
      wait(300)
      assert(system:refresh_processes())
      -- seen twice, so it can be asked to stop; it ends by itself, as a measurement of its own sees
      assert(assert(system:process(child)):terminate())
      assert(ended(child), "the child process did not end")
      -- it has exited, but nothing was measured since: reading is not measuring
      local listed = false
      for _, process in system:processes() do
        if process.pid == child then listed = true end
      end
      if system:process(child) == nil or not listed then return "reading refreshed" end
      wait(300)
      assert(system:refresh_processes())
      return system:process(child) == nil
      """
    Then I get the value true

  Scenario: A process is read from its handle
    Given a new system
    And a running child process "child"
    And the system has measured the processes after 300 ms
    When I run
      """
      local process = assert(system:process(child))
      return process.name ~= "" and tostring(process):find("process:" .. child, 1, true) ~= nil
        and process:memory() > 0 and process:virtual_memory() > 0 and process:run_time() ~= nil
        and process:status() ~= nil and #process:command() >= 1 and process:exe() ~= nil
        and process:parent_pid() ~= nil and process.start_time > 0
        and (process:user() == nil or process:user() ~= "")
      """
    Then I get the value true

  Scenario: A process and its parent know each other
    Given a new system
    And a running child process "child"
    And the system has measured the processes after 300 ms
    When I run
      """
      local process = assert(system:process(child))
      local parent = assert(process:parent())
      if parent.pid ~= process:parent_pid() then return false end
      for _, sibling in parent:children() do
        if sibling.pid == child then return true end
      end
      return false
      """
    Then I get the value true

  Scenario: A process's load is nil, not zero, until it has been seen twice
    Given a new system
    And a running child process "child"
    When I run
      """
      local first = assert(system:process(child))
      if first:cpu_usage() ~= nil then return "a first sighting has no load yet" end
      wait(300)
      assert(system:refresh_processes())
      -- a second sighting confirms the process: take its handle again
      local second = assert(system:process(child)):cpu_usage()
      return second ~= nil and second >= 0
      """
    Then I get the value true

  Scenario: Every process has a sighting of its own, kept across refreshes
    Given a new system
    And a running child process "first"
    And a running child process "second"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local a, b = assert(system:process(first)), assert(system:process(second))
      if a.observation == 0 or b.observation == 0 or a.observation == b.observation then return false end
      wait(300)
      assert(system:refresh_processes())
      return assert(system:process(first)).observation == a.observation and a:alive()
      """
    Then I get the value true

  Scenario: A process that has exited reads as nothing, keeps the name it had, and is not signalled
    Given a new system
    And a running child process "child"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local stale = assert(system:process(child))
      if not stale:alive() then return "it was not there" end
      assert(stale:kill())
      wait(300)
      local _, killed = stale:kill()
      local _, pinned = stale:pin()
      if killed == nil or killed.kind ~= "process_gone" or pinned == nil or pinned.kind ~= "process_gone" then
        return "a gone process was signalled or pinned"
      end
      wait(300)
      assert(system:refresh_processes())
      return not stale:alive() and stale:memory() == nil and stale:cpu_usage() == nil
        and stale:command() == nil and stale.name ~= "" and system:process(child) == nil
        and #stale:children() == 0 and stale:parent_pid() == nil and stale:parent() == nil
      """
    Then I get the value true
