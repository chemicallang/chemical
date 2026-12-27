# A1.20 Goose 16 workloads + 4 evaluations — exploratory results

> **STATUS: EXPLORATORY ONLY — NO CLAIM, NO TARGET BAR MET.** 
> Goose v2026.6 and expert rivals are unavailable; fixtures are deterministic synthetic representative inputs; 
> host load exceeded the claim-grade gate; Python oracles are correctness references, not rivals.

- Commit: `e337c21f8c699885b6d985a717931b78cc951e08` (head_dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler` sha256 `2717f4e2fda98ef8445ea5f835152696a57b2a13c015a4b84314dda794370a3a` (Chemical v0.6.10)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `11`; load1m start/max goose `18.13`/`18.13`, evaluations `11.63`/`11.63` (load_ok=false)
- Scope: whole process spawn-to-exit wall ms + `/usr/bin/time -f %M` peak RSS; 3 measured runs + 1 warmup per workload; `--mode release_fast --no-cache`; single-threaded; glibc allocator.
- Parity: exact stdout equality with independent Python oracles on preflight + every timed run for all 20 workloads.
- Safe-tier: 0 unsafe/FFI/raw/asm tokens across all benchmark Chemical sources and templates; runtime audits clean with explicit `--allow-pthread` disclosure of unused std/environment pthread symbols (linked libs only ld-linux/libc/vdso).

## Goose 16 workloads (exploratory)

| Workload | Fixture B | Median ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity stdout SHA-256 | Target ms (bar, not claim) |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| `sum` | 766676 | 52.439 | 51.224/77.948 | 3.04 | 920.5 | 940956 | 1995.0 | `e3b377a97ae769f10ec27eaba9bdb0b8a8c898b25b04d99825cf744d36c7e3e0` | 283 |
| `push` | 688911 | 52.549 | 52.086/52.855 | 3.82 | 950.8 | 971932 | 1736.2 | `b13ae86ecc09dbe260274082f8c81f2dd768eb6e0b0a38bf65e3e9e6eb64940b` | 153 |
| `strlist` | 765269 | 59.736 | 58.899/59.943 | 4.92 | 920.7 | 941132 | 1694.5 | `5ab991ec82d1764f7a71ede907a2e4418982a5012f121f8dba4d9e589066bfd0` | 249 |
| `records` | 640004 | 72.302 | 59.572/79.040 | 3.57 | 952.1 | 973276 | 2117.2 | `e8338d45df39131bbd55ba9ca00bc37cbd7d2ad947c4bee3337a6c9d50503795` | 374 |
| `tree` | 551058 | 191.097 | 189.542/192.355 | 4.73 | 983.5 | 1005436 | 2377.4 | `7ad867728fb5b25cf05b7ef3228d812d4eddc7184253b889c02a3880aa7c99ad` | 587 |
| `interp` | 600004 | 45.315 | 43.453/46.160 | 2.95 | 958.4 | 979804 | 1729.6 | `07344cac16d0a03f02fb813f08ea05efb2244d97e0fd7626f5aee4b7ce800855` | 58 |
| `graph` | 720008 | 61.254 | 60.459/62.183 | 3.36 | 984.7 | 1006700 | 1899.8 | `716f3adf64acd0e3dca43f9d9c58927b02ba4326c789ffa29f2618f4efb44998` | 585 |
| `words` | 420006 | 91.280 | 90.873/91.566 | 2.80 | 935.0 | 955788 | 2218.6 | `166ad1ff874e9e6c5b1d8198304f1ab9dc4184565612ebd2ce64fb150d8ea1df` | 1139 |
| `particles` | 256004 | 94.920 | 94.185/96.503 | 2.82 | 952.0 | 973196 | 1861.2 | `616b86b26d5abc8dac0537a7ad600f32aac001e943963771b4cd471fb321b644` | 789 |
| `sexp` | 420031 | 125.249 | 122.265/126.229 | 5.45 | 953.1 | 974348 | 1853.6 | `01dff14253bcf8918857d95fbb4d8d2b21ed159280589a51fccb97ad97ab6029` | 1285 |
| `lru` | 800008 | 128.246 | 121.243/145.233 | 3.11 | 986.0 | 1008012 | 1963.3 | `f9bdfd16106401fa0224afb59c619ba2031a6e24f2e958b01f6f4b0e5be73907` | 1964 |
| `scene` | 384004 | 44.243 | 43.253/55.308 | 3.32 | 953.6 | 974844 | 2363.0 | `5349fff3ccbf53734af68133e1e1044eb42759375f71b5a67a5cc34b21e3dada` | 352 |
| `calc` | 690998 | 158.356 | 147.097/163.128 | 3.04 | 922.0 | 942524 | 2368.2 | `a432f4eac2c6f332d66cf02ca57fcf9b595da3965f25d2db56c047816963e68a` | 414 |
| `bintrees` | 44 | 47.767 | 47.744/50.438 | 3.32 | 951.2 | 972380 | 2569.4 | `155fce493fe8cb784386fb84cb2e1c1cbb7f9a91255916a5981197eedc9b9545` | 193 |
| `respond` | 320004 | 253.632 | 240.812/265.621 | 2.67 | 921.9 | 942332 | 3289.0 | `202a7a29d53ca50b5cb04ebc77c626f0ef57127782814ec3ffe8c3cee2ef92c5` | 379 |
| `blur` | 172808 | 114.871 | 114.426/115.561 | 2.67 | 922.5 | 943020 | 1879.3 | `59d3d58e8d80578b26ccfe712143f8b8b9bb7d3417bd40ad2cb88f20c3626cac` | 252 |

## Goose evaluations 4 workloads (exploratory)

| Workload | Fixture B | Median ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity stdout SHA-256 | Target ms (bar, not claim) |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| `ninja-build-graph` | 258504 | 67.020 | 63.209/72.720 | 3.25 | 1007.0 | 1029500 | 2763.2 | `728b29758df6e5478c6319591ee7d56bd81d5edff0e0a770b763845518a96f98` | 570 |
| `yaml-tree` | 61113 | 21.989 | 21.535/24.604 | 2.61 | 991.7 | 1013820 | 2039.6 | `8ce1aa706b22abf92ccf00f8f24c9a1489c137aef74702bf0ad2d67a9466fd78` | 940 |
| `jq-core` | 192312 | 70.820 | 67.563/75.278 | 4.82 | 1071.1 | 1095180 | 2130.6 | `435c9aa9365614973e1911af592cdc6df0252a43981d4196177d6118ae773e70` | 2260 |
| `json-tree` | 197103 | 75.314 | 75.069/77.255 | 5.57 | 1071.0 | 1095100 | 2027.8 | `6cefa8c66d7284c6302720a4810c24f81d01f885a22438965076562800e8efee` | 1330 |

## Rival / availability status

- `goose` / `goose` pinned `v2026.6`: **unavailable** — Goose v2026.6 binary not found: `which goose` returned null, GOOSE_BIN unset/missing, and local exploratory candidate paths are absent on this host.
- `goose-evaluations` / `goose` pinned `v2026.6`: **unavailable** — Goose v2026.6 binary not found: `which goose` returned null, GOOSE_BIN unset/missing, and local exploratory candidate paths are absent on this host.
- `goose-evaluations` / `n2` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — n2 tool/library not available for evaluation workload ninja-build-graph on this host.
- `goose-evaluations` / `rapidyaml` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — rapidyaml tool/library not available for evaluation workload yaml-tree on this host.
- `goose-evaluations` / `jaq` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — jaq tool/library not available for evaluation workload jq-core on this host.
- `goose-evaluations` / `yyjson` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — yyjson tool/library not available for evaluation workload json-tree on this host.

## Safety audit totals

- `goose`: 16 workloads, unsafe=0, ffi=0, raw=0, asm=0, raw_text_unsafe=0, runtime_clean_with_allow_pthread=16/16
- `goose-evaluations`: 4 workloads, unsafe=0, ffi=0, raw=0, asm=0, raw_text_unsafe=0, runtime_clean_with_allow_pthread=4/4

## Caveats / no-claims

- All 20 fixtures are deterministic synthetic representative workloads, not upstream Goose inputs/corpora or exact full-scale Goose algorithms.
- Goose v2026.6 binary and expert rivals (n2/rapidyaml/jaq/yyjson) are unavailable/unmeasured on this host; probes recorded unavailable with minimum install commands; no rival timing/RSS/size fabricated.
- Python oracles are correctness references only, never rival timing claims.
- Shared host load exceeded 0.5 gate; exploratory only. targets.json bars are goals, never claimed met.
- Benchmark Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audits clean only with explicit --allow-pthread disclosure of unused std/environment pthread symbols.
- Peak RSS measured with /usr/bin/time -f %M child ru_maxrss (includes ~1.5 MiB time-wrapper floor) where available, else wait4 ru_maxrss.
- Exact commands and raw samples: see `goose/results.json`, `goose/raw_runs.json`, `goose-evaluations/results.json`, `goose-evaluations/raw_runs.json` (compile/run commands and temp workdir paths retained verbatim).
- Harness `bench-prove.sh` receipt validation not used: unavailable rivals would produce an unavailable-only receipt with no Chemical measurements; this suite-local exploratory JSON is not a claim-grade receipt.
