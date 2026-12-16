# P10.5 — Live GTK input, scroll, redraw and popup shadow fixes

**State:** done · **Date:** 2026-12-17 · **Base:** `e7c0ede78` ·
**Commit:** `b1690e94c` · **Tag:** `ui-P10.5`.

## Root causes fixed

1. **Typing arrived only after Backspace and fields looked laggy.** The GTK
   accessibility mirror owned real GTK focus, and `gtk_a11y_key_cb` swallowed
   keys. Keys reached the IME bridge, whose commit path mutated the edit model
   but notified the app with a neutral `Frame` event; Dashboard/Settings/Chat/
   Media only sync controlled fields on `TextInput`/`KeyDown`. Commits now
   enqueue an empty `TextInput` so normal sync runs without double insertion.
   The IM bridge also sometimes returns consumed=true with no bridge event;
   `gtk_host_raw_key` now falls through to ordinary key/char dispatch when no
   preedit/commit actually occurred.
2. **Every keystroke/scroll rebuilt the entire a11y mirror.** `a11y_signature`
   included text values, labels, bounds and scroll clipping, destroying/recreating
   every mirror widget and stealing focus. The signature is now structural
   (mirrored node sequence/roles/focusability); labels/values/bounds/sensitivity
   update in place with change checks. A scrollable NEVER-policy holder caps the
   mirror's natural size, so off-screen document nodes no longer force Media
   (1273px) or Dashboard (previously 1197px) windows taller than requested; all
   examples now open at the normal 1469×832 window size.
3. **Scrolling/popups/focus borders left stale or clipped pixels.** GTK live
   frames now always raster and present a full frame (`force_full=true`), while
   the damage/partial-scroll paths remain for headless/other hosts. No stale
   partial-damage artifacts after wheel scroll, typing, focus borders or popups.
4. **Popups had a hard gray rectangle around them.** `draw_shadow` extended the
   mask by `2×blur`, but the smooth falloff reaches zero at `3×blur`; pixels at
   the mask edge still had ~28% coverage. Extent is now `spread + 3×blur`.

## Regression coverage

- New `a11y_text` native GTK test: controlled field types `abc`, verifies
  `app.text == "abc"`, `a11y_rebuilds == 1`, `partial_presents == 0`, and
  `full_presents > 0`.
- Existing `native_ime_composition` app now syncs text only on
  `TextInput`/`KeyDown`, so it fails unless IME commits notify via `TextInput`.
- Existing native Settings/Chat/Media/Dashboard tests exercise real pointer,
  key, scroll, cursor, dialogs, palette and collisions.
- Refreshed real pixel fixtures/screenshots affected by the shadow falloff and
  shared fixes; no pixel-identical re-encode bloat committed.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter gtk` | PASS — includes `a11y-text`, IME composition, all native app suites | `logs/gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `logs/gtk-llvm.log` |
| `scripts/ui-test.sh --tcc/--llvm --filter raster` | PASS | `logs/raster-tcc.log`, `raster-llvm.log` |
| TCC + LLVM settings/chat/media/dashboard and all golden-bearing filters | PASS | `logs/*-tcc.log`, `*-llvm.log` |
| `ui-lint`, `ui-api-index --check`, `ui-catalog --check`, `ui_goldens.py check`, `ui-docs-check --full`, `ui-verify --packet P10.5`, `ui-verify --self-test` | PASS | `logs/verification.log` |

## Live visual verification

Rebuilt and relaunched all four binaries in `/tmp/opencode/ui_launch/final/`:
- Dashboard: clicking search + typing `api` shows `api` immediately, filtered KPI
  metrics update, focus border is complete, Clear appears; wheel scroll renders
  the chart section cleanly; Ctrl+K palette opens/closes.
- Settings: typing `api` shows immediately with clear button and complete blue
  focus ring; wheel scroll renders Save/Discard and fields cleanly; Ctrl+K
  command palette draws with a soft shadow (no hard rectangle).
- Chat: wheel scroll renders cleanly; typing filters the message list.
- Media: Playlist/Albums navigation responds immediately; window fits the
  display at 832px height instead of opening off-screen at 1273px.

## Limits

- Full `*` suite was not rerun on the desktop; all affected filters passed
  individually on TCC and LLVM.
- Hardware pointer warping is not claimed; live checks used the desktop portal.
