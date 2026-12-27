# A1.20 image suite exploratory results (safe PNG + JPEG + WebP VP8L/VP8)

> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**
> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libpng, libjpeg-turbo, libwebp) are
> **unavailable** and carry no fabricated values. All eight targets.json image workloads are measured
> exploratory safe Chemical ports (WebP VP8 baseline keyframe subset with exact decoded bytes vs pinned
> Pillow/libwebp oracle).
> Fixtures are deterministic synthetic 3840x2160 RGB images (not upstream photo/UI corpora).

- Commit: `705f1c47f03ab3f9dd368bf16a62ad1ba6a4846c` (dirty=True)
- Compiler: `/var/tmp/chem-bin-vp8/TCCCompiler` (sha256 `10739445c2510a18119a33ace499021b91a7c589c1f1dba16ef9da38a19d08fa`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `11` pinned=True; load1m start/max `1.75`/`3.08` (load_ok=False)
- Fixture: deterministic synthetic 4K RGB (`photo.png`, `ui.png`, `photo.jpg`, `photo.webp`, `ui.webp`, `photo.rgb`, `ui.rgb`); hashes in `fixture_manifest.json`.
- Rivals: blood v0.0.17 = unavailable; libpng re-pin at release = unavailable; libjpeg-turbo re-pin at release = unavailable; libwebp re-pin at release = unavailable

## Measured rows (safe-tier Chemical; exploratory)

| Workload | Runs | Codec median ms | Codec min/max ms | Transform median ms | Wall median ms | Peak RSS MiB | Stripped KiB | Parity | Unsafe tokens |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| `png-decode-photo` | 5 (+2 warmup) | 3259.751 | 3252.868/3297.068 | 272.452 | 4278.359 | 37.11 | 986.7 | png-exact (max_diff=0) | 0 |
| `png-decode-ui` | 5 (+2 warmup) | 1514.372 | 1513.485/1514.880 | 280.158 | 2489.596 | 26.08 | 986.7 | png-exact (max_diff=0) | 0 |
| `png-encode-photo` | 5 (+2 warmup) | 4842.713 | 4784.211/4899.406 | n/a | 6083.482 | 74.31 | 1001.1 | png-encode-exact (max_diff=0) | 0 |
| `jpeg-420-decode` | 5 (+2 warmup) | 3346.723 | 3340.974/3360.886 | 282.316 | 4111.696 | 38.88 | 1012.7 | jpeg-decode-tolerance (max_diff=4) | 0 |
| `jpeg-420-encode` | 5 (+2 warmup) | 2445.602 | 2441.174/2455.708 | n/a | 3165.779 | 29.66 | 979.1 | jpeg-encode-validate (max_diff=57) | 0 |
| `webp-vp8-decode` | 5 (+2 warmup) | 3396.375 | 3394.171/3406.622 | 270.247 | 4135.641 | 39.86 | 1115.2 | vp8-exact (max_diff=0) | 0 |
| `webp-vp8l-decode` | 5 (+2 warmup) | 784.745 | 784.332/796.144 | 274.811 | 1531.685 | 57.68 | 1060.0 | vp8l-exact (max_diff=0) | 0 |
| `webp-vp8l-encode` | 5 (+2 warmup) | 660.297 | 658.111/664.784 | n/a | 1363.262 | 27.58 | 965.4 | vp8l-encode-validate (max_diff=0) | 0 |

## Target bars copied from targets.json (not claimed)

| Workload | target ms | measured codec median ms | ms comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |
|---|---:|---:|---|---|---|
| `png-decode-photo` | 250 | 3259.751 | no (synthetic 4K fixture vs upstream) | 80 / 37.11 / True | 1024 / 986.7 / True |
| `png-decode-ui` | 112 | 1514.372 | no (synthetic 4K fixture vs upstream) | 80 / 26.08 / True | 1024 / 986.7 / True |
| `png-encode-photo` | 280 | 4842.713 | no (synthetic 4K fixture vs upstream) | 80 / 74.31 / True | 1024 / 1001.1 / True |
| `jpeg-420-decode` | 240 | 3346.723 | no (synthetic 4K fixture vs upstream) | 80 / 38.88 / True | 1024 / 1012.7 / True |
| `jpeg-420-encode` | 245 | 2445.602 | no (synthetic 4K fixture vs upstream) | 80 / 29.66 / True | 1024 / 979.1 / True |
| `webp-vp8-decode` | 380 | 3396.375 | no (synthetic 4K fixture vs upstream) | 80 / 39.86 / True | 1024 / 1115.2 / False |
| `webp-vp8l-decode` | 172 | 784.745 | no (synthetic 4K fixture vs upstream) | 80 / 57.68 / True | 1024 / 1060.0 / False |
| `webp-vp8l-encode` | 78 | 660.297 | no (synthetic 4K fixture vs upstream) | 80 / 27.58 / True | 1024 / 965.4 / True |

## Parity, container validation, and audits

- `png-decode-photo`: parity `png-exact` ok=True max_diff=0; checksum stdout sha256 `a300d7790a27b631…`.
  - decoded raw pixels: exact vs Pillow oracle=True, 24883200 B sha256 `bac8e0c811619042…`, max_diff=0, mean_abs=0.000000, tolerance=None.
- `png-decode-ui`: parity `png-exact` ok=True max_diff=0; checksum stdout sha256 `5420bd04d18ca9c2…`.
  - decoded raw pixels: exact vs Pillow oracle=True, 24883200 B sha256 `5923bc0fe0897a3f…`, max_diff=0, mean_abs=0.000000, tolerance=None.
- `png-encode-photo`: parity `png-encode-exact` ok=True max_diff=0; checksum stdout sha256 `8b4bf649363ad2ca…`.
  - encoded output: 12515538 B (ratio 0.503x raw), Pillow exact=True, max_diff=0, chunk_crcs_ok=True, zlib_stream_ok=True (24885360 scanline bytes).
- `jpeg-420-decode`: parity `jpeg-decode-tolerance` ok=True max_diff=4; checksum stdout sha256 `10ef31885c960ed7…`.
  - decoded raw pixels: exact vs Pillow oracle=False, 24883200 B sha256 `2713443165231b1d…`, max_diff=4, mean_abs=0.063881, tolerance={'max_diff_max': 4, 'mean_abs_max': 0.25}.
- `jpeg-420-encode`: parity `jpeg-encode-validate` ok=True max_diff=57; checksum stdout sha256 `a00c6a690e4a3e6c…`.
  - encoded output: 1797250 B (ratio 0.072x raw), Pillow exact=False, max_diff=57, mean_abs=0.967759, psnr=43.386 dB, tolerance={'max_diff_max': 64, 'mean_abs_max': 2.0, 'psnr_min_db': 40.0}, 420_ok=True, eoi=True, chemical_decoder_crosscheck={'exact_bytes_vs_pillow_decode': False, 'max_diff': 4, 'mean_abs': 0.060212834362139915, 'tolerance': {'max_diff_max': 4, 'mean_abs_max': 0.25}, 'within_tolerance': True}.
- `webp-vp8-decode`: parity `vp8-exact` ok=True max_diff=0; checksum stdout sha256 `70da45c0e25546d6…`.
  - decoded raw pixels: exact vs Pillow oracle=True, 24883200 B sha256 `ca7c3da58eecdbd2…`, max_diff=0, mean_abs=0.000000, tolerance={'contract': 'exact decoded RGB bytes vs pinned Pillow/libwebp 1.5.0 oracle (VP8 baseline keyframe 8-bit 4:2:0, libwebp fancy upsampling + fixed-point YUV->RGB); max_diff_max=0, mean_abs_max=0.0', 'max_diff_max': 0, 'mean_abs_max': 0.0}.
- `webp-vp8l-decode`: parity `vp8l-exact` ok=True max_diff=0; checksum stdout sha256 `5420bd04d18ca9c2…`.
  - decoded raw pixels: exact vs Pillow oracle=True, 24883200 B sha256 `5923bc0fe0897a3f…`, max_diff=0, mean_abs=0.000000, tolerance=None.
- `webp-vp8l-encode`: parity `vp8l-encode-validate` ok=True max_diff=0; checksum stdout sha256 `abd6ba39d2a30da6…`.
  - encoded output: 537126 B (ratio 0.022x raw), Pillow exact=True, max_diff=0, container_ok=True, riff_webp_vp8l_ok=True, chemical_decoder_crosscheck={'exact_bytes_vs_input_raw': True, 'max_diff': 0}.
- Safe-tier source audit totals across measured Chemical sources: unsafe=0, ffi=0, raw=0, asm=0 (raw text unsafe token count=0).
- `png-decode-photo` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `png-decode-ui` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `png-encode-photo` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `jpeg-420-decode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `jpeg-420-encode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `webp-vp8-decode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `webp-vp8l-decode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `webp-vp8l-encode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].

## Unavailable workloads (honest; no fabricated values)

- None: all 8 targets.json image workloads have measured exploratory safe Chemical implementations; lossy WebP VP8 is measured on a baseline keyframe 8-bit 4:2:0 subset.

## Rival unavailable status

- **blood** (pinned `v0.0.17`): **unavailable** — Blood v0.0.17 compiler/runtime not installed on host
  - install: Install anomalous/blood v0.0.17 (or latest re-pinned release) into bench/competitive/.cache/toolchains/blood.
  - install: Verify the upstream release artifact SHA-256 and record binary_sha256 in the receipt.
  - install: Run `blood --version` and re-run the image suite same-host on the pinned host.
- **libpng** (pinned `re-pin at release`): **unavailable** — pinned libpng development package/headers/link artifact not provisioned (header /usr/include/png.h present=False, pkg-config libpng present=False); host runtime .so presence is recorded for environment context only and is not a pinned rival
  - install: Select and record an exact libpng release tag/archive SHA-256 at release provisioning (pins.toml).
  - install: Build/install with CFLAGS='-O3 -march=x86-64-v3' (or install matching distro libpng-dev) so /usr/include/png.h, libpng.so and libpng.pc exist.
  - install: Write a pinned same-host C reference driver and record library SHA-256; re-run image suite same-host.
- **libjpeg-turbo** (pinned `re-pin at release`): **unavailable** — pinned libjpeg-turbo development package/headers/link artifact not provisioned (header /usr/include/jpeglib.h present=False, pkg-config libjpeg present=False); host runtime .so presence is recorded for environment context only and is not a pinned rival
  - install: Select and record an exact libjpeg-turbo release tag/archive SHA-256 at release provisioning.
  - install: Build/install with -O3 -march=x86-64-v3 (or install matching distro libjpeg-turbo-dev) so /usr/include/jpeglib.h, libjpeg.so and libjpeg.pc exist.
  - install: Write a pinned same-host C reference driver (4:2:0 decode/encode) and record library SHA-256; re-run same-host.
- **libwebp** (pinned `re-pin at release`): **unavailable** — pinned libwebp development package/headers/link artifact not provisioned (header /usr/include/webp/decode.h present=False, pkg-config libwebp present=False); host runtime .so presence is recorded for environment context only and is not a pinned rival
  - install: Select and record an exact libwebp release tag/archive SHA-256 at release provisioning.
  - install: Build/install with -O3 -march=x86-64-v3 (or install matching distro libwebp-dev) so /usr/include/webp/decode.h, libwebp.so and libwebp.pc exist.
  - install: Write a pinned same-host C reference driver (VP8 decode, VP8L decode/encode) and record library SHA-256; re-run same-host.

## Exact commands

- `png-decode-photo` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-decode-photo/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-decode-photo.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-png-decode-photo`
- `png-decode-photo` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-decode-photo.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.png /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-png-decode-photo`
- `png-decode-photo` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-decode-photo.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.png`
- `png-decode-ui` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-decode-ui/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-decode-ui.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-png-decode-ui`
- `png-decode-ui` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-decode-ui.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/ui.png /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-png-decode-ui`
- `png-decode-ui` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-decode-ui.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/ui.png`
- `png-encode-photo` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-encode-photo/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-encode-photo.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-png-encode-photo`
- `png-encode-photo` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-encode-photo.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.rgb 3840 2160 3 /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-png-encode-photo`
- `png-encode-photo` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-png-encode-photo.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.rgb 3840 2160 3`
- `jpeg-420-decode` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/jpeg-420-decode/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-jpeg-420-decode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-jpeg-420-decode`
- `jpeg-420-decode` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-jpeg-420-decode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.jpg /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-jpeg-420-decode`
- `jpeg-420-decode` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-jpeg-420-decode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.jpg`
- `jpeg-420-encode` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/jpeg-420-encode/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-jpeg-420-encode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-jpeg-420-encode`
- `jpeg-420-encode` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-jpeg-420-encode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.rgb 3840 2160 3 /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-jpeg-420-encode`
- `jpeg-420-encode` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-jpeg-420-encode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.rgb 3840 2160 3`
- `webp-vp8-decode` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/webp-vp8-decode/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8-decode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-webp-vp8-decode`
- `webp-vp8-decode` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8-decode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.webp /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-webp-vp8-decode`
- `webp-vp8-decode` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8-decode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/photo.webp`
- `webp-vp8l-decode` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/webp-vp8l-decode/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8l-decode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-webp-vp8l-decode`
- `webp-vp8l-decode` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8l-decode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/ui.webp /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-webp-vp8l-decode`
- `webp-vp8l-decode` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8l-decode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/ui.webp`
- `webp-vp8l-encode` compile: `/var/tmp/chem-bin-vp8/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/webp-vp8l-encode/chemical/chemical.mod -o /var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8l-encode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-vp8/image-run-uokw2l_5/build-webp-vp8l-encode`
- `webp-vp8l-encode` parity: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8l-encode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/ui.rgb 3840 2160 3 /var/tmp/chem-work-vp8/image-run-uokw2l_5/artifact-webp-vp8l-encode`
- `webp-vp8l-encode` timing: `/var/tmp/chem-work-vp8/image-run-uokw2l_5/image-webp-vp8l-encode.bin /var/tmp/chem-work-vp8/image-run-uokw2l_5/fixtures/ui.rgb 3840 2160 3`

## Limitations / no-claims

- Exploratory/not-a-claim: shared host, load may exceed max_load_1m=0.5; TCCCompiler copied debug binary; no pinned release host.
- All measured results use deterministic synthetic 3840x2160 RGB fixtures (not upstream photo/UI corpora); target ms bars are not comparable and no target is claimed met.
- Pinned rivals Blood v0.0.17, libpng, libjpeg-turbo, libwebp are unavailable on host; no rival timing/size/RSS is measured or fabricated.
- WebP lossy VP8 decode implements a baseline keyframe 8-bit 4:2:0 subset (no alpha/interframe/animation/threads): RIFF/VP8 parse, boolean range decoder, keyframe header/segment/loop-filter/quant/token-partition parsing, token probability updates + skip, keyframe and 4x4 mode trees with contexts, all intra predictors (16x16/8x8 DC/V/H/TM and 10 4x4 modes), WHT/IDCT, normal/simple loop filter, and libwebp-compatible fancy 4:2:0 upsampling + fixed-point YUV->RGB. Exact decoded RGB bytes vs pinned Pillow 12.1.1/libwebp 1.5.0 oracle on photo.webp (max_diff=0, mean_abs=0); non-keyframe/ALPH/VP8L inputs are rejected.
- JPEG 4:2:0 decode parity is explicitly lossy: deterministic exact digest + Pillow oracle max_diff<=4 and mean_abs<=0.25 (observed max_diff=4, mean_abs~0.064 on photo.jpg); IDCT/upsampling/color rounding differ from libjpeg.
- JPEG 4:2:0 encode is deterministic baseline quality=85 4:2:0 with benchmark-local canonical Huffman tables; Pillow decode tolerance PSNR>=40 dB, mean_abs<=2.0, max_diff<=64 (observed PSNR~43.4 dB, mean_abs~0.97, max_diff=57) and Chemical decoder cross-check tolerance max_diff<=4.
- WebP VP8L decode is exact lossless (exact pixel bytes vs Pillow/libwebp); decoder implements RIFF/VP8L, prefix codes, meta groups, LZ77/distance map, color cache, and all four inverse transforms. Encoder is a valid compliant VP8L subset (no transforms/color cache/meta; fixed canonical prefix codes + LZ77), exact pixel parity via Pillow and Chemical decoder, but compressed sizes are much larger than libwebp on UI fixtures.
- PNG codec is benchmark-local safe Chemical (supports 8-bit non-interlaced grayscale/GA/RGB/RGBA/8-bit-indexed PNG, zlib/DEFLATE stored/fixed/dynamic inflate, all 5 filters, adaptive-filter fixed-Huffman LZ77 encode); interlaced/<8-bit PNGs are rejected.
- JPEG decoder supports baseline sequential 8-bit 3-component files with up to 2 DC/AC Huffman table ids (fixture uses 4:2:0 and ids 0/1); progressive/arithmetic/lossless/restart-marker scans are rejected.
- WebP VP8 decoder stripped binary is 1115.2 KiB and exceeds the 1024 KiB numeric size gate; recorded as an honest numeric loss (not hidden). It decodes only baseline keyframe 8-bit 4:2:0 (no alpha/interframe/animation/scaling) and rejects malformed/unsupported streams.
- WebP VP8L decoder outputs RGB (drops alpha); fixture is opaque RGB. Its stripped binary (1060.0 KiB) also exceeds the 1024 KiB numeric size gate; this is recorded as an honest numeric loss, not hidden.
- Safe-tier Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audit passes only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols; single-threaded.
- Pillow used only as independent fixture generator/correctness oracle, never rival timing.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture hashes in `fixture_manifest.json`; oracle metadata in `oracle_manifest.json`; audit in `safe-audit.json`.

