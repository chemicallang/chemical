# P2.6c — FriBidi-aware edit display and hit mapping

**Status:** done for tested base-LTR mixed cases; full UAX #9/RTL-base caret coverage remains documented.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.6a committed:** `78d8cd361`; P2.6b is uncommitted.
**No commit:** this checkpoint is uncommitted.

## Implemented

- `display_edit_overlay` now shapes with the selected shaper (including HarfBuzz)
  and uses FriBidi logical↔visual maps for caret placement and per-glyph
  selection/composition rectangles.
- Selection is drawn per cluster in visual glyph order, so mixed RTL/LTR ranges
  do not get a single incorrectly ordered LTR rectangle.
- IME composition underline is drawn over the logical replacement range using
  the same visual glyph walk.
- `edit_visual_hit(text, shape, visual_x)` maps mouse x to the nearest glyph
  cluster/byte boundary.
- Caret/selection preserve cluster boundaries; no combining/ZWJ splitting.
- `UiCtx.set_text` now initializes the edit model without a shallow `Result`
  handoff, eliminating the previous double-free observed in the mixed bidi
  headless scene.

## Visual/caret results

- Mixed `Hello مرحبا / שלום` renders with Latin LTR and Arabic/Hebrew RTL runs,
  without tofu or reversed Latin.
- Logical selection over the Arabic run produces visual selection glyph
  rectangles in the RTL run.
- Caret before/after Arabic is placed using the FriBidi map, not logical LTR x.
- Mouse hit helper returns a logical byte cluster for visual x (x=0 → 0;
  x=40 → logical cluster 4 in the tested mixed sample).
- IME composition range uses logical byte range to draw visual underlines.
- Tests step `edit_caret_visible` time; no sleeps.

## PNGs

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/complex/bidi_selection_1x.png` | 420×90 | `171cfb368666352975661064a2d8b9be5a234b0ce388f368b99fcb822d095079` |
| `fixtures/complex/bidi_selection_2x.png` | 840×180 | `cd42c106b4b719d49a5db4ebb087a4fb22e775035ffd6684a87e88ce150f174c` |
| `fixtures/complex/complex_1x.png` | 420×180 | `2016d5073cf801c38b6e89650481e5cc3a32fd56289cc94c03d2fe182acf4116` |
| `fixtures/complex/complex_2x.png` | 840×360 | `766bedbf8672b3ebe223a1cc84bf880044ee15d490f7c95ffbdcfea57c50cc5e` |

Review: mixed bidi selection/caret at 1x/2x shows the selected Arabic cluster
in the correct visual position; Latin remains LTR; no tofu. Arabic/Hebrew
complex paragraph PNGs remain correct.

## Tests

- `--tcc/--llvm/--sanitize=address --filter complex_text` and `bidi`: PASS.
- `--filter edit` and full TCC: PASS.
- GTK: PASS.
- ASAN: no LeakSanitizer/double-free report after the edit-model ownership fix.
- `ui-lint`: 0 findings; API index: 438 unchanged.

## Limitations / remaining

- Full UAX #9 conformance and RTL-base paragraph caret behavior are not claimed;
  tested cases are base-LTR mixed strings.
- Mouse hit is exposed as a tested helper; a complete text-field pointer/hit
  event path belongs to P4.
- HarfBuzz shaping is not in the P2.3 shaped-run cache.
- No DirectWrite/CoreText (P2.5b blocked), CFF/color rendering, or full
  complex-script shaping parity.
