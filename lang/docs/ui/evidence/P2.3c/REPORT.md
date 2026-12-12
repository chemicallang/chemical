# P2.3c — rich face selection and background/decoration painting

**Status:** done (rich weight/italic/family/size + background/decorations real and tested).
**Date:** 2026-12-12
**Branch:** `main` · **Commit:** `dd491e32b` · **Tag:** `ui-P2.3c`
**P2.3b committed:** `14b570da3` (P8.1c audit)
**Not covered:** full UAX #9/#14, complex-script rich runs (P2.6), link navigation/hit-test,
per-span selection highlight, cold-shaping budget (P2.3a), macOS/Windows face resolution.

## API (additive)

`lang/libs/ui/src/view_types.ch`:

```chemical
@direct_init public struct RichStyle {
    var weight : FontWeight; var italic : bool; var family : FontFamily
    var family_name : string_view
    var size : float; var line_height : float; var letter_spacing : float
    var features : TextFeatures; var has_features : bool
}
@direct_init public struct RichSpan {
    var text : string_view; var style : RichStyle; var color : ColorToken
    var background : ColorToken; var link : Option<string_view>; var decoration : u8
}
public const TEXT_DECORATION_UNDERLINE : u8 = 1u8
public const TEXT_DECORATION_STRIKETHROUGH : u8 = 2u8
public const TEXT_DECORATION_OVERLINE : u8 = 4u8
public func rich_style_inherit() : RichStyle
public func rich_style_from_text_span(span : TextSpan) : RichStyle
```

- `ViewBuilder.rich_text_styled(key, &[RichSpan], Style)`.
- `TextContext.measure_rich_styled(&[RichSpan], TextStyle, TextConstraints)`.
- `view_span_style` / `view_span_background` / `view_span_link` / `view_span_decoration`
  expose the per-span run metadata for tests and future hit/selection consumers.
- Existing `TextSpan`, `rich_text`, `measure_rich`, span colors/links and decoration
  bit meanings are unchanged; `rich_text` lowers through the same internal run table.

`size == 0`, `line_height == 0`, an empty `family_name`, or `has_features == false`
inherits the paragraph style. Per-span sizes are logical px and are multiplied by
the device transform before shaping; layout measures them in logical px.

## Implementation

### Face identity and selection

- `TextFontFace` now records the face's `family` bucket (`Ui`/`Mono`/`System`),
  real `family_name`, `weight` (OS/2) and `italic` flag, parsed from the font.
- `text_font_set_pick_styled(set, cp, weight, italic, family, family_name)` scores
  loaded faces: requested family → exact italic bit → nearest weight → `glyf`
  preference. Any face with the codepoint is eligible, so per-script fallback
  still works. `text_font_set_pick` is now the Regular/Ui wrapper.
- `text_font_set_add_bundle` adds the `-Bold`/`-Italic`/`-BoldItalic` siblings of
  a pinned `-Regular.ttf` when present. `headless_font_set_into` uses it and also
  registers `LiberationMono-Regular.ttf` from the same directory. This keeps a
  single `Options.font_file` deterministic while exposing real faces.

### Per-span shaping

- `text_shape_rich_styled` builds clusters over the joined span text, attaching
  each cluster to its author span and resolving that span's style. Combining
  marks that begin a new span stay in the preceding cluster.
- Each cluster is shaped with its run's face/weight/italic/family/size/features;
  advances are quantized to 1/64 px per run and kerning applies only inside the
  same face/hash/size run.
- Line geometry is the max ascent/descent/leading (and max `size * line_height`)
  across runs, so mixed sizes share a baseline and a larger run raises the line
  box. Layout uses `measure_rich_styled` for `RichText` nodes.
- Rich cache key includes the base style, every span's text and resolved style,
  constraints and font-set identity; `GlyphQuad` metadata (`background`,
  `baseline`, `line_top`, `line_height`, `font_size`, `pen_x`, `advance`) is not
  part of shaping. Cache remains bounded at 64 entries / 1 MiB.

### Background and decorations

- `RichSpan.background` emits a display-list `Rect` per contiguous span/line run
  **before** the text command; decoration bits emit thin `Rect`s **after** it.
- Rects reuse the node transform/clip/layer/opacity path, so selection/clip,
  layers, rotation and 1x/2x scaling are exact. Background height is the line
  box, so paint cannot bleed above/below adjacent lines.
- Decoration geometry: underline `baseline + 0.08 * size`, strikethrough
  `baseline - 0.30 * size`, overline `line_top + thickness`, thickness
  `max(1px, 0.06 * size)`.
- `GlyphQuad` carries the same background/decoration/link/span metadata for
  hit/selection consumers. No navigation is performed.

## Deterministic rich oracle (committed Liberation faces)

Asset set: `LiberationSans-Regular.ttf` (face 0), `-Bold.ttf` (1), `-Italic.ttf`
(2), `LiberationMono-Regular.ttf` (3). The test `check_mixed_faces` shapes one
paragraph `A` in Regular 14 / Bold 14 / Italic 14 / Mono 14 / Bold 24:

| Run | Face | Advance (1/64 px) | px |
|---|---:|---:|---:|
| Regular 14 | 0 | 598 | 9.34375 |
| Bold 14 | 1 | 647 | 10.109375 |
| Italic 14 | 2 | 598 | 9.34375 |
| Mono 14 | 3 | 538 | 8.40625 |
| Bold 24 | 1 | 1109 | 17.328125 |

- Paragraph width **54.53125 px**; line box **34.285713 px** (driven by 24 px).
- Rich sample (`rich_spans`) now reports **89.422 px** instead of the old
  86.344 px — the real Bold/Italic faces change advances. It contains real
  bold+italic faces and keeps the final combining mark in the preceding cluster.
- `check_rich_decor` paints background/underline/strikethrough/overline and
  asserts: `GlyphQuad.background == Selection`, `decoration == UNDERLINE`,
  non-empty link, one Selection background rect, ≥2 decoration rects, the actual
  background pixel equals `(219,234,254)`, and the pixel one line above is still
  `Surface` (no bleed).

## Goldens (reviewed)

| File | Size | SHA-256 | Review |
|---|---|---|---|
| `fixtures/shaping/rich_style_1x.png` | 400×170 | `81edfc2325cb3df43ed80c6a0f35af148194712c86d3f3c57a78a25f9cf9b5ff` | Blue Bold underlined over Selection, green Italic struck over SurfaceSunken, red Mono overlined, black Bold 24; no clipping/bleed |
| `fixtures/shaping/rich_style_2x.png` | 800×340 | `db0722bb43b86414b5b21c8329d9003d81d18c70e6a3dfeaea7a931f7030b8bb` | Same scene at 2x; per-span sizes scale with DPR; background line boxes stay inside the lines |
| `fixtures/shaping/rich_1x.png` | 400×160 | `a5315f08fb0020bdaca3865103e0c71a22cfbf16f16c74d35452add1c7ce6955` | **Legitimately changed**: “Bold” is real bold (underlined), “italic” real italic (struck); colors/link unchanged |
| `fixtures/shaping/rich_2x.png` | 800×360 | `5de4f624d63b474a69b6c91ff5f905a5ab871f4acbe954bb610c37315e2166ab` | 2x of the same corrected faces |

Old → new rich diff evidence: `rich_1x` 1,831 changed pixels (2.8609%),
`rich_2x` 5,890 changed (2.0451%); only the bold/italic glyphs and their
decoration strokes changed. Paragraph/ellipsis/justify/text-pipeline goldens did
not change.

## Performance (mixed-face rich runs)

Cache key changes on any span text/style/constraint/font-set change; repeated
frames hit. Bounded cache entries stayed ≤64 (observed 3 entries / 128,072 bytes)
and the style-size change invalidated the key (misses increment).

| Route | 1k mixed-face cached | 2k mixed-face cached | Budget/Result |
|---|---:|---:|---|
| TCC debug | **0.074 ms** | **0.130 ms** | functional PASS |
| LLVM debug | **0.028 ms** | **0.050 ms** | informational |
| LLVM `release_fast` | **0.039 ms** | **0.072 ms** | ≤0.4 / ≤2 ms PASS |

The full `lang/tests/ui/chemical.mod` release build stalled for >60 min in the
LLVM optimizer on the `ui_tests` module (TCC and LLVM debug built the same tree
normally). The release numbers above were measured by building
`lang/tests/ui/src/shaping.ch` unchanged in a minimal `release_fast` module that
imports `ui` + `std/font/fs/path/environment` and runs
`shaping_tests::run_shaping_tests()`; log:
`logs/shaping_release_llvm.log`. TCC/LLVM-debug/ASAN full-suite runs are
unaffected.

Cold shaping is unchanged from P2.3a (~4.36 ms/1k, ~8.41 ms/2k); this packet
does not claim the cold budget.

## Verification

| Command | Result |
|---|---|
| `scripts/ui-test.sh --tcc --filter shaping` | PASS |
| `scripts/ui-test.sh --tcc --filter rich_text` | PASS |
| `scripts/ui-test.sh --tcc --filter text` | PASS |
| `scripts/ui-test.sh --tcc --filter text_pipeline` | PASS |
| `scripts/ui-test.sh --tcc --filter golden` | PASS |
| `scripts/ui-test.sh --tcc --filter kit` | PASS |
| `scripts/ui-test.sh --tcc --filter design` | PASS |
| `scripts/ui-test.sh --llvm --filter shaping` | PASS |
| `scripts/ui-test.sh --llvm --filter shaping` | PASS |
| LLVM `release_fast` minimal shaping module | PASS (`logs/shaping_release_llvm.log`); full-suite release stall noted above |
| `scripts/ui-test.sh --llvm --sanitize=address --filter shaping` | PASS, no LeakSanitizer |
| `scripts/ui-test.sh --llvm --sanitize=address --filter text` | PASS, no LeakSanitizer |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS (full TCC UI suite) |
| `scripts/ui-lint.sh` | 0 findings (31/31 whitelisted) |
| `scripts/ui-api-index.sh --check` | 539 declarations, matches |
| `scripts/ui-catalog.sh --check` | 73 components, OK |
| `scripts/ui-docs-check.sh` | PASS |
| `scripts/ui-verify.sh --packet P2.3c` | PASS |

## Remaining / exact misses

- Cold shaping still ~4.36 ms/1k and ~8.41 ms/2k (P2.3a budget); only cached
  rich runs meet the user-visible budgets.
- Rich runs currently use the built-in per-run shaper. HarfBuzz `Auto` splicing
  for complex-script **rich** runs and full UAX #9/#14 remain P2.6.
- Links are metadata on glyphs/display runs; there is no navigation or per-link
  hit-test API.
- Selection highlighting is not modelled per span (no selection field); clip,
  layer and transform are honored for background/decor.
- No GSUB/GPOS ligature claim, CFF/color rich glyph rendering, or macOS/Windows
  face resolution on this host.
