# P3.5 — IME and text input integration (live GTK IME wiring)

**State:** done (live GTK composition + real ibus `table:cangjie5` system engine;
fcitx/Windows/macOS remain out of scope for this packet)
**Date:** 2026-12-12 (original live-GTK report 2026-12-07)
**Branch:** `main` · **Commit:** `3102f67ca` · **Tag:** `ui-P3.5`
**Base:** `b1a5dc7c9`

This supersedes the earlier P3.5 report that marked live GTK composition
BLOCKED. The system-daemon blocker is now cleared on this host: a real
non-Latin ibus engine (`table:cangjie5`) composes through the production
`gtk_im_multicontext` and the committed text reaches the app edit model.
fcitx and the Windows/macOS IME hosts remain unexercised and are documented as
limits below; no claim is made for them.

## System IME verification (2026-12-12)

A real system engine is exercised through the production GTK IM context, not
GTK's built-in table engine and not a mock:

- Host: ibus 1.5.34-rc2, ibus-table-cangjie5 1.8.14, GTK 3.24 Wayland,
  `im-ibus.so` installed; prior engine `xkb:us::eng`.
- Engine: `table:cangjie5` requested with `ibus engine table:cangjie5`.
  `gtk_im_multicontext_get_context_id()` reports `ibus`; the committed Chinese
  text below is the proof the engine consumed the keys.
- Timing: the wrapper switches the engine before launch, and the test
  re-issues `ibus engine table:cangjie5` from a timer **after**
  `gtk_im_context_focus_in()`.
- Sequence (real GDK key press **and release** through the live host path):
  `a` -> preedit `日`, space commits `日`; `b` -> preedit `月`, space commits
  `月`. Final edit-model text is exactly `日月` (6 UTF-8 bytes); no text is
  synthesized by the test.
- Candidate behavior: after each real preedit the test sets the app-supplied
  rect `40,50,36,16`; the host forwards it through
  `gtk_im_context_set_cursor_location` during the composition.

Observed result:

```
ui system_ime PASS
gtk system-ime state engine=ibus consumed_a=1 consumed_space=1 consumed_b=1 consumed_space2=1 preedit_a=日 preedit_b=月 preedits=2 filtered=8 committed=2 text=日月 bytes=6 cursor=40,50,36,16
gtk system-ime PASS engine=ibus requested_engine=table:cangjie5 preedit=日 preedit_b=月 preedits=2 filtered=8 committed=2 text=日月 bytes=6 cursor=40,50,36,16 switch_after_focus=1
system-ime PASS engine=ibus requested-engine=table:cangjie5
```

Exact commands and logs:

| command | result | log |
|---|---|---|
| `scripts/ui-system-ime.sh --tcc --require-system-ime` | PASS, real `日月` | `system-ime-tcc.log` |
| `scripts/ui-system-ime.sh --llvm --require-system-ime` | PASS, real `日月` | `system-ime-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-system-ime.sh --llvm --require-system-ime --no-build --sanitize=address,undefined` | PASS | `system-ime-asan.log` |
| `scripts/ui-test.sh --tcc --no-build --filter system_ime` | BLOCKED (typed reason), exit 0 | `system-ime-blocked.log` |
| `scripts/ui-test.sh --tcc --no-build --filter system_ime --require-system-ime` | BLOCKED, exit 3 | `system-ime-blocked-required.log` |

The normal UI run does not silently skip this path: `--filter gtk` prints
`gtk system-ime BLOCKED reason=system-ime-not-selected` when the dedicated
system-IME environment is not selected, and a dedicated
`--require-system-ime` mode turns any blocker into a nonzero exit.

### Failures found and fixed during the system-IME bring-up

1. **Heap corruption from preedit attributes.** `gtk_im_context_get_preedit_string`
   returns a refcounted `PangoAttrList*` in `attrs`, not a `g_malloc`
   allocation. GTK's built-in table engine returned null, but ibus returned a
   non-null list; the old `g_free(attrs)` aborted with
   `malloc(): unaligned tcache chunk detected`. Fixed by calling
   `pango_attr_list_unref` and linking `libpango-1.0.so.0` from the Linux
   `window` module.
2. **Stack `GdkEventKey` had no device.** A bare stack event has no
   `GdkEventPrivate`, so ibus warned `Event with type 8 not holding a
   GdkDevice` and either ignored or mis-handled the key. The injector now
   allocates with `gdk_event_new`, attaches the seat keyboard via
   `gdk_event_set_device`, refs the GDK window, and frees with
   `gdk_event_free`.
3. **Press-only injection did not commit the second character.** ibus consumed
   the second space but emitted no commit until the key was released. The
   injector now sends a press **and a release**, matching a real keyboard; the
   second commit then arrives (`日月`).
4. **Engine selection timing is not sufficient by itself.** `engine=ibus`
   alone proved nothing; the test only passes when the cangjie5 engine
   actually commits `日` and `月` into the edit model. An attached context that
   does not compose reports a typed `BLOCKED` reason.

Global engine state is restored by the wrapper on exit; every run above ended
with `ibus engine` back at `xkb:us::eng`.

### System IME changes

- `lang/libs/ui_native/src/ime_bridge.ch`: release the preedit `PangoAttrList`
  with `pango_attr_list_unref` instead of `g_free`.
- `lang/libs/ui_native/src/gtk.ch`: inject real GDK events
  (`gdk_event_new`/`gdk_event_set_device`/`gdk_event_free`), deliver press and
  release, and expose `gtk_host_ime_preedit`/`gtk_host_ime_focus` for the
  system test.
- `lang/libs/window/chemical.mod`: link `libpango-1.0.so.0` on Linux.
- `lang/tests/ui/src/gtk.ch`, `lang/tests/ui/src/main.ch`: the
  `run_system_ime` test and `system_ime` filter, including typed BLOCKED
  reasons and the `--require-system-ime` exit.
- `scripts/ui-system-ime.sh`, `scripts/ui-test.sh`: the gated wrapper and
  filter plumbing; `--require-system-ime` is the only mode that turns a
  blocker into a nonzero exit.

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
  - Packet marked `done` after the real ibus `table:cangjie5` system-engine
    run; evidence paths and command list refreshed.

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
| `scripts/ui-api-index.sh --check` | PASS, 539 declarations | `api-index.log` |
| `scripts/ui-gen-theme.sh --check` | PASS | `gen-theme.log` |
| `scripts/ui-gen-design.sh --check` | PASS | `gen-design.log` |

ASAN note: the full/GTK ASAN runs use `detect_leaks=0` because GTK/Pango/
fontconfig leak globally (the P3.2/P3.5 known blocker). Address/UB sanitizers
are active; the new IME paths are clean. The default-leak ASAN run still fails
only with the known GTK global leak report (297654 bytes / 7267 allocations),
not from Chemical code.

## Exact limitations / blockers

1. **fcitx is not exercised.** ibus (`table:cangjie5`) is exercised end to end
   on this host. fcitx has no equivalent engine installed/selected here, so no
   fcitx claim is made. Windows IME and macOS `NSTextInputClient` also remain
   unexercised (their hosts are P3.3/P3.4).
2. **OS key signal path is still simulated at the GDK boundary.** The raw
   callback is wired in `window::deliver_key_event`, but the host test allocates
   real GDK key events (`gdk_event_new` + seat device + press/release) and feeds
   them through the same host IME entry. `gdk_test_simulate_key` is unavailable
   under Wayland; forcing `GDK_BACKEND=x11` delivered simulated keys to a path
   that already fails the pre-existing `native-text` test, so it is not used as
   evidence. No mock IM engine or bypass of the GTK context is involved.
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
- The system-IME test is explicit: it prints a typed `BLOCKED` line when not
  selected/attached and `--require-system-ime` turns that into a nonzero exit.
  It only passes after ibus commits the real Chinese text `日月` into the edit
  model.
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
under-counted. P3.5 is `done` for the Linux GTK/ibus path (see the system-IME
section above); fcitx and Windows/macOS IME remain unexercised.
