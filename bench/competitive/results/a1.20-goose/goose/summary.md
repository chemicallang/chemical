# A1.20 goose benchmark results (exploratory)

> Exploratory local results, **not** a claim-grade receipt and **not** a market/performance claim. 
> No target bar is claimed met. Rivals are unavailable or not measured and carry no fabricated numbers.

- Suite: `goose` (targets tier `idiomatic-safe`; local tier `exploratory`)
- Commit: `e337c21f8c699885b6d985a717931b78cc951e08` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler` (sha256 `2717f4e2fda98ef8445ea5f835152696a57b2a13c015a4b84314dda794370a3a`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `11` pinned=True; load1m start/max `18.13`/`18.13` (load_ok=False)
- Fixtures: 16 deterministic synthetic representative fixtures (see fixture manifest and limitations); not upstream Goose inputs.
- Rivals: goose v2026.6 = unavailable

| Workload | Runs | Median wall ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity SHA-256 | Unsafe | Runtime audit |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---|
| `sum` | 3 (+1 warmup) | 52.439 | 51.224/77.948 | 3.04 | 920.5 | 940956 | 1995.0 | `e3b377a97ae769f10ec27eaba9bdb0b8a8c898b25b04d99825cf744d36c7e3e0` | 0 | ok=True forbidden=0 |
| `push` | 3 (+1 warmup) | 52.549 | 52.086/52.855 | 3.82 | 950.8 | 971932 | 1736.2 | `b13ae86ecc09dbe260274082f8c81f2dd768eb6e0b0a38bf65e3e9e6eb64940b` | 0 | ok=True forbidden=0 |
| `strlist` | 3 (+1 warmup) | 59.736 | 58.899/59.943 | 4.92 | 920.7 | 941132 | 1694.5 | `5ab991ec82d1764f7a71ede907a2e4418982a5012f121f8dba4d9e589066bfd0` | 0 | ok=True forbidden=0 |
| `records` | 3 (+1 warmup) | 72.302 | 59.572/79.040 | 3.57 | 952.1 | 973276 | 2117.2 | `e8338d45df39131bbd55ba9ca00bc37cbd7d2ad947c4bee3337a6c9d50503795` | 0 | ok=True forbidden=0 |
| `tree` | 3 (+1 warmup) | 191.097 | 189.542/192.355 | 4.73 | 983.5 | 1005436 | 2377.4 | `7ad867728fb5b25cf05b7ef3228d812d4eddc7184253b889c02a3880aa7c99ad` | 0 | ok=True forbidden=0 |
| `interp` | 3 (+1 warmup) | 45.315 | 43.453/46.160 | 2.95 | 958.4 | 979804 | 1729.6 | `07344cac16d0a03f02fb813f08ea05efb2244d97e0fd7626f5aee4b7ce800855` | 0 | ok=True forbidden=0 |
| `graph` | 3 (+1 warmup) | 61.254 | 60.459/62.183 | 3.36 | 984.7 | 1006700 | 1899.8 | `716f3adf64acd0e3dca43f9d9c58927b02ba4326c789ffa29f2618f4efb44998` | 0 | ok=True forbidden=0 |
| `words` | 3 (+1 warmup) | 91.280 | 90.873/91.566 | 2.80 | 935.0 | 955788 | 2218.6 | `166ad1ff874e9e6c5b1d8198304f1ab9dc4184565612ebd2ce64fb150d8ea1df` | 0 | ok=True forbidden=0 |
| `particles` | 3 (+1 warmup) | 94.920 | 94.185/96.503 | 2.82 | 952.0 | 973196 | 1861.2 | `616b86b26d5abc8dac0537a7ad600f32aac001e943963771b4cd471fb321b644` | 0 | ok=True forbidden=0 |
| `sexp` | 3 (+1 warmup) | 125.249 | 122.265/126.229 | 5.45 | 953.1 | 974348 | 1853.6 | `01dff14253bcf8918857d95fbb4d8d2b21ed159280589a51fccb97ad97ab6029` | 0 | ok=True forbidden=0 |
| `lru` | 3 (+1 warmup) | 128.246 | 121.243/145.233 | 3.11 | 986.0 | 1008012 | 1963.3 | `f9bdfd16106401fa0224afb59c619ba2031a6e24f2e958b01f6f4b0e5be73907` | 0 | ok=True forbidden=0 |
| `scene` | 3 (+1 warmup) | 44.243 | 43.253/55.308 | 3.32 | 953.6 | 974844 | 2363.0 | `5349fff3ccbf53734af68133e1e1044eb42759375f71b5a67a5cc34b21e3dada` | 0 | ok=True forbidden=0 |
| `calc` | 3 (+1 warmup) | 158.356 | 147.097/163.128 | 3.04 | 922.0 | 942524 | 2368.2 | `a432f4eac2c6f332d66cf02ca57fcf9b595da3965f25d2db56c047816963e68a` | 0 | ok=True forbidden=0 |
| `bintrees` | 3 (+1 warmup) | 47.767 | 47.744/50.438 | 3.32 | 951.2 | 972380 | 2569.4 | `155fce493fe8cb784386fb84cb2e1c1cbb7f9a91255916a5981197eedc9b9545` | 0 | ok=True forbidden=0 |
| `respond` | 3 (+1 warmup) | 253.632 | 240.812/265.621 | 2.67 | 921.9 | 942332 | 3289.0 | `202a7a29d53ca50b5cb04ebc77c626f0ef57127782814ec3ffe8c3cee2ef92c5` | 0 | ok=True forbidden=0 |
| `blur` | 3 (+1 warmup) | 114.871 | 114.426/115.561 | 2.67 | 922.5 | 943020 | 1879.3 | `59d3d58e8d80578b26ccfe712143f8b8b9bb7d3417bd40ad2cb88f20c3626cac` | 0 | ok=True forbidden=0 |

## Target bars copied from targets.json (goals, not claims)

| Workload | target ms (full Goose bar) | measured median ms (synthetic fixture) | comparable? |
|---|---:|---:|---|
| `sum` | 283 | 52.439 | no (synthetic fixture vs Goose workload scale) |
| `push` | 153 | 52.549 | no (synthetic fixture vs Goose workload scale) |
| `strlist` | 249 | 59.736 | no (synthetic fixture vs Goose workload scale) |
| `records` | 374 | 72.302 | no (synthetic fixture vs Goose workload scale) |
| `tree` | 587 | 191.097 | no (synthetic fixture vs Goose workload scale) |
| `interp` | 58 | 45.315 | no (synthetic fixture vs Goose workload scale) |
| `graph` | 585 | 61.254 | no (synthetic fixture vs Goose workload scale) |
| `words` | 1139 | 91.280 | no (synthetic fixture vs Goose workload scale) |
| `particles` | 789 | 94.920 | no (synthetic fixture vs Goose workload scale) |
| `sexp` | 1285 | 125.249 | no (synthetic fixture vs Goose workload scale) |
| `lru` | 1964 | 128.246 | no (synthetic fixture vs Goose workload scale) |
| `scene` | 352 | 44.243 | no (synthetic fixture vs Goose workload scale) |
| `calc` | 414 | 158.356 | no (synthetic fixture vs Goose workload scale) |
| `bintrees` | 193 | 47.767 | no (synthetic fixture vs Goose workload scale) |
| `respond` | 379 | 253.632 | no (synthetic fixture vs Goose workload scale) |
| `blur` | 252 | 114.871 | no (synthetic fixture vs Goose workload scale) |

## Parity, source/runtime audits and unavailable rivals

- Exact stdout parity verified against independent Python oracle on every preflight and timing run for all 16 workloads.
- Safe-tier source audit totals across benchmark Chemical sources: unsafe=0, ffi=0, raw=0, asm=0.
- Template source audit: unsafe=0, ffi=0, raw=0, asm=0.
- `sum` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `push` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `strlist` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `records` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `tree` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `interp` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `graph` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `words` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `particles` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `sexp` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `lru` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `scene` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `calc` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `bintrees` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `respond` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `blur` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- Rival `goose` pinned `v2026.6`: **unavailable** — Goose v2026.6 binary not found: `which goose` returned null, GOOSE_BIN unset/missing, and local exploratory candidate paths are absent on this host.
  - install: Download the Goose v2026.6 Linux x64 archive from the pinned release URL https://github.com/aardappel/goose/releases/download/v2026.6/goose-v2026.6-linux-x64.tar.gz, verify SHA-256 76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b.
  - install: Extract into bench/competitive/.cache/toolchains/goose-v2026.6 and set GOOSE_BIN to the goose executable (pinned binary sha256 cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade, 11628064 bytes).
  - install: Re-run this probe and a same-host comparison on a pinned host; no rival timing/RSS/size is fabricated.

## Exact commands

- `sum` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/sum/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-sum.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-sum`
- `sum` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-sum.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/sum.txt` (runs=3, warmup=1, pin=11)
- `push` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/push/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-push.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-push`
- `push` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-push.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/push.txt` (runs=3, warmup=1, pin=11)
- `strlist` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/strlist/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-strlist.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-strlist`
- `strlist` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-strlist.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/strlist.txt` (runs=3, warmup=1, pin=11)
- `records` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/records/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-records.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-records`
- `records` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-records.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/records.bin` (runs=3, warmup=1, pin=11)
- `tree` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/tree/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-tree.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-tree`
- `tree` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-tree.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/tree.txt` (runs=3, warmup=1, pin=11)
- `interp` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/interp/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-interp.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-interp`
- `interp` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-interp.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/interp.bin` (runs=3, warmup=1, pin=11)
- `graph` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/graph/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-graph.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-graph`
- `graph` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-graph.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/graph.bin` (runs=3, warmup=1, pin=11)
- `words` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/words/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-words.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-words`
- `words` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-words.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/words.txt` (runs=3, warmup=1, pin=11)
- `particles` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/particles/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-particles.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-particles`
- `particles` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-particles.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/particles.bin` (runs=3, warmup=1, pin=11)
- `sexp` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/sexp/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-sexp.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-sexp`
- `sexp` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-sexp.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/sexp.txt` (runs=3, warmup=1, pin=11)
- `lru` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/lru/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-lru.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-lru`
- `lru` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-lru.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/lru.bin` (runs=3, warmup=1, pin=11)
- `scene` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/scene/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-scene.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-scene`
- `scene` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-scene.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/scene.bin` (runs=3, warmup=1, pin=11)
- `calc` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/calc/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-calc.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-calc`
- `calc` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-calc.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/calc.txt` (runs=3, warmup=1, pin=11)
- `bintrees` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/bintrees/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-bintrees.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-bintrees`
- `bintrees` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-bintrees.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/bintrees.bin` (runs=3, warmup=1, pin=11)
- `respond` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/respond/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-respond.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-respond`
- `respond` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-respond.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/respond.bin` (runs=3, warmup=1, pin=11)
- `blur` compile: `/var/tmp/chem-bin-a1.20-goose/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/blur/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-blur.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/build-blur`
- `blur` parity/timing: `/var/tmp/chem-work-a1.20-goose/goose-run-exqsxcfx/goose-blur.bin /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/goose/fixtures/blur.bin` (runs=3, warmup=1, pin=11)

## Limitations / no-claims

- Deterministic fixtures are synthetic representative workloads inspired by Goose workload names, not upstream Goose inputs/corpora or exact Goose algorithms at full scale.
- Pinned Goose v2026.6 binary is absent on this host (probe recorded unavailable with minimum install commands); no rival timing/RSS/size is fabricated.
- Python oracle is a correctness reference only, not a rival timing claim.
- Host is shared and not claim-grade; load may exceed the 0.5 gate; exploratory only, no target bar claimed met.
- Source has 0 unsafe/FFI/raw/asm tokens; runtime audit is clean only with explicit --allow-pthread disclosure of unused std/environment pthread symbols.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`.
