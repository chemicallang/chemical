# A1.16 Allocator Micro / Compile-Scale Follow-up (Exploratory)

> **Exploratory receipt; not a market claim.** Host load was above 0.3 for all runs and often above 1.0 (recorded per run below and in raw JSON), so no claim-grade performance target is asserted. Paired ABBA ordering and taskset CPU pinning were used to reduce drift.

- **Task:** A1.16 parallel allocator / parse-check fixes (`agent-compiler-core`)
- **Baseline / worktree:** `8cbc6c6ee` (dirty, no commit created)
- **Release compiler:** `cmake-build-release/TCCCompiler`, 4,329,344 B, sha256 `4ba5ceea…`
- **Pre-change release baseline:** sha256 `d2d6fa64…`, 4,329,344 B
- **Rollback toggle:** `CHEM_DISABLE_PARALLEL_ALLOC=1` selects the shared-mutex/one-shard path; default is per-thread sharded bump arenas.
- **Raw data:** `micro.json`, `compile-*.json`, `old-vs-new.json`, `determinism.json`, `sanitizer-summary.txt`, `size-metrics.txt`, `runtime-audit-*.json`, `receipt.json`.

## 1. Allocator hot-loop micro (ABBA, n=10 per arm, 5 pairs)

Binary: standalone `ast/base/tests/allocator_micro.cpp` + `ast/base/ASTAllocator.cpp` (`g++ -O2`), pinned `taskset -c 0-7`; load1 `10.10` start / `10.10` end.

| Metric | opt (sharded) | off (`CHEM_DISABLE_PARALLEL_ALLOC=1`) | off/opt |
|---|---:|---:|---:|
| single-thread `allocate_size` (ns/op) | 19.968 | 24.343 | 1.219× |
| single-thread `clear` (ns/op) | 3.485 | 3.630 | 1.042× |
| `allocate_with_cleanup` + clear (ns/op) | 13.539 | 18.351 | 1.355× |
| `allocate_str` (ns/op) | 13.516 | 19.133 | 1.416× |
| 8 threads slowest-thread alloc (ns/op) | 25.834 | 1023.553 | 39.620× |
| 8-thread clear (ms) | 2.234 | 2.030 | 0.909× |
| whole micro process wall (ms) | 90.048 | 601.054 | 6.675× |

The parallel row measures the slowest thread under simultaneous allocation from one shared allocator; the rollback path serializes on the global mutex. Full raw samples: `micro.json`.

## 2. Compile-scale follow-up (release TCCCompiler, ABBA n=6 per arm, pinned per job count)

Workloads use the committed P0.8 compile-scale generator tree (`/var/tmp/chem-compile-scale-main/generated/{small,medium}/chemical`), fresh copy/build dir per sample, isolated HOME/TMPDIR/XDG cache, `FILE_ORDER_SEED=1`, sequential (`opt` = default; `off` = `CHEM_DISABLE_PARALLEL_ALLOC=1`). `cold-*` passes `--no-cache`; `warm-*` runs an unmeasured setup pass in the same isolated workdir then times the next run. RSS is wait4 `maxrss_kib` median.

### Small — check

host load1 start/end: 8.70 / 5.97; pin: jobs1→CPU0, jobs4→CPUs0-3, jobs8→CPUs0-7.

| Workflow / jobs | opt median ms (min–max) | off median ms (min–max) | speedup off/opt | RSS opt / off KiB |
|---|---:|---:|---:|---:|
| small/cold-check/jobs=1 | 502.5 (498.4–513.3) | 505.8 (503.3–534.8) | 1.007× | 42408 / 42080 |
| small/cold-check/jobs=4 | 440.2 (430.3–450.0) | 481.5 (475.2–485.3) | 1.094× | 43432 / 42972 |
| small/cold-check/jobs=8 | 417.4 (408.0–421.2) | 461.8 (459.0–467.2) | 1.106× | 45394 / 43738 |
| small/warm-check/jobs=1 | 226.0 (218.7–236.6) | 226.3 (222.1–245.3) | 1.001× | 30550 / 30420 |
| small/warm-check/jobs=4 | 194.9 (184.2–198.8) | 227.6 (223.6–233.9) | 1.168× | 31298 / 31392 |
| small/warm-check/jobs=8 | 186.1 (182.1–190.7) | 218.9 (215.8–238.0) | 1.176× | 32428 / 32398 |

### Small — dev build (`--mode debug_quick`)

host load1 start/end: 4.79 / 3.90; pin: jobs1→CPU0, jobs4→CPUs0-3, jobs8→CPUs0-7.

| Workflow / jobs | opt median ms (min–max) | off median ms (min–max) | speedup off/opt | RSS opt / off KiB |
|---|---:|---:|---:|---:|
| small/cold-dev/jobs=1 | 723.5 (714.4–753.2) | 721.2 (710.0–725.6) | 0.997× | 64012 / 63656 |
| small/cold-dev/jobs=4 | 652.9 (640.9–658.4) | 698.5 (695.7–714.5) | 1.070× | 65186 / 64172 |
| small/cold-dev/jobs=8 | 629.9 (620.9–639.5) | 687.3 (680.2–694.9) | 1.091× | 66970 / 66800 |
| small/warm-dev/jobs=1 | 40.2 (39.0–41.4) | 39.9 (39.4–45.6) | 0.992× | 15910 / 15926 |
| small/warm-dev/jobs=4 | 41.9 (40.3–43.1) | 42.2 (41.5–43.4) | 1.006× | 15822 / 15922 |
| small/warm-dev/jobs=8 | 42.3 (41.2–43.5) | 41.5 (40.8–43.0) | 0.982× | 15778 / 15864 |

### Medium — check

host load1 start/end: 3.67 / 3.89; pin: jobs1→CPU0, jobs4→CPUs0-3, jobs8→CPUs0-7.

| Workflow / jobs | opt median ms (min–max) | off median ms (min–max) | speedup off/opt | RSS opt / off KiB |
|---|---:|---:|---:|---:|
| medium/cold-check/jobs=1 | 1251.2 (1228.6–1373.7) | 1272.3 (1229.9–1406.0) | 1.017× | 101258 / 101124 |
| medium/cold-check/jobs=4 | 1154.6 (1135.5–1183.3) | 1503.2 (1466.9–1526.9) | 1.302× | 102902 / 102588 |
| medium/cold-check/jobs=8 | 1058.7 (1034.9–1151.8) | 1510.8 (1502.5–1565.8) | 1.427× | 104786 / 104684 |

### Medium — dev build (`--mode debug_quick`)

host load1 start/end: 3.57 / 1.72; pin: jobs1→CPU0, jobs4→CPUs0-3, jobs8→CPUs0-7.

| Workflow / jobs | opt median ms (min–max) | off median ms (min–max) | speedup off/opt | RSS opt / off KiB |
|---|---:|---:|---:|---:|
| medium/cold-dev/jobs=1 | 2546.2 (2439.6–2803.7) | 2598.3 (2468.3–2811.9) | 1.020× | 242704 / 242170 |
| medium/cold-dev/jobs=4 | 2272.0 (2222.5–2318.3) | 2588.9 (2548.2–2623.9) | 1.139× | 243924 / 243290 |
| medium/cold-dev/jobs=8 | 2181.7 (2161.5–2211.1) | 2563.5 (2540.3–2595.3) | 1.175× | 248628 / 245476 |

### Medium — warm check/dev

host load1 start/end: 1.54 / 2.98; pin: jobs1→CPU0, jobs4→CPUs0-3, jobs8→CPUs0-7.

| Workflow / jobs | opt median ms (min–max) | off median ms (min–max) | speedup off/opt | RSS opt / off KiB |
|---|---:|---:|---:|---:|
| medium/warm-check/jobs=1 | 856.3 (806.2–877.7) | 863.3 (829.9–886.6) | 1.008× | 92218 / 92054 |
| medium/warm-check/jobs=4 | 742.5 (724.9–766.9) | 1011.8 (994.2–1079.1) | 1.363× | 94062 / 93880 |
| medium/warm-check/jobs=8 | 689.3 (673.1–702.2) | 1076.3 (1036.3–1105.7) | 1.561× | 95818 / 95688 |
| medium/warm-dev/jobs=1 | 87.4 (83.7–106.2) | 85.7 (84.4–102.1) | 0.981× | 53324 / 53382 |
| medium/warm-dev/jobs=4 | 89.2 (88.0–92.4) | 90.5 (89.3–92.9) | 1.015× | 53242 / 53246 |
| medium/warm-dev/jobs=8 | 89.9 (84.4–98.7) | 89.2 (84.1–102.4) | 0.993× | 53260 / 53306 |

### Pre-change release binary vs new release (ABBA n=6 per arm, jobs=8)

| Workflow | old baseline median ms | new opt median ms | old/new | load1 start/end |
|---|---:|---:|---:|---:|
| medium/cold-check/jobs=8 | 1247.0 | 905.0 | 1.378× | 2.82 / 3.19 |
| medium/cold-dev/jobs=8 | 2568.9 | 2239.1 | 1.147× | 3.01 / 3.36 |
| small/cold-check/jobs=8 | 440.2 | 407.0 | 1.082× | 2.89 / 2.82 |
| small/cold-dev/jobs=8 | 622.5 | 577.0 | 1.079× | 3.19 / 3.01 |

Consistent with the same-binary toggle: single-thread/jobs1 is neutral (small check ±0.7% cold, medium check +1.7%, medium dev +2.1%), while parallel jobs 4/8 improve materially (medium cold-check +30.2%/+42.7% vs toggle; +37.8% vs old baseline at jobs8; medium warm-check +36.3%/+56.1%). Cache-hit warm dev builds (~40 ms small / ~90 ms medium) are dominated by fixed startup and are neutral within noise. Peak RSS grows slightly (≤~1.3% on medium cold-dev jobs8, ~3.1 MiB) from bounded per-thread block slack; this is reclaimed by `clear()`/destructor and is not a leak (unit stress cycles verify exact ownership/free semantics).

## 3. Determinism / equivalence

- `jobs=1` release output is byte-identical across **pre-change baseline**, **new optimized**, and **new rollback**: emitted `Translated.c`, compiled binary, and stdout hashes all match (`e5d3e9b8…`, `6642ed57…`, `7d1be386…`); see `determinism.json`.
- `jobs=8` stdout/behavior is identical to `jobs=1` (`7d1be386…` expected compile-scale output) for new opt, new rollback, and old baseline.
- `jobs=8` emitted C/binary are **not** byte-identical between runs (old baseline `jobs8` differs from old `jobs1` and from new `jobs8` as well). This is a pre-existing parallel symres/typecheck nondeterminism/data-race issue (see sanitizer summary: 370 TSAN reports in pre-existing code; allocator has 0 race top frames).  Under deliberate 2-process CPU oversubscription the old baseline produced 1/24 typecheck failures while new passed 24/24; single-process 20× each at jobs4/8 passed for both. The allocator change does not introduce this race and its own unit/thread tests are deterministic and TSAN-clean.

## 4. Sanitizers / race probes

- Targeted `AllocatorTests` (plain, TSAN, ASAN+UBSAN with leak detection): **OK, 0 sanitizer/race reports**, including 8-thread shared-allocator clear cycles, worker merge/move, stale-TLS after clear/address reuse, oversize/alignment, cleanup/destructor order, rollback mode.
- Compiler ASAN probe (`cmake-build-asan/TCCCompiler`, small compile-scale `--check --no-cache --jobs 8`): **rc 0, 0 diagnostics** (wall 6.45 s, RSS 664,460 KiB).
- Compiler TSAN probe (`cmake-build-tsan/TCCCompiler`, same command): **rc 0, 370 pre-existing warnings, 0 with race top frame in `ast/base/ASTAllocator.cpp`/`BatchAllocator.h`**; top sources are parallel `FunctionDeclaration::set_has_usage`/symres (~186), `MIRModule::symbol_region_signature` vector accesses (~157), and generic/AST copy type resolution. Full summary in `sanitizer-summary.txt`.
- `scripts/thread-tsan.sh`: rc 0.

## 5. Suites, builds, size, runtime audit

All builds/tests run with `TMPDIR=/var/tmp/chem-tmp`; full logs under `/var/tmp/a116-*.log` (outside repo).

| Check | Result |
|---|---|
| Debug TCC build (`./scripts/build.sh --tcc`) | exit 0 |
| Debug LLVM build (`./scripts/build.sh --llvm`) | exit 0 |
| Release TCC rebuild (`cmake --build cmake-build-release --target TCCCompiler`) | exit 0 |
| TCC safety suite (`COMPILER_JOBS=4`, runner `--jobs 4`) | **263/263 passed**, 0 failed (~190 s run) |
| LLVM safety suite (`COMPILER_JOBS=4`, runner `--jobs 4`) | **263/263 passed**, 0 failed (~455 s run) |
| TCC libs suite (runner `--jobs 4`) | **1040/1040 passed**, 0 failed (~17 s run) |
| TCC negative suite (`COMPILER_JOBS=4`, runner `--jobs 4`) | **1034/1034 passed**, 0 failed (~601 s run) |
| TCC API suite | **4/4 passed**, 0 failed |
| MIRTests | **`mir_tests: OK (5758 checks)`** |
| AllocatorTests (plain / TSAN / ASAN+UBSAN) | **OK / OK (0 reports) / OK (0 leaks)** |
| Size gate (`./scripts/safety-sharpen-metrics.sh`) | **PASS** — release TCC **4,329,344 B** / 5,000,000 B; stripped 4,329,344 B; file delta **0 B** (text +3,360 B, bss +256 B) |
| Runtime audit (`audit_runtime.py` on small app) | `forbidden_count=0`; strict rc 1 only for pre-existing `pthread_create`/`pthread_join` from `import std`; `--allow-pthread` rc 0 |

Build/test/sanitizer details and limitations are in `docs/memory-safety-a1.16-parallel-allocator.md`.
