# A1.9 Local Non-Escaping Closure Stack Optimization Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Safe-tier Chemical benchmark source unsafe token count: `0`.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler` (sha256 `e93abf6b360d6a0c…`)
- Commit: `2bc98e6d100917d879173f21462fec9d285d2365` (dirty=True)
- Source: `bench/competitive/suites/micro/closures/chemical/src/main.ch` (1566 B, 42 lines)
- Load 1m start/max: `5.85` / `5.85` (load_ok=False)
- CPU pin: `0` pinned=True
- Checksums: `{'direct': 40001200000, 'multi': 30000600000}` (opt ok=True, baseline ok=True, parity=True)
- Compile time opt/baseline: `315.8` / `270.8` ms
- Binary opt/baseline: `332476` / `332692` B; stripped `334120` / `334336` B
- Peak RSS opt/baseline: `1812` / `1816` KiB
- Wall time median opt/baseline: `12.77` / `30.41` ms over 6 runs
- Emitted-C workload module audit: opt make2 refs=`0`, malloc calls=`0`; baseline make2 refs=`2`, malloc calls=`0`; ok=True
- Runtime allocation audit: malloc opt/baseline `5` / `300005` (delta `300000`, expected `300000`, match=True)
- Runtime symbol audit strict rc opt/baseline: `1` / `1`; with `--allow-pthread` rc: `0` / `0`

| Phase | Opt median ns | Baseline median ns | Opt/baseline | ns/op (opt / baseline) | Direction |
|---|---:|---:|---:|---:|---|
| direct create+call | 5908510 | 16249026 | 0.364x | 29.54 / 81.25 | opt_faster |
| multi 3 calls | 5065480 | 12361842 | 0.410x | 50.65 / 123.62 | opt_faster |

Directional observations only (no claim; host load recorded above):
- Both arms run the same source and produce identical deterministic checksums.
- Emitted-C audit shows the optimized workload module has no `make2` reference
  (and therefore no capture heap allocation) while the disabled baseline calls `make2`.
- Allocation counter delta equals the 300000 capture environment constructions.
- Internal phase timings are single-process phase timings; host wall/RSS/binary
  sizes are recorded above. No target is claimed met.
