# CLBG strict 1:1 kernels (P0.7 local exploratory baseline)

This suite contains five Computer Language Benchmarks Game kernels ported
**strictly 1:1** to safe Chemical (0 `unsafe`/FFI/raw/asm tokens in benchmark
sources) with C reference drivers. The workload tier is `strict-1to1`, but
every local receipt/report is labelled **`exploratory`**: the host only has
clang 21.1.8 (not the pinned claim-grade clang-23 / `pins.toml` pin), Blood
v0.0.17 is unavailable, and the shared host's 1-minute load exceeded the 0.5
gate during recording. Nothing here is a market claim or a met target.

## Layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: workloads, N, parity digests, flags, safety/runtime audit requirements. |
| `<kernel>/bench.toml` | Per-workload harness config consumed by `bench/competitive/harness/run.py`. |
| `<kernel>/chemical/chemical.mod`, `chemical/src/main.ch` | Safe Chemical port (0 `unsafe`; uses `import std` and `import environment` for safe argv parsing). |
| `<kernel>/c/main.c` | Strict 1:1 C reference compiled by host clang (labelled `clang-21`). |
| `scripts/run_checked_release.py` | Suite-local driver for `--checked-release --no-cache` receipts. |
| `scripts/run_tcc_micro.py` | Extra micro: TCCCompiler compile time/size/parity/runtime. |
| `../../results/local-baseline-run/` | Receipts, raw runs, TCC micro JSON, validation log, doctor JSON, summary. |

## Workloads (N and parity)

| Kernel | N | Chemical default / CLI | Parity (exact stdout SHA-256) | C flags |
|---|---:|---|---|---|
| `nbody` | 5,000,000 | `5000000` or `argv[1]` | `9e6262e9c055ce334b0a857555496545c90e536b87df2c7b30bc3732e06650fa` (13 B) | `-O3 -march=x86-64-v3 -ffp-contract=off -lm` |
| `spectral-norm` | 2500 | `2500` or `argv[1]` | `f9d5b5e3eb7657cf1bbba4cc856651864df9cd9fd9a6be9b9bc5fcbb67150deb` (12 B) | same |
| `fannkuch-redux` | 10 | `10` or `argv[1]` | `26f4debed9b9f8db7609e17f35756a3f72c1d85d40977a4377a1ef34ffc4d4c8` (27 B) | same |
| `mandelbrot` | 4000 | `4000` or `argv[1]` | `3f891c7f87b1fd1268f19f7d3e82a389d807f95319d04e35cfe594d1fc95e67f` (2,000,013 PBM bytes) | same |
| `binary-trees` | 16 | `16` or `argv[1]` | `649d7d2dd74192fff66aa69399dcc95c951567a228b64d7abb74f6dfa8f423c0` (359 B) | same |

Harness runs invoke binaries with no arguments; both arms default to the same
required N. Both arms optionally accept the same positive integer N as
`argv[1]` (Chemical parses it through safe `environment::args()`).

## Fairness / scope

- Same host, same process scope (spawn-to-exit wall time via `fork/exec` +
  `wait4`), single-threaded, glibc allocator, system linker.
- Chemical built with LLVM `cmake-build-debug/Compiler` (`--mode release_fast
  --no-cache`, plus `--checked-release --no-cache` receipts). TCCCompiler
  extra micro uses `--mode release_fast --no-cache`.
- **FMA policy:** C is compiled with `-ffp-contract=off`; Chemical's LLVM
  target is `generic` (no FMA), so both evaluate separately-rounded IEEE-754
  operations. Parity is exact byte-for-byte stdout equality on all five
  kernels, including full PBM bytes for mandelbrot.
- Safe-tier source audit: harness counts `unsafe`, FFI (`@extern`/`extern`),
  raw pointer and `asm(` tokens after stripping comments/strings; all are 0
  in benchmark Chemical sources.
- Zero-runtime audit: `import std` / `import environment` pulls unused
  `pthread_create`/`pthread_join` symbols into every Chemical binary (known
  P0.3 finding). Runs pass `--allow-pthread` to declare this explicitly and
  disclose it; the workloads are single-threaded and create no threads.
  No forbidden GC/scheduler/BendRT/refcount/unwind/VM symbols or libs are
  present.

## Commands used

```bash
cd chemical
./scripts/bench-prove.sh doctor --out bench/competitive/results/local-baseline-run/logs/doctor.json
./scripts/bench-prove.sh run --suite clbg-kernels --workload <k> \
  --out bench/competitive/results/local-baseline-run \
  --chemical-compiler "$PWD/cmake-build-debug/Compiler" \
  --chemical-flag=--no-cache --allow-pthread --allow-exploratory
python3 bench/competitive/suites/clbg-kernels/scripts/run_checked_release.py \
  --out bench/competitive/results/local-baseline-run/checked-release
python3 bench/competitive/suites/clbg-kernels/scripts/run_tcc_micro.py \
  --out bench/competitive/results/local-baseline-run/extra/tcc-micro.json
./scripts/bench-prove.sh validate --receipts bench/competitive/results/local-baseline-run --host-policy current
```

Harness gaps found (harness files not modified): `run.py` always passes
`--mode <chemical.mode>`, so it cannot express `--checked-release`
(`bench-checked-release` receipts are produced by the suite-local script that
reuses harness parity/timing/A-A/audit/raw-run logic and only overrides the
compile step and recorded flags); `bench.toml` `no_cache` is ignored, so
`--chemical-flag=--no-cache` is passed explicitly; `bench-prove.sh run`
strips `--allow-exploratory` before forwarding; `rival_source_audit` defaults
to a path relative to the kernel directory and reports its C file as missing.

## Results

See `bench/competitive/results/local-baseline-run/summary.md` for the
exploratory tables, target-gap losses, compiler quirks, and limitations.
Do not cite those numbers as claims.
