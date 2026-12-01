# P3.2a — Linux GTK3 host hardening

**State:** P3.2a done; P3.2b blocked · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P3.1 `7ca5204e8`

## Host backend / environment

- Backend: **Wayland via GTK3** (`WAYLAND_DISPLAY=wayland-0`, `DISPLAY=:0`).
- Native GTK scale: **2.0**; monitors: **1**.
- `HostInfo.backend` is `"wayland"` (X11 is detected when only `DISPLAY` is
  present; otherwise `"unknown"`).
- `HostCaps` for GTK: `partial_present=false`, `vsync=true`, multi-window/IME/
  clipboard-images/file-drop/menus/notifications/a11y false. These are typed
  fallbacks, not faked.

## GTK hardening

- `GtkHost` owns per-window state; `g_gtk_host` is cleared on exit. Two
  sequential `run_with` windows pass without global-state leakage.
- DPI/scale: host scale is taken from `Window.scale_factor`; physical buffer and
  logical viewport are separated (`host_reset` divides allocated physical size by
  scale), and the root display transform scales logical content to physical
  pixels. The 2× screenshot now fills the physical surface.
- Focus: `Window.on_focus` updates `GtkHost.focused`, marks dirty and queues a
  draw; `FrameInfo.focused` is propagated.
- Cursor: `Cursor` maps to `window::CURSOR_*`; mapping test covers Hand/IBeam.
  `gtk_host_set_cursor` applies it through the existing `window` GTK binding.
- Clipboard: `gtk_host_clipboard_set/get` use `window` GTK clipboard bindings.
  The local session has no usable clipboard manager (`gtk clipboard BLOCKED
  manager returned different text`), so the round-trip is **BLOCKED**, not
  failed or faked.
- Dirty/damage/present: host tracks `dirty`, render count, present count and a
  full-frame damage rect; events/resize/animation ticks mark dirty. `host_render`
  skips rerendering when clean. No 1 ms pump; animation uses the existing 16 ms
  active-only tick.
- No GTK widgets are touched by the presenter/render path; GTK stays in the
  draw/signal adapter.

## Screenshots

| file | sha256 |
|---|---|
| `/tmp/ui_gtk_before.png` | `98afb56ed4a7c259517c0dc5c5c3c5fb4fab158ff5ece04567732e74ba445228` |
| `/tmp/ui_gtk_after_click.png` | `dbd51b42d1bd38c69da99c4cb7cf2a4d6d0f41b586ec1cd045abfc9de3326204` |
| `/tmp/ui_gtk_after_resize.png` | `f2f8eef10965b4dea825b5c9fbfb7501a331b78817aefd0383190b485db7b841` |

Review: 640×480 before/click images show the DPI-scaled red/blue toggle button,
secondary tile and real glyph text; click changes red→blue; resize produces a
420×300 frame. The logical scene is scaled to physical pixels, not left in a
top-left 1× island. Text at the resized bottom edge is intentionally clipped by
the small test viewport.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter host` | PASS |
| `ui-test --llvm --filter host` | PASS |
| `ui-test --llvm --filter host --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter gtk` | PASS (incl. two sequential windows) |
| `ui-test --llvm --filter gtk` | PASS |
| `ui-test --llvm --filter gtk --sanitize=address,undefined` | **BLOCKED** — GTK/fontconfig process-global leaks; no app memory error |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |
| `ui-api-index.sh --check` | PASS, 469 declarations |
| `ui-lint` | PASS, 0 findings |

Measured GTK startup: **182–228 µs**, PSS **~76 MB**, 3 frames in the smoke run.

## Blockers

1. **P3.2b native Wayland is BLOCKED**: `pkg-config --exists wayland-client`
   fails and `/usr/include/wayland-client.h` is absent; no `wl_shm`/xdg-shell
   headers or libs are available. GTK3/Wayland remains the accepted fallback;
   no native host was faked.
2. **Xvfb is absent** (`command -v Xvfb` fails). Real-window tests ran under
   `DISPLAY=:0` / Wayland.
3. **GTK clipboard round-trip is BLOCKED** by the local clipboard manager
   returning different text. The binding path is exercised, but no value
   assertion is claimed.
4. **GTK ASAN LeakSanitizer is blocked by GTK/Pango/fontconfig process-global
   allocations** (273,320 bytes / 6,412 allocations). Full LLVM ASAN and host
   ASAN are clean; no app-side leak was observed.
5. GTK drag/drop and IME mapping remain P3.2b/P3.5; the contract queue/payloads
   exist but are not wired into GDK events here.
