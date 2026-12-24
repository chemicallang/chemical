# P3.3 follow-up: Windows host multi-window, Imm32 IME, native shell

**State:** implemented and verified on Windows (Win32 host)
**Date:** 2026-12-24
**Worktree:** `C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-host`
**Base commit:** `d7209fc9b` (`ui(P3.3): Win32 native UI host and Windows compile enablement`)
**Scope:** Windows Win32 host only (`ui_native` + `lang/tests/ui_win32/`).
GTK/Linux paths are untouched; `ui/src/app.ch`, shaping/fonts files,
`vulkan_dyn.ch` and `STATUS.md` were not modified.

## What changed

- `lang/libs/ui_native/src/win32.ch` (uncommitted)
  - **Multi-window (P3.6a):** real extra top-level Win32 windows for every
    non-primary `WindowId` registered through `ctx.open_window`. Each
    `Win32ExtraWindow` owns a `window::NativeWindow`, its own `HeadlessState`
    (view tree, layout, display, ColorBuffer/DIB), `Win32Presenter`, damage
    state, edit slot and IME bridge. The subclassed WndProc intercepts
    `WM_DESTROY` (suppresses the shared window proc's extra `PostQuitMessage`
    for extra windows), `WM_CLOSE` (registry close + primary frame notify),
    paint/erase/char/IME/wheel/focus/DPI and `WM_COMMAND` per window.
    `win32_host_sync_windows` creates/updates/destroys native extras from the
    host registry; title/size/focus/close go through the same registry.
  - **Per-window edit binding:** `win32_host_bind_edit` plus
    `primary_edit_slot` / per-extra `edit_slot` swaps the active edit model
    when dispatching to a different window (same model as the GTK host).
  - **Menus command path:** `WM_COMMAND` (notification code 0) on primary or
    extra windows enqueues `EventKind.Command` into the same pending/drain
    path; non-zero notification codes are ignored.
  - **IME message path:** primary and extra WndProc route
    `WM_IME_STARTCOMPOSITION`, `WM_IME_COMPOSITION`, `WM_IME_ENDCOMPOSITION`
    and `WM_IME_CHAR` into the Imm32 bridge; `WM_CHAR` keeps the existing
    Unicode surrogate-pair text path.
  - Honest stats/getters for extras (`extra_count/id/title/mapped/size/
    renders/presents/pixel_hash/pixel/click/key`), primary pixel hash/pixels,
    and `win32_host_window_hwnd` for native shell owners.
- `lang/libs/ui_native/src/win32_ime.ch` (new, sourced `if windows`)
  - `Win32ImeBridge`: dynamically loads `imm32.dll` (`LoadLibraryA` +
    `GetProcAddress`, so a missing API reports typed unavailable), wraps
    `ImmGetContext`/`ImmReleaseContext`/`ImmSetCompositionWindow`/
    `ImmSetCandidateWindow`/`ImmNotifyIME`/`ImmGetCompositionStringW`.
    Applies preedit/commit/cancel to the shared `UiCtx` edit/composition model
    (edit range owned by the runtime), emits a `TextInput` notification for
    repaint, falls back to normal text input when no edit is active, and
    filters the Imm32 `WM_IME_CHAR` echo of a committed result so text is not
    inserted twice. Candidate/composition position uses the app's
    `ctx.ime_set_candidate` rect, scaled from logical to client pixels.
  - Test hooks: `win32_host_ime_compose/commit/cancel/set_candidate`,
    `win32_host_post_ime_start/end/composition/char`, and query getters
    (`engine/is_available/active/preedit/cursor/committed/preedits/filtered`).
- `lang/libs/ui_native/src/win32_shell.ch` (new, sourced `if windows`)
  - Mirrors the GTK native-shell public value types (`NativeMenuItem`,
    `NativeFileFilter`, `NativeDialogStatus`, `NativeMessageKind`,
    `NativeMessageButton`, `NativeNotification`) with Windows handles:
    - `Win32NativeMenu`: bounded 32-item `CreatePopupMenu`/`AppendMenuW` with
      disabled/separator items; `bind_host`; `show_at`/`show_at_rect` use
      `TrackPopupMenu` (blocking Win32 modal menu loop); `activate_index`
      validates enabled/separator and posts a real `WM_COMMAND` to the owner
      (mapped by the host subclass to `EventKind.Command`); `popdown`
      (`EndMenu`) and `close` (`DestroyMenu`). Win32 command ids are bounded
      to the 16-bit `WM_COMMAND` id range.
    - `Win32FileDialog`: bounded 8-filter validation and `open` state
      preparation; `run_modal` invokes real comdlg32 `GetOpenFileNameW` /
      `GetSaveFileNameW` with an `OPENFILENAMEW` filter/title/start path;
      `run_modal` is the only OS-dialog path because Win32 common dialogs are
      modal; returns Accepted/Cancelled/Failed, `take_path`,
      `CommDlgExtendedError` text, and exposes state/response helpers.
    - `Win32MessageDialog`: real Win32 modal owner-disabled dialog window
      (`STATIC` body + up to 3 `BUTTON`s, default button, nested message loop)
      with caller-defined non-zero action ids; `respond(action)` posts a real
      `WM_COMMAND` to the active dialog; `run_modal()` returns the selected
      action; `take_action`, validation, `close`.
    - `NativeNotification`: validation only; `show` returns typed
      `UiError.Unsupported` with an explicit message (no fake success).
- `lang/libs/ui_native/src/win32_presenter.ch`
  - `win32_host_caps()` now reports honestly:
    `multi_window:true, ime: win32_ime_available(), native_menus:true,
    notifications:false, a11y:false, clipboard_images:false, drop_files:false,
    partial_present:false, vsync:false`.
- `lang/libs/ui_native/chemical.mod`
  - Sources `win32_ime.ch` and `win32_shell.ch` only `if windows`; links
    `comdlg32` on Windows in addition to `gdi32`/`user32`/`kernel32`.
- `lang/tests/ui_win32/src/`
  - `multiwindow.ch` (new): real primary + extra window test with distinct
    content/pixel hashes/DIB sizes, extra click -> command with correct
    `ev.window`, title/size updates, extra close leaving primary alive, and
    primary close exiting cleanly.
  - `ime.ch` (new): `HostCaps.ime` + real `imm32.dll` bridge availability,
    click/focus -> `ctx.begin_edit`, start composition, synthetic preedit,
    candidate rect, real `WM_IME_COMPOSITION(GCS_COMPSTR)` cancel path,
    preedit/commit through the shared edit model (`hello`), real
    `WM_IME_ENDCOMPOSITION`, committed-echo `WM_IME_CHAR` filtering, and
    ordinary `WM_IME_CHAR` text append.
  - `shell.ch` (new): menu validation bounds (empty/33/empty-label/invalid/
    >16-bit command, >8 filters, zero-action/4-button message dialog),
    real `Win32NativeMenu` build/bind/disabled/separator/activate -> real
    `WM_COMMAND` -> host dispatch (`command=301`), real modal
    `Win32MessageDialog` with timer-driven `respond(402)` inside its nested
    loop, file-dialog validation/state transitions, and typed-unsupported
    notification checks.
  - `main.ch`: updated host caps check, calls the three new test suites, and
    uses `Renderer.Cpu` for the real-window tests (see TCC note below).

## HostCaps (honest)

| Capability | Value | Evidence / limitation |
|---|---|---|
| `partial_present` | false | GDI full-frame BitBlt present only |
| `vsync` | false | GDI BitBlt has no vsync |
| `multi_window` | true | `multiwindow` real two-window test passes |
| `ime` | `win32_ime_available()` (true on this Windows) | Imm32 dynamically loaded; synthetic composition/commit/echo-filter + real `WM_IME_*` message path tested. Real third-party IME candidate UI interaction was not automated. |
| `clipboard_images` | false | not implemented |
| `drop_files` | false | not implemented in host yet |
| `native_menus` | true | real Win32 popup menu + WM_COMMAND path tested; file/message dialogs implemented (message modal test passes; file dialog validation/state tested, live OS file dialog automation is not included) |
| `notifications` | false | `NativeNotification.show` returns typed `Unsupported` |
| `a11y` | false | UIA/MSAA not implemented |

## Verification (TCC incremental build)

Compiler shim: `%TEMP%\opencode\wtc_tcc\TCCCompiler.exe` with `libs` junction
to this worktree's `lang\libs`; resource dir passed explicitly; run from the
worktree root.

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc_tcc\TCCCompiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\tests\ui_win32\chemical.mod -o %TEMP%\opencode\ui_win32_tests_tcc.exe
```

Build exit 0; run of `ui_win32_tests_tcc.exe` exit 0:

```
ui_win32 headless PASS views=1
ui_win32 smoke-click PASS renders=3 presents=3 frames=3 clicks=1 commands=1 text=1 views=3 size=600x400 scale=1.00
ui_win32 smoke-close PASS renders=1 presents=1 close_seen=1 closed=1
ui_win32 multiwindow PASS extra_cmds=1 primary_cmds=0 updates=6
ui_win32 ime PASS focus=1 updates=11 len=6 committed=1 preedits>=2
ui_win32 shell PASS menus=win32-popup command=301 modal_action=402 file_state=ok notify=unsupported updates=1
ui_win32 ALL PASS
```

## Verification (LLVM `Compiler.exe`)

Using the temp LLVM compiler shim `%TEMP%\opencode\wtc\Compiler.exe` (with the
same worktree `libs` junction and explicit resource dir), from the worktree
root:

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc\Compiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\tests\ui_win32\chemical.mod -o %TEMP%\opencode\ui_win32_tests_llvm.exe
```

Result: build exit 0 (cold module build; `ui_native` object built after the
final source edits). Running `ui_win32_tests_llvm.exe`: exit 0:

```
ui_win32 headless PASS views=1
ui_win32 smoke-click PASS renders=3 presents=3 frames=3 clicks=1 commands=1 text=1 views=3 size=600x400 scale=1.00
ui_win32 smoke-close PASS renders=1 presents=1 close_seen=1 closed=1
ui_win32 multiwindow PASS extra_cmds=1 primary_cmds=0 updates=6
ui_win32 ime PASS focus=1 updates=11 len=6 committed=1 preedits>=2
ui_win32 shell PASS menus=win32-popup command=301 modal_action=402 file_state=ok notify=unsupported updates=1
ui_win32 ALL PASS
```

An immediate incremental rebuild (sources unchanged) exited 0 in 0.7 s and the
relinked binary produced the same all-PASS output.

### `ui_settings` example

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc\Compiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\examples\ui_settings\app\chemical.mod -o %TEMP%\opencode\ui_settings_llvm.exe
```

Build exit 0 (430.5 s cold under concurrent build load).

- Headless:
  `ui_settings_llvm.exe --ui-headless --ui-width=480 --ui-height=320`
  -> exit 0 in 2812 ms.
- Windowed with `CHEMICAL_UI_QUIT_AFTER_MS=2000`:
  `ui_settings_llvm.exe --ui-width=480 --ui-height=320`
  -> exit 0 in 3159 ms.

### `ui_chat` example

```
C:\Users\ACER\AppData\Local\Temp\opencode\wtc\Compiler.exe ^
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 ^
  lang\examples\ui_chat\app\chemical.mod -o %TEMP%\opencode\ui_chat_llvm.exe
```

Build exit 0 (426.5 s cold). Windowed with
`CHEMICAL_UI_QUIT_AFTER_MS=1800`:
`ui_chat_llvm.exe --ui-width=480 --ui-height=320`
-> exit 0 in 3120 ms.

### TCC GPU note

TCC incremental build of `lang/tests/ui_win32` and the full suite also exit 0
(see above), with real-window tests using `Renderer.Cpu`. TCC-built example
apps still fail at startup in `ui_gpu::resolve` with
`RUNTIME ERROR: caught exception e06d7363` (observed with TCC-built
`ui_settings` `--ui-headless`, exit 255). LLVM-built examples run the default
renderer path successfully, so this is isolated to the TCC-built program /
merged Windows Vulkan loader runtime path; the Windows Vulkan loader in main
was preserved untouched and is not reverted.

## Known limitations / not claimed

- IME: composition/commit/cancel flows use the shared `UiCtx` edit model and
  real Imm32 APIs, but automated tests inject composition strings through the
  public bridge test hooks and exercise `WM_IME_START/COMPOSITION/END/CHAR`
  message routing on a real Win32 window; they do not drive a live third-party
  IME (e.g., Japanese/Chinese input method) UI. `WM_IME_SETCONTEXT` is left to
  `DefWindowProcW`.
- Menus: `Win32NativeMenu.show_at`/`show_at_rect` call `TrackPopupMenu`, which
  is a blocking modal menu loop on Win32 (unlike GTK's popup); the automated
  test covers real `HMENU` build, enable/separator validation, and command
  activation via real `WM_COMMAND`, not an interactive screen click on the
  popup.
- File dialogs: Win32 common dialogs are modal; `open()` prepares validated
  state and `run_modal()` shows the real `comdlg32` dialog. Automated coverage
  verifies validation, state/response transitions and typed failure paths; a
  live OS file-dialog automation attempt in the TCC test build exited with a
  TCC runtime exception (`0x80010108`), so it is not part of the passing suite.
  Interactive/manual OS dialog acceptance remains to be verified.
- Notifications remain typed `Unsupported` on Windows (no Shell_NotifyIcon /
  toast implementation).
- Accessibility (`a11y`) remains `false`; no UIA/MSAA implementation was added.
- Multi-window IME has a per-extra bridge and subclass wiring, but the
  automated IME test exercises the primary window only.
- TCC-built example apps still crash at startup in `ui_gpu::resolve` with
  `RUNTIME ERROR: caught exception e06d7363` once the merged Windows Vulkan
  loader is compiled (e.g., TCC-built `ui_settings_tcc.exe --ui-headless`
  exited 255). The Windows Vulkan loader in main was not changed/reverted;
  `ui_win32` real-window tests use `Renderer.Cpu` to isolate the host from this
  toolchain/runtime issue.
- Existing `HostCaps` not-yet-implemented fields remain honestly false.
