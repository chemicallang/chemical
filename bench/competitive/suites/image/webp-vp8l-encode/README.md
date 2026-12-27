# webp-vp8l-encode — measured exploratory (safe Chemical VP8L lossless encoder)

Safe-tier Chemical WebP lossless VP8L encoder in `chemical/src/vp8l_codec.ch`
(0 `unsafe`/FFI/raw/asm tokens). Emits deterministic RIFF/WEBP/VP8L files
that Pillow/libwebp decodes losslessly. Documented compliant subset:

- Opaque RGB input (alpha=255), no transforms (no predictor/color/subtract
  green/color indexing), no color cache, no meta prefix groups.
- Fixed canonical prefix-code tables: green+length alphabet 280 (232 len8 +
  48 len9), red/blue/alpha 256 (all len8), distance 40 (24 len5 + 16 len6),
  using normal code-length encoding with a 5-symbol code-length Huffman table
  (symbols 5,6,8,9,16).
- LZ77 backward references with a 64K-entry nearest-previous hash matcher,
  max match 4096, distances encoded as direct distance codes >120
  (distance <= 1,000,000 pixels); otherwise literals in G,R,B,A order.
- Compression is much weaker than libwebp on the UI fixture (no transforms or
  color cache), but output is valid, deterministic, and pixel-exact.

Parity contract: Pillow decodes output to 3840x2160 RGB byte-identical to
input raw (`max_diff=0`), Chemical VP8L decoder cross-check exact, RIFF/VP8L
container header/chunk sizes validated, output digest deterministic across
runs. Rivals unavailable; exploratory only; no target bar claimed met.
