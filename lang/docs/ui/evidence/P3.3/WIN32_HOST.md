# P3.3 Windows Win32 native host — implemented and verified on Windows

> **Update (2026-12-24):** Multi-window, Imm32 IME, and Win32 native
> menus/dialogs have since been implemented and verified on top of this
> first-pass host. See `WIN32_HOST_IME_SHELL.md` in this directory; the
> `HostCaps` and "Known limitations" statements below describe the first P3.3
> pass and are superseded by that report.

## What landed

- `lang/libs/ui_native/src/win32.ch`: Win32 host (`ui_native::run_win32` /
  `run_win32_selected`) on the shared UI pipeline (HeadlessState, ViewBuilder,
  reconcile, layout, display, Rasterizer, shared hit-test/focus/command path).
  - Real top-level window from the shared `window` library; WndProc subclass
    only adds WM_PAINT/WM_ERASEBKGND, Unicode WM_CHAR text input (incl.
    surrogate pairs), wheel/horizontal-wheel mapping, focus, and WM_DPICHANGED.
  - GDI presentation through a top-down 32bpp DIB section (BitBlt), full frame
    convert from the shared `ColorBuffer` (BGRA).
  - 16 ms host timer for the frame clock/animation ticks; pointer/key/wheel
    events mapped to `UiEvent` and dispatched through `headless_dispatch_event`;
    cursor hit-test + `window` cursor application; clipboard helpers; close
    semantics (`WM_CLOSE`/`on_close` callback, `ctx.quit`, `max_frames`); DPI
    scale from the window and WM_DPICHANGED rescale.
  - `Win32TestPlan` (deterministic quit/click/key/char/resize/close) and
    `CHEMICAL_UI_QUIT_AFTER_MS` env auto-quit for smoke runs.
  - Honest `HostCaps`: `partial_present:false, vsync:false, multi_window:false,
    ime:false, clipboard_images:false, drop_files:false, native_menus:false,
    notifications:false, a11y:false`.
- `lang/libs/ui_native/src/win32_presenter.ch`: `Win32Presenter` implementing the
  Host/Presenter contract with a DIB section + memory DC (create/resize/close,
  acquire/present/present_to/blit_to, damage tracking, cursor/ime/request_frame).
- `lang/libs/ui_native/chemical.mod`: per-platform source selection
  (`gtk/presenter/gtk_wsi/ime_bridge/native_shell` only `if !windows`;
  `win32/win32_presenter` only `if windows`), `gdi32`/`user32`/`kernel32` links
  on Windows.
- `lang/libs/ui_host/src/host.ch`: platform-selected `run_with` (module-level
  `if(def.windows)` so generic instantiation picks Win32 on Windows, GTK
  otherwise; headless remains shared).
- `lang/libs/ui_host/src/platform_stubs.ch`: `windows_host_support()` is
  `Supported` on Windows, `PlatformNotSupported` elsewhere.
- `lang/libs/ui_debug/src/debug.ch`: Windows builds use cstd/std
  `CreateThread`/`WaitForSingleObject`/`CloseHandle` via portable helpers;
  debug `start()` remains a typed `Unsupported` on Windows (wrapped in a
  comptime else so POSIX-only code is not lowered); strict-switch default cases
  added to `real_path`/`write_private_file` without changing POSIX behavior.
- Minimal Windows link/runtime guards in UI libraries (other agents own these
  areas; strictly required for Windows link/run):
  - `lang/libs/ui/src/shaping_ext.ch`: HarfBuzz/FriBidi dlopen bridge returns
    unavailable on Windows (builtin shaper remains; no unresolved dlopen/dlsym).
  - `lang/libs/ui_gpu/src/vulkan_dyn.ch`: `open_vulkan_loader` returns typed
    `UnsupportedPlatform` on Windows (no unresolved dlopen/dlsym).
  - `lang/libs/ui/src/app.ch`: `headless_font_set_into` Windows fallback loads
    `C:\Windows\Fonts\segoeui.ttf` (then arial/consola) when POSIX font paths
    are absent; headless and native Windows both need this to start.
- `lang/tests/ui_win32/`: standalone test module (chemical.mod + src/main.ch):
  event/VK mapping, host contract/caps, presenter contract tests (headless DIB),
  headless path, real-window smoke (click -> Release/Click/Command dispatch +
  WM_CHAR TextInput + clean quit; second real-window smoke exercises WM_CLOSE).

## Environment note (compiler shim)

The rebuilt `D:\Programming\Chemical\chemical\cmake-build-debug\Compiler.exe`
is a DEBUG build whose library import resolver prefers
`<exe_dir>/libs/<name>` and otherwise falls back to its hardcoded
`PROJECT_SOURCE_DIR/lang/libs` (the coordinator main tree). To compile this
worktree without touching the main tree, a temp copy of the compiler was placed
at `%TEMP%\opencode\wtc\Compiler.exe` with a directory junction `libs` ->
`<worktree>\lang\libs`, and clang's resource dir passed explicitly.

## Commands and observed results

All commands run from the worktree root
`C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-host`.

### Test module (LLVM Compiler.exe)

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc\Compiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\tests\ui_win32\chemical.mod -o %TEMP%\opencode\ui_win32_tests.exe
```
Result: exit 0 (279 s, cold module cache). Running `ui_win32_tests.exe`:

```
ui_win32 headless PASS views=1
ui_win32 smoke-click PASS renders=3 presents=3 frames=3 clicks=1 commands=1 text=1 views=3 size=600x400 scale=1.00
ui_win32 smoke-close PASS renders=1 presents=1 close_seen=1 closed=1
ui_win32 ALL PASS
```
Exit code 0. (The same test also built and passed with TCCCompiler.exe:
`ui_win32 headless PASS ... ALL PASS`, exit 0. Host machine DPI is 250%, hence
the 600x400 physical client for logical 240x160 at app scale 1.0.)

### ui_settings example (real window + headless)

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc\Compiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\examples\ui_settings\app\chemical.mod -o %TEMP%\opencode\ui_settings_win32.exe
```
Result: exit 0 (287 s).

Windowed timed run:
```
$env:CHEMICAL_UI_QUIT_AFTER_MS='2000'
ui_settings_win32.exe --ui-width=480 --ui-height=320
EXIT=0 ELAPSED_MS=2187
```
Headless run:
```
ui_settings_win32.exe --ui-headless --ui-width=480 --ui-height=320
HEADLESS_EXIT=0 ELAPSED_MS=204
```

### ui_chat example (second example)

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc\Compiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\examples\ui_chat\app\chemical.mod -o %TEMP%\opencode\ui_chat_win32.exe
```
Result: exit 0 (199 s). Windowed timed run:
```
$env:CHEMICAL_UI_QUIT_AFTER_MS='1800'
ui_chat_win32.exe --ui-width=480 --ui-height=320
CHAT_EXIT=0 ELAPSED_MS=1993
```

## Known limitations / not claimed

- Multi-window registry is not implemented; only the primary real window is
  hosted. `HostCaps.multi_window` is honestly `false`.
- IME composition is not implemented; `HostCaps.ime` is `false` (Unicode
  WM_CHAR text input works).
- Native menus/dialogs/notifications/auth accessibility are not implemented on
  Windows and reported false.
- `HostCaps.vsync` is false (GDI BitBlt has no vsync).
- Debug server is typed `Unsupported` at runtime on Windows; it compiles/links.
- Clipboard uses the existing `window` backend CF_TEXT API (ASCII/ANSI text;
  Unicode clipboard not verified).
- `on_close` return value (`CloseAction.Veto`) is ignored, matching the
  existing GTK host behavior.
- Dynamic per-monitor DPI rescale is wired via WM_DPICHANGED but not exercised
  by an automated test in this run.
- Existing shared `lang/tests/ui/src/host.ch` asserts the old
  `PlatformNotSupported` stub; left untouched per scope (Windows host test is
  the standalone `lang/tests/ui_win32/` module).
