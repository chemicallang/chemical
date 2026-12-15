# P3.9b — GTK full-frame present correctness

**State:** done · **Date:** 2026-12-16 · **Base:** `9a84c709c` ·\n**Commit:** `553ad998d` · **Tag:** `ui-P3.9b`.

## Symptom

Live example apps showed a dark blank client area. After a forced full frame the
UI appeared, but moving the pointer blanked it again, leaving only small damaged
regions (and, when the accessibility mirror was above the frame, a few mirrored
widgets). The debug server's captured `ColorBuffer` was correct throughout, so
this was a GTK presentation bug, not a renderer/layout bug.

## Root cause

`host_queue_draw` invalidates the whole `GtkDrawingArea`. GTK3/Wayland then calls
the draw callback with a full Cairo target (or a cleared backing surface), while
the host only converted and painted the current `present_damage` rectangles.
Everything outside those rectangles was never written into the presented frame,
so pointer motion that produced a small hover damage rect blanked the rest of
the window. The accessibility mirror was above the drawing area at the time, so
its widgets were visible through the blank pixels and made the failure look like
an overlay bug.

## Fix

- `host_present` always converts the complete `ColorBuffer` to BGRA and paints
  the complete Cairo target, with `cairo_reset_clip`; damage is still tracked for
  stats/raster, but is not used to leave unwritten pixels in the window buffer.
- `host_extra_present` uses the same full-frame rule.
- The accessibility mirror is stacked **below** the live drawing area, so ATK
  widgets stay mapped/focusable but cannot visually cover the frame.
- The window is focused/presented at startup and focus triggers a full present.
- `HostCaps.partial_present` is now `false` for GTK3 (`GtkHost` and
  `GtkPresenter`). No GTK partial-present claim remains.
- GTK tests now require a full 300×180 / 320×240 paint after text input and
  click-driven invalidation, and the presenter contract expects full frames.
  The existing damage raster path and cache remain unchanged.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter gtk` | PASS; `native-text full=21 painted=216000`, `present-equivalence natural_full=17 forced_full=17 natural_px=307200 forced_px=307200` | `logs/gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `logs/gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (7/7 mirrored, focus/action/extra) | `logs/a11y-tcc.log` |
| `scripts/ui-test.sh --tcc --filter contract` | PASS | `logs/contract-tcc.log` |
| `scripts/ui-test.sh --llvm --filter contract` | PASS | `logs/contract-llvm.log` |
| `scripts/ui-test.sh --tcc --filter multiwindow` | PASS (extra window, distinct hashes, IME) | `logs/multiwindow-tcc.log` |
| `settings`, `dashboard`, `chat`, `media`, `kit` filters | PASS | `logs/<name>-tcc.log` |

Live verification: a fixed Settings run was raised on the real Wayland desktop
with the UI visible; pointer hover over the sidebar/button left the full UI
painted. The fix is also applied to the other three examples. The final four
TCC `release_fast` example binaries were built from this worktree and launched
visibly (`/tmp/opencode/ui_launch/final/`).

One initial LLVM `--filter gtk` run flaked in the IME text case (`text=''`),
then a clean rerun passed all GTK cases. The failure and rerun are both kept in
`logs/gtk-llvm-first-flake.log` and `logs/gtk-llvm.log`; it is not presented as
a deterministic pass and should be treated as a separate intermittent.

## Limits / tradeoff

- GTK partial **present** is disabled because the backend does not guarantee a
  preserved back buffer for full-widget invalidation. The damage **raster** path
  (tile replay and scroll blit) remains active.
- This is correctness-first; a future partial presenter needs an explicit
  preserved back buffer or exact partial invalidation before restoring the
  `HostCaps.partial_present = true` claim.
- No budgets were lowered and no test was deleted. Tests were strengthened to
  require full pixel coverage instead of the previous partial-present
  assumption.
