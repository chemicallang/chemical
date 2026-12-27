# A1.20 image suite exploratory results (safe PNG + JPEG + VP8L; lossy WebP VP8 unavailable)

> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**
> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libpng, libjpeg-turbo, libwebp) are
> **unavailable** and carry no fabricated values. Seven of eight workloads are measured exploratory safe
> Chemical ports; lossy WebP VP8 decode remains **unavailable** with no timing/RSS/size/parity values.
> Fixtures are deterministic synthetic 3840x2160 RGB images (not upstream photo/UI corpora).

- Commit: `599ebbcbc5e0531be2fa393723658af1dcae091f` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler` (sha256 `2717f4e2fda98ef8445ea5f835152696a57b2a13c015a4b84314dda794370a3a`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `7` pinned=True; load1m start/max `1.70`/`2.95` (load_ok=False)
- Fixture: deterministic synthetic 4K RGB (`photo.png`, `ui.png`, `photo.jpg`, `photo.webp`, `ui.webp`, `photo.rgb`, `ui.rgb`); hashes in `fixture_manifest.json`.
- Rivals: blood v0.0.17 = unavailable; libpng re-pin at release = unavailable; libjpeg-turbo re-pin at release = unavailable; libwebp re-pin at release = unavailable

## Measured rows (safe-tier Chemical; exploratory)

| Workload | Runs | Codec median ms | Codec min/max ms | Transform median ms | Wall median ms | Peak RSS MiB | Stripped KiB | Parity | Unsafe tokens |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| `png-decode-photo` | 5 (+2 warmup) | 4679.467 | 3677.498/5055.472 | 381.987 | 5868.411 | 37.08 | 986.7 | png-exact (max_diff=0) | 0 |
| `png-decode-ui` | 5 (+2 warmup) | 1572.902 | 1545.133/1580.063 | 297.792 | 2628.486 | 26.08 | 986.7 | png-exact (max_diff=0) | 0 |
| `png-encode-photo` | 5 (+2 warmup) | 5141.704 | 5116.944/5462.602 | n/a | 6488.566 | 74.31 | 1001.1 | png-encode-exact (max_diff=0) | 0 |
| `jpeg-420-decode` | 5 (+2 warmup) | 3724.881 | 3677.127/3747.017 | 302.832 | 4563.962 | 38.83 | 1012.7 | jpeg-decode-tolerance (max_diff=4) | 0 |
| `jpeg-420-encode` | 5 (+2 warmup) | 2741.642 | 2696.129/2793.941 | n/a | 3557.131 | 29.66 | 979.1 | jpeg-encode-validate (max_diff=57) | 0 |
| `webp-vp8l-decode` | 5 (+2 warmup) | 867.714 | 861.357/874.371 | 299.541 | 1694.113 | 57.66 | 1060.0 | vp8l-exact (max_diff=0) | 0 |
| `webp-vp8l-encode` | 5 (+2 warmup) | 724.133 | 721.842/728.501 | n/a | 1514.893 | 27.52 | 965.4 | vp8l-encode-validate (max_diff=0) | 0 |

## Target bars copied from targets.json (not claimed)

| Workload | target ms | measured codec median ms | ms comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |
|---|---:|---:|---|---|---|
| `png-decode-photo` | 250 | 4679.467 | no (synthetic 4K fixture vs upstream) | 80 / 37.08 / True | 1024 / 986.7 / True |
| `png-decode-ui` | 112 | 1572.902 | no (synthetic 4K fixture vs upstream) | 80 / 26.08 / True | 1024 / 986.7 / True |
| `png-encode-photo` | 280 | 5141.704 | no (synthetic 4K fixture vs upstream) | 80 / 74.31 / True | 1024 / 1001.1 / True |
| `jpeg-420-decode` | 240 | 3724.881 | no (synthetic 4K fixture vs upstream) | 80 / 38.83 / True | 1024 / 1012.7 / True |
| `jpeg-420-encode` | 245 | 2741.642 | no (synthetic 4K fixture vs upstream) | 80 / 29.66 / True | 1024 / 979.1 / True |
| `webp-vp8-decode` | 380 | unavailable | n/a | 80 / n/a / n/a | 1024 / n/a / n/a |
| `webp-vp8l-decode` | 172 | 867.714 | no (synthetic 4K fixture vs upstream) | 80 / 57.66 / True | 1024 / 1060.0 / False |
| `webp-vp8l-encode` | 78 | 724.133 | no (synthetic 4K fixture vs upstream) | 80 / 27.52 / True | 1024 / 965.4 / True |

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
- `webp-vp8l-decode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `webp-vp8l-encode` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].

## Unavailable workloads (honest; no fabricated values)

- `webp-vp8-decode`: **unavailable** — Safe-tier Chemical JPEG baseline 4:2:0 and WebP VP8L lossless decoders/encoders are implemented in this suite, but lossy WebP VP8 (RFC 6386 boolean decoder, intra prediction, transforms, loop filter, entropy coding) remains out of the bounded A1.20 image scope; no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only. (fixture `photo.webp` 346412 B sha256 `c984ca43bbbb0ad3…`; target 380 ms recorded from targets.json as goal only)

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

- `png-decode-photo` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-decode-photo/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-decode-photo.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-png-decode-photo`
- `png-decode-photo` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-decode-photo.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.png /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-png-decode-photo`
- `png-decode-photo` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-decode-photo.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.png`
- `png-decode-ui` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-decode-ui/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-decode-ui.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-png-decode-ui`
- `png-decode-ui` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-decode-ui.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/ui.png /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-png-decode-ui`
- `png-decode-ui` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-decode-ui.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/ui.png`
- `png-encode-photo` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-encode-photo/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-encode-photo.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-png-encode-photo`
- `png-encode-photo` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-encode-photo.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.rgb 3840 2160 3 /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-png-encode-photo`
- `png-encode-photo` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-png-encode-photo.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.rgb 3840 2160 3`
- `jpeg-420-decode` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/jpeg-420-decode/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-jpeg-420-decode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-jpeg-420-decode`
- `jpeg-420-decode` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-jpeg-420-decode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.jpg /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-jpeg-420-decode`
- `jpeg-420-decode` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-jpeg-420-decode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.jpg`
- `jpeg-420-encode` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/jpeg-420-encode/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-jpeg-420-encode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-jpeg-420-encode`
- `jpeg-420-encode` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-jpeg-420-encode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.rgb 3840 2160 3 /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-jpeg-420-encode`
- `jpeg-420-encode` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-jpeg-420-encode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/photo.rgb 3840 2160 3`
- `webp-vp8l-decode` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/webp-vp8l-decode/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-webp-vp8l-decode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-webp-vp8l-decode`
- `webp-vp8l-decode` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-webp-vp8l-decode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/ui.webp /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-webp-vp8l-decode`
- `webp-vp8l-decode` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-webp-vp8l-decode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/ui.webp`
- `webp-vp8l-encode` compile: `/var/tmp/chem-bin-a1.20-image2/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/webp-vp8l-encode/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-webp-vp8l-encode.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/build-webp-vp8l-encode`
- `webp-vp8l-encode` parity: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-webp-vp8l-encode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/ui.rgb 3840 2160 3 /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/artifact-webp-vp8l-encode`
- `webp-vp8l-encode` timing: `/var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/image-webp-vp8l-encode.bin /var/tmp/chem-work-a1.20-image2/image-run-vq5q8wlp/fixtures/ui.rgb 3840 2160 3`

## Limitations / no-claims

- Exploratory/not-a-claim: shared host, load may exceed max_load_1m=0.5; TCCCompiler copied debug binary; no pinned release host.
- All measured results use deterministic synthetic 3840x2160 RGB fixtures (not upstream photo/UI corpora); target ms bars are not comparable and no target is claimed met.
- Pinned rivals Blood v0.0.17, libpng, libjpeg-turbo, libwebp are unavailable on host; no rival timing/size/RSS is measured or fabricated.
- 1 of 8 targets.json image workloads (WebP lossy VP8 decode) remains unavailable: no safe Chemical VP8 lossy codec implemented in bounded scope; no fake parity or placeholder numbers.
- JPEG 4:2:0 decode parity is explicitly lossy: deterministic exact digest + Pillow oracle max_diff<=4 and mean_abs<=0.25 (observed max_diff=4, mean_abs~0.064 on photo.jpg); IDCT/upsampling/color rounding differ from libjpeg.
- JPEG 4:2:0 encode is deterministic baseline quality=85 4:2:0 with benchmark-local canonical Huffman tables; Pillow decode tolerance PSNR>=40 dB, mean_abs<=2.0, max_diff<=64 (observed PSNR~43.4 dB, mean_abs~0.97, max_diff=57) and Chemical decoder cross-check tolerance max_diff<=4.
- WebP VP8L decode is exact lossless (exact pixel bytes vs Pillow/libwebp); decoder implements RIFF/VP8L, prefix codes, meta groups, LZ77/distance map, color cache, and all four inverse transforms. Encoder is a valid compliant VP8L subset (no transforms/color cache/meta; fixed canonical prefix codes + LZ77), exact pixel parity via Pillow and Chemical decoder, but compressed sizes are much larger than libwebp on UI fixtures.
- PNG codec is benchmark-local safe Chemical (supports 8-bit non-interlaced grayscale/GA/RGB/RGBA/8-bit-indexed PNG, zlib/DEFLATE stored/fixed/dynamic inflate, all 5 filters, adaptive-filter fixed-Huffman LZ77 encode); interlaced/<8-bit PNGs are rejected.
- JPEG decoder supports baseline sequential 8-bit 3-component files with up to 2 DC/AC Huffman table ids (fixture uses 4:2:0 and ids 0/1); progressive/arithmetic/lossless/restart-marker scans are rejected.
- WebP VP8L decoder outputs RGB (drops alpha); fixture is opaque RGB. Its stripped binary exceeds the 1024 KiB numeric size gate; this is recorded as an honest numeric loss, not hidden.
- Safe-tier Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audit passes only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols; single-threaded.
- Pillow used only as independent fixture generator/correctness oracle, never rival timing.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture hashes in `fixture_manifest.json`; oracle metadata in `oracle_manifest.json`; audit in `safe-audit.json`.

