# P3.4 macOS Cocoa host — BLOCKED

**Date:** 2026-12-01 · **Branch:** `feature/ui-v1`
**State:** blocked on macOS SDK/Objective-C/runner; no macOS backend exists.

## Existing code

- `lang/libs/window` has `posix/linux.ch` and `win/win.ch`; there is **no**
  `cocoa`, `mac`, or `darwin` backend.
- `ui_native/src` has only GTK and the contract presenter; no NSWindow/NSView
  host.
- `ui_host` has typed `PlatformNotSupported` stubs for macOS, not a fake host.

## Probe output

```text
$ command -v xcrun
MISSING
$ command -v sw_vers
MISSING
$ clang --target=x86_64-apple-darwin -fsyntax-only -x objective-c /tmp/p34_cocoa_probe.m
/tmp/p34_cocoa_probe.m:1:9: fatal error: 'Cocoa/Cocoa.h' file not found
1 error generated.
$ command -v objc
MISSING
```

## Missing prerequisites

- macOS SDK: `Cocoa/Cocoa.h`, Foundation, AppKit, CoreGraphics/CGImage,
  Metal/CAMetalLayer headers/frameworks.
- Objective-C/Objective-C++ compiler and a macOS runner; `clang` on Linux cannot
  link Cocoa.
- A `window` macOS backend (`lang/libs/window/cocoa/cocoa.ch` or equivalent)
  and `ui_native/src/cocoa.ch` implementing NSWindow/NSView, CGImage/layer
  present, NSEvent input, DPI, focus, clipboard, close.
- `ui_host` platform dispatch and a macOS presenter with `HostCaps`.
- `.m`/`.mm` C shim support and AppKit main-thread lifecycle verification.

## What CI can validate later

- macOS runner builds `window` Cocoa and a Cocoa `ui_native` host.
- Present a known frame, resize/DPI, input, focus, close-veto, clipboard.
- Record screenshot and HostCaps; no claim from Linux.

## Wayland-native relation

P3.2b native Wayland is also blocked here: `pkg-config --exists wayland-client`
and `/usr/include/wayland-client.h` are absent. GTK3/Wayland remains the
accepted fallback.
