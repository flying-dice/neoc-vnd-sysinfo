//! The executable spec: the Gherkin features in `features/`, plus the standard ones neoc-module-spec ships (require,
//! types, performance), run against the built module as a black box by the neoc module kit (`neoc-kit spec`).
//!
//! The scenarios that need a process to look at start one here, in Rust, and hand its PID to the script: a child that
//! sleeps, one that ends when asked to, or one that ignores the request to stop. They only ever signal those children,
//! never any other process. The child of the stale-snapshot scenario stays alive for the script's observations and is
//! stopped through the API; all children are cleaned up when the scenario ends, however it ends.

use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use cucumber::gherkin::Step;
use cucumber::{given, then, when};
use neoc_module_spec::Spec;

/// A child, shared with the thread that reaps it: a process that has ended and is not waited for stays listed as a
/// zombie, and a script that watches it end must see it gone, as it would for a parent that waits for its child.
type Shared = Arc<Mutex<Child>>;

/// What a scenario has built so far: the Luau its Given steps wrote, and the children it started.
#[derive(Default)]
struct Scene {
    lines: Vec<String>,
    children: Vec<(String, Shared)>,
}

impl Drop for Scene {
    fn drop(&mut self) {
        for (_, child) in &self.children {
            let mut child = child.lock().expect("the child is not poisoned");
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

impl Scene {
    fn child(&self, name: &str) -> Shared {
        let (_, child) = self
            .children
            .iter()
            .find(|(called, _)| called == name)
            .unwrap_or_else(|| panic!("the scenario has no child process {name:?}"));
        Arc::clone(child)
    }
}

/// Waits for the child to end and reaps it, as long as the scenario holds it.
fn reap(child: Shared) {
    std::thread::spawn(move || {
        loop {
            let ended = child
                .lock()
                .expect("the child is not poisoned")
                .try_wait()
                .map(|s| s.is_some());
            if ended.unwrap_or(true) || Arc::strong_count(&child) == 1 {
                return;
            }
            std::thread::sleep(Duration::from_millis(25));
        }
    });
}

/// Luau every script of a scenario has: `wait(ms)` really waits (`os.clock` is the monotonic clock in Luau), since
/// the module measures between two moments and a script owns its own clock; and `ended(pid)`, which waits (at most
/// 10 s) until a measurement of its own, never the system under test's, no longer lists the process.
const PRELUDE: &str = "local function wait(ms)\n\
    local start = os.clock()\n\
    while (os.clock() - start) * 1000 < ms do end\n\
    end\n\
    local function ended(pid)\n\
    local deadline = os.clock() + 10\n\
    while os.clock() < deadline do\n\
    if assert(sysinfo.system()):process(pid) == nil then return true end\n\
    wait(50)\n\
    end\n\
    return false\n\
    end\n";

/// The call of a scenario: the Luau its steps wrote, then `body`, run as a function whose results are the call's.
fn script(world: &mut Spec, body: &str) {
    let lines = world.state::<Scene>().lines.join("\n");
    world.call = Some(format!("(function()\n{PRELUDE}{lines}\n{body}\nend)()"));
}

/// A program that does nothing for a minute.
fn sleeper() -> Command {
    let mut command = Command::new("sleep");
    command.arg("60");
    command
}

/// A program that ends, by itself and with success, when it is asked to stop (`SIGTERM`), and otherwise after about
/// two minutes: its end is the script's to choose, so no slow start can outlive it, and none abandoned lingers.
fn obliging() -> Command {
    let mut command = Command::new("sh");
    command.args([
        "-c",
        "trap 'exit 0' TERM; i=0; while [ $i -lt 2400 ]; do sleep 0.05; i=$((i+1)); done",
    ]);
    command
}

/// A program that ignores the request to stop.
fn stubborn() -> Command {
    let mut command = Command::new("sh");
    command.args(["-c", "trap '' TERM; while true; do sleep 1; done"]);
    command
}

fn start(world: &mut Spec, name: &str, mut command: Command) {
    let child = command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .expect("a child process starts");
    let scene = world.state::<Scene>();
    scene.lines.push(format!("local {name} = {}", child.id()));
    let child = Arc::new(Mutex::new(child));
    reap(Arc::clone(&child));
    scene.children.push((name.to_owned(), child));
}

// ---------------------------------------------------------------- the machine and the processes it runs

#[given(regex = r"^a new system$")]
fn new_system(world: &mut Spec) {
    world
        .state::<Scene>()
        .lines
        .push("local system = assert(sysinfo.system())".into());
}

#[given(regex = r#"^a running child process "(\w+)"$"#)]
fn running_child(world: &mut Spec, name: String) {
    start(world, &name, sleeper());
}

#[given(regex = r#"^a child process "(\w+)" that ignores the request to stop$"#)]
fn stubborn_child(world: &mut Spec, name: String) {
    start(world, &name, stubborn());
}

#[given(regex = r"^the system has measured the processes after (\d+) ms$")]
fn measured_after(world: &mut Spec, ms: u64) {
    world
        .state::<Scene>()
        .lines
        .push(format!("wait({ms})\nassert(system:refresh_processes())"));
}

#[given(regex = r#"^a child process "(\w+)" that exits by itself when asked to stop$"#)]
fn obliging_child(world: &mut Spec, name: String) {
    start(world, &name, obliging());
}

// ---------------------------------------------------------------- a call, and what comes back

#[when(regex = r"^I evaluate (.+)$")]
fn evaluate(world: &mut Spec, expression: String) {
    script(world, &format!("return {expression}"));
}

#[when(regex = r"^I run$")]
fn run(world: &mut Spec, step: &Step) {
    let body = step
        .docstring
        .clone()
        .expect("the step has a docstring of Luau");
    script(world, &body);
}

#[when(regex = r"^I get the error kind of (.+)$")]
fn error_kind(world: &mut Spec, expression: String) {
    script(
        world,
        &format!(
            "local ok, err = {expression}\n\
             if ok ~= nil or err == nil then return \"no error\" end\n\
             return err.kind"
        ),
    );
}

// ---------------------------------------------------------------- what the children were left in

/// The child's end, waited for: how it stopped, as the platform says.
fn ended(world: &mut Spec, name: &str) -> std::process::ExitStatus {
    let child = world.state::<Scene>().child(name);
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        if let Some(status) = child
            .lock()
            .expect("the child is not poisoned")
            .try_wait()
            .expect("the child can be waited for")
        {
            return status;
        }
        assert!(
            Instant::now() < deadline,
            "the child process {name:?} did not end"
        );
        std::thread::sleep(Duration::from_millis(20));
    }
}

#[cfg(unix)]
#[then(regex = r#"^the child process "(\w+)" was stopped by (SIGTERM|SIGKILL)$"#)]
fn stopped_by(world: &mut Spec, name: String, signal: String) {
    use std::os::unix::process::ExitStatusExt;
    let want = if signal == "SIGTERM" { 15 } else { 9 };
    let status = ended(world, &name);
    assert_eq!(status.signal(), Some(want), "{name}: {status:?}");
}

#[then(regex = r#"^the child process "(\w+)" is still running$"#)]
fn still_running(world: &mut Spec, name: String) {
    let child = world.state::<Scene>().child(&name);
    let status = child
        .lock()
        .expect("the child is not poisoned")
        .try_wait()
        .expect("the child can be waited for");
    assert!(
        status.is_none(),
        "the child process {name:?} ended: {status:?}"
    );
}

fn main() {
    neoc_module_spec::run(env!("CARGO_MANIFEST_DIR"));
}
