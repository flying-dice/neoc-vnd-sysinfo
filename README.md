# neoc-vnd-sysinfo

[![Live CI status](https://github.com/flying-dice/neoc-vnd-sysinfo/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/flying-dice/neoc-vnd-sysinfo/actions/workflows/ci.yml)

<a href="https://github.com/flying-dice/neoc-vnd-sysinfo/actions/workflows/ci.yml">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/flying-dice/neoc-vnd-sysinfo/metrics/dashboard.dark.svg">
    <img alt="Module health dashboard from this repository's metrics branch" src="https://raw.githubusercontent.com/flying-dice/neoc-vnd-sysinfo/metrics/dashboard.light.svg" width="420">
  </picture>
</a>

The dashboard image is read from this repository's dedicated `metrics` branch. That branch holds a verified snapshot:
the coordinator populates it manually, after hosted CI, using the real released standalone reporter. Automatic
publishing by the shared NeoC metrics publisher (NeoC pull request #127) awaits a compatible workflow. No figures are
copied into this README. The CI badge above is live.

`sysinfo` is a native [NeoC](https://github.com/flying-dice/neoc) module: what the machine is doing (processor, memory,
swap, disks, network, host) and the processes on it, over the [`sysinfo`](https://crates.io/crates/sysinfo) crate, with
the platform's own process identity and signals (a `pidfd` on Linux, a process handle on Windows) so that a signal
reaches the process you observed and no other. It ships as a shared library (`neoc-sysinfo.so`, `.dylib` on macOS) that
`neoc` loads with `require("@sysinfo")`. It is the `vnd:sysinfo` module of earlier NeoC releases, ported to the native
ABI: the same API, behaviour and typed errors (the old source is in this repository's history, see
[Moving from `vnd:sysinfo`](#moving-from-vndsysinfo)).

```luau
local sysinfo = require("@sysinfo")   -- an alias for the library, see "Get the library"

local system = assert(sysinfo.system())
print(system:cpu().usage)                -- nil: a load is measured between two refreshes, not guessed
-- (wait at least sysinfo.MIN_CPU_INTERVAL_MS)
assert(system:refresh_processes())
print(system:cpu().usage)                -- 7.5

local me = assert(system:process(1234))
print(me.name, me:cpu_usage(), me:memory())
assert(me:terminate())                   -- asks (SIGTERM); me:kill() is the forced stop
```

## The API

The declarations are in [`types/sysinfo.d.luau`](types/sysinfo.d.luau), generated from the Rust signatures, and every
function's doc comment in [`src/lib.rs`](src/lib.rs) says what it does. The rules, which are the module's:

- **A `System` is a reference to what was last measured, and reading is not measuring.** `refresh_*` measure; `cpu`,
  `memory`, `swap`, `disks`, `networks`, `host`, `process` and `processes` only read what the last refresh left. A script
  owns its own clock.
- **Sampling.** A load is a difference between two moments, so a first reading is `nil`, not `0`: per process, per core,
  per disk and per network interface. A refresh sooner than `sysinfo.MIN_CPU_INTERVAL_MS` after the last is refused as
  `too_soon` (with `retry_after_ms`).
- **A process is a reference too.** A `Process` names the process observed: its PID *and* its start time (and, on Linux
  and Windows, a finer one). A getter reads that process or is `nil` when it is gone; `terminate()` and `kill()` act on
  it and on no other. `pin()` holds the native reference until `release()`; `binding()` says what binds a signal
  (`pidfd`, `process_handle`, or `start_time`, where the platform has nothing to hold and a small gap is left).
- **Signals.** `terminate()` asks (`SIGTERM`) and is never turned into `kill()`; Windows has no such request, so there it
  is `unsupported`. A script cannot signal the process it runs in (`own_process`).
- **Failures** are the typed `Error`: `too_soon`, `process_gone`, `pid_reused`, `own_process`, `permission_denied`,
  `unknown_identity`, `released`, `unsupported`, `failed`. A script reads `err.kind`. A reading that is not there (not
  sampled yet, not reported by the platform, a process that is gone) is `nil`, never `0` and never an error.
- **On Linux `processes()` lists a process's threads too**, under the same command line, as the `sysinfo` crate does.

**What differs from `vnd:sysinfo`: a call blocks.** A native module cannot yield, so a refresh, a `pin` or a signal runs
on the calling thread and the script waits for it (they are reads of the platform's files and one signal call; no
runtime is needed, and the module starts none). Other coroutines of the same script do not run meanwhile.

## What the grant means

A native library has the process's full power. A script that holds `sysinfo` can read every process the user can see
(its command line, executable and owner included) and can end any process the user may signal (`kill()`, and
`terminate()` on Linux and macOS). Give the grant only to the apps that need it, and trust where the file came from (the
`.sha256` checks the archive against its download, not its publisher).

## Benchmarks

The kit benches `memory`, `host` and `cpu` under neoc against the same readings through Lute's own `@lute/system`
(libuv), on the pinned Lute 1.0.0, in `bench/bench.lua` and `bench/bench.lute.luau`. Lute reads the machine on every
call and a `System` reads what it last measured, so each side measures and then reads: `memory` is `refresh_memory()` and
`memory()` against `totalMemory()` and `freeMemory()`, and both sides must agree on the machine's total memory in whole
mebibytes.

- `memory` and `cpu` are gated at the kit's 1.5x, warning over 1.1x.
- `host` is measured and reported but **not gated**: `host()` reads seven facts (name, OS, OS and kernel versions,
  architecture, uptime, boot time) and `@lute/system` offers two of them, so it is not the same work.
- Processes, disks, networks, `pin` and the signals have **no reference**: Lute has nothing like them. The unit benches
  (`benches/units.rs`) count their instructions, next to floors that run the `sysinfo` crate's own calls without the
  module.

The measured times are in each run's `bench.md`, which the kit writes and CI uploads, and on the dashboard above once it
is published; this README copies none of them.

## Get the library

Each release has one archive per machine, with a `.sha256` next to it. Download it once per machine, into a `native/`
folder in your project:

| machine | `t` | `e` |
|---|---|---|
| Linux x86-64 | `x86_64-unknown-linux-gnu` | `so` |
| Linux arm64 | `aarch64-unknown-linux-gnu` | `so` |
| macOS arm64 | `aarch64-apple-darwin` | `dylib` |
| macOS x86-64 | `x86_64-apple-darwin` | `dylib` |

```sh
v=0.1.0 t=x86_64-unknown-linux-gnu e=so   # your machine's row
a=neoc-sysinfo-$v-$t.tar.gz
u=https://github.com/flying-dice/neoc-vnd-sysinfo/releases/download/v$v
curl -fsSLO "$u/$a" && curl -fsSLO "$u/$a.sha256" && shasum -a 256 -c "$a.sha256" &&
  mkdir -p native && tar xzf "$a" -C native "neoc-sysinfo.$e" "types/sysinfo.d.luau" &&
  mv "native/neoc-sysinfo.$e" "native/sysinfo.$e" && rm "$a" "$a.sha256"
```

Nothing is unpacked unless both downloads succeed and `shasum` prints `OK`. Alias the library in your project's
`.luaurc` (`{ "aliases": { "sysinfo": "./native/sysinfo" } }`), require it as `require("@sysinfo")`, and grant it by its
library name, in the project's `neoc.json` (`{ "allow": ["sysinfo"] }`) or on the command line:
`neoc run --allow sysinfo main.luau`. The older bare-name lookup (`require("sysinfo")` with `LUA_CPATH`) still works in
NeoC v0.3.0 but is deprecated and retired after it. Don't commit `native/`. NeoC v0.3.0 does not support native modules
on Windows. [NeoC's native-modules guide for v0.3.0](https://github.com/flying-dice/neoc/blob/v0.3.0/_docs/native-modules/neoc.md)
has the rest.

The archive's declarations, now at `native/types/sysinfo.d.luau`, declare `require("sysinfo")` only, so luau-lsp rejects
`require("@sysinfo")` with them as they are. Leave that file as it is and give luau-lsp a copy that also accepts the
alias, in place of it:

```sh
awk '{ print } $0 == "declare require: ((path: \"sysinfo\") -> sysinfo)" { printf "\t& ((path: \"@sysinfo\") -> sysinfo)\n" }' \
  native/types/sysinfo.d.luau > sysinfo.alias.d.luau
```

## Develop

Every check runs in the neoc module kit, the image of the NeoC version this module builds against, from the repository
root (use a cache volume of this module's own). It builds what it tests and writes reports to `bench/out/`:

```sh
kit() { docker run --rm -v "$PWD:/work" -v neoc-kit-cache-sysinfo:/cache ghcr.io/flying-dice/neoc-module-kit:0.3.0 "$@"; }
kit doctor --strict             # the pins and the DRY rules, as CI checks them; builds nothing
kit spec                        # bench against Lute, then every feature against the built library
kit spec --coverage --no-bench  # feature coverage, through the Gherkin features alone
kit coverage-units              # unit coverage, through the unit tests alone
kit lint                        # rustfmt's default style and clippy -D warnings
kit units -- --save-baseline=before                      # instructions per call; then -- --baseline=before
```

The bench reference is Lute 1.0.0: give the kit the optimised release binary in `LUTE` (`-e LUTE=/path -v /path:/path:ro`)
as the kit's README says. `NEOC_REGENERATE=1 cargo test --no-default-features --lib` rewrites the declarations after an
API change.

The spec starts child processes of its own (a `sleep`, and a shell that ignores `SIGTERM`) and signals only those; the
unit tests do the same. Neither signals, reads or changes anything else on the machine.

The two agent skills of the template come with the repository (`git clone --recurse-submodules`, or
`git submodule update --init` in a clone), linked for Claude Code from `.claude/skills/`.

**Coverage gaps.** The kit's two coverage gates ask for 100% of `src/` lines, which this module does not yet reach. What
the unit tests and the features do not run is platform-specific and cannot run on a Linux CI machine: `terminate`'s
`unsupported` on Windows, the Windows and non-Linux backends in `src/native.rs`, the fall-back to the start-time check
on a kernel older than 5.3 (no `pidfd_open`), the system's own errors from `pidfd_open` and a signal call, and the
mapping of process statuses and disk kinds the CI machine's processes never have (the unit tests map every one, but the
features never meet them).

## NeoC version

This module builds against NeoC v0.3.0, pinned in four places that the kit refuses to see differ: `neoc-module` and
`neoc-module-spec` in `Cargo.toml` (`tag = "v0.3.0"`, locked in `Cargo.lock`), `ci.yml` (`native-module-ci.yml@v0.3.0`
with `neoc: 0.3.0`), `release.yml` (`native-module-release.yml@v0.3.0` with `neoc: 0.3.0`) and the kit image (`:0.3.0`,
above). To move to a newer NeoC, change all of them together and run `cargo update -p neoc-module -p neoc-module-spec`,
then regenerate the declarations and run every check.

## Moving from `vnd:sysinfo`

`vnd:sysinfo` was linked into `neoc` and loaded with `require("vnd:sysinfo")`. This is the same module as a native
library, so callers change in three places:

1. **Require it through an alias**: `require("@sysinfo")`, after [getting the library](#get-the-library) and aliasing it
   in `.luaurc`. The old built-in name is gone.
2. **Grant it by the library's name**: `--allow sysinfo` or `{ "allow": ["sysinfo"] }`, not the old module grant.
3. **Calls block.** `system()`, the `refresh_*` functions, `pin()`, `terminate()` and `kill()` were async and yielded
   to the scheduler while they waited; now they return when done and nothing else of the script runs meanwhile. Code
   that called them the same way keeps working; code that relied on other tasks making progress during a call does not
   get that.

The declared type names are now `sysinfo_Error`, `sysinfo_Process` and so on (they were `vnd_sysinfo_...`).

The old source is not in the tree: it is in git history. With `M` the commit that moved the crate into `_legacy/`
(`a7e3af3`, "Move everything into _legacy"), `git show M^:src/lib.rs`, `git show M^:src/native.rs` and
`git show M^:src/tests.rs` are the module's code and tests as they were, and `git log -- _legacy` finds the rest. The
port keeps `src/native.rs` with only the paths of the modules it names changed (and formatted to rustfmt's default style), and ports `src/lib.rs` and the tests
without changing what the module does: the async functions became plain ones, the runtime is gone (`tokio` is no longer
a dependency), and the tests, which ran under `#[tokio::test]` on the NeoC workspace's engine, run with Luau embedded
through `neoc_module::testing`.

## Releasing

A release is built by `release.yml` (NeoC's reusable workflow) for Linux x86-64 and arm64 and macOS arm64 and x86-64:
it builds the library, checks it with NeoC v0.3.0's `neoc`, packages `neoc-sysinfo-<version>-<target>.tar.gz`
(the library, `types/sysinfo.d.luau`, `manifest.json`) and its `.sha256`, specs each unpacked archive, and on a tag
`v<version>` (`Cargo.toml`'s version) attaches them to the GitHub release.

- **Tag a version not yet released.** `Cargo.toml` says `0.1.0`. No release of this repository had been published when
  this port was made (`gh release list` showed none), so `v0.1.0` is the first; after it, change `version` before
  tagging again. A release that exists is never overwritten and its assets are never removed or replaced: ship a new tag.
- Running `release.yml` by hand against `main` is a packaging rehearsal: it builds and checks the archives and publishes
  nothing, since only a tag publishes.
- Change `Cargo.toml`'s `version`, the pins above and the tag together.

## Licence

MIT or Apache-2.0, at your option, as NeoC: [LICENSE-MIT](LICENSE-MIT), [LICENSE-APACHE](LICENSE-APACHE).
