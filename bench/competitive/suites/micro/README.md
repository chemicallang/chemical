# Micro suite

Tiny smoke workloads for the competitive harness (`P0.3`/`P0.4`). They verify
harness wiring and honest reporting; they are **not** market claims.

| Workload | Purpose | Tier | Notes |
|---|---|---|---|
| `hello` | CLI startup wall time, peak RSS, stripped binary size, parity | `exploratory` | Chemical `import std` + `println("hello world")` (0 `unsafe`/FFI/raw/asm tokens in benchmark source) vs C reference compiled with host clang labelled by version. Targets: ≤5 ms spawn-to-exit, ≤2 MiB RSS, ≤64 KiB stripped TCC binary (from plan §4.2). Even target misses are recorded as losses. |
| `checked-overflow` | Placeholder for checked-release overflow/trap policy | `exploratory` | `placeholder = true` until P0.5 wires the opt-in checked profile and `@overflow(wrap)`. `bench-prove run` writes an honest `status=unavailable` receipt with no timing/size numbers. |

## Running

```bash
./scripts/bench-prove.sh doctor
# Note: current `import std` hello links std's threadpool symbols (pthread_create/
# pthread_join) into the binary even though hello does not use threads. The zero-
# runtime audit catches this; pass --allow-pthread to explicitly declare/record it
# in the exploratory receipt (never hide it; it is a P0.3 finding to follow up).
./scripts/bench-prove.sh run --suite micro --workload hello --allow-pthread \
  --allow-exploratory --out bench/competitive/results/local-micro
# placeholder -> unavailable receipt (no claim):
./scripts/bench-prove.sh run --suite micro --workload checked-overflow \
  --out bench/competitive/results/local-micro
```

The latest exploratory smoke run against host clang (clang 21, not pinned
clang-23) measured ~0.66 ms startup and ~1.54 MiB peak RSS (targets met) but a
241,224 B stripped TCC debug binary (target ≤64 KiB missed; recorded as a loss).
That is diagnostic only, never a claim. Without `--allow-pthread` the receipt
is still written but fails zero-runtime validation because of the linked
pthread symbols above.

Host `clang` may be clang 21 rather than the claim-grade pinned clang-23; the
receipt records the actual version and `pinned_match=false`, forcing the tier
to remain `exploratory`. Rival compiler missing = `unavailable`, never zero.
Every `status=ok` receipt keeps records of parity digest, A/A control, CPU
pinning, load, all raw samples, zero-runtime symbol/lib audit, and safe-tier
source token audit.
