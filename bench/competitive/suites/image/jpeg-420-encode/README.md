# jpeg-420-encode — measured exploratory (safe Chemical baseline JPEG encoder)

Safe-tier Chemical baseline JPEG 4:2:0 encoder in `chemical/src/jpeg_codec.ch`
(0 `unsafe`/FFI/raw/asm tokens). Converts raw RGB to YCbCr with fixed-point
integer formulas, applies 2x2 box chroma subsampling, 8x8 forward DCT
(fixed-point cosine matrix), quantizes with IJG quality=85 scaled standard
luma/chroma tables (scale=200-2*85=30, clamp 1..255), and entropy-codes DC/AC
coefficients with deterministic benchmark-local canonical Huffman tables
that avoid the all-ones codeword (DC: 11 codes len4 + 1 len5; AC: 255 codes
len9 + 1 len10). Output includes DQT/SOF0/DHT/SOS/EOI and 0xFF byte stuffing.

- Input: `photo.rgb` (3840x2160 RGB); output deterministic baseline 4:2:0 JPEG.
- Parity contract: lossy JPEG cannot reproduce input pixels exactly. Output
  digest must be deterministic across runs; output must be valid baseline
  JPEG with 4:2:0 sampling and decode via Pillow to 3840x2160 RGB within
  recorded tolerance `PSNR >= 40 dB`, `mean_abs <= 2.0`, `max_diff <= 64`
  (observed PSNR~43.4 dB, mean_abs~0.97, max_diff=57). Cross-check: Chemical
  decoder on the encoded artifact differs from Pillow decode by
  `max_diff <= 4`, `mean_abs <= 0.25`.
- Status: exploratory measured; rivals unavailable; no target bar claimed met.
