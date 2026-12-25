# Local baseline run — CLBG strict 1:1 kernels (P0.7)

> **EXPLORATORY — NOT A CLAIM.** Host C compiler is **clang 21.1.8** (`clang-21`), not the pinned claim-grade `clang-23`; Blood `v0.0.17` is unavailable; the shared host load gate failed. Workloads are strict 1:1 ports (`workload_tier=strict-1to1`) but receipts are `tier=exploratory`, `claim.claimed=false`, `targets_met=null`. No win/target is claimed; losses are listed below.

Generated from the retained receipts in this directory by the `agent-bench` P0.7 run. All 10 receipts (5 kernels × LLVM `release_fast` + LLVM `checked-release`) pass `./scripts/bench-prove.sh validate --receipts bench/competitive/results/local-baseline-run --host-policy current` (see `logs/validate.txt`).

## Host, toolchain, and run configuration

- **Host:** AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Ubuntu 26.04.1 LTS, kernel 7.0.0-48-generic, governor `performance`, SMT `on`, steal jiffies 0; host fingerprint `4f8f17997b3dd203458568fa7ea138e00c5ac58f17809c08c567357630c08468`.
- **Commit:** head `6d2e95dd6bb3d7d72a4b3d6ee660b29dc5e7526a` (dirty=`true` because P0.7 adds untracked bench files; no commits made). No base-vs-head claim.
- **Chemical LLVM compiler:** `/home/wakaztahir/work/Chemical/chemical/cmake-build-debug/Compiler` version `0.6.10` kind `llvm`, sha256 `6cd2375770e28c44463c47482da537745fd979da4195067d95a3eed2c984427d`.
- **Chemical TCC compiler (extra micro only):** `/home/wakaztahir/work/Chemical/chemical/cmake-build-debug/TCCCompiler` version `0.6.10`, sha256 `d906c7c1b05f6a118b4a2d59d548764131a9d7ce7a122baf7589487868c17036`.
- **Rival/toolchain probe:** clang 21.1.8 (`clang-21`, not clang-23), gcc 15.2.0, rustc 1.96.0, python 3.14.4; Blood/Go unavailable, Goose present but unused for CLBG; clang-23 unavailable (see `logs/doctor.json`).
- **Flags:** Chemical LLVM baseline `--mode release_fast --no-cache`; checked `--checked-release --no-cache`; C `clang -O3 -march=x86-64-v3 -ffp-contract=off -lm` (host clang 21.1.8). Chemical LLVM target is `generic` (no FMA), so C uses `-ffp-contract=off` for matching separately-rounded IEEE-754 results on nbody/spectral/mandelbrot (and uniformly on integer kernels).
- **Scope/method:** single-threaded whole process (fork/exec + wait4 wall time and peak RSS), glibc allocator, system linker, 10 measured runs/arm + 3 warmup/arm per receipt, ABBA order, pinned CPU `11`, 10-run A/A control, exact stdout SHA-256 parity required before timing and verified on every timed run.
- **Load gate:** observed 1-minute load maxima ranged ~1.23–1.37 (baseline) and ~1.58–2.99 (checked); all exceed `max_load_1m=0.5`, so every receipt has `load_ok=false` (exploratory).
- **Safety/runtime audit:** all benchmark Chemical sources have 0 `unsafe`, 0 FFI, 0 raw, 0 asm tokens. Every Chemical binary links unused `pthread_create`/`pthread_join` from std/environment; declared explicitly with `--allow-pthread` (workloads spawn no threads). No forbidden GC/scheduler/BendRT/refcount/unwind/VM symbols/libs; runtime audit passes with that declaration.

## 1. LLVM `release_fast` baseline (exploratory, not claim-grade)

| Kernel | N | Chemical median ms [CI95] | C median ms [CI95] | Ratio Chem/C [CI95] | Verdict | A/A ratio [CI95] | Load max | Parity |
|---|---:|---:|---:|---:|---|---|---:|---|
| `nbody` | 5000000 | 921.057 [918.723, 925.672] | 334.247 [333.783, 334.907] | 2.756 [2.748, 2.770] | `slower` | 1.0012 [0.9979, 1.0072] ok=true | 1.3740 (FAIL) | `9e6262e9c055ce33…`, 13 B, ok=true |
| `spectral-norm` | 2500 | 900.037 [898.101, 903.157] | 315.345 [313.273, 318.048] | 2.854 [2.833, 2.873] | `slower` | 1.0022 [0.9975, 1.0062] ok=true | 1.2324 (FAIL) | `f9d5b5e3eb7657cf…`, 12 B, ok=true |
| `fannkuch-redux` | 10 | 171.275 [170.552, 171.980] | 243.486 [242.606, 244.423] | 0.703 [0.700, 0.707] | `faster` | 0.9904 [0.9766, 1.0012] ok=true | 1.2759 (FAIL) | `26f4debed9b9f8db…`, 27 B, ok=true |
| `mandelbrot` | 4000 | 973.056 [968.364, 976.565] | 938.764 [936.957, 940.446] | 1.037 [1.031, 1.042] | `slower` | 1.0008 [0.9983, 1.0097] ok=true | 1.2710 (FAIL) | `3f891c7f87b1fd12…`, 2000013 B, ok=true |
| `binary-trees` | 16 | 1114.291 [1103.555, 1128.897] | 980.318 [970.519, 985.646] | 1.137 [1.131, 1.150] | `slower` | 1.0072 [0.9970, 1.0167] ok=true | 1.2734 (FAIL) | `649d7d2dd74192ff…`, 359 B, ok=true |

**Ratio geomean (Chemical/C, lower is faster): 1.4549** vs plan geomean target `≤0.95` (stretch `0.90`) — target missed by a wide margin. Fannkuch-redux is faster than our local C reference (`0.703×`) but still misses its RSS/binary-size bars, so it is not a target-met row.

| Kernel | Chemical RSS MiB | C RSS MiB | Chem stripped B (KiB) | C stripped B (KiB) | Chem bin B | C bin B | Chem compile ms | C compile ms | Unsafe/FFI/raw/asm | Runtime audit |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| `nbody` | 1.5625 | 2.3477 | 154240 (150.62) | 14528 (14.19) | 227272 | 16104 | 2988.5 | 119.9 | 0/0/0/0 | ok=true (pthread declared) |
| `spectral-norm` | 1.6914 | 2.4727 | 158336 (154.62) | 14528 (14.19) | 235024 | 16144 | 3097.1 | 108.6 | 0/0/0/0 | ok=true (pthread declared) |
| `fannkuch-redux` | 1.5664 | 2.2227 | 158336 (154.62) | 14552 (14.21) | 231216 | 16256 | 3012.6 | 96.2 | 0/0/0/0 | ok=true (pthread declared) |
| `mandelbrot` | 1.5625 | 2.2188 | 154240 (150.62) | 14528 (14.19) | 227072 | 16144 | 3065.1 | 87.6 | 0/0/0/0 | ok=true (pthread declared) |
| `binary-trees` | 19.6719 | 14.2344 | 158336 (154.62) | 14536 (14.20) | 232656 | 16264 | 3187.1 | 84.9 | 0/0/0/0 | ok=true (pthread declared) |

Notes: `perf` counters were null/Error in all runs (`perf_note` records the probe error, likely permission); no instruction/cycle numbers are claimed. Chemical binaries include ~150–155 KiB stripped of std/environment code and unused pthread symbols, exceeding the 100/105 KiB bars. All C references are simple canonical CLBG implementations compiled same-host; they are not the tuned Blood/clang-23 binaries from the research table.

## 2. LLVM `--checked-release` (P0.5 safety profile) vs baseline

| Kernel | `release_fast` median ms | `--checked-release` median ms | Checked/base | Checked ratio vs C [CI95] | Verdict | Checked RSS MiB | Checked stripped B | Checked compile ms | A/A ok | Parity | Unsafe |
|---|---:|---:|---:|---:|---|---:|---:|---:|---|---|---|
| `nbody` | 921.057 | 927.101 [924.288, 936.080] | 1.007× | 2.762 [2.744, 2.820] | `slower` | 1.5703 | 166528 | 3191.9 | true | ok=true | 0 |
| `spectral-norm` | 900.037 | 963.115 [959.544, 974.234] | 1.070× | 3.020 [2.986, 3.057] | `slower` | 1.6992 | 166528 | 3322.0 | true | ok=true | 0 |
| `fannkuch-redux` | 171.275 | 199.857 [197.813, 200.337] | 1.167× | 0.777 [0.768, 0.780] | `faster` | 1.5742 | 166528 | 3284.3 | true | ok=true | 0 |
| `mandelbrot` | 973.056 | 992.538 [990.487, 995.352] | 1.020× | 1.038 [1.035, 1.040] | `slower` | 1.5664 | 158336 | 3141.8 | true | ok=true | 0 |
| `binary-trees` | 1114.291 | 1130.899 [1123.313, 1154.663] | 1.015× | 1.133 [1.118, 1.156] | `slower` | 19.6797 | 166528 | 3258.3 | true | ok=true | 0 |

**Checked-release ratio geomean vs C: 1.5009.** Each checked receipt recompiled and re-measured its own C arm, so C medians differ slightly from the baseline table; checked/baseline overhead is therefore approximate and includes run-to-run/host-load variation (load was 1.6–3.0 during checked runs). Observed checked overhead: nbody +0.7%, spectral-norm +7.0%, fannkuch-redux +16.7%, mandelbrot +2.0%, binary-trees +1.5% (not a claim-grade safety-overhead measurement). All checked outputs remain parity-exact and all A/A controls pass.

## 3. Target evaluation (all losses published)

Bars below are from `bench/competitive/targets.json` (plan §4.2) and are evaluated by the harness from measured receipts; they are goals, not results.

| Kernel | Target ms (actual) | Time met? | Req. speedup vs C (actual) | Speedup met? | RSS limit (actual MiB) | RSS met? | Stripped limit (actual KiB) | Bin met? | Overall |
|---|---:|---|---:|---|---:|---|---:|---|---|
| `nbody` | ≤178 (921.057) | no (loss) | ≥1.04× (0.3629×) | no (loss) | ≤1.5 (1.5625) | no (loss) | ≤105 (150.62) | no (loss) | **MISSED (loss)** |
| `spectral-norm` | ≤318 (900.037) | no (loss) | ≥1.04× (0.3504×) | no (loss) | ≤1.5 (1.6914) | no (loss) | ≤105 (154.62) | no (loss) | **MISSED (loss)** |
| `fannkuch-redux` | ≤210 (171.275) | YES | ≥1.12× (1.4216×) | YES | ≤1.5 (1.5664) | no (loss) | ≤100 (154.62) | no (loss) | **MISSED (loss)** |
| `mandelbrot` | ≤970 (973.056) | no (loss) | ≥1.05× (0.9648×) | no (loss) | ≤3.4 (1.5625) | YES | ≤100 (150.62) | no (loss) | **MISSED (loss)** |
| `binary-trees` | ≤270 (1114.291) | no (loss) | ≥1.17× (0.8798×) | no (loss) | ≤9.0 (19.6719) | no (loss) | ≤100 (154.62) | no (loss) | **MISSED (loss)** |

No kernel meets all its target checks. Fannkuch-redux meets the median-time and speedup bars against this local simple C reference, but misses RSS (1.5664 vs 1.5 MiB) and stripped size (154.6 vs 100 KiB); the latter is common to all Chemical binaries. Per plan §4.2, geomean target ≤0.95× C and no-kernel-slower-than-1.02× C are both missed. **No claim is made.**

## 4. TCCCompiler extra micro (not a claim; primary timing is LLVM)

| Kernel | TCC compile ms | Stripped B (KiB) | Median ms (5 runs) | RSS MiB | Parity | Runtime audit (allow_pthread) |
|---|---:|---:|---:|---:|---|---|
| `nbody` | 609.3 | 339136 (331.19) | 7734.577 | 1.7070 | ok=true | ok=true |
| `spectral-norm` | 640.0 | 341296 (333.30) | 2776.253 | 1.8086 | ok=true | ok=true |
| `fannkuch-redux` | 623.9 | 331656 (323.88) | 1067.164 | 1.6953 | ok=true | ok=true |
| `mandelbrot` | 627.5 | 329184 (321.47) | 5700.814 | 1.6680 | ok=true | ok=true |
| `binary-trees` | 876.5 | 336680 (328.79) | 3773.511 | 19.6797 | ok=true | ok=true |

TCCCompiler builds all five ports with exact parity and much faster compile time (~0.6–0.9 s vs ~3.0–3.3 s LLVM), but produces larger stripped binaries (~322–334 KiB) and much slower runtime (1.1–7.7 s median). Recorded as an extra micro in `extra/tcc-micro.json`; binaries are not committed.

## 5. Exact parity digests (full)

- `nbody`: `9e6262e9c055ce334b0a857555496545c90e536b87df2c7b30bc3732e06650fa` (13 stdout bytes), matches C arm and `bench.toml expected_sha256`; parity ok true in baseline and checked-release.
- `spectral-norm`: `f9d5b5e3eb7657cf1bbba4cc856651864df9cd9fd9a6be9b9bc5fcbb67150deb` (12 stdout bytes), matches C arm and `bench.toml expected_sha256`; parity ok true in baseline and checked-release.
- `fannkuch-redux`: `26f4debed9b9f8db7609e17f35756a3f72c1d85d40977a4377a1ef34ffc4d4c8` (27 stdout bytes), matches C arm and `bench.toml expected_sha256`; parity ok true in baseline and checked-release.
- `mandelbrot`: `3f891c7f87b1fd1268f19f7d3e82a389d807f95319d04e35cfe594d1fc95e67f` (2000013 stdout bytes), matches C arm and `bench.toml expected_sha256`; parity ok true in baseline and checked-release.
- `binary-trees`: `649d7d2dd74192fff66aa69399dcc95c951567a228b64d7abb74f6dfa8f423c0` (359 stdout bytes), matches C arm and `bench.toml expected_sha256`; parity ok true in baseline and checked-release.
- Mandelbrot PBM bytes are compared exactly as stdout (`P4\n4000 4000\n` + 2,000,000 bitmap bytes = 2,000,013 bytes); `max_diff` is not applicable because byte equality is used.

## 6. Chemical compiler / std quirks and apparent bugs (not fixed here)

1. **Fixed-array reference parameters are miscompiled.** Passing a fixed array as `arr : &[5]int` / `&mut [5]int` reads/writes garbage (probe: `read(&arr)`/`bump(&mut arr)` returned `99690226645751`/`99690226645752` instead of `15`/`65`, LLVM v0.6.10). Worked around by wrapping arrays in a struct (`System { bodies : [5]Body }`) or keeping loops in `main`; reported only, compiler untouched.
2. **Recursive struct drop glue missing for `Option<Box<Node>>`.** A self-referential `Node` without an explicit `@delete` leaked every node: binary-trees N=16 peaked at ~1.38 GB RSS. Adding a safe explicit `@delete` on `Node` that assigns `None` to `left`/`right` restored recursive deallocation and dropped RSS to ~19.7 MiB. Likely compiler auto-destructor cycle limitation; not fixed here.
3. **Float literals do not accept exponent notation.** `4.84143144246472090e+00` etc. fail to parse/lower as a float in v0.6.10; constants were expanded to equivalent decimal literals (same binary64 values, parity exact).
4. **Runtime globals/const arithmetic.** `const SOLAR_MASS = 4.0 * PI * PI` at top level failed with “cannot evaluate expression at runtime outside function body”; `comptime const ... : double = ...` works.
5. **Safe std lacks a safe `sqrt`.** `cstd::sqrt` is `@extern` and requires an `unsafe` call; the safe ports implement a Newton-Raphson `safe_sqrt` (scaling + 6 iterations, parity-exact printed results) for nbody/spectral-norm. This is an adaptation recorded in the source, not a compiler fix.
6. **`import std`/`import environment` links unused pthread symbols.** Every Chemical binary contains `pthread_create`/`pthread_join` references even though these kernels are single-threaded; harness `--allow-pthread` explicitly discloses them and runtime audit passes. This also contributes to ~150–155 KiB stripped binaries (target 100/105 KiB missed).
7. **Minor syntax/std usability quirks:** `using std::vector;` is needed for unqualified `vector<T>` in function parameter types (qualified `&mut std::vector<T>` hit a parser error); `write_stdout` is global rather than under `std::`; variadic/libc `printf`/`fwrite`/`sqrt` all require an unsafe context, so output goes through safe `println`/`std::string`/`write_stdout`.
8. **Harness gaps (not modified):** `run.py` always passes `--mode <chemical.mode>`, so it cannot express `--checked-release` (which rejects `--mode`); `no_cache` in `bench.toml` is ignored (we passed `--chemical-flag=--no-cache`); `bench-prove.sh run` strips `--allow-exploratory`; default compiler resolution picks TCCCompiler (we passed `--chemical-compiler` LLVM explicitly); `rival_source_audit` reports C source as missing due to relative-path handling. Checked-release receipts are generated by the suite-local `scripts/run_checked_release.py`, which reuses the harness unchanged logic for parity/timing/A-A/audits/raw runs and only overrides the compile step and recorded flags; no receipt JSON was hand-edited.

## 7. Honest limitations / unavailable evidence

- **clang-23 unavailable:** all C baselines use host clang 21.1.8 labelled `clang-21`; not claim-grade and not comparable to the searcher/research pin clang-23 numbers.
- **Blood v0.0.17 unavailable:** no Blood measurements; the Blood/C reference bars in `targets.json` are goals only and were not reprovisioned. Goose was not used (CLBG does not need it).
- **Host load gate failed:** shared host load exceeded `0.5` during all runs; timings are exploratory/noisy and ratios are not claim-grade even apart from clang-23/Blood gaps.
- **All targets missed except partial fannkuch bars:** see table; stripped binary sizes miss every bar, RSS misses nbody/spectral/fannkuch slightly and binary-trees substantially, and timing/speedup misses nbody/spectral/mandelbrot/binary-trees vs this simple C reference. Do not cite numbers as wins or as meeting plan bars.
- **No `perf` counters:** `perf stat` unavailable/permission-error in this environment; instructions/cycles are null.
- **No sanitizer/UBSan/ASan run for the ports in this task:** parity + safe-source/runtime audits + harness A/A only; checked-release traps are exercised by the 10-run batches (all exit 0, parity exact) but a full negative/safety suite run is an external release gate.
- **RSS measurement caveat:** peak RSS from `wait4` includes process images/loader; C binaries show ~2.2–2.5 MiB baseline even for tiny outputs, while Chemical shows ~1.56–1.69 MiB (except binary-trees ~19.7 MiB due to larger Node layout/allocator behavior).

## 8. Validator / gate / reproduction status

- `./scripts/bench-prove.sh validate --receipts bench/competitive/results/local-baseline-run --host-policy current` → **PASSED (10 receipt(s))**; only warnings are `head_dirty=true` (exploratory allowed). Log: `logs/validate.txt`.
- Gate is expected to fail closed for claims because every receipt is `tier=exploratory`, targets are unmet, and load_ok=false; we did not request a claim. A/A controls pass in all 10 receipts; parity passes in all 10; source unsafe/FFI/raw/asm = 0; runtime audit ok with explicit `--allow-pthread`.
- Commands used:

```bash
cd chemical
./scripts/bench-prove.sh doctor --out bench/competitive/results/local-baseline-run/logs/doctor.json
for k in nbody spectral-norm fannkuch-redux mandelbrot binary-trees; do
  ./scripts/bench-prove.sh run --suite clbg-kernels --workload "$k" \
    --out bench/competitive/results/local-baseline-run \
    --chemical-compiler "$PWD/cmake-build-debug/Compiler" \
    --chemical-flag=--no-cache --allow-pthread --allow-exploratory
done
python3 bench/competitive/suites/clbg-kernels/scripts/run_checked_release.py --out bench/competitive/results/local-baseline-run/checked-release
python3 bench/competitive/suites/clbg-kernels/scripts/run_tcc_micro.py --out bench/competitive/results/local-baseline-run/extra/tcc-micro.json
./scripts/bench-prove.sh validate --receipts bench/competitive/results/local-baseline-run --host-policy current
```

Raw samples (all measured runs, warmup excluded from stats, AA samples) are retained under `raw/` and `checked-release/raw/`; receipt JSONs are in this directory and `checked-release/`.

