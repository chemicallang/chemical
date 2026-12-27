# jpeg-420-decode — measured exploratory (safe Chemical baseline JPEG decoder)

Safe-tier Chemical baseline JPEG 4:2:0 decoder in `chemical/src/jpeg_codec.ch`
(0 `unsafe`/FFI/raw/asm tokens). Scope: baseline sequential 8-bit 3-component
JPEG, 4:2:0 sampling (general per-component h/v sampling supported by block
layout and triangle 2x upsampling), DQT (8/16-bit), 4 DHT ids limited to 2
DC/ID tables (ids 0/1 as in the fixture), SOF0, SOS baseline, canonical
Huffman, dequant, fixed-point 8x8 IDCT, triangle 4:2:0 chroma upsampling,
YCbCr->RGB, CRC32/FNV64/luma-flip digest. Progressive/arithmetic/lossless and
restart-marker scans are rejected.

- Fixture: `photo.jpg` (baseline 4:2:0 q=85, 3840x2160).
- Parity contract: JPEG is lossy, so exact pixel equality vs Pillow/libjpeg is
  not claimed. Every run must produce deterministic exact checksums matching
  the dumped raw artifact; the Pillow decode oracle must match within recorded
  tolerance `max_diff <= 4`, `mean_abs <= 0.25` (observed max_diff=4,
  mean_abs~0.064; ~95% bytes exact). Differences come from IDCT/upsampling/color
  rounding vs libjpeg.
- Status: exploratory measured; rivals unavailable; no target bar claimed met.
