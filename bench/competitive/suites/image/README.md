# A1.20 image suite (exploratory, partial coverage: PNG safe codec)

Safe-tier Chemical workloads for the `image` rows of
`bench/competitive/targets.json`. Everything here is **exploratory,
not-a-claim**: fixtures are deterministic synthetic 4K images (not upstream
photo/UI corpora), pinned rivals (Blood v0.0.17, libpng, libjpeg-turbo,
libwebp) are **unavailable** on this host, and the host is shared/not
claim-grade. No target bar is claimed met.

## Coverage (honest)

| Workload | targets.json bar | Status in this suite |
|---|---:|---|
| `png-decode-photo` | ≤250 ms | **Measured exploratory** safe Chemical PNG decode (zlib/DEFLATE inflate + all 5 filters + pixel digest + luma/flip transform kernel). |
| `png-decode-ui` | ≤112 ms | **Measured exploratory** safe Chemical PNG decode on UI-like 4K fixture + transform kernel. |
| `png-encode-photo` | ≤280 ms | **Measured exploratory** safe Chemical PNG encode: adaptive 5-filter selection, streaming fixed-Huffman LZ77 DEFLATE + zlib wrapper + CRC chunks. |
| `jpeg-420-decode` | ≤240 ms | **Unavailable** — no safe Chemical JPEG codec implemented in bounded A1.20 scope; no values fabricated. |
| `jpeg-420-encode` | ≤245 ms | **Unavailable** — same. |
| `webp-vp8-decode` | ≤380 ms | **Unavailable** — no safe Chemical WebP VP8 codec implemented; no values fabricated. |
| `webp-vp8l-decode` | ≤172 ms | **Unavailable** — no safe Chemical WebP VP8L codec implemented; no values fabricated. |
| `webp-vp8l-encode` | ≤78 ms | **Unavailable** — same. |

Suite gates copied from `targets.json`: peak RSS ≤80 MiB, stripped binary
≤1024 KiB, parity `max_diff=0` or exact digest per fixture, record
presets/options and encode size deltas. Millisecond bars come from upstream
fixture measurements; our synthetic 4K fixtures are labelled and not directly
comparable (recorded `comparable=false` in results).

## Files and layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: bars copied from `targets.json`, gates, labels, commands, safety audit config. |
| `README.md` | This file. |
| `fixture.py` | Deterministic synthetic 4K fixture generator: `photo.png` (RGB 3840x2160), `ui.png` (RGB flat UI-like), `photo.rgb` (raw RGB input for encode), `photo.jpg` (baseline 4:2:0 q=85), `photo.webp` (VP8 lossy q=75 m=4), `ui.webp` (VP8L lossless q=80 m=4), plus `manifest.json` with SHA-256 hashes. |
| `runner.py` | Build/parity/timing runner: generates fixtures, calls rival probes, compiles workloads sequentially with one copied `TCCCompiler`, checks parity vs independent Pillow oracle, times codec-only + wall/RSS, writes results JSON/Markdown. |
| `rivals/probe.py` | Probes Blood v0.0.17, libpng, libjpeg-turbo, libwebp; records honest `unavailable` rows with probe output and minimum install commands. |
| `png-decode-photo/`, `png-decode-ui/`, `png-encode-photo/` | Safe Chemical PNG workloads: `chemical/chemical.mod`, `chemical/src/main.ch`, `chemical/src/png_codec.ch` + per-workload `bench.toml`. |
| `jpeg-420-decode/`, `jpeg-420-encode/`, `webp-vp8-decode/`, `webp-vp8l-decode/`, `webp-vp8l-encode/` | Per-workload `bench.toml` + `README.md` recording `status = unavailable` and the reason; no source, no fake parity/numbers. |
| `scripts/run_suite.sh` | Convenience wrapper around `runner.py` using the isolated compiler copy. |

## Safe-tier PNG codec (`png_codec.ch`)

Benchmark-local safe Chemical implementation (0 `unsafe`/FFI/raw/asm tokens;
comments/strings stripped audit). All bytes go through bounds-checked
`vector<u8>` operations (`at`/`set`/`resize`/`push`); no raw pointers, C
FFI, or inline assembly.

- **Decode**: PNG container parse (8-byte signature; IHDR/PLTE/IDAT/IEND; CRC-32
  validated per chunk), zlib RFC 1950 header + Adler-32 validation, DEFLATE
  RFC 1951 inflate (stored, fixed-Huffman, dynamic-Huffman blocks; 9-bit
  prefix lookup table + canonical slow path), in-place PNG unfilter for
  None/Sub/Up/Average/Paeth, 8-bit non-interlaced grayscale/GA/RGB/RGBA and
  8-bit indexed palette expansion. Interlaced and non-8-bit-depth PNGs are
  rejected with an error.
- **Transform kernel**: deterministic luma `(77r + 150g + 29b) >> 8` over
  horizontally flipped decoded pixels, FNV-1a 64 digest. Measured separately
  as `timing transform_ns`, printed as `checksum transform_fnv64`.
- **Encode**: deterministic per-row adaptive filter selection (sampled cost
  across None/Sub/Up/Average/Paeth), all five filter applications, streaming
  fixed-Huffman LZ77 DEFLATE (64K hash table, 32 KiB window, max match 258),
  zlib header/trailer, PNG IHDR/IDAT/IEND with CRC-32. Output is validated
  independently with Pillow (pixel-exact `max_diff=0`) and Python `zlib`
  (chunk CRCs + decompressed scanline length).
- **Fixtures**: `photo.png` (5.78 MB) is decoded and re-encoded from/to
  `photo.rgb`; `ui.png` is decoded only. Exact pixel digests (CRC32 + FNV64 +
  transform FNV64) are compared to the independent Pillow oracle on every
  preflight and timing run. Optional raw pixel dump is compared byte-identical
  to Pillow's `Image.tobytes()` (`max_diff=0`).

## Build/run flags and allocator

- Compiler: isolated copy `TCCCompiler` v0.6.10 + `libtcc.so` beside it under
  `/var/tmp/chem-bin-a1.20-image/`; worktree not rebuilt. Mode `release_fast`,
  `--no-cache`, one sequential compiler invocation at a time, build dirs under
  `/var/tmp/chem-work-a1.20-image/`.
- Allocator: glibc via Chemical `std::vector` / `fs` safe APIs, single-threaded.
- Overflow policy: `release_fast` legacy wrapping (opt-in checked profile not
  wired); all indices are checked by safe vector access. FMA: not applicable.
- `import std/fs/environment` links unused `pthread_create`/`pthread_join`
  symbols; workloads spawn no threads and declare `explicit_threads = false`.
  Runtime audit passes with explicit `--allow-pthread`; strict audit is also
  recorded.
- Commands:

```bash
python3 bench/competitive/suites/image/rivals/probe.py --json
python3 bench/competitive/suites/image/fixture.py --out-dir /var/tmp/chem-work-a1.20-image/fixtures
python3 bench/competitive/suites/image/runner.py \
  --compiler /var/tmp/chem-bin-a1.20-image/TCCCompiler \
  --runs 5 --warmup 2 \
  --out-dir bench/competitive/results/a1.20-image
```

Harness `bench-prove.sh run` is not used for claims here because pinned rivals
are unavailable (it would emit unavailable-only rival receipts without a
Chemical measurement); the runner uses the harness `audit_runtime.py` tool for
zero-runtime audits and writes suite-local exploratory JSON/Markdown. No
claim-grade receipt exists and none is claimed.

## Rivals: unavailable (never zero)

`rivals/probe.py` probes and records:

- **Blood v0.0.17**: `blood --version` not found.
- **libpng**: `/usr/include/png.h`, `pkg-config libpng` absent (host runtime
  `libpng16.so.16` recorded only as environment context).
- **libjpeg-turbo**: `/usr/include/jpeglib.h`, `pkg-config libjpeg` absent
  (host runtime `libjpeg.so.8` recorded only as environment context).
- **libwebp**: `/usr/include/webp/decode.h`, `pkg-config libwebp` absent
  (host runtime `libwebp.so.7` recorded only as environment context).

Each unavailable row carries probe output and minimum install commands; no
rival timing/RSS/size is fabricated or zeroed. Pillow is used only as an
independent fixture generator/correctness oracle, never for rival timing.

## Results and no-claims

Results live in `bench/competitive/results/a1.20-image/` (`results.json`,
`raw_runs.json`, `summary.md`, `fixture_manifest.json`, `oracle_manifest.json`,
`safe-audit.json`, `rival_probes.json`). They are exploratory,
`claim=false`, `targets_met=false`; no target bar is claimed met. See
`docs/memory-safety-a1.20-image.md` for the full measured summary and
limitations.
