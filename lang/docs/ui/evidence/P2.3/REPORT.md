# P2.3a — shaping v1, clusters and paragraph breaks

**Status:** P2.3a functional green; **P2.3b pending** (rich spans, full UAX #14, shaping cache/performance).
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.2 committed:** `fa140a7f1`
**Not covered:** full bidi/complex shaping (P2.6), editing/IME (P2.4), GSUB/GPOS
ligatures (P2.5), CFF/color-bitmap rendering.

## Implemented

- **Clusters:** base codepoint plus combining marks/variation selectors
  (`U+0300–036F`, combining supplements, FE00–FE0F, E0100–E01EF). This is a
  bounded Latin/combining subset, **not full UAX #29**; other scripts remain
  codepoint fallback.
- **Shaper:** cmap → glyph ids, hmtx advances, and TrueType `kern` format 0
  pair kerning. Advances are quantized to 1/64 px. No GSUB/GPOS/ligature claim.
- **Fallback:** each cluster picks its face deterministically through the P2.2
  `TextFontSet`; a cluster is never split by fallback or line breaking.
- **Line breaking:** greedy breaks at spaces, hyphens and CJK boundaries;
  hard-break fallback for long words; NBSP binds adjacent words; trailing
  spaces do not affect measured line width; `max_width`, `max_lines`,
  `WrapMode.NoWrap/Wrap`, ellipsis, and Start/Center/End/Justify display
  alignment are wired. `WrapReverse` currently uses the same break sequence.
- **Metrics/display:** production `TextContext.measure` (font-set contexts)
  returns the shaped line metrics; display glyph quads use `ShapedGlyph`
  positions/UVs; layout intrinsic width uses explicit width + wrap style.
- **Cache:** none yet. Every shape call allocates/frees local vectors; ASAN is
  clean, but the 1k/2k performance budgets are not met (below).

## Shaping oracle (pinned Liberation Sans)

| Case | Result |
|---|---|
| `A` advance | 9.34375 px |
| `AV` advance | 17.640625 px |
| Kerning delta (`A`+`V` minus `AV`) | 1.046875 px |
| `e` / `e`+U+0301 | 7.78125 px / 7.78125 px, two glyphs in one cluster |
| Latin + CJK fallback | faces 0/1, no cluster split |
| `hello world`, width 40 | 2 lines, width 33.4375 px |
| Long word | 6 lines |
| CJK `世界世界世界`, width 30 | 2 lines |
| `hello-world`, width 35 | 2 lines |
| Ellipsis (`max_lines=1`) | 1 truncated line, ellipsis glyph |
| NBSP no-break | 1 line |
| `"A "` trailing space | width 9.34375 px (trailing space ignored) |

## Visuals

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/shaping/paragraph_1x.png` | 400×180 | `335dd113e831861445e359a10b5f7dd4d1bea07e84d8ba58befea6c09543dcdf` |
| `fixtures/shaping/paragraph_2x.png` | 800×360 | `eb90d9fe815dd6b69acb26623dcbe8a126a59d7e82389cdc7923544d1dc9411b` |
| `fixtures/shaping/ellipsis_1x.png` | 400×100 | `f3c8ca025ea7828c7d7160feea9e705ca9938db21e765e0e693a3da7dfed0310` |
| `fixtures/shaping/justify_1x.png` | 400×180 | `2b7a4bc6b47b247d50bad5baabe7c24ddd3785037a47a2dd1c50a92602a82733` |
| `fixtures/text_pipeline/latin_1x.png` | 480×150 | `9bbaf9ae67d844c9f2daa0a223360c16b75a0c82c3967300c662f9ffcfb33f93` |
| `fixtures/text_pipeline/latin_1_5x.png` | 720×225 | `c46d473fb37efaf63657ae5412c3c03bebd9726195a24fa4317872f5b882e030` |
| `fixtures/text_pipeline/latin_2x.png` | 960×300 | `189a80e2a9a6e96479de598426c013e2c59fd275d3cee5ba672ca3fabf6b8875` |
| `fixtures/text_pipeline/fallback_1x.png` | 480×150 | `433887197a76a897c71b072170034de76f9c97a9d563a5c55cf0014b8fc149fa` |
| `fixtures/gtk/before.png` | 640×480 | `c31b62f7073ea4e32e05a5712763bca87a9796ce861389b40848e568681f13b5` |
| `fixtures/gtk/after_click.png` | 640×480 | `2e7af401800e3e19ddbaa6d0164da37c76ebd93f2494fc3931cd4109fcc9053c` |
| `fixtures/gtk/after_resize.png` | 420×300 | `6bc856c760ed5c4dc74e152c548aade6f5a8031c67e06870f99cf81dc17095b5` |

Review: paragraph 1x/2x is centered, wrapped into two clean lines with no
clipping or seams; the 2x glyph outlines are sharp. Ellipsis is visible and
replaces the overflow tail. Justify stretches word spaces on non-final lines.
The real GTK window and text pipeline still render the expected Latin, CJK
fallback, and notdef emoji.

## Performance

LLVM `release_fast`:

| Measurement | p50 | p95 | Budget | Result |
|---|---:|---:|---:|---|
| 1k glyphs shaped | **4.36 ms** | 4.54 ms | ≤0.4 ms cached | **BLOCKER** |
| 2k-char paragraph re-shape | **8.41 ms** | 8.73 ms | ≤2 ms | **BLOCKER** |
| 5k cached glyph blits | — | — | ≤2 ms | **1.405 ms PASS** |
| Cold first text page 1x/1.5x/2x | 34.7 / 71.8 / 114.9 ms | — | not gated | measured |
| TCC shaping suite | functional | functional | functional | PASS |

No shaping cache exists yet. The 1k/2k budgets are not met and are recorded as
P2.3b blockers rather than silently changing the budgets.

## Verification

| Command | Result |
|---|---|
| `scripts/ui-test.sh --tcc --filter shaping` | PASS |
| `scripts/ui-test.sh --tcc --filter linebreak` | PASS (shaping alias) |
| `scripts/ui-test.sh --llvm --filter shaping` | PASS |
| `scripts/ui-test.sh --llvm --release --filter shaping` | PASS |
| `scripts/ui-test.sh --llvm --sanitize=address --filter shaping` | PASS, no LeakSanitizer |
| `scripts/ui-test.sh --tcc --filter text` | PASS |
| `scripts/ui-test.sh --llvm --release --filter text` | PASS |
| `scripts/ui-test.sh --llvm --sanitize=address --filter text` | PASS |
| `scripts/ui-test.sh --llvm --release --filter atlas` | PASS, 5k 1.405 ms |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `DISPLAY=:0 scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `scripts/ui-lint.sh` | 0 findings |
| `scripts/ui-api-index.sh --check` | 438 declarations, unchanged |

## Limitations / P2.3b blockers

- **Rich spans are not shaped/displayed yet.** `measure_rich` remains the old
  span-sum path; style/color/link boundaries, cluster-span protection, and rich
  display are P2.3b.
- **Full UAX #14/UAX #29 are not implemented;** this is a Latin/combining/CJK
  subset. Justify and `WrapReverse` have limited conformance coverage.
- **No shaping cache;** 1k/2k performance budgets fail as measured.
- No GSUB/GPOS ligatures, full bidi/Arabic/Indic shaping, editing/IME, or
  CFF/color glyph rendering.
- `Painter.text` remains outside the text-run path.
- macOS/Windows shaping/font resolution remains BLOCKED on this Linux host.
