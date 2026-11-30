# P2.3b — rich spans and shaping cache

**Status:** functional rich spans + cache green; **rich font-face style boundaries remain P2.5**.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.3a committed:** `69a0be6d1`
**No commit:** this checkpoint is uncommitted.

## Implemented

### Rich spans

- `TextContext.measure_rich` now uses the shaper for font-set contexts and
  concatenates spans for cluster-safe line breaking.
- Display RichText nodes consume builder spans in order, with wrapping,
  alignment, max-lines and ellipsis across span boundaries.
- Span colors are resolved through the theme and carried on every
  `GlyphQuad`.
- Span links and decoration metadata are carried on `GlyphQuad` (`link`,
  `span`, `decoration`) for link hit-region data; no navigation is performed.
- A combining mark at the start of a following span remains in the preceding
  cluster; the rich test verifies the final `e` + U+0301 stays one cluster.
- Empty spans and style continuity are handled by the concatenated run.
- **Boundary:** weight/italic/family/size affect metadata and span identity but
  do not select a different face yet; that is a P2.5 system-face requirement.

### Shaping cache

- One-entry bounded deterministic cache in `TextFontSet`; key includes font-set
  identity, text bytes, style size/weight/family, max width/lines, wrap/overflow,
  tab size and direction.
- Hit path returns a deep copy of shaped glyphs/lines/metrics without
  re-clustering or re-shaping.
- Miss replaces the entry and counts an eviction; large text (>8192 bytes) is
  not cached.
- Stats: `cache_hits`, `cache_misses`, `cache_evictions`, `cache_bytes`.
- Cache vectors release on `TextFontSet.close`; ASAN is clean.

## Rich results

- Rich sample: 14 glyph quads, first line width 86.344 px in the metadata probe.
- `rich_display`: at least one non-empty link and multiple span colors.
- Rich paragraph PNG wraps at width 180 into two lines, with color transitions
  at span boundaries.
- Rich 1x/2x PNGs reviewed: colors correct, no clipping/seams, cluster intact.

## Cache results

LLVM `release_fast` shaping test:

| Route | 1k cached | 2k paragraph cached | Budget |
|---|---:|---:|---:|
| Shaping test (release) | **0.010 ms** | **0.018 ms** | 0.4 / 2 ms PASS |
| TCC functional | 0.036 ms | 0.068 ms | functional |
| LLVM debug | 0.014 ms | 0.030 ms | informational |

Cold path (no cache hit) remains **~4.36 ms for 1k glyphs** and **~8.41 ms for
2k paragraph**; the user-visible cached budgets now pass. Cache stats after the
test: 20 hits, 3 misses, 2 evictions, 32,024 cached bytes. A style-size change
invalidates the cache and increments misses.

5k cached glyph blits: **1.405 ms** (≤2 ms).

## PNGs

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/shaping/rich_1x.png` | 400×160 | `40e9eebcfb78808e9c8acfcdcebfc4cfd09a762c5034768844c2802f925fb054` |
| `fixtures/shaping/rich_2x.png` | 800×360 | `0215d949704cc5917e27db5abfcaaf6d36e9b3e8fc6b8c5433d16cd231fefcd7` |
| `fixtures/shaping/paragraph_1x.png` | 400×180 | `335dd113e831861445e359a10b5f7dd4d1bea07e84d8ba58befea6c09543dcdf` |
| `fixtures/shaping/paragraph_2x.png` | 800×360 | `eb90d9fe815dd6b69acb26623dcbe8a126a59d7e82389cdc7923544d1dc9411b` |
| `fixtures/shaping/ellipsis_1x.png` | 400×100 | `f3c8ca025ea7828c7d7160feea9e705ca9938db21e765e0e693a3da7dfed0310` |
| `fixtures/shaping/justify_1x.png` | 400×180 | `2b7a4bc6b47b247d50bad5baabe7c24ddd3785037a47a2dd1c50a92602a82733` |
| `fixtures/text_pipeline/latin_1x.png` | 480×150 | `9bbaf9ae67d844c9f2daa0a223360c16b75a0c82c3967300c662f9ffcfb33f93` |
| `fixtures/text_pipeline/latin_2x.png` | 960×300 | `189a80e2a9a6e96479de598426c013e2c59fd275d3cee5ba672ca3fabf6b8875` |

Review: rich 1x/2x shows distinct blue/green/red span colors, two-line wrapping,
and the full text is visible; paragraph/ellipsis/justify remain correct. No
seams or clipping.

## Verification

- `--tcc --filter shaping` and `--filter rich_text`: PASS.
- `--llvm --filter shaping`: PASS.
- `--llvm --release --filter shaping`: PASS.
- `--llvm --sanitize=address --filter shaping`: PASS, no LeakSanitizer.
- `--llvm --sanitize=address --filter text`: PASS.
- Full TCC UI suite: PASS.
- Atlas release: PASS, 5k blits 1.405 ms.
- Real GTK: PASS.
- `ui-lint`: 0 findings; API index: 438 unchanged.

## Remaining / blockers

- **Rich font styling:** weight/italic/family/size are retained as span metadata
  but do not resolve distinct faces in the single-face `TextFontSet`. Real face
  selection belongs to P2.5.
- Rich background painting and decoration drawing are metadata only; links have
  glyph-region data, not a navigation/hit-test API.
- Full UAX #14/#29, bidi/Arabic/Indic, GSUB/GPOS ligatures, CFF/color rendering,
  editing/IME, and rotated text are still out of scope (P2.4/P2.5/P2.6).
- Cold shaping remains 4/8 ms; only cached budgets pass.
- macOS/Windows font/shaping resolution remains BLOCKED on this Linux host.
