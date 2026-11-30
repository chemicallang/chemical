# P2.2a — TrueType outlines, coverage, R8 atlas

**Status:** done (split checkpoint; P2.2b remains todo)
**Date:** 2026-11-28
**Branch:** `feature/ui-v1`
**Backend:** TCC functional, LLVM functional + release gate, LLVM ASAN
**Not covered here:** display/`TextContext`/GTK text integration, fallback runs,
shaping, line breaking, CFF/CFF2 outline execution, color-bitmap rendering.
Those are P2.2b/P2.3/P2.5.

This packet implements the P2.2a slice of `EXECUTION.md` §2 P2.2:
deterministic TrueType `glyf` extraction (simple + composite), 1/16-px
quadratic flattening, 8-bit coverage rasterization, and a shelf/paged R8 atlas.
A pinned-Liberation Sans text sample is rendered from the atlas as a P2.2a
integration check; **production display/GTK text is not wired yet**.

## Files

- `lang/libs/font/src/ttf.ch` — simple/composite outline extraction, contour
  ends, flags/repeat decoding, zero-length glyph handling.
- `lang/libs/font/src/types.ch` — `GlyphOutline.contour_ends`.
- `lang/libs/ui/src/glyph.ch` — flattening, coverage, atlas, simple text line.
- `lang/libs/ui/src/raster_simd.c` — bounded alpha-mask atlas blit fast path.
- `lang/tests/ui/src/glyph.ch` — outline/composite/coverage/notdef/CFF/PNG/fuzz.
- `lang/tests/ui/src/atlas.ch` — cache/paging/eviction/gutter/perf.
- `lang/tests/ui/src/main.ch`, `scripts/ui-test.sh` — `glyph`/`atlas` filters.
- `lang/tests/ui/fixtures/glyphs/` — glyph sheet and 1x/2x pinned text PNGs.

## Outline extraction

`font::Font.glyph_outline` now returns contour ends and supports:

- simple glyphs: flags with repeat, x/y short/same, signed deltas, on/off curve;
- composite glyphs: component indices, `ARGS_ARE_XY_VALUES`, scale/x-y scale/
  2×2 F2Dot14 transforms, nested components, depth cap 8;
- point-matching composites (no XY args) are typed `UnsupportedFeature`;
- zero-length `loca` glyphs (space) return an empty outline instead of reading
  the next glyph;
- malformed/out-of-range contour/instruction/coordinate offsets return typed
  errors; no unchecked indexing escapes the parser.

Pinned Liberation Sans:

| Check | Result |
|---|---|
| `A` | gid 36, 2 contours, 20 flattened points, bitmap 16×17, 120 covered pixels, 75 partial-alpha pixels |
| `é` | composite, 3 flattened contours |
| space | gid 3, 0 points / 0 contours, advance preserved |
| missing gid 0 | deterministic `.notdef` box (`outline_kind=3`) |
| CFF (`NimbusSans-Regular.otf`) | font-level outline typed unsupported; atlas placeholder |
| Noto Color Emoji | atlas placeholder (`ColorBitmap` path remains P2.5) |

Flattening uses quadratic de Casteljau subdivision with a 1/16 px flatness
tolerance. Paths are in pixel space with y down; advance and bearing come from
the existing metrics plus glyph bounds.

## Coverage rasterizer

- 4×4 supersampling per pixel (17 alpha levels), nonzero winding (font default).
- 8-bit alpha coverage in an R8 atlas; no hinting in v1.
- Subpixel policy: integer origin by default; `subpixel_q` 0..3 applies a
  quarter-pixel shift and is part of the atlas cache key. Fractional advances
  are not fabricated.
- Missing/unsupported/color-bitmap glyphs render the deterministic `.notdef`
  box; no fake glyph is emitted.
- Oversized (over 512×512 or 256 KiB) bitmaps and malformed paths are typed
  errors; a 64-case deterministic random-contour fuzz loop exercised the
  rasterizer without a trap or OOB access.

## R8 atlas

- 1024×1024 R8 pages, shelf allocation, 1 px gutter, max 4 pages by default.
- Key: `(font hash, glyph id, size_q, subpixel_q)` with an FNV-style stable hash.
- LRU page eviction; bounded page count/bytes; stats expose pages, entries,
  bytes, hits, misses, evictions and rasterizations.
- `GlyphAtlas.close()`/`@delete` clear pages and entries; tests close every
  atlas. Blits are bounded and clipped in the C helper.
- Atlas pages are reusable across frames; the simple text line and 1x/2x PNG
  writes reuse one atlas.

## Performance

Measured with `scripts/ui-test.sh --filter atlas`:

| Build | Cold 95-glyph Latin set | 5k cached blits | Gate |
|---|---:|---:|---|
| LLVM `release_fast` | 60.239 ms | **1.356 ms** | PASS (≤2 ms) |
| LLVM debug | 150.265 ms | 1.537 ms | informational |
| LLVM ASAN (debug) | 135.136 ms | 1.332 ms | informational (LeakSanitizer on) |
| TCC debug | 400.130 ms | 7.377 ms | TCC functional only |

The 5k gate is LLVM release, as specified. TCC executes the same code path but
is not held to the 2 ms release gate. Cold raster is measured and reported,
not gated.

## PNG goldens

All three are pinned Liberation Sans, deterministic pixels across TCC and LLVM
(the test compares decoded pixels, not PNG compression bytes):

| File | Size | SHA-256 |
|---|---|---|
| `glyph_sheet_1x.png` | 640×240 | `4b0d4339418b36c9e9f0bd967b2450283c1f703a3c04e40e84effa62ef16ff39` |
| `text_1x.png` | 640×80 | `5471cc297c77722f50bedeea91b89feb1783b2a49b65ef0b2e8e92ed0341e746` |
| `text_2x.png` | 1280×160 | `4c4ca59fb33ab23352baf7058c2cca7e9b068b234c0ccd501170e6027b8f88f3` |

Review:

- Glyph sheet: all 95 printable ASCII glyphs, five rows, no clipping; spaces
  are correctly blank.
- Text 1x/2x: real outlined glyphs from the atlas, crisp at both scales, spaces
  blank, no seam or placeholder artifacts.
- No CJK/emoji sample yet: multi-font fallback runs need P2.2b. The tests do
  verify CFF/color-bitmap inputs produce typed unsupported/placeholder output.

Regenerate with:

```bash
CHEMICAL_UI_UPDATE_GOLDENS=1 ./scripts/ui-test.sh --tcc --filter glyph
```

## Verification

All commands run on a Linux host; logs in `logs/`.

| Command | Result |
|---|---|
| `scripts/ui-test.sh --tcc --filter glyph` | PASS |
| `scripts/ui-test.sh --tcc --filter atlas` | PASS |
| `scripts/ui-test.sh --llvm --filter glyph` | PASS |
| `scripts/ui-test.sh --llvm --filter atlas` | PASS |
| `scripts/ui-test.sh --llvm --release --filter glyph` | PASS |
| `scripts/ui-test.sh --llvm --release --filter atlas` | PASS (5k 1.380 ms) |
| `scripts/ui-test.sh --llvm --sanitize=address --filter glyph` | PASS, no LeakSanitizer report |
| `scripts/ui-test.sh --llvm --sanitize=address --filter atlas` | PASS, no LeakSanitizer report |
| `scripts/ui-test.sh --tcc --filter raster/display/layout/headless/fonts/font_cache/fallback/text_metrics` | PASS |
| `scripts/ui-test.sh --tcc --filter '*'` (full UI suite incl. new glyph/atlas) | PASS |
| `DISPLAY=:0 scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `scripts/ui-lint.sh` | 0 findings |
| `scripts/ui-api-index.sh --check` | 438 declarations, unchanged |

ASAN was run without `ASAN_OPTIONS=detect_leaks=0`; no `LeakSanitizer` or
`SUMMARY: AddressSanitizer` output appeared.

## Limitations / blockers

- **P2.2b not started (intentional split):** `TextContext`, the display list,
  `Rasterizer`, headless/GTK text, fallback runs from P2.1c, glyph quads with
  atlas UVs, and production text replacing test-only 5×7 labels are pending.
  The ASCII PNG proves atlas/blit correctness only.
- **CFF/CFF2 outlines remain typed unsupported** (P2.5); no CFF claim.
- **Color bitmap emoji remain placeholders**; no color rendering claim.
- **Composite point matching** (non-XY component placement) is typed
  unsupported; Liberation's XY composites are covered.
- **No hinting**; 4×4 supersampling is the v1 coverage policy (not analytic
  scanline). Subpixel is integer origin or quarter-pixel shift only.
- **macOS/Windows determinism: BLOCKED** — only a Linux host/runner is
  available; no non-Linux system-font discovery or display was exercised.
- Atlas page/test coverage uses small pages for eviction/gutter behavior; the
  95-glyph set fits one 1024 page, so full-page pressure at production sizes is
  only structurally bounded, not stress-tested at 4×1024 pages.
