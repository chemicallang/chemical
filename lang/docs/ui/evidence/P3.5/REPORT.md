# P3.5 — IME and text input integration

**State:** done (live GTK IME composition BLOCKED) · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P3.2a/P3.3/P3.4 committed

## Mock IME core

`lang/tests/ui/src/ime.ch` covers:

- candidate metadata: composition snapshot carries `candidate: Rect` (40×18 test
  rect); cursor/caret metadata preserved;
- secure redaction: secure text is `••••` and the composition/preedit is hidden
  (`edit_snapshot` no longer leaks preedit);
- text-vs-key ordering: inserted keys and IME commit preserve order;
- dead-key/combining sequence `e + ◌́` commits correctly;
- key repeat: repeated text is not deduplicated;
- stale composition: commit without preedit and commit after cancel fail typed;
- 1,000 scripted preedit/commit cycles: exactly one character per cycle, no
  lost/duplicated characters (final 1,000 bytes);
- 1,000-event deterministic fuzz (preedit/commit/cancel/selection/insert):
  bounded to 512 bytes, no panic, secure composition never leaks;
- composition PNG includes preedit underline, caret and candidate rectangle.

Fuzz result: `ime_fuzz_events=1000 final_bytes=8` (bounded random final state).

## GTK IMContext bridge

`lang/libs/ui_native/src/ime_bridge.ch` adds manual GTK externs only:

- `gtk_im_multicontext_new`, `gtk_im_context_set_client_window`,
  `focus_in/out`, `filter_keypress`, `get_preedit_string`,
  `set_cursor_location`, `reset`;
- `g_free`/`g_object_unref` cleanup;
- `GtkImeBridge` preedit/commit/preedit-end signal state, bounded strings,
  cursor rect, event count;
- callbacks are connected to `preedit-changed`, `commit`, `preedit-end` on the
  GtkDrawingArea's IM context; `host.focused` drives focus in/out;
- bridge is closed on host shutdown.

**Live composition is BLOCKED:** no real IM engine produced a composition in
this session, and key filtering is not wired because the current `window`
adapter delivers normalized key events rather than a `GdkEventKey` to the area.
The bridge is a safe no-op when no IM engine is active; no live IME result is
claimed. This is the exact remaining bridge gap: route `GdkEventKey` through
`gtk_im_context_filter_keypress` before normalized key dispatch, and feed the
commit/preedit signals into the active edit model.

## Composition PNG

`lang/tests/ui/fixtures/edit/composition_1x.png`

- sha256: `334a2d8dc0032ec38a88d6ec9deee848545fdecc8c6b558697aaf23396708000`
- Review: `Hello world` with selected range, blue preedit underline under
  `world`, caret, and a framed candidate rectangle at the requested location.
  No clipping or duplicate text.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter ime` | PASS |
| `ui-test --llvm --filter ime` | PASS |
| `ui-test --llvm --filter ime --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter edit` | PASS |
| `ui-test --llvm --filter edit` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `DISPLAY=:0 ui-test --tcc --filter gtk` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-api-index --check` | PASS, 470 declarations |
| `ui-gen-theme.sh --check` / `ui-gen-design.sh --check` | PASS |

GTK clipboard remains BLOCKED by the local manager; GTK LeakSanitizer remains
BLOCKED by GTK/Pango/fontconfig global allocations (full/host ASAN clean).

## Limitations / blockers

1. Live GTK IME composition is BLOCKED; bridge signals are connected but no IM
   engine composition was observed and key filtering is not wired.
2. Windows/macOS live IME remains blocked with their hosts (P3.3/P3.4).
3. Candidate/cursor placement is exercised in the mock path; real candidate
   placement awaits live IME.
4. GTK ASAN LeakSanitizer and clipboard remain blocked as recorded in P3.2.
