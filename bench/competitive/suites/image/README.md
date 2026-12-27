# A1.20 image suite (exploratory: safe PNG + JPEG 4:2:0 + WebP VP8 lossy keyframe + VP8L)

Safe-tier Chemical workloads for all eight `image` rows of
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
| `jpeg-420-decode` | ≤240 ms | **Measured exploratory** safe Chemical baseline JPEG 4:2:0 decode (DQT/DHT/SOF0/SOS, Huffman, dequant, fixed-point IDCT, triangle chroma upsampling, YCbCr->RGB). **Lossy tolerance parity**: deterministic digest + Pillow oracle `max_diff<=4`, `mean_abs<=0.25`. |
| `jpeg-420-encode` | ≤245 ms | **Measured exploratory** safe Chemical baseline JPEG 4:2:0 encode (RGB->YCbCr, 4:2:0 subsampling, forward DCT, IJG quality=85 quant tables, deterministic canonical non-all-ones Huffman tables, byte stuffing). **Lossy tolerance parity**: Pillow decode `PSNR>=40 dB`, `mean_abs<=2.0`, `max_diff<=64`; Chemical decoder cross-check `max_diff<=4`. |
| `webp-vp8-decode` | ≤380 ms | **Measured exploratory** safe Chemical lossy VP8 baseline keyframe 8-bit 4:2:0 decoder (RIFF/VP8 parse, boolean range decoder, token probability updates/skip, keyframe/4x4 mode trees with contexts, all intra predictors, WHT/IDCT, normal/simple loop filter, libwebp-compatible fancy 4:2:0 upsampling + fixed-point YUV->RGB). **Exact decoded RGB parity** vs pinned Pillow 12.1.1/libwebp 1.5.0 oracle (`max_diff=0`, `mean_abs=0.0`) on `photo.webp`; alpha/interframe/animation rejected. Note stripped binary is 1115.2 KiB (exceeds 1024 KiB gate; honest numeric loss). |
| `webp-vp8l-decode` | ≤172 ms | **Measured exploratory** safe Chemical WebP VP8L lossless decode (RIFF/VP8L, simple/normal canonical prefix codes, meta prefix groups, LZ77 + distance map, color cache, color-indexing/predictor/color/subtract-green inverse transforms). **Exact lossless parity** (`max_diff=0` vs Pillow/libwebp + exact digest). Note stripped binary exceeds 1024 KiB gate (honest numeric loss). |
| `webp-vp8l-encode` | ≤78 ms | **Measured exploratory** safe Chemical WebP VP8L lossless encode (valid compliant subset: no transforms/color cache/meta prefix; fixed canonical prefix-code tables + hash LZ77 backward refs). **Exact lossless parity** via Pillow decode and Chemical decoder cross-check; weaker compression than libwebp on UI fixture. |

Suite gates copied from `targets.json`: peak RSS ≤80 MiB, stripped binary
≤1024 KiB, parity per workload contract (PNG/VP8L exact `max_diff=0` + digest;
JPEG explicit lossy tolerance recorded in `results.json`), record
presets/options and encode size deltas. Millisecond bars come from upstream
fixture measurements; our synthetic 4K fixtures are labelled and not directly
comparable (recorded `comparable=false` in results). No target bar is claimed
met (`claim.claimed=false`, `targets_met=false`).

## Files and layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: bars copied from `targets.json`, gates, labels, commands, safety audit config. |
| `README.md` | This file. |
| `fixture.py` | Deterministic synthetic 4K fixture generator: `photo.png` (RGB 3840x2160), `ui.png` (RGB flat UI-like), `photo.rgb` (raw RGB input for PNG/JPEG encode), `ui.rgb` (raw RGB input for VP8L encode), `photo.jpg` (baseline 4:2:0 q=85), `photo.webp` (VP8 lossy q=75 m=4 input for VP8 decode + Pillow oracle), `ui.webp` (VP8L lossless q=80 m=4), plus `manifest.json` with SHA-256 hashes. |
| `runner.py` | Build/parity/timing runner: generates fixtures, calls rival probes, compiles all measured workloads sequentially with one copied `TCCCompiler`, validates parity against independent Pillow oracle + container checks + Chemical decoder cross-checks, times codec-only + wall/RSS, writes results JSON/Markdown. |
| `rivals/probe.py` | Probes Blood v0.0.17, libpng, libjpeg-turbo, libwebp; records honest `unavailable` rows with probe output and minimum install commands. |
| `png-decode-photo/`, `png-decode-ui/`, `png-encode-photo/` | Safe Chemical PNG workloads: `chemical/chemical.mod`, `chemical/src/main.ch`, `chemical/src/png_codec.ch` + per-workload `bench.toml`/`README.md`. |
| `jpeg-420-decode/`, `jpeg-420-encode/` | Safe Chemical baseline JPEG 4:2:0 decode/encode workloads (`chemical/src/jpeg_codec.ch`) + per-workload `bench.toml`/`README.md`. |
| `webp-vp8l-decode/`, `webp-vp8l-encode/` | Safe Chemical VP8L lossless decode/encode workloads (`chemical/src/vp8l_codec.ch`) + per-workload `bench.toml`/`README.md`. |
| `webp-vp8-decode/` | Safe Chemical VP8 baseline keyframe decoder (`chemical/src/vp8_codec.ch`) + per-workload `bench.toml`/`README.md`; exact RGB byte parity vs pinned Pillow/libwebp oracle on `photo.webp`. |
| `scripts/run_suite.sh` | Convenience wrapper around `runner.py` using the isolated compiler copy. |

## Safe-tier codecs (benchmark-local, 0 unsafe/FFI/raw/asm tokens)

All sources pass the stripped-comment/string token audit (unsafe=ffi=raw=asm=0)
and all buffers go through bounds-checked `vector` operations; no raw pointers,
C FFI, or inline assembly.

- **PNG** (`png_codec.ch`, split decode-only/encode-only): PNG container parse
  with chunk CRC-32 validation, zlib RFC 1950 + DEFLATE RFC 1951 inflate
  (stored/fixed/dynamic), all five unfilters, 8-bit non-interlaced
  gray/GA/RGB/RGBA and 8-bit indexed palette; encode uses per-row adaptive
  filter selection, streaming fixed-Huffman LZ77 DEFLATE, zlib wrapper,
  IHDR/IDAT/IEND CRC-32. Exact pixel parity (`max_diff=0`).
- **JPEG baseline 4:2:0 decode** (`jpeg_codec.ch`): DQT (8/16-bit), DHT
  (DC/AC ids 0/1), SOF0, SOS baseline, canonical Huffman, dequant, fixed-point
  8x8 IDCT (12-bit cosine matrix), triangle 4:2:0 chroma upsampling,
  YCbCr->RGB, CRC32/FNV64/luma-flip digest. Progressive/arithmetic/lossless and
  restart-marker scans rejected. Lossy parity contract documented above and in
  `jpeg-420-decode/bench.toml` (observed max_diff=4, mean_abs≈0.0639).
- **JPEG baseline 4:2:0 encode** (`jpeg_codec.ch`): RGB->YCbCr fixed-point
  conversion, 2x2 box chroma subsampling, fixed-point 8x8 forward DCT,
  quantize with IJG quality=85 standard luma/chroma tables (scale=30), custom
  canonical Huffman tables avoiding the all-ones codeword (DC 11×len4 +1×len5;
  AC 255×len9 +1×len10), 0xFF byte stuffing, DQT/SOF0/DHT/SOS/EOI. Output is
  deterministic and decodable by Pillow; observed PSNR≈43.4 dB, mean_abs≈0.97,
  max_diff=57 vs input, and Chemical decoder differs from Pillow decode by
  max_diff=4.
- **WebP VP8 lossy decode** (`vp8_codec.ch`): RIFF/WEBP/`VP8 ` parse; VP8
  frame/keyframe header; boolean arithmetic range decoder (header + 1..8 token
  partitions); segmentation/loop-filter/quant/reference/entropy header; token
  probability updates + skip; keyframe y/uv/4x4 b-mode trees with above/left
  contexts; residual token tree with dequant; WHT/IDCT; all intra predictors
  (16x16/8x8 DC/V/H/TM and 10 4x4 modes); normal/simple loop filter; and
  libwebp-compatible fancy 4:2:0 chroma upsampling + fixed-point YUV->RGB.
  Baseline keyframe 8-bit 4:2:0 subset only; alpha (`ALPH`), interframes,
  animations, scaling and malformed/truncated streams rejected. Observed
  decoded RGB bytes byte-identical to pinned Pillow 12.1.1/libwebp 1.5.0 on
  `photo.webp` (max_diff=0, mean_abs=0.0); tolerance contract documented in
  `bench.toml`/`results.json` depends on libwebp fancy upsampling + RGB
  conversion rounding.
- **WebP VP8L decode** (`vp8l_codec.ch`): RIFF/WEBP/VP8L parse, signature/
  version/dimensions check, canonical prefix codes (simple/normal code-length
  codes, meta prefix groups + entropy image), LZ77 + 2D distance map, color
  cache, recursive subimages, inverse color-indexing (palette delta decode and
  pixel bundling), predictor (modes 0..13), color transform, subtract-green.
  Exact lossless pixel parity vs Pillow/libwebp on 3840x2160 `ui.webp` plus
  localized 256x144 photo-derived and 97x53 noise Pillow VP8L tests covering
  other transforms/cache/meta paths. Outputs RGB (drops alpha; fixture opaque).
- **WebP VP8L encode** (`vp8l_codec.ch`): valid compliant lossless subset with
  opaque RGB input, no transforms/color cache/meta prefix groups, deterministic
  fixed canonical prefix-code tables (green+len alphabet 280: 232×len8 +48×len9;
  RGBA 256×len8; distance 40: 24×len5 +16×len6; 5-symbol code-length table
  5/6/8/9/16), and hash-LZ77 backward references (64K hash, max match 4096,
  direct distance codes >120, distance ≤1,000,000). Pillow decodes output
  byte-exact to input; Chemical decoder cross-check exact; output is larger than
  libwebp's transform/cache-compressed `ui.webp` (documented honest limit).

## Build/run flags and allocator

- Compiler: isolated copy `TCCCompiler` v0.6.10 + `libtcc.so` beside it under
  `/var/tmp/chem-bin-vp8/`; worktree not rebuilt (shared main worktree was not
  built/copied LLVM). Mode `release_fast`, `--no-cache`, one sequential compiler
  invocation at a time, build dirs under `/var/tmp/chem-work-vp8/`; temporary
  binary/workdir were removed after the run.
- Allocator: glibc via Chemical `std::vector` / `fs` safe APIs, single-threaded.
- Overflow policy: `release_fast` legacy wrapping; all indices checked by safe
  vector access. FMA: not applicable (integer codecs).
- `import std/fs/environment` links unused `pthread_create`/`pthread_join`
  symbols; workloads spawn no threads and declare `explicit_threads = false`.
  Runtime audit passes with explicit `--allow-pthread`; strict audit is also
  recorded.
- Commands:

```bash
python3 bench/competitive/suites/image/rivals/probe.py --json
python3 bench/competitive/suites/image/fixture.py --out-dir /var/tmp/chem-work-vp8/fixtures
python3 bench/competitive/suites/image/runner.py \
  --compiler /var/tmp/chem-bin-vp8/TCCCompiler \
  --runs 5 --warmup 2 \
  --out-dir bench/competitive/results/a1.20-image \
  --work-dir /var/tmp/chem-work-vp8
```

Harness `bench-prove.sh run` is not used for claims here because pinned rivals
are unavailable; the runner uses the harness `audit_runtime.py` tool for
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
