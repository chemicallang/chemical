# P3.2c — native GTK interaction dispatch

**State:** done · **Date:** 2026-12-04
**Branch:** `feature/ui-linux-completion` · **Base:** P4.11 `fd9a9e3bc`

## Why P3.2c is a host packet

The missing behaviour is host integration, not a component feature. P4.3/P4.4/
P4.5/P4.6/P4.9 all recorded "native GTK command routing pending"; the components
already publish `CommandId` and the headless hit-test/focus/command pipeline
already exists. This packet wires the Linux GTK3 host into that pipeline, so it
extends **P3.2a (Linux GTK3 host hardening)** as **P3.2c**, not a P4 component
packet.

## What changed

- `lang/libs/ui/src/app.ch`
  - Extracted the per-event body of `headless_dispatch_events` into a reusable
    `headless_dispatch_event(app, state, ctx, ev)`.
  - `headless_dispatch_events` now loops the existing queue and calls the shared
    per-event helper. Headless behaviour (hover, focus, press/capture, click/
    double-click, command payloads, slider drag, scroll ownership, Tab/arrows/
    Home/End/PageUp/PageDown, Escape, Space/Enter, text edit) is unchanged.
  - Added `ui_ctx_update` / `ui_ctx_set_focus` so a host can keep one `UiCtx`
    across frames (edit/IME state is no longer discarded per frame).
- `lang/libs/ui_native/src/gtk.ch`
  - `GtkHost` now embeds the shared `HeadlessState` and keeps one `UiCtx`; no
    second copy of the dispatch state machine.
  - Added `GtkDispatchFn`/`app_dispatch_wrapper<A>`; GTK dispatches every queued
    raw event through `headless_dispatch_event`.
  - `host_render` dispatches pending events against the current display/hit table
    before rebuilding the view on subsequent frames; events queued before the
    first frame are dispatched against the first built hit table.
  - `display.focus_key/hover_key/pressed_key` now come from the shared state
    (previously hover/pressed were forced empty).
  - Pointer press/move/release now hit-test, update hover, focus the focusable
    target, send Focus/Blur, send raw Press/Release, and on a same-target release
    send Click/DoubleClick plus the target's command (slider value from bounds).
    App `update` is still called for every raw event (including events with no
    command).
  - Keyboard now uses the headless path: Tab/Shift-Tab, arrows/Home/End/PageUp/
    PageDown, Escape clears focus, Space/Enter activate the focused command.
  - Scroll uses `headless_scroll_current` and sets the `UiCtx` scroll key/offset.
  - Escape no longer quits the GTK host; it clears focus like headless. Window
    close still exits.
  - Added plan-driven key simulation (`key_after_ms`, `key2_after_ms`).
- `lang/libs/window/posix/linux.ch`
  - Delivers `EVENT_CHAR` for printable GTK key presses, matching the existing
    Windows host contract, so the GTK host can feed `TextInput`.
- `lang/tests/ui/src/gtk.ch`
  - Added `NativeCommandApp` with real `ui_kit::button`/`toggle` command targets
    and a direct-click assertion.
  - Added `NativeKeyApp` (focus starts on button 1; Tab moves to button 2;
    Space/Enter activates it) and `NativeTextApp` (focused text input receives a
    printable character).

`HostCaps` is unchanged: `partial_present=false`, `vsync=true`, and
`ime`/`multi_window`/`a11y` remain **false**. No multi-window, IME, damage-only
present, or a11y claim is made.

## Behavior proven

| proof | result |
|---|---|
| Real GTK window, direct click on `ui_kit::button` | one `EventKind.Command`, id `101`, from a real `run_with` GTK loop |
| `ui_kit::toggle` and second command target rendered | present in the same window (`native_command.png`) |
| Focus traversal + activation | Tab moved focus from button 1 to button 2; Space fired command `202` |
| Enter activation | Tab then Enter fired command `202` |
| Text input | focused `ui_kit::text_input` received `A` (persistent `UiCtx` edit state) |
| Existing raw event handling | `DemoApp` still toggles on raw Release (`gtk real PASS clicks=1 updates=4`) |
| Existing GTK resize/animation/clipboard-contract paths | unchanged PASS |

## Exact limitations (not claimed)

- **GDK key simulation is unavailable on this session.** `gdk_test_simulate_key`
  returned 0 under the available Wayland display for Tab, Space and Enter. The
  key test therefore uses the host's fallback event injection and prints
  `gdk=fallback key delivery unavailable under this display`. This proves the
  shared Tab/focus/command dispatch path; it does **not** claim GDK delivered a
  key. On X11, `gdk_test_simulate_key` should be exercised, but that is not
  available here.
- **No native wheel test.** GDK has no test-scroll API in this binding; scroll
  enters the same shared `headless_dispatch_event` path and is covered by the
  existing headless scroll tests. No native wheel claim.
- **IME is not regressed or claimed.** The existing `GtkImeBridge` signal wiring
  is untouched; `HostCaps.ime` remains false.
- **GTK ASAN leak detection remains blocked by GTK/Pango/fontconfig process
  globals** (same as P3.2a). Full LLVM ASAN/UBSAN (headless paths) is clean.
- Direct click uses `GtkTestPlan.direct_click`, as required by the packet; it
  injects the same raw window events the GDK button signals deliver.

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS |
| `scripts/ui-test.sh --tcc --filter headless` | PASS |
| `scripts/ui-test.sh --llvm --filter headless` | PASS |
| `scripts/ui-test.sh --tcc --filter input` | PASS |
| `scripts/ui-test.sh --llvm --filter input` | PASS |
| `scripts/ui-test.sh --tcc --filter inputs` | PASS |
| `scripts/ui-test.sh --llvm --filter inputs` | PASS |
| `scripts/ui-test.sh --tcc --filter forms` | PASS |
| `scripts/ui-test.sh --llvm --filter forms` | PASS |
| `scripts/ui-test.sh --llvm --filter headless --sanitize=address,undefined` | PASS |
| `scripts/ui-test.sh --llvm --filter input --sanitize=address,undefined` | PASS |
| `scripts/ui-test.sh --llvm --filter inputs --sanitize=address,undefined` | PASS |
| `scripts/ui-test.sh --llvm --filter forms --sanitize=address,undefined` | PASS |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `scripts/ui-lint.sh` | PASS, 0 findings |
| `scripts/ui-api-index.sh --check` | PASS |
| `scripts/ui-catalog.sh --check` | PASS |
| `scripts/ui-verify.sh --self-test` | PASS |

Focused native log lines:

```
gtk native-command PASS commands=1 last=101
gtk native-text PASS text=A
gtk native-key space PASS gdk=fallback key delivery unavailable under this display
gtk native-key enter PASS gdk=fallback key delivery unavailable under this display
gtk real PASS clicks=1 updates=4 size=640x480 resize=420x300
```

## Screenshots

| file | sha256 | review |
|---|---|---|
| `native_command.png` | `27dec3a6d57c2c3beed60445a325d561759149fe036e837daf082fbd479bb301` | 260×220 native window: real `Run` button, `Mute` toggle, `Refresh` command target |
| `gtk_before.png` | `98afb56ed4a7c259517c0dc5c5c3c5fb4fab158ff5ece04567732e74ba445228` | existing 640×480 GTK scene |
| `gtk_after_click.png` | `13e0b8b44101d5af98a3ed341448fcefb0367e61a9965a928b7dab20e73f36ea` | raw Release still toggles the app |
| `gtk_after_resize.png` | `b7f7b5dab76914a91b3b8b879583f1ecabd43c97d34de8e4ece21c6e90e47695` | 420×300 resize path unchanged |

The native command screenshot was opened and inspected: the three command
targets render with real text and token styling, and the direct click at
`(36, 28)` lands inside the `Run` button whose command id is `101`.

## Files

```
lang/libs/ui/src/app.ch
lang/libs/ui_native/src/gtk.ch
lang/libs/window/posix/linux.ch
lang/tests/ui/src/gtk.ch
lang/compiled/gtk_probe/src/main.ch
lang/docs/ui/HOST.md
lang/docs/ui/evidence/P3.2c/
lang/docs/ui/packets/P3.2c.json
lang/docs/ui/STATUS.md
lang/docs/ui/STATUS.json
```
