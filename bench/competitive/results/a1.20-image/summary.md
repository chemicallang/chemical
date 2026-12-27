# A1.20 image suite exploratory results (PNG safe codec; JPEG/WebP unavailable)

> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**
> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libpng, libjpeg-turbo, libwebp) are
> **unavailable** and carry no fabricated values. Five of eight workloads (JPEG/WebP) are
> **unavailable** (no safe Chemical codec implemented in bounded scope) and carry no timing/RSS/size.
> Fixtures are deterministic synthetic 3840x2160 RGB images (not upstream photo/UI corpora).

- Commit: `3a130ee78a23c9a022993beca28f53938273c734` (dirty=True)
- Compiler: `/var/tmp/chem-bin-a1.20-image/TCCCompiler` (sha256 `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`; `Chemical v0.6.10`)
- Host: AMD Ryzen 5 7430U with Radeon Graphics, 12 vCPUs, Linux-7.0.0-48-generic-x86_64-with-glibc2.43, kernel 7.0.0-48-generic
- CPU pin: `7` pinned=True; load1m start/max `2.34`/`2.45` (load_ok=False)
- Fixture: deterministic synthetic 4K RGB (`photo.png`, `ui.png`, `photo.jpg`, `photo.webp`, `ui.webp`, `photo.rgb`); hashes in `fixture_manifest.json`.
- Rivals: blood v0.0.17 = unavailable; libpng re-pin at release = unavailable; libjpeg-turbo re-pin at release = unavailable; libwebp re-pin at release = unavailable

## Measured rows (safe-tier Chemical PNG; exploratory)

| Workload | Runs | Codec median ms | Codec min/max ms | Transform median ms | Wall median ms | Peak RSS MiB | Stripped KiB | Parity | Unsafe tokens |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| `png-decode-photo` | 5 (+2 warmup) | 3640.913 | 3610.804/3670.242 | 298.614 | 4767.910 | 37.11 | 986.7 | exact max_diff=0 (Pillow oracle + digest) | 0 |
| `png-decode-ui` | 5 (+2 warmup) | 1585.195 | 1571.150/1589.973 | 301.965 | 2640.737 | 26.08 | 986.7 | exact max_diff=0 (Pillow oracle + digest) | 0 |
| `png-encode-photo` | 5 (+2 warmup) | 5302.125 | 5280.141/5390.633 | n/a | 6680.880 | 74.31 | 1001.1 | exact max_diff=0 (Pillow oracle + digest) | 0 |

## Target bars copied from targets.json (not claimed)

| Workload | target ms | measured codec median ms | ms comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |
|---|---:|---:|---|---|---|
| `png-decode-photo` | 250 | 3640.913 | no (synthetic 4K fixture vs upstream) | 80 / 37.11 / True | 1024 / 986.7 / True |
| `png-decode-ui` | 112 | 1585.195 | no (synthetic 4K fixture vs upstream) | 80 / 26.08 / True | 1024 / 986.7 / True |
| `png-encode-photo` | 280 | 5302.125 | no (synthetic 4K fixture vs upstream) | 80 / 74.31 / True | 1024 / 1001.1 / True |
| `jpeg-420-decode` | 240 | unavailable | n/a | 80 / n/a / n/a | 1024 / n/a / n/a |
| `jpeg-420-encode` | 245 | unavailable | n/a | 80 / n/a / n/a | 1024 / n/a / n/a |
| `webp-vp8-decode` | 380 | unavailable | n/a | 80 / n/a / n/a | 1024 / n/a / n/a |
| `webp-vp8l-decode` | 172 | unavailable | n/a | 80 / n/a / n/a | 1024 / n/a / n/a |
| `webp-vp8l-encode` | 78 | unavailable | n/a | 80 / n/a / n/a | 1024 / n/a / n/a |

## PNG parity, container validation, and audits

- `png-decode-photo`: parity `png-pixel-max_diff=0+exact-digest` ok=True max_diff=0; checksum stdout sha256 `a300d7790a27b631…`.
  - decoded raw pixels exact vs Pillow oracle: True, 24883200 B sha256 `bac8e0c811619042…`; transform luma+flip digest matches oracle.
- `png-decode-ui`: parity `png-pixel-max_diff=0+exact-digest` ok=True max_diff=0; checksum stdout sha256 `5420bd04d18ca9c2…`.
  - decoded raw pixels exact vs Pillow oracle: True, 24883200 B sha256 `5923bc0fe0897a3f…`; transform luma+flip digest matches oracle.
- `png-encode-photo`: parity `png-pixel-max_diff=0+exact-digest` ok=True max_diff=0; checksum stdout sha256 `8b4bf649363ad2ca…`.
  - encoded PNG: 12515538 B (ratio 0.503x raw), Pillow RGB exact=True, max_diff=0, chunk CRCs ok=True, zlib stream ok=True (24885360 scanline bytes).
- Safe-tier source audit totals across measured PNG Chemical sources: unsafe=0, ffi=0, raw=0, asm=0 (raw text unsafe token count=0).
- `png-decode-photo` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `png-decode-ui` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].
- `png-encode-photo` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok=True, linked_libs=['ld-linux-x86-64.so.2', 'libc.so.6', 'linux-vdso.so.1'], forbidden=0, unexpected_libs=[].

## Unavailable workloads (honest; no fabricated values)

- `jpeg-420-decode`: **unavailable** — No safe-tier Chemical JPEG/WebP codec exists in the repository or this bounded A1.20 image track; no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only. (fixture `photo.jpg` 889882 B sha256 `1d81f202ce4b919c…`; target 240 ms recorded from targets.json as goal only)
- `jpeg-420-encode`: **unavailable** — No safe-tier Chemical JPEG/WebP codec exists in the repository or this bounded A1.20 image track; no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only. (fixture `photo.rgb` 24883200 B sha256 `bac8e0c811619042…`; target 245 ms recorded from targets.json as goal only)
- `webp-vp8-decode`: **unavailable** — No safe-tier Chemical JPEG/WebP codec exists in the repository or this bounded A1.20 image track; no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only. (fixture `photo.webp` 346412 B sha256 `c984ca43bbbb0ad3…`; target 380 ms recorded from targets.json as goal only)
- `webp-vp8l-decode`: **unavailable** — No safe-tier Chemical JPEG/WebP codec exists in the repository or this bounded A1.20 image track; no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only. (fixture `ui.webp` 2912 B sha256 `93f1d216bffc6958…`; target 172 ms recorded from targets.json as goal only)
- `webp-vp8l-encode`: **unavailable** — No safe-tier Chemical JPEG/WebP codec exists in the repository or this bounded A1.20 image track; no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only. (fixture `ui.webp` 2912 B sha256 `93f1d216bffc6958…`; target 78 ms recorded from targets.json as goal only)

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

- `png-decode-photo` compile: `/var/tmp/chem-bin-a1.20-image/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-decode-photo/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-decode-photo.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/build-png-decode-photo`
- `png-decode-photo` parity: `/var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-decode-photo.bin /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/fixtures/photo.png /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/artifact-png-decode-photo`
- `png-decode-photo` timing: `/var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-decode-photo.bin /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/fixtures/photo.png`
- `png-decode-ui` compile: `/var/tmp/chem-bin-a1.20-image/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-decode-ui/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-decode-ui.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/build-png-decode-ui`
- `png-decode-ui` parity: `/var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-decode-ui.bin /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/fixtures/ui.png /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/artifact-png-decode-ui`
- `png-decode-ui` timing: `/var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-decode-ui.bin /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/fixtures/ui.png`
- `png-encode-photo` compile: `/var/tmp/chem-bin-a1.20-image/TCCCompiler /home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/image/png-encode-photo/chemical/chemical.mod -o /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-encode-photo.bin --mode release_fast --no-cache --build-dir /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/build-png-encode-photo`
- `png-encode-photo` parity: `/var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-encode-photo.bin /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/fixtures/photo.rgb 3840 2160 3 /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/artifact-png-encode-photo`
- `png-encode-photo` timing: `/var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/image-png-encode-photo.bin /var/tmp/chem-work-a1.20-image/image-run-hhsu31bo/fixtures/photo.rgb 3840 2160 3`

## Limitations / no-claims

- Exploratory/not-a-claim: shared host, load may exceed max_load_1m=0.5; TCCCompiler copied debug binary; no pinned release host.
- All PNG results use deterministic synthetic 3840x2160 RGB fixtures (not upstream photo/UI corpora); target ms bars are not comparable and no target is claimed met.
- Pinned rivals Blood v0.0.17, libpng, libjpeg-turbo, libwebp are unavailable on host; no rival timing/size/RSS is measured or fabricated.
- 5 of 8 targets.json image workloads (JPEG 4:2:0 decode/encode, WebP VP8 decode, WebP VP8L decode/encode) are unavailable: no safe Chemical codec implemented in this bounded track; no fake parity or placeholder numbers.
- PNG codec is benchmark-local safe Chemical (supports 8-bit non-interlaced grayscale/GA/RGB/RGBA/8-bit-indexed PNG, zlib/DEFLATE stored/fixed/dynamic inflate, all 5 filters, adaptive-filter fixed-Huffman LZ77 encode); interlaced/<8-bit PNGs are rejected.
- Safe-tier Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audit passes only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols; single-threaded.
- Pillow used only as independent fixture generator/correctness oracle, never rival timing.
- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture hashes in `fixture_manifest.json`; oracle metadata in `oracle_manifest.json`; audit in `safe-audit.json`.

