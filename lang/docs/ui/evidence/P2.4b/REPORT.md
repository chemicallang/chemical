# P2.4b — caret/selection/composition display and host hooks

**Status:** done for headless rendering and GTK key/text hooks; native GTK IME remains P3.5.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.4a committed:** `1a1420467`
**No commit:** this checkpoint is uncommitted.

## Implemented

- Focused edit state is rendered into the real display list after `display_build`:
  - selection background rectangles for single/multi-line ranges;
  - caret at the cluster boundary with focus-ring color and a 1.25em height;
  - IME composition underline for the replaced/preedit range;
  - overlay is clipped by the normal raster path and respects the text node key.
- Blink is data-only: `edit_caret_visible(now_ms, reduced_motion)`; no sleeps,
  reduced-motion keeps the caret visible. Tests step time explicitly.
- Headless rendering uses the same display/raster path as production; no
  test-only pixel drawing.
- `UiCtx` exposes edit state, text, selection, secure, clipboard and IME methods;
  headless TextInput/KeyDown events are applied before the app update.
- GTK host routes key/text events through `UiCtx.edit_event` and renders the same
  edit overlay. Native `GtkIMContext` preedit/commit is **not** implemented;
  this remains the explicit P3.5 gap. No fake GTK composition is emitted.

## Visuals

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/edit/selection_1x.png` | 240×64 | `e79440b5355643916b3499ddd61c624870571aaff881bc4e7fe151ddf38ce345` |
| `fixtures/edit/selection_2x.png` | 480×128 | `0c68e008378b886452aba1295f62d15885fa8be1993887fcff636c6469f480b0` |
| `fixtures/edit/composition_1x.png` | 240×64 | `696213e2ea881cd972f62eef4d0aadec2c5f68be0327cf6e596b869bab983446` |

Review:

- `selection_1x/2x`: “Hello world” with a focused caret and selection tint at a
  cluster boundary; no clipping or seams; the 2x glyphs are sharp.
- `composition_1x`: same scene plus a blue composition underline under the
  preedit replacement range.
- No secure TEXT is present in these goldens; secure snapshots are masked with
  `••••` and tested separately.

## Tests

- Caret/selection/composition rendering in headless: PASS.
- Blink step/reduced motion: PASS.
- Secure mask/read-only/UTF-8/IME matrix from P2.4a: PASS.
- `edit` / `edit_display` / `text_edit` filters: PASS.
- TCC, LLVM, LLVM release, LLVM ASAN: PASS; no LeakSanitizer.
- Full TCC UI suite: PASS.
- GTK host regression: PASS (no text-edit screenshot in this packet).
- `ui-lint`: 0 findings; API index: 438 unchanged.

## Performance

5-run LLVM `release_fast`, 100,000-character buffer:

| Work | p50 | p95 |
|---|---:|---:|
| 100 insert+backspace cycles | ~297 ms | ~314 ms |
| 50 undo+redo cycles | ~0.61 ms | ~0.65 ms |

TCC functional: ~2.5 s typing / ~64 ms undo-redo. No budget claim.

## Remaining / blockers

- **No native GTK IME/`GtkIMContext` composition bridge**; P3.5. Headless
  `ImeTestEvent` and composition underline are complete, but real GTK candidates,
  preedit callbacks and commit integration remain.
- No full bidi/RTL caret (P2.6); current behavior is LTR.
- No full text-field component (P4); this packet renders edit state on a text
  node, not a complete input widget.
- Secure fields have masked state/goldens but no redacted screenshot variant;
  secure editing uses the same model.
- Multi-line selection is supported by the overlay range math but the golden
  sample is single-line.
- Buffer edits remain O(n); no editing performance budget.
