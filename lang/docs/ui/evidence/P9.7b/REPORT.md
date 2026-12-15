# P9.7b — Chemical-only image blit/sampling and gradient kernels

**State:** done · **Date:** 2026-12-15 · **Base:** `59de9ee9b` ·
**Commit:** uncommitted (parent review) · **Tag:** none.

## What changed

`lang/libs/ui/src/image_simd.c` (**222 lines**) is deleted and its
`link c "src/image_simd.c"` entry is removed from `lang/libs/ui/chemical.mod`.
The allocation-free image and gradient hot loops are now Chemical in
`lang/libs/ui/src/image_ops.ch` (**426 lines**):

| Function | Role |
|---|---|
| `ui_image_blit_nearest` | exact nearest sampling, channel expansion, opaque full-copy fast path, clipping/opacity, premultiplied source-over blend |
| `ui_image_blit_bilinear` | two-sample integer weighted bilinear path, 8192-column bounded precompute and wide-span generic float fallback |
| `ui_gradient_linear2` | two-stop opaque linear gradient LUT and span fill |

The `@extern` declarations for these three functions were removed from
`lang/libs/ui/src/raster.ch`; the call sites are unchanged. The public
`Rasterizer`/`Image` behavior and return counts are unchanged.

`lang/libs/ui/chemical.mod` now has exactly one remaining C link:
`link c "src/raster_simd.c"`. No C/C++/Rust/JS/TS shim or compiler feature was
added.

## Behavior preserved

- Validation: null pointers, channel range 1..4, non-zero source/destination
  dimensions, destination stride >= `dw*4`, source stride >= `sw*ch`, and
  clip bounds `x0<x1`, `y0<y1`, `x1<=dw`, `y1<=dh`.
- `img_opacity` preserves NaN/negative -> 0, >1 -> 1; `floorf` is used for
  source-coordinate clamping.
- Nearest and bilinear sampling use the same source clamping, channel expansion
  (R8/RG8/RGB8/RGBA8), integer `div255`, premultiplied destination storage,
  and `(opacity * 255)` byte quantization as the former C implementation.
- The opaque full-surface path uses `memcpy` per row; the >8192-column bilinear
  case uses the generic float sampler; the bounded path uses the precomputed
  x/y coordinate weights and integer sample math.
- `ui_gradient_linear2` builds the same 256-entry LUT with `(a*inv + b*i + 127)/255`,
  normalizes the projection, and uses the same integer blend for opacity < 1.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter images` | PASS | `logs/images-tcc.log` |
| `scripts/ui-test.sh --llvm --filter images` | PASS | `logs/images-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter raster` | PASS | `logs/raster-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter raster` | PASS | `logs/raster-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter effects` | PASS | `logs/effects-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter effects` | PASS | `logs/effects-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter images` | PASS | `logs/images-asan.log` |

The `images` suite includes the existing cache/fit/9-slice/sheet checks and the
new P9.7b 9000-column bilinear fallback test (`wide_bilinear_checks`), which
builds a real 9000x1 source, renders through the production `Painter` /
`DisplayList` / `Rasterizer`, and probes sample and edge pixels. No pixel drift
was observed in the image/raster/effects suites on TCC or LLVM.

## Chemical-only verification

```
find lang/libs/ui/src -maxdepth 1 -name '*.c' -printf '%f\n'
  raster_simd.c
grep -n 'image_simd\|link c' lang/libs/ui/chemical.mod
  link c "src/raster_simd.c"
```

`image_simd.c` is absent; `raster_simd.c` (724 lines) remains the final UI C
shim for P9.7c. No `image_simd.c` artifact remains in build inputs.

## Limits / remaining work

- The performance of the Chemical implementation was not re-benchmarked against
  the former C helper in this packet; existing functional/parity tests pass. A
  release benchmark comparison and, if needed, targeted inline asm belong in the
  P9.7c/P9.8 performance audit.
- `raster_simd.c` remains C until P9.7c; the final audit gate (P9.8) will fail on
  any remaining `link c` or UI `.c` source.
- `ui` still links `libm` (`link "m" if linux or freebsd`) for `floorf`; that is
  a system library link, not a C helper.
