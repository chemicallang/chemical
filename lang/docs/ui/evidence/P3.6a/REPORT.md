# P3.6a — multi-window, monitors, DPI and window state

**State:** blocked (headless registry green; GTK simultaneous windows blocked) · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P3.5 `f0be04144`

## Headless multi-window registry — green

- `WindowId` now has private generational `index/generation`, `index()`,
  `generation()`, `is_valid()`, `equals_window()`.
- `WindowSpec` is public with title/size/min/max/position/resizable/decorated/
  always-on-top/transparent/start-visible and `WindowSpec.make()`.
- `UiCtx` implements `window/open_window/close_window/focus_window/windows/
  window_size/set_window_size/set_window_title` with:
  - max 16 live entries; invalid size returns typed `InvalidArgument`;
  - closed/stale/forged `WindowId` values return no size and cannot alias;
  - per-window size/title/focused flags in a bounded registry;
  - current-window id initialized for headless contexts.
- `windows` filter covers open/focus/close, size/title updates, stale/forged ids,
  generation alias avoidance, limit, `WindowSpec` defaults, and a
  `HeadlessPresenter` resize/DPI scale check (`scale 1→2`, width 64→128).

No per-window rendering/tree was claimed in headless; the registry and presenter
contract are tested independently.

## GTK simultaneous windows — BLOCKED

The current `window` GTK backend exposes a process-global `window_run` loop and
the UI host has one global `g_gtk_host`, one `GtkDrawingArea`, one cairo
presenter and one per-run host. There is no per-window session/host registry.
Creating two simultaneous Gtk windows would require the P3.2b per-window host
session refactor; this packet does not fake it.

- One-window GTK remains green (screenshot/click/resize/animation).
- Two sequential windows are already covered by P3.2a; simultaneous windows are
  not.
- No two-window screenshot was produced.

## Monitors / DPI / state

- Headless presenter reports 1 monitor and resize scale changes; GTK reports
  `backend=wayland scale=2.00 monitors=1`.
- Monitor enumeration/bounds/scale remain host-level `window` APIs; no OS types
  entered core.
- `WindowSpec` stores min/max/resizable/decorated/always-on-top/transparent/
  start-visible, but fullscreen/maximize/minimize/normal state hooks are not
  exposed by the current `UiCtx` API; documented rather than faked.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter windows` | PASS |
| `ui-test --llvm --filter windows` | PASS |
| `ui-test --llvm --filter windows --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `DISPLAY=:0 ui-test --tcc --filter gtk` | PASS (one window) |
| `ui-lint` | PASS, 0 findings |
| `ui-api-index --check` | PASS, 470 declarations |
| `ui-gen-theme.sh --check` / `ui-gen-design.sh --check` | PASS |

One-window GTK hashes (no two-window claim):

```text
98afb56ed4a7c259517c0dc5c5c3c5fb4fab158ff5ece04567732e74ba445228  /tmp/ui_gtk_before.png
dbd51b42d1bd38c69da99c4cb7cf2a4d6d0f41b586ec1cd045abfc9de3326204  /tmp/ui_gtk_after_click.png
f2f8eef10965b4dea825b5c9fbfb7501a331b78817aefd0383190b485db7b841  /tmp/ui_gtk_after_resize.png
```

## Blockers / limitations

1. GTK simultaneous windows blocked by the single global `window_run`/
   `g_gtk_host`/drawing-area host; needs per-window sessions.
2. No two-window GTK screenshot; no fake image.
3. Headless registry has no per-window tree/presenter ownership; it validates
   the public window-state contract only.
4. Monitor bounds/scale enumeration is host-level; headless reports one monitor.
5. Window min/max/fullscreen/maximize/minimize/normal state hooks are not
   exposed by `UiCtx`; `WindowSpec` stores the available fields.
6. P3.6b menus/dialogs/notifications remain pending; tray is v1.1.
