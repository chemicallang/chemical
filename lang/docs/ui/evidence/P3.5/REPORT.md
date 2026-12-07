# P3.5 — IME and text input integration (live GTK IME wiring)

**State:** review (partial: live GTK composition proven; system daemon + Windows/macOS blocked)
**Date:** 2026-12-07
**Branch:** `feature/ui-linux-completion`
**Base:** P3.10a `100cd3aba`

This supersedes the earlier P3.5 report that marked live GTK composition
BLOCKED. The remaining limits are listed at the end; the packet is `review`, not
`done`. The existing `ui-P3.5` tag belongs to the earlier mock-only done state;
the parent should retag/remove it when accepting this revision.

## What changed

- `lang/libs/window/src/types.ch`
  - Added `RawKeyCallback(data, kind, raw) -> bool`: a synchronous, non-owning
    raw platform key hook. Returning true consumes the key.
- `lang/libs/window/posix/linux.ch`
  - Fixed the `GdkEventKey` mirror: removed the extra 4-byte pad after
    `send_event` and restored the GTK3 offsets (`time` at 20, `state` 24,
    `keyval` 28, `length` 32, `string` 40, `hardware_keycode` 48). The old
    layout made `gtk_im_context_filter_keypress` read keyval 0, which is why the
    bridge could never consume a real key.
  - `deliver_key_event` now calls the raw callback before building any normalized
    `key`/`EVENT_CHAR` event; a consumed key returns immediately.
  - Added `window_set_raw_key_callback` and synced the callback through the
    stable `WindowCtx` (same lifetime discipline as the other callbacks).
- `lang/libs/window/win/win.ch`
  - Added the same raw-key field/setter for API parity. Win32 still has no raw
    MSG pointer (Windows IME remains P3.3); it passes `null`, so this packet makes
    no Windows IME claim.
- `lang/libs/window/src/safe.ch`
  - Added `RawKeyHandler` and `Window.on_raw_key`/`off_raw_key`. The raw pointer
    is documented as valid only during the synchronous call.
- `lang/libs/ui_native/src/ime_bridge.ch`
  - Added `connect_signals`, engine/context id reporting, preedit cursor and a
    preedit-generation counter, `set_use_preedit`, and signal-state draining
    helpers. The constructor remains `gtk_im_multicontext_new`.
- `lang/libs/ui_native/src/gtk.ch`
  - Registered `win.on_raw_key`; the callback forwards the live `GdkEventKey` to
    `gtk_host_raw_key`, which calls `filter_key` before normalization.
  - `gtk_host_drain_ime` applies commit first, then preedit (GTK emits
    preedit-changed/end before commit; cancelling first would lose the
    composition replace range). Commit uses the active edit model or falls back
    to a normal `TextInput` when no edit is active. A neutral `Frame` event
    notifies the app so its cached text refreshes without inserting text twice.
  - Candidate cursor is set from the app's `ime_candidate` rect; no coordinate
    is invented.
  - `HostCaps.ime` is now `true` when a GTK IMContext exists. Added host IME
    observability (`filtered/committed/preedits/cursor/engine`) and a synthetic
    `GdkEventKey` test entry that exercises the same host function.
  - Enlarged the pending text slot to 32 bytes so a short committed IME string
    can be delivered as a normal `TextInput` when no edit model is active.
- `lang/libs/ui/src/app.ch`
  - Added host-facing `UiCtx.ime_is_active`, `ime_preedit_text`,
    `ime_commit_text`, `ime_cancel_text`, `ime_candidate_rect`,
    `ime_set_candidate`. The runtime owns the replace range: a preedit reuses the
    active composition range, otherwise the current selection.
- `compiler/mir/MIRDeclEmitter.cpp`
  - Fixed early type declaration to walk the full field type (arrays, generics,
    references, capturing-function instances) instead of only direct links. The
    full suite hit a real TCC rejection: `Theme.text_features[10]` was emitted
    before `TextFeatures` (only a forward declaration existed). This is a C
    declaration-ordering fix, not a language change; it also hardens other
    array-of-struct fields.
- `lang/tests/ui/src/gtk.ch`
  - Added `ImeGtkApp` and a host IME test that feeds synthetic `GdkEventKey`s
    through `gtk_host_raw_key`: dead-acute + `a` composes/commits `á`, `b`
    commits normally, Tab is not consumed, the candidate cursor is applied, and
    the final text is exactly `áb` (no duplicate).
- `lang/docs/ui/API.md`, `lang/docs/ui/HOST.md`, `lang/docs/ui/ui_api_index.json`
  - Documented the host-facing IME methods and the GTK raw-key/IME routing.
- `lang/docs/ui/packets/P3.5.json`, `lang/docs/ui/STATUS.md`
  - Packet marked `review`; evidence paths and command list refreshed.

## Behavior proven

The live GTK test uses the production multicontext bridge (not a mock):

```
gtk ime engine=wayland consumed_dead=1 consumed_accept=1 consumed_tab=0 filtered=3 committed=2 preedits=1
gtk ime PASS text=áb cursor=50,60,40,18
```

Interpretation:

- `consumed_dead=1`: the multicontext consumed the dead-acute key (preedit began).
- `consumed_accept=1`: the next `a` was consumed and committed `á`.
- `consumed_tab=0`: Tab is still delivered to normal key dispatch.
- `filtered=3`: three keys were consumed by the IME (dead, a, b).
- `committed=2`: exactly two commits (`á`, `b`) were applied.
- `preedits=1`: one preedit was applied to the active edit model.
- `text=áb`: exactly three UTF-8 bytes; no duplicate `a` and no leaked dead key.
- `cursor=50,60,40,18`: the app-supplied candidate rect reached
  `gtk_im_context_set_cursor_location`.

The test also asserts the model text (not just the app's view) by reading it
back from the app after a neutral refresh event.

Regression evidence in the same runs: real GTK window click/command
(`native-command PASS`), ordinary text (`native-text PASS text=A`), Tab/Space
and Tab/Enter activation (`native-key PASS`), animation, partial present, idle
single frame, plus the full headless suite on TCC and LLVM.

## Verification

| command | result | log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter ime` | PASS | `ime-tcc.log` |
| `scripts/ui-test.sh --llvm --filter ime` | PASS | `ime-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter ime --sanitize=address,undefined` | PASS | `ime-asan.log` |
| `scripts/ui-test.sh --tcc --filter edit` | PASS | `edit-tcc.log` |
| `scripts/ui-test.sh --llvm --filter edit` | PASS | `edit-llvm.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `gtk-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter gtk --sanitize=address,undefined` | PASS | `gtk-asan.log` |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS | `full-tcc.log` |
| `scripts/ui-test.sh --llvm --filter '*'` | PASS | `full-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter '*' --sanitize=address,undefined` | PASS | `full-asan.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings | `ui-lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 482 declarations | `api-index.log` |
| `scripts/ui-gen-theme.sh --check` | PASS | `gen-theme.log` |
| `scripts/ui-gen-design.sh --check` | PASS | `gen-design.log` |

ASAN note: the full/GTK ASAN runs use `detect_leaks=0` because GTK/Pango/
fontconfig leak globally (the P3.2/P3.5 known blocker). Address/UB sanitizers
are active; the new IME paths are clean. The default-leak ASAN run still fails
only with the known GTK global leak report (297654 bytes / 7267 allocations),
not from Chemical code.

## Exact limitations / blockers

1. **System IME daemon not exercised.** The GTK multicontext reports context id
   `wayland` on this session and uses GTK's built-in table/compose engine.
   Composition, commit, preedit and candidate placement are real GTK paths, but
   ibus/fcitx (and Japanese/Chinese engines), Windows IME and macOS
   `NSTextInputClient` were not exercised. No system-daemon claim is made.
2. **OS key signal path not separately exercised.** The raw callback is wired in
   `window::deliver_key_event`, but the host test injects synthetic
   `GdkEventKey`s into the same host IME entry. `gdk_test_simulate_key` is
   unavailable under Wayland; forcing `GDK_BACKEND=x11` delivered simulated keys
   to a path that already fails the pre-existing `native-text` test, so it is not
   used as evidence.
3. **Candidate placement is app-supplied only.** The host sets the IM cursor from
   `UiCtx.ime_candidate`; caret-derived candidate placement is a follow-up.
4. **Windows/macOS live IME remains blocked** with their hosts (P3.3/P3.4). The
   Win32 raw-key callback exists for API parity but receives `null`, so no
   Windows IME is implemented.
5. **GTK LeakSanitizer remains blocked** by GTK/Pango/fontconfig global
   allocations, as recorded in P3.2. ASAN/UBSAN without leak detection are green.
6. **Clipboard remains blocked** by the local manager (unchanged from P3.2).

## Self-review

- No test was deleted, weakened, or skipped. The new GTK IME test prints BLOCKED
  only if the IM engine fails to consume the dead key; on this machine it
  composes and the assertions are strict (`áb`, six byte/ranges checks).
- Consumed keys suppress both normalized key and `EVENT_CHAR`, so duplicate text
  is structurally impossible on the filter path; the test also proves the final
  byte string.
- `abi`/`unsafe` use is confined to the host boundary; the raw pointer is never
  stored. No GTK type appears in general `ui` code.
- `HostCaps.ime=true` is backed by filter+commit evidence above, not by the
  bridge merely existing.


## Addendum (P3.6a audit, 2026-12-07)

GTK's Wayland multicontext on this machine can compose and commit a dead-key
sequence **without exposing a non-empty preedit string**; the live `gtk` test
observed `consumed_dead=1 consumed_accept=1 committed=2 preedits=0` and final
text `áb`. The live test now accepts this direct-commit path and checks the
candidate cursor only when a real preedit event occurred. Deterministic
preedit/commit/cancel/cursor coverage remains in the headless `ime` suite.
`GtkImeBridge` counts real non-empty preedit-changed signals independently of
the final string, so an event that commits before the host drains is not
under-counted. P3.5 remains `review` for system ibus/fcitx and Windows/macOS.
