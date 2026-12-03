# P3.2b — per-window GTK / native Wayland refactor — BLOCKED

**Date:** 2026-12-01 · **Branch:** `feature/ui-v1`

## Why simultaneous GTK windows are not safe with the current host

1. `lang/libs/window/posix/linux.ch` has one process-global loop:
   - `window_run()` sets `g_in_main_loop=1`, calls `gtk_main()`, then clears it.
   - `linux_on_destroy()` calls `gtk_main_quit()` on **any** window destroy while
     that loop is active. Closing one of two windows would stop the shared loop
     for the other window.
   - `g_quit_by_destroy` is a single global flag; the backend itself documents
     that it reflects “a window was destroyed during the last run”, not which
     window.
2. `lang/libs/ui_native/src/gtk.ch` still has one `g_gtk_host`, one
   `GtkDrawingArea`, one cairo presenter and one `run_gtk` host stack. There is
   no bounded heap registry, per-widget slot pointer, or per-window `UiCtx`.
3. `UiCtx.open_window/close_window/focus_window` only mutate the headless
   registry. There is no host callback/manager pointer by which core can ask
   GTK to create/destroy a window while the shared loop is running.
4. `window::Window` exposes no per-window run/session API; manual
   `gtk_main`/`gtk_main_quit` would require replacing the window, input, focus,
   IME, clipboard and DPI bindings in `ui_native`, not just a small adapter.

## What is green instead

- Headless `WindowId`/`WindowSpec`/`UiCtx` registry: open/focus/close,
  per-window size/title, stale/forged ids, generation avoidance, 16-window
  limit, DPI presenter resize.
- One-window GTK and two **sequential** GTK windows (P3.2a).
- No two-window screenshot or simultaneous GTK claim is made.

## Required next step

Introduce a bounded heap `GtkWindowHost` registry (max 16), per-widget user-data
slot pointers, a manager-owned shared font/theme/atlas/image cache, and either:
- a `window` multi-session API where destroying one window does not quit the
  shared loop, or
- manual `gtk_main`/`gtk_main_quit` + per-window window/input/IME creation in
  `ui_native` (not reusing `window_run`).
The manager must route `UiCtx.open_window/close_window/focus_window` through
host callbacks, with last-close quitting the loop.

## Evidence

- `evidence/P3.6a/REPORT.md` — headless registry green; GTK simultaneous blocked.
- `ui-test --filter windows` — PASS (headless).
- `ui-test --filter gtk` — PASS (one window).
