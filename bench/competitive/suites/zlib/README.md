# A1.20 zlib / gzip compression suite (exploratory)

Safe-tier Chemical compression/decompression workloads for `targets.json`
suite `zlib`. Everything here is **exploratory, not-a-claim**: the Silesia-12
corpus is absent on the host, the pinned rivals (Blood v0.0.17 and libdeflate
x86-64-v3) are unavailable, and the host is shared/not claim-grade. No target
bar is claimed met.

## Files and layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: target bars copied from `targets.json`, gates, labels, observed rival status, commands. |
| `README.md` | This file. |
| `fixture.py` | Deterministic synthetic 12-segment Silesia-like fixture generator (default 524,288 bytes = 512 KiB). |
| `runner.py` | Builds all workloads with one copied `TCCCompiler`, checks parity/format first, times codec-only + process wall/RSS, audits source/runtime, probes rivals, writes JSON/Markdown results. |
| `rivals/probe.py` | Probes Blood v0.0.17 and libdeflate; writes honest `unavailable` rows with probe output and minimum install commands. |
| `compress-l1/`, `compress-l6/`, `compress-l9/` | Safe Chemical gzip/DEFLATE compress workloads (`chemical/chemical.mod`, `src/main.ch`, `src/codec.ch`) + per-workload `bench.toml`. |
| `decompress/` | Safe Chemical decompression workload using `import compression` (`compression::gunzip`) + CRC helper. |

Benchmark Chemical sources contain **0 `unsafe`/FFI/raw/asm tokens** (comments
and strings stripped by the audit); all buffer access goes through safe
`vector<u8>`/span/fs APIs. `import std/fs/environment` pulls unused
`pthread_create`/`pthread_join` symbols, so the clean runtime audit discloses
`--allow-pthread`; workloads are single-threaded and declare `explicit_threads = false`.

## Workloads and target bars (targets, not measurements)

| Workload | Target bar from `targets.json` | What it runs |
|---|---:|---|
| `compress-l1` | ≤650 ms | Benchmark-local fixed-Huffman DEFLATE/gzip encoder, level 1 (greedy, chain limit 2, XFL=4). |
| `compress-l6` | ≤1730 ms | Same encoder, level 6 (lazy matching, chain limit 32, XFL=0). |
| `compress-l9` | ≤3790 ms | Same encoder, level 9 (lazy matching, chain limit 256, XFL=2). |
| `decompress` | ≤900 ms | Safe `compression::gunzip` over a standard Python `gzip` level-6 fixture. |

Suite gates copied from `targets.json`: peak RSS ≤320 MiB, stripped binary
≤340 KiB, output byte-identical and compressed sizes/levels recorded. The
millisecond bars are Silesia-12 bars; the suite fixture is only 512 KiB
synthetic, so speed numbers are **not comparable** to those bars. RSS and
binary-size gates are scale-independent and evaluated honestly in the results
JSON, but the overall `targets_met`/claim stays `false`.

## Format compatibility (honest)

- Compression emits a standard **RFC 1952 gzip** stream wrapping a standard
  **RFC 1951 DEFLATE** body using **fixed-Huffman blocks only** (no dynamic
  Huffman). It is accepted by Python `gzip.decompress` and `gzip -t`, and by
  the safe std `compression::gunzip` decoder. It is gzip-compatible, **not**
  the RFC 1950 zlib wrapper, and compressed bytes/sizes are **not** expected to
  be byte-identical to zlib/libdeflate.
- Levels 1/6/9 are benchmark-defined LZ77 search-effort levels (chain depth /
  lazy matching / XFL), not zlib's exact level heuristics; compressed sizes for
  each level are recorded.
- Decompression uses the existing safe std API `compression::gunzip`, which
  supports stored/fixed/dynamic DEFLATE gzip streams; the decompress fixture is
  produced by Python `gzip.compress(level=6, mtime=0)` so it is independent of
  the Chemical encoder.

## Fixture / corpus caveat

The real Silesia-12 corpus was not found in the repo or temp search paths.
`fixture.py` generates a deterministic 524,288-byte fixture with 12
Silesia-like segments (English-like prose, source code, XML-like tags,
executable-like bytes, dense pseudo-random bytes, fixed database records,
numeric tables, DNA-like alphabet, sparse zeros, structured u32 records, log
lines, mixed dictionary/random tail). Its SHA-256 is recorded in
`results/a1.20-compression/fixture_manifest.json` and `results.json`. This is
clearly labelled synthetic and must not be presented as Silesia results.

## Rivals: unavailable (never zero)

`rivals/probe.py` records both rivals as `unavailable` with probe output and
minimum install commands:

- **Blood v0.0.17**: `blood --version` not found.
- **libdeflate x86-64-v3**: pinned release/header/pkg-config not provisioned
  (host has an unpinned runtime `libdeflate.so.0` only, which is not used as a
  rival). Minimum install: pin an exact libdeflate release SHA-256, build with
  `-O3 -march=x86-64-v3`, install headers + `libdeflate.so` + pkg-config, then
  re-run same-host on a pinned host.

No C/reference timing driver is built here; the Python `gzip` module is used
only as an independent standard-format correctness oracle, never as a rival.

## Build / run flags and allocator

- Compiler: copied `TCCCompiler` (v0.6.10) + required `libtcc.so` beside it;
  worktree was not rebuilt. Mode `release_fast`, `--no-cache`, per-workload build dir under `/var/tmp/chem-work-a1.20-compression/`.
- Allocator: glibc via Chemical `std::vector`/`fs` safe APIs; single-threaded.
- Commands:

```bash
python3 bench/competitive/suites/zlib/rivals/probe.py --json
python3 bench/competitive/suites/zlib/runner.py \
  --compiler /var/tmp/chem-bin-a1.20-compression/TCCCompiler \
  --runs 5 --warmup 2 \
  --out-dir bench/competitive/results/a1.20-compression/zlib
```

Harness `bench-prove.sh run` is not used for claims here because pinned rivals
are unavailable (its runner would emit an unavailable-only receipt with no
Chemical measurements); the suite-local results JSON records raw commands,
samples, parity, RSS, sizes, source/runtime audits and explicit unavailable
rows. `results/a1.20-compression/summary.md` is the combined exploratory
summary and is not a claim-grade receipt.
