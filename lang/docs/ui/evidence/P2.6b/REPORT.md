# P2.6b — mixed-direction visual order and caret maps

**Status:** functional for tested visual/map cases; **full bidi painter and visual caret/selection overlay remain a follow-up**.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.6a committed:** `78d8cd361`
**No commit:** this checkpoint is uncommitted.

## What is implemented

- Runtime HarfBuzz/FriBidi bridge from P2.6a is active when selected.
- `BidiResult` exposes:
  - visual codepoint order,
  - logical→visual and visual→logical maps,
  - embedding levels,
  - base direction.
- `bidi_visual_for_logical`, `bidi_logical_for_visual`, and
  `bidi_caret_visual` expose caret mapping data without splitting clusters.
- Per-face fallback runs preserve Arabic/Hebrew/Latin clusters. The mixed sample
  no longer produces tofu for supported scripts.
- Arabic-only and Hebrew-only samples render with HarfBuzz.
- Mixed Latin/Arabic/Hebrew sample renders with the expected LTR paragraph run
  order for the tested string.

## Visual / bidi results

| Input | Result |
|---|---|
| Arabic `مرحبا بالعالم` | HarfBuzz shaped, 5 glyphs, rendered |
| Hebrew `שלום עולם` | HarfBuzz shaped, rendered RTL |
| Mixed `Hello مرحبا / שלום` | Latin + Arabic + Hebrew runs, no tofu |
| Mixed with numbers/punctuation | FriBidi maps total and in range |
| LTR-only | identity visual map |
| Caret API | logical/visual index mapping round-trips inside ranges |

The mixed PNG is a real display/raster frame; no test-only glyph substitution is used.

## PNGs

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/complex/complex_1x.png` | 420×180 | `2016d5073cf801c38b6e89650481e5cc3a32fd56289cc94c03d2fe182acf4116` |
| `fixtures/complex/complex_2x.png` | 840×360 | `766bedbf8672b3ebe223a1cc84bf880044ee15d490f7c95ffbdcfea57c50cc5e` |

Review: Arabic and Hebrew show real glyphs; mixed line has real fallback runs and
no tofu; 2x is sharp. The remaining visual limitation is full mixed-run
reordering/caret overlay, described below.

## Tests

- `--tcc/--llvm/--sanitize=address --filter complex_text`: PASS.
- `--filter bidi`: PASS.
- `--filter shaping`, `shaper`, full TCC: PASS.
- GTK: PASS after retry; the first run was frames=2 and the second frames=3.
- ASAN: no LeakSanitizer report.
- `ui-lint`: 0 findings; API index: 438 unchanged.

## Limitations / remaining

- The edit caret/selection overlay is still logical LTR order; `BidiResult` maps
  are available but not yet used by `display_edit_overlay` for visual caret
  rectangles and mouse hit mapping.
- Mixed paragraph run order is the tested base-LTR run order; full UAX #9
  neutral/level reordering and RTL-base paragraph layout are not claimed.
- HarfBuzz shaping is not in the P2.3 shaped-run cache; cached shaping remains
  built-in-only.
- No CFF/color rendering; DirectWrite/CoreText remain P2.5b blocked.
- No platform-specific bidi/caret goldens.
