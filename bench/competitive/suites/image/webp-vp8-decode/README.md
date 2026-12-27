# webp-vp8-decode — safe Chemical WebP VP8 baseline keyframe decoder (exploratory)

This workload is declared in `bench/competitive/targets.json` suite `image`
with target bar `chemical_target_ms = 380`. It is implemented as a
benchmark-local safe-tier Chemical decoder for a compliant baseline VP8
keyframe subset and measured exploratory against the deterministic 4K
`photo.webp` fixture.

- Scope: RIFF/WEBP/`VP8 ` chunk parse; VP8 frame tag + keyframe header
  (`9d 01 2a`, dimensions); boolean arithmetic range decoder (header partition
  and 1..8 token partitions); keyframe segmentation loop-filter/quant header;
  loop-filter header (simple/normal, deltas); quantizer index/deltas;
  reference/entropy header; per-frame coefficient probability updates + skip;
  keyframe y/uv/4x4 b-mode trees with above/left contexts; residual token
  tree decode (ZERO/ONE/LOW_VAL/CATS, extra bits, sign, dequant, WHT/IDCT);
  all intra predictors (16x16 and 8x8 DC/V/H/TM; 10 4x4 modes); normal and
  simple loop filters; libwebp-compatible fancy 4:2:0 chroma upsampling and
  fixed-point YUV->RGB conversion.
- Rejected honestly (no error masking): non-keyframe/interframe VP8, alpha
  (`ALPH`) WebP, VP8L input, experimental/unsupported headers, truncated or
  malformed partitions, scaling/interframe features. 8-bit 4:2:0 only.
- Fixture: `photo.webp` (VP8 lossy quality=75 method=4, 3840x2160) generated
  deterministically by `../fixture.py` and hashed in `fixture_manifest.json`.
  Pillow 12.1.1 / libwebp 1.5.0 is only an independent decode correctness
  oracle, never rival timing.
- Parity contract: decoded RGB bytes are deterministic across runs and
  byte-identical to the pinned Pillow/libwebp oracle on `photo.webp`
  (`max_diff=0`, `mean_abs=0.0`, exact CRC32/FNV64/luma-flip stdout digest).
  This relies on libwebp 1.5.0 fancy 4:2:0 upsampling + fixed-point YUV->RGB;
  a non-fancy or alternate color-conversion oracle could differ in RGB
  rounding. `max_diff=0, mean_abs=0.0` is recorded explicitly in
  `results.json`/`bench.toml`; the VP8 YUV reconstruction itself follows RFC
  6386 integer transforms/prediction/filtering exactly.
- Result row: `status = "measured_exploratory"`, 5 timed runs + 2 warmup,
  `claim.claimed = false`, `targets_met = false`; millisecond target is not
  met/comparable (synthetic 4K fixture, copied debug TCCCompiler, exploratory
  only) and rivals remain unavailable with no fabricated values.
