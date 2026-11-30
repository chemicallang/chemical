# P2.9 — gradients, shadows, opacity and transforms

**State:** done · **Date:** 2026-11-30
**Branch:** `feature/ui-v1` · **Base:** P2.8b `2374eacfe`

## Effect matrix

| effect | implementation | status |
|---|---|---|
| linear gradient | 2+ stops, clamped offsets, premultiplied sRGB interpolation, rect/rounded/path, inverse transform, clip/opacity | implemented/tested |
| radial gradient | center/radius, same stop/clamp/transform rules | implemented/tested |
| conic gradient | not in the frozen `Gradient` API | not applicable |
| outer box shadow | offset, blur, spread, rounded rect; deterministic SDF/smoothstep falloff; clip/opacity | implemented/tested |
| inset shadow | not in the frozen `Shadow` API | not applicable |
| layer opacity | bounded offscreen premultiplied group buffer, composited once; nested layers supported | implemented/tested |
| rect/rounded/border transforms | inverse affine mapping for rotate/skew/scale/translate, 4x4 AA | implemented/tested |
| path transforms | inverse affine mapping of flattened path | implemented/tested |
| image transforms | inverse affine image sampling, clip/opacity | implemented/tested |
| text/glyph transforms | inverse-affine glyph atlas sampling for translate/scale/rotate/skew; text shaping unchanged | implemented/tested |

## Goldens

Generated at 1x/2x, light/dark, 360x120 logical. Reviewed: gradients, rounded
cards, rotated gradient, shadow and translucent rounded card are visible and
deterministic. Dark shadow is subtle because the dark elevation token is black;
the token contrast is intentional and acceptable.

| fixture | sha256 |
|---|---|
| `effects_light_1x.png` | `b3ca3fe1b3226668be3fd7fb7b4505f00ba433ee35f1e0c3a3aedda2e3e0c17f` |
| `effects_light_2x.png` | `d018e7195bd7ad8eb77b320a4b3bf22d9be723b4d8a534dc00e657313e2189d7` |
| `effects_dark_1x.png` | `1d6184e7c39c48b1c2078c9bb1ecf3e00a6ed175e23c8af45eedc8fb0bd40d45` |
| `effects_dark_2x.png` | `6726180cdfb511a4a9e37ebf688dc15eff67f9d23aed6c99c19f9e6401fb6587` |

## Performance (LLVM release, 5 runs)

| scene | p50 | p95 | plan gate |
|---|---:|---:|---|
| 1k box shadows (512x512, cached alpha sprites) | **1.960 ms** | **2.170 ms** | ≤2 / ≤4 ms PASS |
| 1080p gradient fill | **2.892 ms** | **3.368 ms** | ≤8 / ≤16 ms PASS |
| TCC release, 1k shadows | 12.659 ms | 14.436 ms | functional |
| TCC release, 1080p gradient | 9.945 ms | 10.602 ms | functional |

Shadow masks are cached by shape and the opaque/linear gradient path is a C
fast path. The measured gates are now met.

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --tcc --filter effects` | PASS |
| `scripts/ui-test.sh --llvm --filter effects` | PASS |
| `scripts/ui-test.sh --llvm --release --filter effects` | PASS; performance miss recorded |
| `scripts/ui-test.sh --llvm --filter effects --sanitize=address,undefined` | PASS, no LeakSanitizer report |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `DISPLAY=:0 scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `scripts/ui-lint.sh` | pass, 0 findings |
| `scripts/ui-api-index.sh --check` | pass, 455 declarations |

Tests cover gradient stop/offset clamping, linear/radial order, rounded/path
gradient fills, shadow coverage/bounds, rect rotate/scale, path transforms,
opacity, transform/clip fuzz, and all four effects goldens.

## Limitations

- Shadow blur is a deterministic rounded-rect SDF/smoothstep approximation, not
  a separable box/Gaussian kernel. Inset shadow is not in the frozen API.
- Conic gradients are not in the frozen API.
- Text caret/selection overlay is not transformed with rotated text; glyph text
  itself uses the inverse-affine atlas path. This is a P4 text-field follow-up.
- Layer buffers are bounded to 8 layers and 16M pixels per layer; allocation
  failure falls back to per-primitive opacity.
- No filters or blend modes beyond the existing API were added.
