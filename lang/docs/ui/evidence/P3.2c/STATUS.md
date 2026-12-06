# P3.2c status

**State:** done
**Date:** 2026-12-04
**Packet:** P3.2c — Native GTK interaction dispatch (host packet; extends P3.2a)

- Shared headless per-event dispatch extracted and used by both headless and GTK.
- GTK pointer press/move/release drives hit-test, hover, focus, Click/DoubleClick
  and target `CommandId`; app `update` still receives every raw event.
- GTK keyboard drives Tab/Shift-Tab, arrows/Home/End/PageUp/PageDown, Escape,
  Space/Enter and scroll ownership through the headless helpers.
- Real GTK test: `ui_kit::button` command 101 fires from a direct click.
- Real GTK test: Tab moves focus and Space/Enter fire command 202.
- Real GTK test: focused text input receives `A`.
- `HostCaps.ime`, `HostCaps.multi_window`, `HostCaps.a11y` remain false.
- GDK key simulation was unavailable on the available Wayland display; the test
  reports `gdk=fallback` and does not claim GDK delivery.
- TCC/LLVM GTK, focused headless/input/inputs/forms suites, full TCC/LLVM,
  full LLVM ASAN/UBSAN, lint, API index, catalog and verify all pass.
