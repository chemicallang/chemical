# P3.6a — simultaneous GTK windows (bounded v1)

**State:** review (implementation + real two-window test pass; parent audit/commit
pending) · **Date:** 2026-12-07
**Base:** `main` at `4647b8545`

## What was implemented

`UiCtx` remains the source of truth for window lifetime. The GTK host now diffs
`ctx.windows()` after `on_start`/`update` and maps each live non-primary
`WindowId` to a real `GtkWindow` + `GtkDrawingArea` toplevel:

- `host_sync_windows` creates one native toplevel per new registry id and
  destroys native toplevels whose id left the registry. It is idempotent and
  never creates a window per frame.
- Registry diffs run from a 0 ms timeout, not inside a draw signal. A pending
  timer is cancelled on teardown (`g_source_remove`) so no timer can outlive the
  host and fire into stale stack memory.
- Each extra window presents the **live primary frame buffer** (the same app
  tree/state) scaled to that window's allocation. It is never a stale or blank
  window; no second app tree is claimed.
- Pointer/key events from an extra are transformed back into primary frame
  coordinates, tagged with that `WindowId` in `UiEvent.window`, and fed through
  the same `map_window_event` → pending queue → `headless_dispatch_event`
  hit-test/focus/command path. Printable keys also emit `EVENT_CHAR` through
  the same path.
- A native `delete-event` on an extra calls `ctx.close_window(id)` through the
  public app/host path and then destroys the GTK widget after the registry
  observes the close. It pushes one neutral `EventKind.Frame` update so the app
  can read `ctx.windows()`. Closing an extra never quits while other windows
  remain. Closing the primary/last quits the GTK loop.
- `WindowSpec.title` is applied on creation; `ctx.set_window_title` updates the
  native title on the next registry diff. `WindowSpec.size` is applied as the
  native default size.
- `UiCtx.window_title(id)` was added (borrowed view) so the host can apply
  title changes without exposing registry internals.
- `HostCaps.multi_window` is **true** for the GTK host after the real path was
  implemented and exercised.

## Test (real GTK windows, not a mock)

`lang/tests/ui/src/gtk.ch` adds `multiwindow_real` (filter `multiwindow`):

1. `MultiWindowApp.on_start` opens `WindowSpec("Inspector", 360×240)` and
   asserts `ctx.windows().size() == 2`.
2. The probe waits for the mapped extra, then asserts:
   - `HostCaps.multi_window == true`;
   - one extra record and **two mapped GTK toplevels** (`gtk_window_list_toplevels`
     + mapped filter; real GTK, not a mock);
   - the extra drawing area is mapped and its allocation matches
     `360×240 × host scale`;
   - a pointer click on the extra dispatches the app command (1);
   - a key delivered by the extra carries the extra `WindowId`;
   - renaming through `ctx.set_window_title` reaches the native GTK title
     (`Inspector Live`).
3. The extra is closed through `gtk_host_request_close_window` (the same path
   as the native delete-event). The test asserts the extra record is gone, the
   mapped GTK toplevel count returns to 1, the primary remains, and the app saw
   `ctx.windows().size() == 1` through a normal update.
4. The primary is destroyed as the last window; `window_run` returns and
   `on_close` ran.

Output:

```text
ui multiwindow PASS
gtk multiwindow PASS extra_windows=1 toplevels=2->1 title=updated clicks=1 keys=1 frames=9
```

## Bounded v1 limitations (documented, not hidden)

- **Shared app tree/content.** Every window presents the live primary frame
  buffer; independent per-window app state/trees are not implemented. Extra
  windows with a different allocation present the primary snapshot scaled to
  fit.
- **Primary-only a11y and IME.** The P3.8 AT-SPI mirror and P3.5
  `GtkIMContext` are attached to the primary drawing area. Extra windows accept
  pointer/key events (including plain printable text) but have no per-window
  AT-SPI mirror or IME preedit/commit context.
- **Primary-only damage present.** Extra windows repaint the full shared snapshot
  on expose; the P3.9 damage-only path remains primary-only.
- **No per-window commands attribution.** A command synthesized by the shared
  dispatch path carries the shared app command id; pointer/key events do carry
  the originating `WindowId`.
- **Linux GTK3 only.** Windows/macOS simultaneous windows are not implemented.
- On GTK3/Wayland, a destroyed toplevel can linger unmapped in
  `gtk_window_list_toplevels` briefly; the test uses the mapped-toplevel count
  for the user-visible frame claim.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter multiwindow` | PASS |
| `ui-test --llvm --filter multiwindow` | PASS |
| `ui-test --tcc --no-build --filter windows` | PASS |
| `ui-test --llvm --no-build --filter windows` | PASS |
| `ui-test --llvm --filter windows --sanitize=address,undefined` | PASS |
| `ui-test --tcc --no-build --filter headless` | PASS |
| `ui-test --llvm --no-build --filter headless` | PASS |
| `ui-test --llvm --filter headless --sanitize=address,undefined` | PASS |
| `ui-test --tcc --no-build --filter native` | PASS |
| `ui-test --llvm --no-build --filter native` | PASS |
| `ui-test --tcc --no-build --filter ime` | PASS |
| `ui-test --llvm --no-build --filter ime` | PASS |
| `ui-test --tcc --filter a11y` | PASS (real AT-SPI) |
| `ui-test --tcc --filter debug` | PASS (real TCP probe) |
| `ui-test --tcc --no-build --filter '*'` | PASS |
| `ui-test --llvm --no-build --filter '*'` | PASS |
| `ui-test --llvm --filter gtk` | PASS |
| `ui-test --tcc --no-build --filter gtk` | PASS after P3.5 live-IME test correction |
| `ui-lint.sh` | PASS (0 findings) |
| `ui-api-index.sh --check` | PASS (486 declarations) |
| `ui-catalog.sh --check` | PASS |

### Live IME test correction

`gtk ime` now passes on both backends. GTK's Wayland multicontext can compose
a dead-key sequence and commit `á` without ever exposing a non-empty preedit
string. The live test now accepts that direct-commit path and only checks the
candidate cursor when a real preedit event was observed; the headless `ime`
suite still tests preedit application, commit/cancel and cursor placement
deterministically. This is a test-accuracy fix, not an IME plumbing change:
`GtkImeBridge` now counts real non-empty preedit-changed signals so a signal
that commits before the host drains is not silently under-counted.

## Files

- `lang/libs/ui/src/app.ch` — `UiCtx.window_title`
- `lang/libs/ui_native/src/gtk.ch` — extra GTK toplevel/drawing-area host,
  registry diff, event routing, close/title/size, timer lifetime
- `lang/tests/ui/src/gtk.ch` — real two-window test
- `lang/tests/ui/src/main.ch` — `multiwindow` filter
- `scripts/ui-test.sh` — `--filter multiwindow`
- `lang/docs/ui/API.md`, `lang/docs/ui/HOST.md` — contract/limitations
- `lang/docs/ui/evidence/P3.6a/` — this report and logs
