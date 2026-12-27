# A1.20 compression track (zlib + lz4) results (combined, exploratory)

> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**
> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libdeflate,
> liblz4 1.10.0 dev package) are **unavailable** and carry no fabricated values.
> The real Silesia-12 corpus is absent; both suites use a deterministic 512 KiB
> synthetic 12-segment Silesia-like fixture, so millisecond bars are not comparable.

- Commit: `66d994e5433879af3a2d1e5a81430769e7f6cc14` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler` (sha256 `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`; `Chemical v0.6.10`)
- Suite results: `results.json` (this root file embeds both suites under `suites.zlib` / `suites.lz4`);
  detailed per-suite files under `zlib/` and `lz4/`.
- Raw samples/commands: `raw_runs.json`; rival probes: `rival_probes.json`; fixture manifests: `fixture_manifest.json`.
- Harness validation: custom exploratory schema (harness `run` would only emit unavailable-only
  receipts because pinned rivals are unavailable); no claim-grade receipt exists and none is claimed.
- Safe-tier source audit across both suites: 0 `unsafe` / FFI / raw / asm tokens; runtime audits
  clean with explicit `--allow-pthread` disclosure of unused std/fs/environment pthread symbols
  (single-threaded workloads).
- Common limitations: All rows are exploratory/not-a-claim; targets.json bars are goals, not measured results.; Silesia-12 corpus absent; deterministic synthetic 512 KiB fixture used and not comparable to Silesia-12 target ms bars.; Pinned rivals Blood v0.0.17, libdeflate x86-64-v3, liblz4 1.10.0 dev package unavailable on host; recorded with probes/minimum install commands; never zero/fabricated.; zlib compressor emits standard gzip RFC 1952 / fixed-Huffman DEFLATE RFC 1951 with benchmark-defined levels 1/6/9 (not zlib byte-identical sizes); decompression uses safe std compression::gunzip over standard Python gzip fixture.; lz4 codec emits/accepts standard LZ4 raw block and frame v1.6.x formats validated by pure-Python oracle and host liblz4 1.10.0 runtime format decode only (not rival timing); greedy matcher level recorded.; Safe-tier Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audit clean with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols; single-threaded.; Shared host load exceeded 0.5 and is not claim-grade; no target claimed met; stripped binary sizes miss targets on this TCC build.


---

### A1.20 zlib/gzip compression benchmark results (exploratory)

> Exploratory local results, **not** a claim-grade receipt and **not** a market/performance claim. 
> No target bar is claimed met. Rivals are unavailable and carry no fabricated numbers.

- Suite: `zlib` (targets tier `idiomatic-safe`; local tier `exploratory`)
- Commit: `66d994e5433879af3a2d1e5a81430769e7f6cc14` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler` (sha256 `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `11` pinned=True; load1m start/max `2.85`/`6.51` (load_ok=False)
- Fixture: **synthetic 12-segment Silesia-like** 524288 B sha256 `f736e5d51b4be1fdc6e9b8ca515b684d8e835723e11a8eb994dbb042466fc23e` (real Silesia-12 corpus absent; not comparable to full-corpus target ms bar)
- Rivals: blood v0.0.17 = unavailable; libdeflate re-pin-at-release = unavailable

| Workload | Runs | Codec median ms | Codec min/max ms | Wall median ms | Peak RSS MiB | Stripped KiB | Compressed/Decompressed bytes | Parity | Format validation |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| `compress-l1` | 5 (+2 warmup) | 157.284 | 142.827/205.748 | 189.817 | 17.04 | 993.9 | 225169 B (0.429x) | exact | gzip/DEFLATE fixed-Huffman (Python gzip+`gzip -t` ok) |
| `compress-l6` | 5 (+2 warmup) | 474.530 | 436.241/586.848 | 526.320 | 18.28 | 993.9 | 212520 B (0.405x) | exact | gzip/DEFLATE fixed-Huffman (Python gzip+`gzip -t` ok) |
| `compress-l9` | 5 (+2 warmup) | 1408.174 | 1353.321/1743.236 | 1444.759 | 18.77 | 993.9 | 212188 B (0.405x) | exact | gzip/DEFLATE fixed-Huffman (Python gzip+`gzip -t` ok) |
| `decompress` | 5 (+2 warmup) | 234.251 | 176.738/262.950 | 265.688 | 19.79 | 1091.1 | 524288 B exact | exact | RFC1952 gzip level-6 fixture -> exact bytes |

#### Target bars copied from targets.json (not claimed)

| Workload | target ms (Silesia-12 bar) | codec median ms (512 KiB fixture) | speed comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |
|---|---:|---:|---|---|---|
| `compress-l1` | 650 | 157.284 | no (fixture 512 KiB vs Silesia-12) | 320 / 17.04 / True | 340 / 993.9 / False |
| `compress-l6` | 1730 | 474.530 | no (fixture 512 KiB vs Silesia-12) | 320 / 18.28 / True | 340 / 993.9 / False |
| `compress-l9` | 3790 | 1408.174 | no (fixture 512 KiB vs Silesia-12) | 320 / 18.77 / True | 340 / 993.9 / False |
| `decompress` | 900 | 234.251 | no (fixture 512 KiB vs Silesia-12) | 320 / 19.79 / True | 340 / 1091.1 / False |

#### Parity, source/runtime audit, and unavailable rivals

- Exact roundtrip/checksum parity verified on every timing run; compressed gzip artifacts validated externally with Python `gzip.decompress` and `gzip -t` (level 1/6/9 headers XFL=4/0/2).
- Decompress fixture produced by Python `gzip.compress(level=6, mtime=0)`; Chemical `compression::gunzip` output byte-identical to raw fixture.
- Safe-tier source audit totals across benchmark Chemical sources: unsafe=0, ffi=0, raw=0, asm=0.
- `compress-l1` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `compress-l6` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `compress-l9` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `decompress` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- Rival `blood` pinned `v0.0.17`: **unavailable** — Blood v0.0.17 compiler/runtime not installed on host
  - probe: `{"command": "blood --version", "found": false, "returncode": null, "stderr": "not found", "stdout": ""}`
  - install: Install anomalous/blood v0.0.17 (or latest re-pinned release) into bench/competitive/.cache/toolchains/blood.
  - install: Verify the upstream release artifact SHA-256 and record binary_sha256 in the receipt.
  - install: Run `blood --version` and re-run the zlib suite same-host on the pinned host.
- Rival `libdeflate` pinned `re-pin-at-release`: **unavailable** — pinned libdeflate x86-64-v3 development release not provisioned (no libdeflate.h / pkg-config package; unpinned runtime .so presence is not a pinned rival)
  - probe: `{"header_/usr/include/libdeflate.h": false, "ldconfig_libdeflate_lines": ["libdeflate.so.0 (libc6,x86-64) => /usr/lib/x86_64-linux-gnu/libdeflate.so.0"], "pkg_config_exists_libdeflate": {"command": "pkg-config --exists libdeflate", "found": true, "returncode": 1, "stderr": "", "stdout": ""}}`
  - install: Select and record an exact libdeflate release tag/archive SHA-256 at release provisioning.
  - install: Build from source with `cmake -DLIBDEFLATE_BUILD_SHARED_LIB=ON -DCMAKE_C_FLAGS='-O3 -march=x86-64-v3'` and install headers + libdeflate.so.
  - install: Verify `pkg-config --exists libdeflate` and record library SHA-256; re-run same-host.

#### Exact commands

- `compress-l1` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/zlib/compress-l1/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l1.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/build-compress-l1`
- `compress-l1` parity: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l1.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/artifact-compress-l1`
- `compress-l1` timing: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l1.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture.bin` (runs=5, warmup=2, pin=11)
- `compress-l6` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/zlib/compress-l6/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l6.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/build-compress-l6`
- `compress-l6` parity: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l6.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/artifact-compress-l6`
- `compress-l6` timing: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l6.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture.bin` (runs=5, warmup=2, pin=11)
- `compress-l9` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/zlib/compress-l9/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l9.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/build-compress-l9`
- `compress-l9` parity: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l9.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/artifact-compress-l9`
- `compress-l9` timing: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-compress-l9.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture.bin` (runs=5, warmup=2, pin=11)
- `decompress` compile: `/var/tmp/chem-bin-a1.20-compression/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/zlib/decompress/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-decompress.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/build-decompress`
- `decompress` parity: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-decompress.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture-l6.gz /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/artifact-decompress`
- `decompress` timing: `/var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/zlib-decompress.bin /var/tmp/chem-work-a1.20-compression/zlib-run-m83vbqrq/fixture-l6.gz` (runs=5, warmup=2, pin=11)

#### Limitations / no-claims

- Silesia-12 corpus absent on host; 512 KiB deterministic synthetic 12-segment fixture used, not directly comparable to Silesia-12 timing bars.
- Pinned Blood v0.0.17 and libdeflate x86-64-v3 rivals unavailable; no rival timing/size/RSS measured or fabricated.
- Chemical compressor is benchmark-local fixed-Huffman DEFLATE (standard gzip-compatible); levels select benchmark search effort, not zlib's exact level heuristics, so compressed sizes are not byte-identical to zlib/libdeflate.
- Decompress workload uses safe std compression::gunzip on a standard Python gzip level-6 fixture.
- Source has 0 unsafe tokens; runtime audit is clean only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols.
- Host is shared and not claim-grade; load may exceed 0.5; exploratory only, no target bar claimed met.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture manifest in `fixture_manifest.json`.

---

### A1.20 lz4 block/frame compression benchmark results (exploratory)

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

#### Target bars copied from targets.json (not claimed)

| Workload | target ms (Silesia-12 bar) | codec median ms (512 KiB fixture) | speed comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |
|---|---:|---:|---|---|---|
| `block-compress` | 1250 | 60.785 | no (fixture 512 KiB vs Silesia-12) | 330 / 23.50 / True | 200 / 997.2 / False |
| `block-decompress` | 990 | 18.515 | no (fixture 512 KiB vs Silesia-12) | 330 / 23.91 / True | 200 / 998.1 / False |
| `frame-compress` | 1090 | 94.454 | no (fixture 512 KiB vs Silesia-12) | 330 / 24.27 / True | 200 / 997.2 / False |
| `frame-decompress` | 910 | 30.004 | no (fixture 512 KiB vs Silesia-12) | 330 / 24.20 / True | 200 / 997.2 / False |

#### Parity, source/runtime audit, and unavailable rivals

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

#### Exact commands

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

#### Limitations / no-claims

- Silesia-12 corpus absent on host; 512 KiB deterministic synthetic 12-segment fixture used, not directly comparable to Silesia-12 timing bars.
- Pinned Blood v0.0.17 and liblz4 1.10.0 dev package rivals unavailable; host liblz4.so.1 runtime is used only as a format decode oracle, never for rival timing; no rival numbers fabricated.
- Chemical matcher is a benchmark-local greedy hash4 LZ4 compressor (no liblz4 acceleration-level tuning); block-compress and frame-compress emit standard LZ4 block/frame formats validated by both a pure-Python oracle and host liblz4 1.10.0 runtime.
- Block decompression needs the independent expected-size argument (standard LZ4 block format has no header); max_out is set to the fixture length.
- Source has 0 unsafe tokens; runtime audit is clean only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols.
- Host is shared and not claim-grade; load may exceed 0.5; exploratory only, no target bar claimed met.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture manifest in `fixture_manifest.json`.