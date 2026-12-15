# P9.7c — Chemical-only CPU raster hot loops

**State:** done (working tree, parent review; no commit/tag/push) ·
**Date:** 2026-12-15 · **Base:** `7d82fcba7` · **Host:** Linux x86-64
(AMD Ryzen 5 7430U, 12 threads; shared/loaded).

## What changed

`lang/libs/ui/src/raster_simd.c` (**724 lines**) is deleted. The final UI C
shim is replaced by Chemical `lang/libs/ui/src/raster_ops.ch` (**974 lines**):

| Function | Role |
|---|---|
| `ui_raster_clear` | zero a validated byte buffer with `memset` |
| `ui_raster_fill` | solid RGBA fill; 32-bit little-endian stores when aligned, byte-equivalent fallback |
| `ui_raster_blend_rect` | clipped solid rect; opaque word-store fast path, non-opaque span blend |
| `ui_raster_blend_alpha_mask` | R8 glyph/icon alpha-mask source-over blit with the cached 1.25 KiB `src[256][4]` + `ia[256]` table |
| `ui_raster_rounded_rect` | analytic SDF rounded-rect coverage; integral fully-visible span+corner fast path, general fractional/clipped loop |
| `ui_raster_rounded_border` | analytic outer-minus-inner ring coverage; integral span+corner fast path, general fractional/clipped loop |
| `ui_raster_copy` | validated row `memmove` copy (forward row order, same as the C helper) |
| `ui_raster_clear_rect` | zero one clipped device rectangle (`memset` per row) |
| `ui_raster_blit_offset` | in-place scroll blit with downward/upward row order and per-row `memmove` |
| `ui_raster_to_bgra` | RGBA8 -> BGRA8 rect conversion returning the converted pixel count |

The obsolete declarations are removed:

- `link c "src/raster_simd.c"` in `lang/libs/ui/chemical.mod` — **1 line removed**.
  The only remaining link is `link "m" if linux or freebsd` (system `floorf`).
- The nine `@extern @no_mangle func ui_raster_*` declarations in
  `lang/libs/ui/src/raster.ch` — **removed**; call sites and public APIs are
  unchanged.
- The duplicate `@extern @no_mangle func ui_raster_blend_alpha_mask` declaration
  in `lang/libs/ui/src/glyph.ch` — **removed** (its `glyph_atlas_blit_region`
  and `glyph_blit_page_region` call sites are unchanged).
- `lang/libs/ui/src/raster_simd.c` — **deleted (724 lines)**.

No C/C++/Rust/JS/TS shim or compiler feature was added. No golden, test budget,
or benchmark baseline was lowered.

## Chemical-only mechanism

- Exact integer arithmetic: `div255(c) = (n + (n >> 8)) >> 8` with
  `n = c + 128`; clamp to `255`; opacity clamp maps NaN/negative to `0` and
  `> 1` to `1`; integer divisions match the C `uint32_t` formulas.
- 32-bit little-endian pixel stores are used for opaque fills/spans when the
  base/stride are 4-byte aligned; unaligned or big-endian targets use the
  byte-equivalent loop. `comptime if(def.big_endian)` selects the fallback.
- Non-opaque spans use a pure Chemical aligned 64-bit SWAR kernel
  (`ui_blend_span_terms`): two RGBA pixels per `u64`, even/odd byte lanes in
  four 16-bit lanes per chain, exact `div255`, saturating add, and scalar
  alignment lead/tail pixels. This replaced the former C SSE2 loop without
  inline asm; the LLVM backend currently emits no code for `InlineAsm`, and
  none was required to stay within host noise of the C baseline.
- The R8 alpha-mask table is a pair of file-scope globals plus a `u32` key
  initialized to `0xffffffff` (`g_ui_alpha_src[1024]`, `g_ui_alpha_ia[256]`,
  `g_ui_alpha_key`). The key (`rgb a ^ (oq<<4)`, with `oq = (uint32_t)
  (clamp(opacity)*255 + 0.5)`) and rebuild behavior are identical to the C
  statics, preserving cache-hit/rebuild and key-collision behavior. Like the
  old C statics they are process-global, non-atomic and intended for the
  single-threaded UI renderer.
- Analytic rounded coverage is copied verbatim (`ui_round_cov`), including the
  integral fast path conditions, corner-table generation, straight-span split,
  general fractional/clipped loop, outer/inner border test, and early ring
  skip. Fast-path corner blending computes the same generic source-over formula
  with opacity quantization hoisted (`opq`), which is byte-identical for all
  opacity values including NaN/negative/`>1`/`+inf`.
- Validation preserved for every entry point: null pointers, zero dimensions,
  `stride < w*4`, `x0>=x1`/`y0>=y1`, x/y clamp, source/mask range checks with
  size_t mask bounds, copy bounds `sx+cw`, `sy+ch`, `dx+cw`, `dy+ch`, to-BGRA
  count/stride checks, and mask offset clipping (negative `dx`/`dy`).
- `ui_raster_blend_rounded_*` corner tables are raw-pointer indexed (no
  compiler array bounds checks in the hot loop); they remain stack arrays
  written before read, matching the C helper's no-allocation behavior.
- `raster_copy` and `raster_blit_offset` call the existing std/cstd `memmove`;
  `raster_clear`, `raster_fill`, `raster_clear_rect` use `memset`. No new
  allocation, extern symbol, or C dependency was introduced.

## Test additions

`lang/tests/ui/src/raster.ch` adds:

- `span_parity()` — renders a 97x61 mixed scene with off-surface/fractional
  rects at varied x positions/widths, alpha `0/1/77/128/180/200/254/255`,
  opacity `0/0.25/0.5/1/1.5/-1` and NaN, fractional/integral rounded rects and
  borders, then compares every pixel against `Rasterizer.new_scalar()`; also
  directly checks odd-width `raster_fill`, `raster_clear`, `raster_clear_cpu`
  and `raster_copy` bounds/content.
- `alpha_mask_checks()` — fills a 64-byte R8 page with varied coverage
  (including 0 and 255), checks `glyph_blit_page_region` against an explicit
  reference formula over eight cases: cache hit (same color/opacity), color
  change/rebuild, negative offset clipping, bottom/right clipping, opacity
  `-1`/NaN no-ops, a source sub-rect (`sx=2,sy=1,sw=4,sh=5`), and opaque white
  `cov=255` blending.

All existing raster tests (golden 1x/2x torture PNGs, fuzz, `simd_scalar`,
`fast_parity`, clip/tile/damage/edge clamps) still pass unchanged.

## Verification

All commands were run from the repository root; logs are in `logs/`.

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter raster` | PASS | `logs/raster-tcc.log` |
| `scripts/ui-test.sh --llvm --filter raster` | PASS | `logs/raster-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter images` | PASS | `logs/images-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter images` | PASS | `logs/images-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter effects` | PASS | `logs/effects-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter effects` | PASS | `logs/effects-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter patterns` | PASS | `logs/patterns-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter patterns` | PASS | `logs/patterns-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter damage` | PASS | `logs/damage-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter damage` | PASS | `logs/damage-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter kit` | PASS | `logs/kit-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter kit` | FAIL: pre-existing `chart chart_light_1x.png got=f0b158268790f711` / `kit FAIL chart-golden` | `logs/kit-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter settings` | PASS | `logs/settings-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter settings` | PASS | `logs/settings-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter dashboard` | PASS | `logs/dashboard-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter dashboard` | PASS | `logs/dashboard-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter chat` | PASS | `logs/chat-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter chat` | PASS | `logs/chat-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter media` | PASS | `logs/media-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter media` | PASS | `logs/media-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter golden` | PASS | `logs/golden-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter golden` | PASS | `logs/golden-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter raster` | PASS, no sanitizer report | `logs/raster-asan.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --filter images` | PASS, no sanitizer report | `logs/images-asan.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --filter effects` | PASS, no sanitizer report | `logs/effects-asan.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --filter patterns` | PASS, no sanitizer report | `logs/patterns-asan.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --filter damage` | PASS, no sanitizer report | `logs/damage-asan.log` |
| `scripts/ui-bench.sh --all --both --mode release_fast --compare` | PASS, counter gate 14/14 | `logs/bench-release-after.log` |
| `scripts/ui-lint.sh` | PASS (0 findings; 31/31 whitelisted panic guards) | `logs/lint.log` |
| `scripts/ui-api-index.sh --check` | PASS | `logs/api.log` |
| `scripts/ui-catalog.sh --check` | PASS | `logs/catalog.log` |
| `scripts/ui-docs-check.sh --full` | PASS | `logs/docs.log` |
| `scripts/ui-verify.sh --packet P9.7c` | PASS | `logs/verification.log` |

The LLVM `kit` failure is the same pre-existing chart golden drift recorded in
P9.7a (`evidence/P9.7a/logs/llvm-kit-baseline.log` shows the identical
`got=f0b158268790f711` output on clean base `c1be02ce3`); all other listed
LLVM filters pass, including `images`, `effects`, `patterns`, `damage`,
`settings`, `dashboard`, `chat`, `media` and `golden`. TCC `kit` passes.

## Byte-exactness / parity

- Committed torture goldens (1x/2x) pass unchanged on TCC and LLVM; no PNG or
  hash fixture was edited.
- `simd_scalar`, `fast_parity`, `span_parity`, `alpha_mask_checks`, fuzz,
  clip/tile/damage/present/scroll checks pass; `images`/`effects`/`patterns` and
  the scene/example filters pass with identical deterministic counters.
- The release scene runner reports identical counters for all seven scenes
  (nodes/visited/relaid_out/layout_nodes/commands/glyphs/paint_bytes) between
  baseline and Chemical binaries (`bench-scenes-*.txt`); `bench-release-after`
  reports `counter gate PASS (14 result(s), 2% tolerance)`.

## Release performance

Method: baseline binaries were built from base `7d82fcba7` with the C shim
before deletion (`/tmp/opencode/micro_base_*`, `/tmp/opencode/bench_base_*`);
chemical binaries were built from the final tree. Both sides were run
interleaved on the same shared host (alternating order per repetition), with
raw samples recorded in `logs/`. The host load was variable, so absolute
numbers move with load; ratios are the measured comparison.

### Dedicated raster probe (`release_fast`, 10 renders per timed sample; 7 LLVM / 3 TCC interleaved runs)

| Scenario | Baseline LLVM p50 us | Chemical LLVM p50 us | Ratio | Baseline TCC p50 us | Chemical TCC p50 us | Ratio |
|---|---:|---:|---:|---:|---:|---:|
| `solid_opaque` (10k rects) | 11,238 | 11,491 | 1.023× | 115,674 | 116,383 | 1.006× |
| `aa_opaque` (10k fractional rounded rects) | 46,779 | 47,741 | 1.021× | 382,854 | 394,565 | 1.031× |
| `aa_alpha` (same, alpha 180) | 73,906 | 74,048 | 1.002× | 559,303 | 589,323 | 1.054× |
| `full_alpha` (1080p alpha span) | 41,746 | 42,631 | 1.021× | 380,620 | 390,651 | 1.026× |
| `borders1k` (1k rounded border+fill) | 27,155 | 27,198 | 1.002× | 208,593 | 217,504 | 1.043× |

See `logs/bench-micro-llvm.txt` and `logs/bench-micro-tcc.txt` for all raw runs.

### Real `ui_bench` scenes (`release_fast`, 5 interleaved runs pooled)

| Scene | Baseline LLVM p50 us | Chemical LLVM p50 us | Ratio | Baseline TCC p50 us | Chemical TCC p50 us | Ratio |
|---|---:|---:|---:|---:|---:|---:|
| `static-1k` | 3,342 | 2,938 | 0.879× | 32,934 | 31,309 | 0.951× |
| `list-100k` | 2,054 | 1,844 | 0.898× | 28,168 | 25,242 | 0.896× |
| `components-1k` | 12,964 | 12,290 | 0.948× | 107,260 | 103,427 | 0.964× |
| `media-grid` | 2,194 | 1,854 | 0.845× | 29,350 | 26,745 | 0.911× |
| `chat-10k` | 892 | 784 | 0.878× | 14,058 | 12,617 | 0.898× |
| `chart-10k` | 1,494 | 1,337 | 0.895× | 17,549 | 17,470 | 0.995× |
| `empty` | 208 | 157 | 0.755× | 2,419 | 1,927 | 0.797× |

Full p50/p95/p99 and raw counter equality are in `logs/bench-scenes-llvm.txt`
and `logs/bench-scenes-tcc.txt`; the after-only canonical gate/table is in
`logs/bench-release-after.log`. No performance or counter regression was
observed; the Chemical-side scene numbers were 0.755–0.948× on LLVM (0.845–0.948× excluding empty) and 0.797–0.995× on TCC (0.896–0.995× excluding empty) on this run,
while the dedicated TCC raster probe was 0–5% slower, so no absolute parity
claim beyond these measurements is made.

## Chemical-only verification

```
find lang/libs/ui \( -name '*.c' -o -name '*.cpp' -o -name '*.h' \) -print
  (empty; ignored lang/libs/ui/build removed)
grep -rn 'link c' lang/libs/ui
  (no match)
grep -n 'link ' lang/libs/ui/chemical.mod
  5:link "m" if linux or freebsd
```

`raster_simd.c` is deleted; no `@extern func ui_raster_*` declaration remains in
`lang/libs/ui/src`; no `.c`/`.cpp`/`.h` file exists anywhere under
`lang/libs/ui` after removing ignored build output.

## Limits / remaining work

- `lang/libs/ui/src/raster_ops.ch` uses raw pointer arithmetic and a pure
  Chemical aligned 64-bit SWAR kernel for non-opaque spans; it does not use
  inline `asm` or a compiler change (LLVM currently ignores `InlineAsm`). The
  TCC probe shows up to ~5% slowdown in some micro cases while LLVM is within
  ~2% and the real scene benchmarks were slightly faster; host variance is
  material and no budget was lowered.
- The release_fast full `ui_tests` binary compile was not completed on this
  shared host (the release LLVM test-module compile exceeded 20 minutes); release
  measurements use dedicated release_fast probe and real `ui_bench` binaries.
  Focused functional TCC/LLVM/ASAN tests use the normal debug_quick test binary.
- LLVM `kit` still has the pre-existing `chart_light_1x.png`
  `got=f0b158268790f711` drift recorded in P9.7a; this packet's focused LLVM
  tests pass. `P3.11` remains review.
- The alpha-mask table globals preserve the former C file-scope, non-atomic,
  single-threaded semantics (no new locking; concurrent rendering was already
  outside the UI renderer contract).
- `P9.8` (automated audit gate against new UI C files/`link c` and full-suite
  rerun) is still the next packet; this packet leaves zero UI C/C++/header
  source shims and zero `link c` entries.
