Feature: Stop a process, and only the process I saw
  As a script author
  I want to ask a process to stop, or force it to, and be told why when I cannot
  So that nothing is signalled that I did not mean to signal, even if its PID has been given to another process

  Background:
    Given a new system

  Scenario: What the platform can do is declared
    When I run
      """
      local can = sysinfo.capabilities()
      return can.kill and (can.binding == "pidfd" or can.binding == "process_handle" or can.binding == "start_time")
      """
    Then I get the value true

  Scenario: terminate asks the process to stop with SIGTERM
    Given a running child process "child"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      return assert(system:process(child)):terminate()
      """
    Then I get the value true
    And the child process "child" was stopped by SIGTERM

  Scenario: kill stops the process with SIGKILL
    Given a running child process "child"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      return assert(system:process(child)):kill()
      """
    Then I get the value true
    And the child process "child" was stopped by SIGKILL

  Scenario: terminate is never turned into kill
    Given a child process "stubborn" that ignores the request to stop
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local process = assert(system:process(stubborn))
      assert(process:terminate())
      wait(700)
      assert(system:refresh_processes())
      return process:alive()
      """
    Then I get the value true
    And the child process "stubborn" is still running

  Scenario: A process that ignored the request can still be forced to stop
    Given a child process "stubborn" that ignores the request to stop
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local process = assert(system:process(stubborn))
      assert(process:terminate())
      return process:kill()
      """
    Then I get the value true
    And the child process "stubborn" was stopped by SIGKILL

  Scenario: A process seen once is not signalled where a second sighting is needed to tell it apart
    Given a running child process "child"
    When I run
      """
      local process = assert(system:process(child))
      local ok, err = process:kill()
      if sysinfo.capabilities().binding == "start_time" then
        -- no finer identity on this platform: there is nothing a second sighting would confirm
        return ok == true
      end
      return ok == nil and err ~= nil and err.kind == "unknown_identity"
      """
    Then I get the value true

  Scenario: A pinned process is held until it is released, and a signal goes through the hold
    Given a running child process "child"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local process = assert(system:process(child))
      if process:pinned() or process:binding() ~= "start_time" then return "pinned before pin" end
      local binding = assert(process:pin())
      if process:binding() ~= binding or process:pinned() ~= (binding ~= "start_time") then return "pin" end
      if assert(process:pin()) ~= binding then return "pinning twice is not the same hold" end
      return assert(process:kill())
      """
    Then I get the value true
    And the child process "child" was stopped by SIGKILL

  Scenario: A released handle is finished: it signals nothing and is not pinned again
    Given a running child process "child"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local process = assert(system:process(child))
      assert(process:pin())
      process:release()
      local _, late = process:kill()
      local _, again = process:pin()
      return process:released() and not process:pinned() and process:binding() == "start_time"
        and late ~= nil and late.kind == "released" and again ~= nil and again.kind == "released"
        and process:alive()
      """
    Then I get the value true
    And the child process "child" is still running

  Scenario: A new handle to a process whose old handle was released can be pinned
    Given a running child process "child"
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      local old = assert(system:process(child))
      assert(old:pin())
      old:release()
      local fresh = assert(system:process(child))
      return old:released() and not fresh:released() and assert(fresh:pin()) ~= nil and assert(fresh:kill())
      """
    Then I get the value true
    And the child process "child" was stopped by SIGKILL

  Scenario: A script does not signal the process it runs in
    And the system has measured the processes after 300 ms
    And the system has measured the processes after 300 ms
    When I run
      """
      -- the process that runs this script is the one whose command line names it (Linux lists a process's threads
      -- too, under the same command line: the process is the one called neoc)
      local here = string.gsub(debug.info(1, "s"), "^[=@]", "")
      local mine
      for _, process in system:processes() do
        for _, argument in process:command() or {} do
          if argument == here and process.name == "neoc" then mine = process end
        end
      end
      if mine == nil then return "the process running this script was not found" end
      local _, killed = mine:kill()
      local _, asked = mine:terminate()
      return killed ~= nil and killed.kind == "own_process" and asked ~= nil and asked.kind == "own_process"
      """
    Then I get the value true
