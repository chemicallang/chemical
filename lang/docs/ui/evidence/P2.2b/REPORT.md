# P2.2b — real text pipeline integration

**Status:** done (P2.2a + P2.2b functional; text-heavy frame budget remains a documented miss)
**Date:** 2026-11-28
**Branch:** `feature/ui-v1`
**P2.2a:** committed at `668a7979a`
**Not covered:** shaping, line breaking, editing/IME, CFF/CFF2 outline execution,
color-bitmap rendering. Those are P2.3/P2.4/P2.5.

## Integration

`TextContext.measure`/`measure_rich` now use an ordered `TextFontSet` when one is
installed, and `display_build` turns every text node into real glyph quads with
atlas UVs:

```text
View text -> TextContext.measure -> display text run
          -> TextFontSet pick -> glyph_atlas_get
          -> GlyphQuad { atlas page, UVs, device bearing, advance }
          -> Rasterizer text clip/crop -> R8 atlas blit
          -> ColorBuffer -> headless PNG / GTK cairo surface
```

- **Saved:** `TextContext.measure`/`measure_rich` no longer use only the primary
  font; fallback advances are measured from the selected face.
- **Saved:** `GlyphQuad` carries the `GlyphAtlasEntry`, UVs, color, opacity and
  outcome (`glyf`, unsupported CFF, color bitmap, missing).
- **Saved:** `Rasterizer` draws `Text` commands through atlas pages with
  per-quad clipping/cropping. Text commands carry device-space clip and baked
  glyph positions; uniform translation/scale transforms, parent clips and
  `LayerPush`/`LayerPop` opacity work. Painter keeps its neutral-layer marker so
  already-combined painter opacity is not applied twice; the raster torture
  golden remains unchanged.
- **Saved:** headless and GTK use real glyph text. GTK's existing test window now
  displays `GTK real glyph text`; test-only 5x7 debug labels remain only in
  explicit test overlays.
- **Saved:** `FrameStats.glyphs` now reports emitted glyph quads.

`Painter.text` (immediate Canvas text) remains a P2.3/P2.7 follow-up; the view
builder text path is the production path.

## Font selection / fallback

- **Pinned tests:** `Options.font_file` adds only that face. Pinned Liberation Sans
  is strict; no system face is substituted, preserving deterministic Latin
  goldens.
- **Default Linux stack:** Liberation Sans/DejaVu primary; **Droid Sans Fallback
  Full** and **Noto Color Emoji** are registered as *pending* fallbacks. They load
  only when a codepoint first needs them, so Latin-only pages do not pay TTC/color
  font parse cost.
- **CJK:** `世界` selects the Droid glyf face (`cjk_face=1`, `kind=1`) and renders
  real glyphs.
- **Emoji:** Noto Color Emoji is detected as `kind=3` (`ColorBitmap`); the
  renderer draws the deterministic `.notdef` placeholder. No fake emoji/color
  claim.
- **Missing:** U+10FFFF returns `found=false`; the renderer draws `.notdef`.
- **CFF:** a CFF-only face is `kind=2`; the renderer uses `.notdef`, never a
  fabricated glyph.
- No font is bundled.

## Visuals

Deterministic Latin samples use pinned Liberation Sans. The fallback sample uses
the host system stack and is a local/tolerance golden (emits
`CJK golden BLOCKED` if Droid is absent rather than claiming CJK).

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/text_pipeline/latin_1x.png` | 480×150 | `9bbaf9ae67d844c9f2daa0a223360c16b75a0c82c3967300c662f9ffcfb33f93` |
| `fixtures/text_pipeline/latin_1_5x.png` | 720×225 | `c46d473fb37efaf63657ae5412c3c03bebd9726195a24fa4317872f5b882e030` |
| `fixtures/text_pipeline/latin_2x.png` | 960×300 | `189a80e2a9a6e96479de598426c013e2c59fd275d3cee5ba672ca3fabf6b8875` |
| `fixtures/text_pipeline/fallback_1x.png` | 480×150 | `433887197a76a897c71b072170034de76f9c97a9d563a5c55cf0014b8fc149fa` |
| `fixtures/gtk/before.png` | 640×480 | `c31b62f7073ea4e32e05a5712763bca87a9796ce861389b40848e568681f13b5` |
| `fixtures/gtk/after_click.png` | 640×480 | `2e7af401800e3e19ddbaa6d0164da37c76ebd93f2494fc3931cd4109fcc9053c` |
| `fixtures/gtk/after_resize.png` | 420×300 | `6bc856c760ed5c4dc74e152c548aade6f5a8031c67e06870f99cf81dc17095b5` |

P2.2a's glyph/text fixtures were regenerated after the empty-space cache fix:

| File | SHA-256 |
|---|---|
| `fixtures/glyphs/glyph_sheet_1x.png` | `4b0d4339418b36c9e9f0bd967b2450283c1f703a3c04e40e84effa62ef16ff39` |
| `fixtures/glyphs/text_1x.png` | `5471cc297c77722f50bedeea91b89feb1783b2a49b65ef0b2e8e92ed0341e746` |
| `fixtures/glyphs/text_2x.png` | `4c4ca59fb33ab23352baf7058c2cca7e9b068b234c0ccd501170e6027b8f88f3` |
| `fixtures/raster/torture_320x240.png` | `1d3050fd906f2055a67c58bd485f73b27404ba024a9a44cbfda1477f6b068a70` |
| `fixtures/raster/torture_640x480.png` | `735b12d15812fd2648e0bcf8a522ccaabacb0b08c95ac8882130cb1d86a2d3e6` |

Review:

- Latin 1x/1.5x/2x: real glyphs at all scales, spaces have correct advances,
  baselines align, no clipped right edge, no seams.
- Fallback: Latin plus real CJK `世界`; emoji is an explicitly deterministic
  `.notdef` box (`ColorBitmap`), not a fake glyph.
- GTK: real glyph label is visible in the real GTK3 window before click and
  after resize; text is not a 5x7 debug label.

## Performance

LLVM `release_fast`, this Linux host:

| Measurement | Result |
|---|---:|
| 5k cached glyph blits | **1.464 ms** (P2.2a ≤2 ms gate PASS) |
| 5k-glyph paragraph, frame stats | build 0.019 ms + layout 1.440 ms + paint 2.890 ms = **4.35 ms** |
| 1k text-node page (243 visible glyphs), frame stats | build 0.585 ms + layout 7.534 ms + paint 3.256 ms = **11.38 ms** |
| Cold first text page, 1x (includes session/font/PNG) | 34.1 ms |
| Cold first text page, 1.5x | 69.8 ms |
| Cold first text page, 2x | 113.0 ms |
| Cold first fallback page (CJK+emoji pending loads) | 140.6 ms |
| TCC text pages | 186/379/652/444 ms (functional only) |

The text-heavy `≤4 ms p50 / ≤7 ms p99` budget is **not met** by the 1k-node page
(layout dominates) and the 5k-glyph paragraph misses the 4 ms p50 target at
4.35 ms while staying inside 7 ms. No gate is claimed; the packet is functionally
green and the measured miss is recorded for the parent/P2.3 work.

Atlas behavior after the deterministic sample: 1 page, 11 entries, 1,048,576
bytes, 11 hits/11 misses, and **zero additional misses on a second display
build**; text pages reuse the atlas rather than re-rasterizing per frame.

## Verification

Logs are in `logs/`.

| Command | Result |
|---|---|
| `scripts/ui-test.sh --tcc --filter text` | PASS |
| `scripts/ui-test.sh --llvm --filter text` | PASS |
| `scripts/ui-test.sh --llvm --release --filter text` | PASS |
| `scripts/ui-test.sh --llvm --sanitize=address --filter text` | PASS, no LeakSanitizer report |
| `scripts/ui-test.sh --llvm --release --filter atlas` | PASS, 5k 1.464 ms |
| `scripts/ui-test.sh --llvm --release --filter glyph` | PASS |
| `scripts/ui-test.sh --tcc --filter '*'` (full UI suite) | PASS |
| `DISPLAY=:0 scripts/ui-test.sh --tcc --filter gtk` | PASS, real GTK text window |
| `scripts/ui-lint.sh` | 0 findings |
| `scripts/ui-api-index.sh --check` | 438 declarations, unchanged |

ASAN was run with default LeakSanitizer enabled (no
`ASAN_OPTIONS=detect_leaks=0`); no sanitizer report appeared.

## Limitations / blockers

- **No shaping or line breaking** (P2.3). Text is advance-sum per codepoint; kerning,
  ligatures, GPOS and wrap rules remain P2.3.
- **No editing/IME** (P2.4).
- **Painter.text** immediate canvas text is not wired to the atlas yet.
- **CFF/CFF2** stays typed unsupported; **color-bitmap emoji** stays `.notdef`.
- **Rotated/non-axis-aligned text transforms** are not rasterized as rotated
  glyphs; translation/uniform scale is supported.
- **Text-heavy frame budget miss:** 1k text-node page 11.38 ms and 5k paragraph
  4.35 ms; recorded above.
- **Default system stack is Linux-path based** in this checkpoint. macOS/Windows
  font paths and native font resolution are **BLOCKED** on this host (no
  macOS/Windows runner). Pinned Liberation remains the deterministic test path.
- Fallback visual is host-dependent (Droid Sans Fallback); the test skips the
  golden when that face is unavailable instead of faking CJK.
