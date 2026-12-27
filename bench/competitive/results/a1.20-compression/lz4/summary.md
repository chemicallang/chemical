# A1.20 lz4 block/frame compression benchmark results (exploratory)

> Exploratory local results, **not** a claim-grade receipt and **not** a market/performance claim. 
> No target bar is claimed met. Rivals are unavailable and carry no fabricated numbers.

- Suite: `lz4` (targets tier `idiomatic-safe`; local tier `exploratory`)
- Commit: `66d994e5433879af3a2d1e5a81430769e7f6cc14` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler` (sha256 `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `11` pinned=True; load1m start/max `6.15`/`6.61` (load_ok=False)
- Fixture: **synthetic 12-segment Silesia-like** 524288 B sha256 `f736e5d51b4be1fdc6e9b8ca515b684d8e835723e11a8eb994dbb042466fc23e` (real Silesia-12 corpus absent; not comparable to full-corpus target ms bar)
- Format oracles: pure-Python LZ4 block/frame oracle; host runtime `liblz4.so.1` version `1.10.0` used for format decode validation only (not rival timing).
- Rivals: blood v0.0.17 = unavailable; liblz4 1.10.0 = unavailable

| Workload | Runs | Codec median ms | Codec min/max ms | Wall median ms | Peak RSS MiB | Stripped KiB | Compressed/Decompressed bytes | Parity | Format validation |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| `block-compress` | 5 (+2 warmup) | 60.785 | 59.392/62.778 | 91.656 | 23.50 | 997.2 | 249275 B (0.475x) | exact | LZ4 raw block; Python oracle exact; liblz4 runtime exact |
| `block-decompress` | 5 (+2 warmup) | 18.515 | 18.307/19.245 | 47.046 | 23.91 | 998.1 | 524288 B exact | exact | LZ4 raw block fixture -> exact bytes; Python oracle exact; liblz4 runtime exact |
| `frame-compress` | 5 (+2 warmup) | 94.454 | 86.258/98.855 | 131.342 | 24.27 | 997.2 | 250616 B (0.478x) | exact | LZ4 frame v1.6.x; Python oracle exact; liblz4 runtime exact |
| `frame-decompress` | 5 (+2 warmup) | 30.004 | 29.956/30.147 | 57.272 | 24.20 | 997.2 | 524288 B exact | exact | LZ4 frame fixture -> exact bytes; Python oracle exact; liblz4 runtime exact |

## Target bars copied from targets.json (not claimed)

| Workload | target ms (Silesia-12 bar) | codec median ms (512 KiB fixture) | speed comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |
|---|---:|---:|---|---|---|
| `block-compress` | 1250 | 60.785 | no (fixture 512 KiB vs Silesia-12) | 330 / 23.50 / True | 200 / 997.2 / False |
| `block-decompress` | 990 | 18.515 | no (fixture 512 KiB vs Silesia-12) | 330 / 23.91 / True | 200 / 998.1 / False |
| `frame-compress` | 1090 | 94.454 | no (fixture 512 KiB vs Silesia-12) | 330 / 24.27 / True | 200 / 997.2 / False |
| `frame-decompress` | 910 | 30.004 | no (fixture 512 KiB vs Silesia-12) | 330 / 24.20 / True | 200 / 997.2 / False |

## Parity, source/runtime audit, and unavailable rivals

- Exact roundtrip/checksum parity verified on every timing run; artifacts validated against a pure-Python LZ4 block/frame oracle and (when present) the host liblz4 1.10.0 runtime via ctypes for format decode only.
- Block/frame levels recorded: greedy hash4 matcher, 64 KiB max offset (block), 64 KiB independent blocks + content size + XXH32 header checksum (frame).
- Safe-tier source audit totals across benchmark Chemical sources: unsafe=0, ffi=0, raw=0, asm=0.
- `block-compress` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `block-decompress` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `frame-compress` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `frame-decompress` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- Rival `blood` pinned `v0.0.17`: **unavailable** — Blood v0.0.17 compiler/runtime not installed on host
  - probe: `{"command": "blood --version", "found": false, "returncode": null, "stderr": "not found", "stdout": ""}`
  - install: Install anomalous/blood v0.0.17 (or latest re-pinned release) into bench/competitive/.cache/toolchains/blood.
  - install: Verify the upstream release artifact SHA-256 and record binary_sha256 in the receipt.
  - install: Run `blood --version` and re-run the lz4 suite same-host on the pinned host.
- Rival `liblz4` pinned `1.10.0`: **unavailable** — pinned liblz4 1.10.0 development package/headers/link artifact not provisioned; host runtime liblz4.so.1 is used only for format validation, not rival timing
  - probe: `{"ctypes_find_library": "liblz4.so.1", "dev_link_liblz4.so": false, "header_/usr/include/lz4.h": false, "header_/usr/include/lz4frame.h": false, "pkg_config_exists_liblz4": {"command": "pkg-config --exists liblz4", "found": true, "returncode": 1, "stderr": "", "stdout": ""}, "runtime_liblz4.so.1": true, "runtime_version_string": "1.10.0"}`
  - install: Provision pinned lz4 v1.10.0 source/tarball with verified SHA-256 (or distro liblz4-dev matching 1.10.0).
  - install: Build/install headers lz4.h/lz4frame.h, liblz4.so and pkg-config liblz4.pc; verify `pkg-config --exists liblz4`.
  - install: Record the library SHA-256 and re-run same-host on the pinned host.

## Exact commands

- `block-compress` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/lz4/block-compress/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-block-compress.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/build-block-compress`
- `block-compress` parity: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-block-compress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/artifact-block-compress`
- `block-compress` timing: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-block-compress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.bin` (runs=5, warmup=2, pin=11)
- `block-decompress` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/lz4/block-decompress/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-block-decompress.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/build-block-decompress`
- `block-decompress` parity: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-block-decompress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.lz4b 524288 /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/artifact-block-decompress`
- `block-decompress` timing: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-block-decompress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.lz4b 524288` (runs=5, warmup=2, pin=11)
- `frame-compress` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/lz4/frame-compress/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-frame-compress.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/build-frame-compress`
- `frame-compress` parity: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-frame-compress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/artifact-frame-compress`
- `frame-compress` timing: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-frame-compress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.bin` (runs=5, warmup=2, pin=11)
- `frame-decompress` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/lz4/frame-decompress/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-frame-decompress.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/build-frame-decompress`
- `frame-decompress` parity: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-frame-decompress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.lz4f /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/artifact-frame-decompress`
- `frame-decompress` timing: `/var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/lz4-frame-decompress.bin /var/tmp/chem-work-a1.20-compression/lz4-run-y4adsymu/fixture.lz4f` (runs=5, warmup=2, pin=11)

## Limitations / no-claims

- Silesia-12 corpus absent on host; 512 KiB deterministic synthetic 12-segment fixture used, not directly comparable to Silesia-12 timing bars.
- Pinned Blood v0.0.17 and liblz4 1.10.0 dev package rivals unavailable; host liblz4.so.1 runtime is used only as a format decode oracle, never for rival timing; no rival numbers fabricated.
- Chemical matcher is a benchmark-local greedy hash4 LZ4 compressor (no liblz4 acceleration-level tuning); block-compress and frame-compress emit standard LZ4 block/frame formats validated by both a pure-Python oracle and host liblz4 1.10.0 runtime.
- Block decompression needs the independent expected-size argument (standard LZ4 block format has no header); max_out is set to the fixture length.
- Source has 0 unsafe tokens; runtime audit is clean only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols.
- Host is shared and not claim-grade; load may exceed 0.5; exploratory only, no target bar claimed met.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture manifest in `fixture_manifest.json`.
