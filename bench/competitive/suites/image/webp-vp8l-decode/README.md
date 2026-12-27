# webp-vp8l-decode — measured exploratory (safe Chemical VP8L lossless decoder)

Safe-tier Chemical WebP lossless VP8L decoder in `chemical/src/vp8l_codec.ch`
(0 `unsafe`/FFI/raw/asm tokens). Implements RIFF/WEBP/VP8L container parse,
14-bit dimensions/version check, canonical prefix codes (simple and normal
code length codes, meta prefix groups + entropy image), LZ77 backward
references with the VP8L 2D distance map, color cache, and inverse transforms
for color indexing (including pixel bundling and delta-coded palette),
predictor (modes 0..13), color transform, and subtract-green. Subresolution
images are decoded recursively. Output is RGB (alpha channel dropped; fixture
is opaque RGB); malformed/unsupported streams are rejected.

- Fixture: `ui.webp` (lossless VP8L, 3840x2160, Pillow/libwebp produced).
- Parity contract: exact lossless pixel byte parity vs independent Pillow
  oracle (`max_diff=0`) plus exact CRC32/FNV64/luma-flip checksum digest on
  every run.
- Additional localized tests during development (not timing): Pillow-produced
  lossless 256x144 photo-derived WebP and 97x53 noise WebP (different
  transforms/cache/meta usage) decoded byte-exact, exercising predictor/color/
  subtract-green/color-cache/meta code paths.
- Note: stripped binary exceeds the 1024 KiB numeric gate (recorded honestly
  as a loss in results; no target/claim awarded). Exploratory measured;
  rivals unavailable.
