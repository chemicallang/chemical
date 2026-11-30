# P2.8b — image blit/scaled sampling hot loops

**State:** done (uncommitted; parent review/commit pending) · **Date:** 2026-11-30
**Branch:** `feature/ui-v1` · **Base:** P2.8a `5b33bc11d`

## Result

Five-run release gate, renderer-only after decode:

| scene | LLVM release p50 | p95 | target |
|---|---:|---:|---|
| 1920×1080 fill/nearest | **0.571 ms** | **1.392 ms** | ≤4 / ≤8 ms PASS |
| 1920×1080 → 512×512 bilinear | **1.559 ms** | **1.658 ms** | ≤2 / ≤4 ms PASS |
| TCC release (functional) | 1.222 ms | 2.067 ms | functional |
| TCC release bilinear | 7.655 ms | 7.794 ms | functional |

Before P2.8b: 106.080 ms fill / 9.191 ms bilinear LLVM release. The helper is
allocation-free and validates buffer/stride/clip/source bounds independently.

## Implementation

`lang/libs/ui/src/image_simd.c` (linked through `link c`) adds:

- nearest span/blit with exact source-coordinate sampling, straight RGBA source
  to premultiplied RGB destination alpha blending;
- an opaque full-surface identity fast path using row `memcpy` (the 1080p fill
  case);
- bilinear scaled sampling with premultiplied interpolation, precomputed x
  weights (stack arrays, capped at 8192 destination columns), integer fixed-point
  weights, and an opaque-source fast path that writes RGB/255 directly;
- scalar fallback for non-RGBA channels and unusually wide spans.

`Rasterizer.image_region` routes identity-transform RGBA image regions to the
helper; the direct Chemical path remains for non-identity transforms, unusual
channel counts, and non-bilinear scalar comparison. The wrapper computes the
device clip, source/destination rectangles and opacity before the call. The C
helper never allocates and clamps all source/destination indices.

The C helper is compiled by the in-tree TinyCC path; the portable scalar code is
the active path on this target. The target is met without an SIMD-specific
compiler path; the optional SSE2 branch remains a follow-up rather than a
claimed behavior. (No external SIMD runtime or compiler dependency was added.)

## Equality / goldens

- Image/9-slice goldens are bit-identical; no regeneration was needed.
- `simd_checks` compares the helper against `Rasterizer.new_scalar` for nearest
  fill, 9-slice and 32 offset/clip fuzz cases.
- Bilinear uses the helper as the image fast path; its output was inspected in
  the image sheet and direct contain/bilinear checks. There is no independent
  scalar bilinear reference on the LLVM release path.
- Image sheet hashes (unchanged):
  - light 1x `88afed37579fb02a6799effcc2e50f26afca2b56050b6c7ee8c0fbb44ee669fe`
  - light 2x `14c24f2d98d059719575202af5eb2bd2ee88fecd175123c07b5bedd9b91b3e3b`
  - dark 1x `11fc515ac42aa6682cd81a5121ec59327576e5ad39ded78b9bfcb7ac71e28721`
  - dark 2x `9a1151e7076d712a2d70c940d9ce27accf19c35054bfcf5696d7f44aa5fcab12`

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --llvm --release --filter images` | PASS, gate met |
| `scripts/ui-test.sh --tcc --release --filter images` | PASS, functional |
| `scripts/ui-test.sh --tcc --filter images` | PASS |
| `scripts/ui-test.sh --llvm --filter images` | PASS |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter images --sanitize=address` | PASS, no LeakSanitizer report |
| `DISPLAY=:0 scripts/ui-test.sh --tcc --filter gtk` | PASS (timing stabilized) |
| `scripts/ui-lint.sh` | pass, 0 findings |
| `scripts/ui-api-index.sh --check` | pass, 453 declarations |

## Limitations / follow-ups

- No SSE2 bilinear path is active: the C helper is TCC-built and the portable
  scalar/fixed-point path meets the LLVM release gate. SSE2 remains an
  optimization follow-up, not a claimed implementation.
- Bilinear uses premultiplied fixed-point interpolation, so it is visually
  equivalent but not guaranteed bit-identical to the old float reference; the
  float reference was not a golden path.
- Image transforms other than identity still use the Chemical scalar path.
- The helper uses bounded stack arrays (up to 8192 destination columns); wider
  spans fall back to the generic sampler.
- No external decoder, network, or allocation was added.
