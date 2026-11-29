# P2.7b — masked icon/path raster cache and draw performance

**State:** done (uncommitted; parent review/commit pending) · **Date:** 2026-11-29
**Branch:** `feature/ui-v1` · **Base:** P2.7a `e57612ce9`

## Result

1000 cached icon draws, render-only, same `DisplayList`, five consecutive
renders through one `MaskCache`:

| build | p50 | p95 | gate |
|---|---:|---:|---|
| LLVM release (`release_fast`) | **1.313 ms** | **2.517 ms** | **PASS** (≤2 ms / ≤4 ms) |
| TCC release | 11.901 ms | 22.551 ms | functional (not the LLVM gate) |
| LLVM debug | 3.306 ms | 6.332 ms | diagnostic only |

Cold work is separate:

| workload | LLVM release | TCC debug |
|---|---:|---:|
| cold 24 distinct icons | **20.637 ms** | **84.564 ms** |
| cold 1000-icon headless app (`icons_1k_us`) | **60.457 ms** | **371.029 ms** |

Cache stats for the 1000-icon scene after five renders: **24 entries, 9,600 bytes,
24 misses, 4,976 hits, 0 evictions**. The first icon of each id misses; all
later draws hit. The 24 entries are 20x20 alpha masks.

## Design

`ui_internal::MaskCache` is a bounded LRU owned by `DisplayList`; the cache
survives `display_build` clearing per-frame paths/commands. It stores **alpha-only
masks**. Color, fill/stroke tint, and opacity are applied at blit time, so a
color change reuses the mask. The cache is deliberately conservative:

- max 256 entries and 8 MiB by default; eviction is oldest-age-first;
- explicit `close()`/`clear()` make stale lookups miss and reject new puts;
- each entry holds width, height, device origin, alpha bytes, key, age;
- icon keys: icon id, mask pixel width/height, stroke width bits, cap, join;
- path keys: flattened geometry, fill rule, stroke width/cap/join, and the full
  transform matrix; translation is part of the key;
- icon cache only accepts axis-aligned, positive-scale transforms with an
  integral device origin, which keeps the local mask blit exact;
- other icon transforms fall back to the direct raster path;
- path masks are device-space and keyed by their exact transform;
- alpha masks are tinted at blit with a direct premultiplied byte blend;
- masks are capped by the existing 4,000,000-pixel path guard and cache byte cap.

No color is part of an icon/path alpha key. Tint reuse is tested directly.

## Tests

Added in `lang/tests/ui/src/icons.ch`:

- LRU put/get/eviction/bytes and max-entry cap;
- stale `close()` misses and rejected post-close puts;
- icon color tint with unchanged misses and increased hits, plus color check;
- pixel-size invalidation;
- path color/tint-independent reuse;
- path stroke-width invalidation;
- path transform invalidation;
- cold-vs-hit buffer equality for both icon and path caches;
- five-render 1k cache benchmark with p50/p95 print and an LLVM-release gate;
- cold 24-icon and cold 1k app measurements.

Goldens remain bit-identical: all icon sheets and path/display tests pass without
regeneration; PNG hashes are unchanged from P2.7.

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --llvm --release --filter icons` | PASS; 1.313/2.517 ms |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `scripts/ui-test.sh --tcc --filter path` / `icons` | PASS |
| `scripts/ui-test.sh --tcc --release --filter icons` | PASS (functional) |
| `scripts/ui-test.sh --llvm --filter icons --sanitize=address` | PASS, no LeakSanitizer report |
| `DISPLAY=:0 scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `scripts/ui-lint.sh` | pass, 0 findings |
| `scripts/ui-api-index.sh --check` | pass |

The first ASAN run exposed bounded-cache buffers retained by the deliberately
`@no_drop` cache; `MaskCache.clear/close` now uses `release()` for nested alpha
vectors and the entry store, and the headless/app boundaries close the cache.
The final ASAN run is clean with no suppression.

## Golden hashes (unchanged)

- `icons_light_1x.png` `9c8c9e35dc4163ea5498f67aa4984ca492dac3de28c064de770cfdd922db5dae`
- `icons_light_2x.png` `8e734d504d476137bb626b4cab688713f66e184a966eb526e920ff919c6f9f04`
- `icons_dark_1x.png` `b71af734fe1f922fd17a730ba41793c67f87a5261c4a11b579c3b6ce596a5f8c`
- `icons_dark_2x.png` `38fbfdf13fc2650f367882f395e72311f29ba13c64f7a4a801a721381979ae56`

## Limitations

- Cache is alpha-only; color is intentionally not keyed.
- Icon fast path requires axis-aligned positive scale and integral origin.
- Path masks include exact translation in the key; moving a path creates a new
  entry rather than translating a cached mask.
- Miter/bevel join geometry limitation inherited from P2.7a.
- Cache is per `DisplayState`/`DisplayList`; no process-global cache.
- Gradients/image masks remain P2.9/P2.8.
