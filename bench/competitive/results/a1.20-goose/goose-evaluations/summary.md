# A1.20 goose-evaluations benchmark results (exploratory)

> Exploratory local results, **not** a claim-grade receipt and **not** a market/performance claim. 
> No target bar is claimed met. Rivals are unavailable or not measured and carry no fabricated numbers.

- Suite: `goose-evaluations` (targets tier `idiomatic-safe`; local tier `exploratory`)
- Commit: `e337c21f8c699885b6d985a717931b78cc951e08` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler` (sha256 `2717f4e2fda98ef8445ea5f835152696a57b2a13c015a4b84314dda794370a3a`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `11` pinned=True; load1m start/max `11.63`/`11.63` (load_ok=False)
- Fixtures: 4 deterministic synthetic representative fixtures (see fixture manifest and limitations); not upstream Goose inputs.
- Rivals: goose v2026.6 = unavailable; n2 expert-rival-recorded-in-targets.json = unavailable; rapidyaml expert-rival-recorded-in-targets.json = unavailable; jaq expert-rival-recorded-in-targets.json = unavailable; yyjson expert-rival-recorded-in-targets.json = unavailable

| Workload | Runs | Median wall ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity SHA-256 | Unsafe | Runtime audit |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---|
| `ninja-build-graph` | 3 (+1 warmup) | 67.020 | 63.209/72.720 | 3.25 | 1007.0 | 1029500 | 2763.2 | `728b29758df6e5478c6319591ee7d56bd81d5edff0e0a770b763845518a96f98` | 0 | ok=True forbidden=0 |
| `yaml-tree` | 3 (+1 warmup) | 21.989 | 21.535/24.604 | 2.61 | 991.7 | 1013820 | 2039.6 | `8ce1aa706b22abf92ccf00f8f24c9a1489c137aef74702bf0ad2d67a9466fd78` | 0 | ok=True forbidden=0 |
| `jq-core` | 3 (+1 warmup) | 70.820 | 67.563/75.278 | 4.82 | 1071.1 | 1095180 | 2130.6 | `435c9aa9365614973e1911af592cdc6df0252a43981d4196177d6118ae773e70` | 0 | ok=True forbidden=0 |
| `json-tree` | 3 (+1 warmup) | 75.314 | 75.069/77.255 | 5.57 | 1071.0 | 1095100 | 2027.8 | `6cefa8c66d7284c6302720a4810c24f81d01f885a22438965076562800e8efee` | 0 | ok=True forbidden=0 |

## Target bars copied from targets.json (goals, not claims)

| Workload | target ms (full Goose bar) | measured median ms (synthetic fixture) | comparable? |
|---|---:|---:|---|
| `ninja-build-graph` | 570 | 67.020 | no (synthetic fixture vs Goose workload scale) |
| `yaml-tree` | 940 | 21.989 | no (synthetic fixture vs Goose workload scale) |
| `jq-core` | 2260 | 70.820 | no (synthetic fixture vs Goose workload scale) |
| `json-tree` | 1330 | 75.314 | no (synthetic fixture vs Goose workload scale) |

## Parity, source/runtime audits and unavailable rivals

- Exact stdout parity verified against independent Python oracle on every preflight and timing run for all 4 workloads.
- Safe-tier source audit totals across benchmark Chemical sources: unsafe=0, ffi=0, raw=0, asm=0.
- Template source audit: unsafe=0, ffi=0, raw=0, asm=0.
- `ninja-build-graph` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `yaml-tree` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `jq-core` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `json-tree` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- Rival `goose` pinned `v2026.6`: **unavailable** — Goose v2026.6 binary not found: `which goose` returned null, GOOSE_BIN unset/missing, and local exploratory candidate paths are absent on this host.
  - install: Download the Goose v2026.6 Linux x64 archive from https://github.com/aardappel/goose/releases/download/v2026.6/goose-v2026.6-linux-x64.tar.gz, verify SHA-256 76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b.
  - install: Extract into bench/competitive/.cache/toolchains/goose-v2026.6 and set GOOSE_BIN to the goose executable (pinned binary sha256 cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade).
  - install: Re-run this probe and a same-host comparison on a pinned host; no rival number is fabricated.
- Rival `n2` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — n2 tool/library not available for evaluation workload ninja-build-graph on this host.
  - install: Install pinned n2 binary from upstream release and verify SHA-256.
  - install: Build a faithful same-scope driver with pinned source SHA-256 and re-run same-host on a pinned host.
- Rival `rapidyaml` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — rapidyaml tool/library not available for evaluation workload yaml-tree on this host.
  - install: Build pinned rapidyaml library/CLI driver from pinned release and record library SHA-256.
  - install: Build a faithful same-scope driver with pinned source SHA-256 and re-run same-host on a pinned host.
- Rival `jaq` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — jaq tool/library not available for evaluation workload jq-core on this host.
  - install: Install pinned jaq release binary and verify SHA-256.
  - install: Build a faithful same-scope driver with pinned source SHA-256 and re-run same-host on a pinned host.
- Rival `yyjson` pinned `expert-rival-recorded-in-targets.json`: **unavailable** — yyjson tool/library not available for evaluation workload json-tree on this host.
  - install: Build pinned yyjson library/CLI driver from pinned release and record library SHA-256.
  - install: Build a faithful same-scope driver with pinned source SHA-256 and re-run same-host on a pinned host.

## Exact commands

- `ninja-build-graph` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/ninja-build-graph/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-ninja-build-graph.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/build-ninja-build-graph`
- `ninja-build-graph` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-ninja-build-graph.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/fixtures/ninja-build-graph.ninja` (runs=3, warmup=1, pin=11)
- `yaml-tree` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/yaml-tree/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-yaml-tree.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/build-yaml-tree`
- `yaml-tree` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-yaml-tree.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/fixtures/yaml-tree.yaml` (runs=3, warmup=1, pin=11)
- `jq-core` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/jq-core/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-jq-core.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/build-jq-core`
- `jq-core` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-jq-core.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/fixtures/jq-core.json` (runs=3, warmup=1, pin=11)
- `json-tree` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/json-tree/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-json-tree.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/build-json-tree`
- `json-tree` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-evaluations-run-3_1lyl3m/goose-evaluations-json-tree.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose-evaluations/fixtures/json-tree.json` (runs=3, warmup=1, pin=11)

## Limitations / no-claims

- Deterministic fixtures are synthetic representative workloads inspired by Goose workload names, not upstream Goose inputs/corpora or exact Goose algorithms at full scale.
- Pinned Goose v2026.6 binary is absent on this host (probe recorded unavailable with minimum install commands); no rival timing/RSS/size is fabricated.
- Python oracle is a correctness reference only, not a rival timing claim.
- Host is shared and not claim-grade; load may exceed the 0.5 gate; exploratory only, no target bar claimed met.
- Source has 0 unsafe/FFI/raw/asm tokens; runtime audit is clean only with explicit --allow-pthread disclosure of unused std/environment pthread symbols.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`.
