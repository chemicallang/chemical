# Compile-scale suite (P0.8 baseline)

Reproduces the Blood-style compile-scale benchmark shape from research §9.5 and
plan §4.2: **50 packages in a linear dependency chain, ~1.045M non-blank LOC at
large scale, strictly monomorphic `u64` functions**. This directory contains the
deterministic generator, multi-toolchain runner, summarizer, and manifests/manifest
configuration. Generated 1M-LOC source trees are **never committed**; they are
regenerated into `/var/tmp` scratch from the salt and generator hash.

**All results here are `exploratory` / not a claim.** Blood v0.0.17, Go 1.27.4
and clang-23 are unavailable on this host, Cargo/Rust is the host 1.96.0
fallback (reference pin 1.100.1), and runs were not CPU-pinned (default
parallelism on 12 vCPUs, with some load >0.5). Target bars are goals, not
measured claims. See `bench/competitive/results/compile-baseline/summary.md`.

## Layout

| Path | Purpose |
|---|---|
| `generator.py` | Deterministic Python-stdlib generator for Chemical (`.ch` + `chemical.mod`) and Rust/Cargo equivalent; `--scale small|medium|large`, `--language chemical|rust`, `--salt`, `--out`; writes `manifest.json`. Go is not generated because Go is absent on this host. |
| `runner.py` | Cold/warm/edit/negative/build runner for `chemical-llvm`, `chemical-tcc`, `cargo`; wait4 wall/user/sys/peak-RSS, isolated caches/env, edit restore, output parity, raw logs, receipts. |
| `summarize.py` | Builds `summary.md` from receipts/manifests/targets. |
| `bench.toml` | Suite manifest: generator semantics, scales, workflows, targets, pins, commands, caveats. |
| `../../results/compile-baseline/` | `summary.md`, `receipts/`, `raw/`, `logs/`, `manifests/`, `config*.json`, `host.json`, `validate.txt`. |

## Generator semantics and exact counts

The generator emits **50 packages** `pkg_00`..`pkg_49` in a linear dependency
chain (`pkg_XX` imports/depends on `pkg_{XX-1}`; the root `app` imports/depends
on `pkg_49`). Each package has its own `chemical.mod` (`module pkg_XX`,
`source "src"`, relative import of previous package) and `src/entry.ch` call
chain, plus split function files `src/f_NN.ch`; Rust emits the equivalent Cargo
workspace (`pkg_XX/Cargo.toml`, `src/lib.rs`, split `src/f_NN.rs`, root
`Cargo.toml` workspace + `app` binary crate). There are **no generics, traits,
macros, async, or non-`u64` function types**.

Every generated function has the same language-independent arithmetic plan:

- `a : u64, b : u64` → `u64`
- `var x = a ^ b`, `var y = b + C0`
- 15 rounds of `x = x * Ck + y`, `y = y ^ (x >> Sk)`, `x = x + y`
- deterministic extra `x = x + Ce` statements distributed round-robin so the
  exact scale non-blank LOC target is hit in both languages
- `return x ^ y`

Constants are derived from SHA-256 of `salt|package|function|tag|index`; `--salt`
therefore changes header comments and every constant, so different salts give
different source tree hashes and expected outputs. `--salt` is recorded in every
manifest. File header comments identify package/file/salt, and `manifest.json`
records source tree SHA-256, per-file SHA-256, generator SHA-256, counts, edit
targets, and expected stdout/result.

Counts (non-blank `.ch` for Chemical, non-blank `.rs` for Rust; `.mod` and
`Cargo.toml` excluded):

| Scale | Packages | Functions/pkg | Files/pkg | Funcs/file | Function count | Non-blank LOC | Salt-independent policy |
|---|---:|---:|---:|---:|---:|---:|---|
| small | 50 | 8 | 2 | 4 | 400 | 21,000 | exact asserted by generator |
| medium | 50 | 80 | 10 | 8 | 4,000 | 210,000 | exact asserted by generator |
| large | 50 | 400 | 25 | 16 | 20,000 | **1,045,000** | exact asserted by generator |

Each generated file contains `total_source_lines` = non-blank lines (no blank
lines are emitted) plus `manifest.json`. The generator raises an error if the
rendered count differs from the scale target. Exact hashes for the baseline run
(`salt=compile-baseline-v1`) are in `results/compile-baseline/manifests/` and
`summary.md`; source tree hashes differ by language because of language syntax
/ Cargo harness lines, while both have the same function count and exact LOC.
The semantic body operations and constants are shared; Rust uses `wrapping_*`
to guarantee identical u64 wrap semantics in dev/release builds, and Chemical
uses `u64`-suffixed literals.

## Workflows

Priority order in the runner is checks, cold dev build, incremental dev builds,
warm no-op dev build, cold release build, test-mode check, cold-load proxy,
unavailable leaf-single-test.

| Workflow | Chemical command | Cargo equivalent |
|---|---|---|
| `cold-check` | `<compiler> app/chemical.mod --check -o out/check.bin` (fresh cache/env) | `cargo check --workspace --offline` (fresh target/env) |
| `warm-noop-check` | same after unmeasured setup pass | same after setup pass |
| `leaf-body-edit-check` | commutative `u64` add edit in `pkg_49_fn_0000` | same edit in `pkg_49/src/f_00.rs` |
| `mid-body-edit-check` | same edit in `pkg_25_fn_0000` | same edit in `pkg_25/src/f_00.rs` |
| `comment-edit-check` | header comment edit only in leaf file | same |
| `signature-break-check` | add 3rd param to `pkg_25_entry`, callers unupdated; expects non-zero type/arity error | same, expects rustc `E0061`/type error |
| `cold-dev-build` | `--mode debug -o out/dev.bin` | `cargo build --workspace` (dev profile) |
| `leaf-dev-build` | `--mode debug` after leaf body edit; execute + stdout parity | cargo build dev after leaf body edit + execute |
| `mid-body-edit-dev-build` | `--mode debug` after mid body edit; execute + stdout parity | cargo build dev after mid edit + execute |
| `warm-noop-dev-build` | `--mode debug` on warm cache | cargo build dev on warm target |
| `cold-release-build` | `--mode release_fast` | `cargo build --workspace --release` |
| `warm-noop-test` | `--check --test` | `cargo test --workspace --no-run --offline` |
| `cold-load` | `--check --no-cache` (fresh cache/env; proxy for Blood cold-load) | cargo check fresh target/env |
| `leaf-single-test` | **unavailable** (no generated test harness) | **unavailable** (no generated tests) |

`leaf` is defined as `pkg_49` (has no library dependents; only `app` depends on
it). `mid` is `pkg_25` (`pkg_26`..`pkg_49` depend on it). This makes leaf vs mid
incremental invalidation meaningful under module-level caching.

Body edits swap a commutative wrapping u64 add (`x = x + y` → `x = y + x`,
Rust `x = x.wrapping_add(y)` → `x = y.wrapping_add(x)`) so behavior/output must
not change; comment edits only change a header comment; signature-break expects
failure and is marked `parity.mode=expected_compile_failure` only when non-zero
exit and a type/arity diagnostic are observed. Build workflows execute the
produced binary and compare stdout SHA-256 exactly to the manifest expected
digest. `--check` emits no binary; its parity records compile success + manifest
expected digest and is cross-checked by the matching dev-build workflows that
actually run the edited binary.

## Runner, cache isolation, timing, and receipts

- **Timing:** whole-process wall time via `fork`/`exec` + `wait4` (includes
  child compiler/linker); records `ru_utime`, `ru_stime`, `ru_maxrss` (peak RSS),
  1-minute load before/after each sample, CPU affinity/vCPUs, host fingerprint
  (shared harness `host_environment`), exact command/cwd, exit code, timeout,
  log paths, hashes.
- **CPU pinning:** intentionally not pinned to a single CPU so compiler/Cargo
  default parallelism (12 vCPUs) is retained; `pinned=false` and
  `affinity_allowed` recorded. Exploratory only; load gate evaluated per sample.
- **Cache/env isolation:** each workflow gets a hardlink copy of the pristine
  generated tree and its own isolated `HOME`/`TMPDIR`/`XDG_*`; Cargo also gets
  isolated `CARGO_HOME` and `CARGO_TARGET_DIR` (host `RUSTUP_HOME` is preserved
  so the rustup shim resolves the toolchain). Cold samples remove Chemical
  `app/build` or Cargo `target` and recreate fresh env dirs before every sample.
  Warm workflows run one unmeasured setup pass and keep only workflow-local
  cache. Each arm/workflow has separate cache/env paths.
- **Edits:** atomic temp-file + `os.replace` (so hardlinks to pristine are not
  mutated), mtime advanced past baseline and prior sample, restored from
  pristine after every sample, restored SHA-256 compared to baseline. Setup or
  compile failures abort that workflow as `error`; timeouts kill the process
  group and record `timeout`/`partial`.
- **Run counts:** baseline used n=3 for small and medium, n=1 for large
  (`--runs-by-scale`), all labelled exploratory. Every raw sample is retained in
  `raw/`; no outlier deletion/cherry-picking.
- **Receipts:** suite-local schema `chemical-compile-scale-baseline.v1`, with
  all plan §3.3-style fields: exploratory tier, labels, commit, compiler/version
  hashes, toolchains, unavailable rivals, flags/scope, generator manifest/hashes,
  environment+host fingerprint, config (runs/order/load/cache isolation/timeouts),
  parity (mode/digest/expected/size/reason), measurements per arm (samples,
  median, CI95, MAD, mean/min/max, peak RSS median/max, CPU ms, per-sample edit
  restore/parity), target evaluation (bar/ratio/gap, met diagnostic only),
  claim (always `claimed=false`, `targets_met=false`), artifacts (commands,
  logs, raw run path+SHA-256), unavailable/partial/error flags. `blood` and `go`
  are recorded `unavailable`, never zero.
- `target_evaluation` pulls bars from `bench/competitive/targets.json` and
  records `ratio_to_target = median/bar` and `gap_ms`; research `recorded`
  values are copied into the table only as reference, clearly labelled
  not-same-host.

## Commands

```bash
cd chemical
# regenerate any scale (writes only to scratch/out; never commit the tree)
python3 bench/competitive/suites/compile-scale/generator.py \
  --language chemical --scale large --salt compile-baseline-v1 --out /var/tmp/cs-large-chem
python3 bench/competitive/suites/compile-scale/generator.py \
  --language rust --scale large --salt compile-baseline-v1 --out /var/tmp/cs-large-rust

# baseline runs (results already recorded under results/compile-baseline)
TMPDIR=/var/tmp/chem-tmp python3 bench/competitive/suites/compile-scale/runner.py \
  --scale small --arms chemical-llvm,chemical-tcc,cargo --runs-by-scale small=3 \
  --out bench/competitive/results/compile-baseline \
  --scratch /var/tmp/chem-compile-scale-main --salt compile-baseline-v1
# ... medium=3, large=1 likewise (exact commands in bench.toml and config*.json)

python3 bench/competitive/suites/compile-scale/summarize.py
./scripts/bench-prove.sh doctor --out bench/competitive/results/compile-baseline/logs/doctor.json
./scripts/bench-prove.sh validate --receipts bench/competitive/results/compile-baseline --host-policy current
```

## Pinned/observed versions

Observed on this host (also in `host.json` and every receipt):

- Chemical LLVM primary: `cmake-build-debug/Compiler`, Chemical v0.6.10,
  355,838,728 B, sha256 `6cd2375770e28c44463c47482da537745fd979da4195067d95a3eed2c984427d`.
- Chemical TCC: `cmake-build-debug/TCCCompiler`, Chemical v0.6.10, 100,964,936 B,
  sha256 `d906c7c1b05f6a118b4a2d59d548764131a9d7ce7a122baf7589487868c17036`.
- Rust/Cargo host fallback: rustc/cargo 1.96.0 (reference pin cargo 1.100.1).
- clang 21.1.8 (label fallback, not pinned clang-23), gcc 15.2.0, Python 3.14.4.
- **Unavailable:** Blood v0.0.17, Go 1.27.4 (so no Go generator/runner output),
  clang-23, pinned native libs, hyperfine.
- Host: AMD Ryzen 5 7430U, 12 vCPUs, 14 GiB RAM, Ubuntu 26.04.1,
  kernel 7.0.0-48-generic; fingerprint in receipts.

## Target bars / honest status

Large research targets (targets.json): leaf check ≤60 ms, mid check ≤60 ms,
signature-break ≤300 ms, comment ≤35 ms, warm check ≤20 ms, warm test ≤35 ms,
leaf dev build ≤600 ms, mid dev build ≤2200 ms, cold dev build ≤30 s, cold
release ≤40 s, cold check ≤14 s, cold load ≤11 s; compiler size goal ≤4 MB /
ceiling 5 MB. **No bar is claimed met**: this is exploratory, missing Blood/Go
same-host and real-world Chemical self-build corpus. Observed ratios/gaps are
in `summary.md` and `target_evaluation` per receipt; the expected finding is a
large gap for Chemical checks because `--check` currently has no persistent
per-module cache, while Cargo shows a warm cache and Chemical dev builds show
working module-level warm cache.

## Caveats / harness gaps

- Blood/Go unavailable; Go generator was not run/faked. Cargo host version
  differs from reference pin. No CPU pinning and load may exceed 0.5.
- `--check` workflow parity is compile success + manifest expected output, not
  an executed binary; runtime checksum for edits is verified by build workflows.
- `warm-noop-test` is Chemical `--check --test` (test-mode check), not an
  executed test suite; `leaf-single-test` is unavailable because the synthetic
  chain has no test harness.
- `cold-load` is a documented proxy (`--check --no-cache` / fresh cargo check),
  not a separate Blood-style load phase.
- Real-world Chemical self-build/std/libs corpus is not run in P0.8; required
  before any claim.
- Shared `scripts/bench-prove.sh validate` recognizes only
  `schema=chemical-bench.v1` (single workload ABBA/rival shape), so these
  suite-local receipts are not validated by it; see `results/compile-baseline/validate.txt`.
- Generator semantics are documented from research §9.5 requirements, not a
  byte-for-byte copy of Blood's generator source; record generator hash/config
  for reproducibility. `--salt` changes constants/comments and expected output.
