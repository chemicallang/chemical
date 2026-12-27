# A1.20 LZ4 block/frame suite (exploratory)

Safe-tier Chemical LZ4 block/frame compress/decompress workloads for
`targets.json` suite `lz4`. Everything here is **exploratory, not-a-claim**:
the Silesia-12 corpus is absent on the host, the pinned rivals (Blood v0.0.17
and liblz4 1.10.0 dev package) are unavailable, and the host is shared/not
claim-grade. No target bar is claimed met.

## Files and layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: target bars copied from `targets.json`, gates, labels, observed rival status, commands. |
| `README.md` | This file. |
| `fixture.py` | Deterministic synthetic 12-segment Silesia-like fixture generator (default 524,288 bytes = 512 KiB). |
| `lz4_oracle.py` | Pure-Python standard LZ4 block/frame reference encode/decode + XXH32, used only as a format correctness oracle. |
| `runner.py` | Builds all workloads with one copied `TCCCompiler`, checks parity/format first, times codec-only + process wall/RSS, audits source/runtime, probes rivals, writes JSON/Markdown results. |
| `rivals/probe.py` | Probes Blood v0.0.17 and liblz4 1.10.0; writes honest `unavailable` rows with probe output and minimum install commands. |
| `block-compress/`, `block-decompress/`, `frame-compress/`, `frame-decompress/` | Safe Chemical LZ4 workloads (`chemical/chemical.mod`, `src/main.ch`, `src/codec.ch`) + per-workload `bench.toml`. |

Benchmark Chemical sources contain **0 `unsafe`/FFI/raw/asm tokens** (comments
and strings stripped by the audit); all buffer access goes through safe
`vector<u8>`/span/fs APIs. `import std/fs/environment` pulls unused
`pthread_create`/`pthread_join` symbols, so the clean runtime audit discloses
`--allow-pthread`; workloads are single-threaded and declare `explicit_threads = false`.

## Workloads and target bars (targets, not measurements)

| Workload | Target bar from `targets.json` | What it runs |
|---|---:|---|
| `block-compress` | ≤1250 ms | Standard LZ4 raw block compression (greedy 4-byte hash matcher, 64 KiB max offset). |
| `block-decompress` | ≤990 ms | Standard LZ4 raw block decompression; expected size passed as `max_out` (block format has no header). |
| `frame-compress` | ≤1090 ms | Standard LZ4 frame v1.6.x compression: magic `04 22 4d 18`, FLG `0x68` (version 01, block-independent, content size), BD `0x40` (64 KiB blocks), XXH32 header checksum, 4-byte LE block sizes, 4-byte zero end mark. |
| `frame-decompress` | ≤910 ms | Standard LZ4 frame decompression parsing header/content size/blocks/end mark, validating header checksum and content size. |

Suite gates copied from `targets.json`: peak RSS ≤330 MiB, stripped binary
≤200 KiB, exact output parity, record block/frame levels. The millisecond bars
are Silesia-12 bars; the suite fixture is only 512 KiB synthetic, so speed
numbers are **not comparable** to those bars. RSS and binary-size gates are
scale-independent and evaluated honestly in the results JSON, but the overall
`targets_met`/claim stays `false`.

## Format compatibility and levels (honest)

- Block and frame outputs are standard LZ4 formats, validated byte-identically
  by the pure-Python oracle AND cross-checked for decode with the host's
  `liblz4.so.1` runtime (version string `1.10.0`) via ctypes. That runtime is
  **only a format oracle**, never a rival timing measurement; pinned liblz4
  headers/dev linkage are absent and recorded `unavailable`.
- Matcher/level recorded: benchmark-local greedy 4-byte-hash matcher with one
  latest candidate per hash slot and a 64 KiB window; it is not liblz4's
  acceleration-level heuristics. Frame uses 64 KiB independent blocks, content
  size present, no block/content checksums. Compressed sizes/ratios are recorded.
- Decompress fixtures are produced independently by `lz4_oracle.py` (Python
  greedy encoder) and validated with the Python decoder and host liblz4
  runtime decode; `block-decompress` needs the caller's expected output size
  (`max_out` = fixture length) exactly like the liblz4 block API.

## Fixture / corpus caveat

The real Silesia-12 corpus was not found in the repo or temp search paths.
`fixture.py` generates a deterministic 524,288-byte fixture with 12
Silesia-like segments (English-like prose, source code, XML-like tags,
executable-like bytes, dense pseudo-random bytes, fixed database records,
numeric tables, DNA-like alphabet, sparse zeros, structured u32 records, log
lines, mixed dictionary/random tail). Its SHA-256 and domain-separated input
fixture hashes are recorded in `results/a1.20-compression/fixture_manifest.json`
and `results.json`. This is clearly labelled synthetic and must not be
presented as Silesia results.

## Rivals: unavailable (never zero)

`rivals/probe.py` records both rivals as `unavailable` with probe output and
minimum install commands:

- **Blood v0.0.17**: `blood --version` not found.
- **liblz4 1.10.0**: headers `/usr/include/lz4.h` and `lz4frame.h`, dev symlink
  `liblz4.so`, and pkg-config package are absent; the host runtime
  `liblz4.so.1` (version 1.10.0) is used only as a format oracle, not a rival
  timing source. Minimum install: provision pinned lz4 v1.10.0 source/tarball
  with verified SHA-256 (or matching distro `liblz4-dev`), build/install
  headers + `liblz4.so` + `liblz4.pc`, then re-run same-host on a pinned host.

No C/reference timing driver is built here; the Python oracle and host runtime
are correctness/format oracles only, never rival claims.

## Build / run flags and allocator

- Compiler: copied `TCCCompiler` (v0.6.10) + required `libtcc.so` beside it;
  worktree was not rebuilt. Mode `release_fast`, `--no-cache`, per-workload build
  dir under `/var/tmp/chem-work-a1.20-compression/`.
- Allocator: glibc via Chemical `std::vector`/`fs` safe APIs; single-threaded.
- Commands:

```bash
python3 bench/competitive/suites/lz4/rivals/probe.py --json
python3 bench/competitive/suites/lz4/runner.py \
  --compiler /var/tmp/chem-bin-a1.20-compression/TCCCompiler \
  --runs 5 --warmup 2 \
  --out-dir bench/competitive/results/a1.20-compression/lz4
```

Harness `bench-prove.sh run` is not used for claims here because pinned rivals
are unavailable (its runner would emit an unavailable-only receipt with no
Chemical measurements); the suite-local results JSON records raw commands,
samples, parity, RSS, sizes, source/runtime audits and explicit unavailable
rows. `results/a1.20-compression/summary.md` is the combined exploratory
summary and is not a claim-grade receipt.
