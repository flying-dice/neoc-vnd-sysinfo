//! Unit benches: instructions per call of the module's own functions, counted by callgrind (gungraun), with Luau
//! embedded. Deterministic for the work the module does itself, so a change of 1% there shows; what `sysinfo` and the
//! kernel do varies with the machine (how many processes, disks and interfaces it has), so the floors below isolate
//! it. The neoc module kit runs them (`kit units`, and `-- --save-baseline=NAME` / `-- --baseline=NAME` to compare).
//!
//! Each bench builds its Lua state and its `System` in a setup that is not counted, and returns them, so that dropping
//! them is not counted either.

use std::hint::black_box;

use gungraun::prelude::*;
use neoc_module::mlua::prelude::*;
use si::{CpuRefreshKind, Disks, Networks, ProcessRefreshKind, ProcessesToUpdate, System, Users};

/// A Lua state as neoc sets one up, and the module's table in it.
fn module() -> (Lua, LuaTable) {
    let lua = neoc_module::testing::lua();
    let exports = sysinfo::sysinfo(&lua).unwrap();
    (lua, exports)
}

/// A `System` the module made, to call `method` of.
fn system_for(method: &'static str) -> (Lua, LuaAnyUserData, &'static str) {
    let (lua, exports) = module();
    let system: LuaAnyUserData = exports
        .get::<LuaFunction>("system")
        .unwrap()
        .call(())
        .unwrap();
    (lua, system, method)
}

/// A process handle the module made: the one for this process, which a reading bench then reads.
fn process_for(method: &'static str) -> (Lua, LuaAnyUserData, &'static str) {
    let (lua, system, _) = system_for(method);
    let pid = std::process::id();
    let process: LuaAnyUserData = system.call_method("process", pid).unwrap();
    (lua, process, method)
}

// system: a measured `System` (memory, disks, networks, users and every process read once).
#[library_benchmark]
#[bench::system(setup = module)]
fn system((lua, exports): (Lua, LuaTable)) -> (Lua, LuaTable, LuaValue) {
    let system: LuaValue = black_box(&exports)
        .get::<LuaFunction>("system")
        .unwrap()
        .call(())
        .unwrap();
    (lua, exports, system)
}

// read: what a script reads of the last measurement, which measures nothing.
#[library_benchmark]
#[bench::memory(args = ("memory"), setup = system_for)]
#[bench::swap(args = ("swap"), setup = system_for)]
#[bench::cpu(args = ("cpu"), setup = system_for)]
#[bench::host(args = ("host"), setup = system_for)]
#[bench::disks(args = ("disks"), setup = system_for)]
#[bench::networks(args = ("networks"), setup = system_for)]
#[bench::processes(args = ("processes"), setup = system_for)]
fn read(
    (lua, system, method): (Lua, LuaAnyUserData, &'static str),
) -> (Lua, LuaAnyUserData, LuaValue) {
    let value: LuaValue = black_box(&system)
        .call_method(black_box(method), ())
        .unwrap();
    (lua, system, value)
}

// refresh: the measurements that have no CPU clock, so they can run again at once.
#[library_benchmark]
#[bench::memory(args = ("refresh_memory"), setup = system_for)]
#[bench::disks(args = ("refresh_disks"), setup = system_for)]
#[bench::networks(args = ("refresh_networks"), setup = system_for)]
fn refresh(
    (lua, system, method): (Lua, LuaAnyUserData, &'static str),
) -> (Lua, LuaAnyUserData, LuaValue) {
    let value: LuaValue = black_box(&system)
        .call_method(black_box(method), ())
        .unwrap();
    (lua, system, value)
}

// process: what a script reads of one process, by its handle.
#[library_benchmark]
#[bench::memory(args = ("memory"), setup = process_for)]
#[bench::command(args = ("command"), setup = process_for)]
#[bench::status(args = ("status"), setup = process_for)]
#[bench::alive(args = ("alive"), setup = process_for)]
fn process_read(
    (lua, process, method): (Lua, LuaAnyUserData, &'static str),
) -> (Lua, LuaAnyUserData, LuaValue) {
    let value: LuaValue = black_box(&process)
        .call_method(black_box(method), ())
        .unwrap();
    (lua, process, value)
}

// The floors: the `sysinfo` crate's own calls for the same work, without the module. What is left above them is the
// module's: the lock, the conversion to Luau values and the identity bookkeeping.

// floor_refresh_memory: `refresh_memory` alone.
#[library_benchmark]
#[bench::refresh_memory(setup = System::new)]
fn floor_refresh_memory(mut system: System) -> System {
    black_box(&mut system).refresh_memory();
    system
}

// floor_system: the calls `system()` makes, in the order it makes them (without the identity read it adds per process).
#[library_benchmark]
#[bench::system(setup = module)]
fn floor_system(module: (Lua, LuaTable)) -> ((Lua, LuaTable), (System, Disks, Networks, Users)) {
    let mut system = System::new();
    let disks = Disks::new_with_refreshed_list();
    let networks = Networks::new_with_refreshed_list();
    let users = Users::new_with_refreshed_list();
    system.refresh_memory();
    system.refresh_cpu_specifics(CpuRefreshKind::nothing().with_cpu_usage().with_frequency());
    system.refresh_processes_specifics(ProcessesToUpdate::All, true, ProcessRefreshKind::nothing());
    (module, (black_box(system), disks, networks, users))
}

library_benchmark_group!(
    name = units,
    benchmarks = [
        system,
        read,
        refresh,
        process_read,
        floor_refresh_memory,
        floor_system
    ]
);
main!(library_benchmark_groups = units);
