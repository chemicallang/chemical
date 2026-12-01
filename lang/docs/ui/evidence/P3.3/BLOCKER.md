# P3.3 Windows Win32 host — BLOCKED

**Date:** 2026-12-01 · **Branch:** `feature/ui-v1`
**State:** blocked on Windows SDK/runner, not implemented here.

## Existing code

- `lang/libs/window/win/win.ch` exists (1,410 lines) and is selected by
  `source "win" if windows`; it declares Win32 APIs directly and cannot be
  linked or executed on this Linux host.
- No `ui_native` Win32 host exists; `ui_native/src` contains only GTK and the
  contract presenter.
- `ui_host` has a typed `PlatformNotSupported` stub for Windows
  (`windows_host_support()` / `windows_host_unavailable()`), not a fake host.

## Probe output

```text
$ command -v x86_64-w64-mingw32-gcc
MISSING
$ command -v clang-cl
/usr/bin/clang-cl
$ clang-cl /nologo /c /tmp/p33_windows_probe.c /Fo/tmp/p33_windows_probe.obj
/tmp/p33_windows_probe.c(1,10): fatal error: 'windows.h' file not found
1 error generated.
$ clang --target=x86_64-pc-windows-msvc -fsyntax-only /tmp/p33_windows_probe.c
/tmp/p33_windows_probe.c:1:10: fatal error: 'windows.h' file not found
1 error generated.
$ command -v wine
MISSING
$ command -v wine64
MISSING
```

`TCCCompiler --check --target x86_64-pc-windows-msvc` exits 0, but this is a
front-end check only; no Windows headers, import libraries, linker, or runner
exists, so it is not evidence of a working Win32 host.

## Missing prerequisites

- Windows SDK headers: `windows.h`, `windowsx.h`, `shellapi.h`, `dwmapi.h`.
- MinGW-w64 or MSVC import libraries (`user32`, `gdi32`, `shell32`, `dwmapi`,
  `imm32`, `ole32`).
- Windows runner or Wine (`wine`/`wine64` absent).
- Win32 host implementation: `lang/libs/ui_native/src/win32.ch` (HWND +
  `CreateDIBSection`, `WM_PAINT`, `WM_INPUT`/pointer, DPI, IME, clipboard,
  close); `ui_host` platform dispatch.
- The existing `window/win/win.ch` can supply window/input bindings but has not
  been built or tested here.

## What CI can validate later

- Compile `window` with Windows source selection.
- Build/link a Win32 `ui_native` host and run a Wine smoke if Wine is installed.
- Present a known frame, resize/DPI, pointer/key, close-veto, clipboard.
- Do not mark this packet done until a Windows runner (or Wine) produces a
  screenshot and HostCaps.
