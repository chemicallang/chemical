# P3.3-gaps — Windows host capability gaps (notifications, clipboard, partial present/vsync, MSAA)

**Date:** 2026-12-24
**Worktree:** `C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-host2` (branch `ui/windows-host-gaps`, based on `764aaf6b7`; uncommitted)
**Scope:** `ui_native` Win32 files, `window` Win32 clipboard, `lang/tests/ui_win32/**`, this evidence directory. No edits to `ui_debug`, `ui/src` text/shaper, `ui_gpu`, `net`, or docs owned by other agents.

## Files changed

| File | Change |
|---|---|
| `lang/libs/ui_native/src/win32_shell.ch` | Real `NativeNotification`: `Shell_NotifyIconW` tray icon (`NIM_ADD`/`NIM_MODIFY` with `NIF_INFO` balloon)/`NIM_DELETE` cleanup, `NOTIFYICONDATAW` x64 layout (sizeof 976), bounded UTF-16 title/body validation (63/255 units, invalid UTF-8 / embedded NUL / oversize rejected with typed `InvalidArgument`), hidden owner window when no live host HWND (destroyed on close), live-host HWND ownership when running, per-notification uid/tray state/refcount, availability probe (`NIM_ADD` hidden icon + delete). If the shell rejects the icon, `show` returns typed `Unsupported`/`Platform` (never fake success). |
| `lang/libs/window/win/win.ch` | Replaced `CF_TEXT`-only clipboard with real `CF_UNICODETEXT` (`OpenClipboard` retry, `GlobalAlloc`/`Lock`/`Unlock`/`Free`, `EmptyClipboard`, `SetClipboardData`/`GetClipboardData`), UTF-8↔UTF-16 via `MultiByteToWideChar`/`WideCharToMultiByte`, NUL-terminated buffers, 1 MiB UTF-8 / 512K UTF-16 bounds, empty string supported, embedded NUL/invalid UTF-8/oversize rejected before touching clipboard. ASCII text is also published as `CF_TEXT`; `get` falls back to `CF_TEXT` when needed. |
| `lang/libs/ui_native/src/win32_presenter.ch` | Real damage-rect partial present: first frame / resize / reallocation / empty damage / >64 damage / single full-frame damage are full presents; otherwise damage rects are clipped, merged (overlap-safe), converted into the persistent DIB only within damage, and `BitBlt`ed from matching source offsets; shared DIB stays pixel-identical to a full conversion. Accurate counters (`converted_pixels`, `painted_pixels`, `partial_presents`, `full_presents`, `damage_count`, `damage_bounds`, `damage_dropped`). Dynamic `dwmapi.dll!DwmFlush` probe/call for vsync pacing on real window/paint-DC presents; honest `win32_vsync_available()`/`win32_vsync_flush()`. Test readback helpers (`dib_pixel`, `dib_hash`, `vsync_wait_count`, `last_vsync_flush_ok`). `win32_host_caps()` reports `partial_present:true`, `vsync: win32_vsync_available()`, `notifications: win32_notifications_available()`, `a11y: win32_a11y_available()`, `clipboard_images:false`. |
| `lang/libs/ui_native/src/win32_a11y.ch` (new) | Real cross-process MSAA COM provider: `IAccessible`/`IDispatch`/`IUnknown` vtable (28 entries), object pool per HWND, `WM_GETOBJECT(OBJID_CLIENT)` → `oleacc!LresultFromObject`, STA COM init (`ole32!CoInitializeEx`), `SysAllocStringLen` BSTR output. Root = `ROLE_SYSTEM_CLIENT` named from window options title; children = live `SemanticsTree` nodes (simple MSAA child IDs 1..N) with roles, names, descriptions, values, checked/disabled/focused/offscreen states, bounds in screen pixels (scaled + `ClientToScreen`), hit test, navigate, focus via semantic tree/UI focus update, `accSelect(TAKEFOCUS)`, default action ("Press"/"Toggle"/"Focus"), `accDoDefaultAction` dispatching press/release through the normal host dispatch/ctx pipeline so app commands/repaint run. `put_accName/Value`, IDispatch `Invoke/GetIDsOfNames`, help topics return honest `E_NOTIMPL`/`DISP_E_*`. |
| `lang/libs/ui_native/src/win32.ch` | Intercepts `WM_GETOBJECT` (primary + extra windows) before the shared window proc; calls `win32_a11y_init()` at host start; host render uses real `force_full_present`/`force_full` instead of hard-coded full damage (preserves full on reset/DPI/debug overlays); exposes presenter split/vsync counters in `Win32HostStats`. |
| `lang/libs/ui_native/chemical.mod` | Sources `src/win32_a11y.ch` when `windows`; adds `import core` (for `Zeroable` impl in the new file). |
| `lang/tests/ui_win32/src/clipboard.ch` (new) | Real clipboard roundtrip tests: Unicode/emoji/combining, empty string, ASCII, multiline, invalid UTF-8 (two forms), embedded NUL, oversize (>1 MiB) all rejected without clobbering guard value, 64 KiB large roundtrip, restores prior clipboard. |
| `lang/tests/ui_win32/src/main.ch` | Updated honest cap checks; extended presenter suite (first-frame full, partial 3x2 exact counters/bounds/hash, overlapping damage merge, clipped edge, empty damage full fallback, >64 rects full fallback + dropped count, full-frame damage full, resize full, DIB pixel-for-pixel match vs full-conversion reference); smoke asserts vsync waits/split counters; dispatches `--a11y-fixture`; prints cap summary. |
| `lang/tests/ui_win32/src/shell.ch` | Updated notifications tests: validation (empty title/body, 64-unit title, 256-unit body, >64 icon, embedded NUL), real Unicode show/close with refcounts, re-show replacement, concurrent notifications, error-icon variant, standalone hidden-owner path, shell-available vs typed-unsupported branches; modal response timer shortened to 20 ms to avoid reentrant outer test timer race. |
| `lang/tests/ui_win32/src/a11y_fixture.ch` (new) | Real Win32 fixture app (`--a11y-fixture`) with heading, primary command button (777), disabled button, checked checkbox, text entry with value/description, status text changing on command dispatch; prints `A11Y_FIXTURE_CLICKED 1` and checks clean close. |
| `lang/tests/ui_win32/a11y_probe.ps1` (new) | External PowerShell 5.1 + .NET `Accessibility`/`UIAutomationClient` probe: launches fixture, finds real `chem_window` by PID, calls `AccessibleObjectFromWindow(OBJID_CLIENT, IID_IAccessible)`, verifies root name/role/children, child roles/states/names/values/descriptions/actions/bounds, `accSelect(TAKEFOCUS)`+`accFocus`+focused state, `accNavigate`, `accHitTest`, `accDoDefaultAction` → real app update (button name/status child change), clean `WM_CLOSE` + stdout `A11Y_FIXTURE_CLICKED 1`, and reports UIAutomationClient `FromHandle` result honestly. |

## Honest HostCaps

| Capability | Value | Evidence / limit |
|---|---|---|
| `partial_present` | **true** | Real damage-rect convert + per-rect `BitBlt`; unit tests verify partial DIB pixel-identical to full conversion; live smoke shows partial=1, full=2, pixel counters. |
| `vsync` | `win32_vsync_available()` (**true here**) | `dwmapi.dll!DwmFlush` dynamically loaded, probed with real call returning S_OK; called only on real window/paint-DC presents; smoke `vsync_waits=3`. Reports false if dwmapi/DwmFlush missing/fails. |
| `multi_window` | true | Existing multiwindow suite passes unchanged. |
| `ime` | `win32_ime_available()` (true) | Existing IME suite passes unchanged. |
| `clipboard_images` | **false** | No public host API exposes clipboard images; CF_UNICODETEXT/CF_TEXT only. Not claimed. |
| `drop_files` | false | Unchanged/not implemented in host. |
| `native_menus` | true | Existing real popup/message dialog/file validation suite passes. |
| `notifications` | `win32_notifications_available()` (**true here**) | Real Shell_NotifyIconW tray icon + NIF_INFO balloon; probe adds/deletes hidden icon; shell tests exercise add/modify/delete, refcounts, hidden owner and host HWND paths. This is tray-balloon (not WinRT Toast XML). |
| `a11y` | `win32_a11y_available()` (**true here**) | Real MSAA `IAccessible` via `WM_GETOBJECT`+`LresultFromObject`; external cross-process PowerShell MSAA probe passes all checks. |

## Commands / results

Compiler shim: LLVM `%TEMP%\opencode\wtc-host2\Compiler.exe` (copied from `chemical\cmake-build-debug\Compiler.exe`) and TCC `%TEMP%\opencode\wtc-host2-tcc\TCCCompiler.exe`, each with a `libs` junction to this worktree's `lang\libs`; resource dir `D:\Programming\Chemical\chemical\out\host\lib\clang\22`; run from worktree root.

```
<shim>\Compiler.exe --res D:\Programming\Chemical\chemical\out\host\lib\clang\22 lang\tests\ui_win32\chemical.mod -o ui_win32_host2_llvm.exe
<shim>\TCCCompiler.exe --res ... lang\tests\ui_win32\chemical.mod -o ui_win32_host2_tcc.exe
ui_win32_host2_llvm.exe   -> exit 0 (logs/ui_win32-llvm.log)
ui_win32_host2_tcc.exe    -> exit 0 (logs/ui_win32-tcc.log)
powershell -File lang\tests\ui_win32\a11y_probe.ps1 -Exe ...llvm.exe -> exit 0 (logs/a11y-probe-llvm.log)
powershell -File lang\tests\ui_win32\a11y_probe.ps1 -Exe ...tcc.exe  -> exit 0 (logs/a11y-probe-tcc.log)
ui_settings_host2_llvm.exe --ui-headless                 -> exit 0
CHEMICAL_UI_QUIT_AFTER_MS=1800 ui_settings_host2_llvm.exe -> exit 0
python scripts\ui_lint.py          -> ui-lint: pass (0 findings; 30 whitelisted UI-PANIC-003)
python scripts\ui_chemical_only.py -> PASS (18 UI source trees, 0 forbidden, 0 link c)
```

`ui_win32` LLVM/TCC output (identical):

```
ui_win32 clipboard PASS unicode=1 emoji=1 empty=1 invalid=rejected oversize=rejected
ui_win32 headless PASS views=1
ui_win32 smoke-click PASS renders=3 presents=3 frames=3 clicks=1 commands=1 text=1 views=3 size=600x400 scale=1.00 partial=1 full=2 vsync_waits=3
ui_win32 smoke-close PASS renders=1 presents=1 close_seen=1 closed=1
ui_win32 multiwindow PASS extra_cmds=1 primary_cmds=0 updates=6
ui_win32 ime PASS focus=1 updates=11 len=6 committed=1 preedits>=2
ui_win32 shell PASS menus=win32-popup command=301 modal_action=402 file_state=ok notify=shell-tray refs=0 updates=1
ui_win32 caps partial=1 vsync=1 multi_window=1 ime=1 clipboard_images=0 drop_files=0 menus=1 notifications=1 a11y=1
ui_win32 ALL PASS
```

External MSAA probe (both LLVM and TCC build; see logs/a11y-probe-*.log):

```
A11Y PROBE root name='Chemical A11y Fixture' role=10 children=7
A11Y PROBE child 1 name='Accessibility' role=41 state=0x00000000 ...
A11Y PROBE child 2 name='Activate Save' role=43 state=0x00100000 desc='Primary action' action='Press' ...
A11Y PROBE child 4 name='Disabled Action' role=43 state=0x00000001 action='' ...
A11Y PROBE child 5 name='Remember me' role=44 state=0x00100010 action='Toggle' ...
A11Y PROBE child 6 name='Name' role=42 state=0x00100000 value='Ada Lovelace' desc='Your name' action='Focus' ...
A11Y PROBE child 7 name='Ready' role=41 ...
A11Y PROBE hittest center -> child 2
A11Y PROBE msaa PASS root=10 children=7 focus=6 action=desc-changed status=7
A11Y PROBE uia root='' children=0 []
A11Y PROBE PASS msaa=1 msaa_children=7 focus=6 action=1 uia_client_children=0 clicked=1 exit=0
```

## Remaining gaps / notes (honest)

- **Accessibility:** Full MSAA `IAccessible` tree is real and externally verified (root + all 7 semantic nodes; names, roles, states, description, value, default actions, hit-test, navigation, focus, invoke). Gaps: UIA native `IRawElementProviderSimple/Fragment` is **not** implemented — `UIAutomationClient.AutomationElement.FromHandle` sees only a root element with 0 children (no automatic MSAA→UIA bridge observed with that client); UIA clients requiring native UIA providers are not covered. `put_accName`/`put_accValue`, IDispatch dynamic `Invoke/GetIDsOfNames`, help topics return honest `E_NOTIMPL`/`DISP_E_*`. Extra-window `WM_GETOBJECT` is wired and returns per-extra tree objects, but the external probe currently exercises the primary window only. Object pool is a fixed 16-slot table; providers are not freed on `Release` (bounded, reused by HWND/closed window).
- **Notifications:** Windows tray-balloon implementation (`Shell_NotifyIconW` + `NIF_INFO`), not WinRT Toast XML; balloon buttons/click callback events are not surfaced (only tray icon cleanup/refcounts). Caller must call `close()` to remove the tray icon (no Chemical destructor hook). Shell availability is probed once per process and cached; if Explorer restarts mid-process, capability stays as probed. On machines without a notification area, `show` returns typed `Unsupported` and `HostCaps.notifications` is false.
- **Clipboard:** Unicode text only (`CF_UNICODETEXT` + ASCII `CF_TEXT` fallback). `clipboard_images=false` because there is no public host API for clipboard images. Bounds: 1 MiB UTF-8 / 512K UTF-16 units; larger writes reject false and large reads return `None`.
- **Vsync/partial:** `DwmFlush` is called once per real presented frame after BitBlt; this is DWM compositor pacing, not DXGI waitable swapchain tearing control. `DwmFlush` present when DWM composition is active; capability false otherwise. Partial present clips/merges rects; overlapping rects are replaced by bounding union (may repaint extra pixels within union, still pixel-correct and counters reflect the merged area).
- **ui_settings TCC build:** LLVM build + headless + 1800 ms windowed run pass. A TCC build attempt of `ui_settings` failed in translated C with `incompatible types for redefinition of 'RegOpenKeyExA'` (outside touched files; UI win32 tests themselves compile and pass under TCC). Not investigated further as outside scope.
- Native window title text was observed empty via `GetWindowText` on the fixture (root MSAA name comes from `Options.title`, which is correct). Pre-existing/unrelated to this packet; not modified.

## Review follow-up (2026-12-24)

Small correctness fixes applied after review, then LLVM + TCC `ui_win32` suites and both
external MSAA probes were rebuilt and rerun (all exit 0, identical PASS output):

- `win.ch` CF_TEXT fallback read used `GlobalSize + 1` as scan bound (1-byte overread if
  unterminated); now bounded by `GlobalSize`.
- `win.ch` CF_UNICODETEXT length scan could not see the NUL at the exact 512K-unit limit;
  now scans the actual `GlobalSize/2` units so valid max-size text roundtrips while
  unterminated/oversize is rejected.
- `win32_a11y.ch` `win32_a11y_forget_window` clears pooled provider slots on primary/extra
  window teardown and all provider accessors gate on live HWND/host (`win32_a11y_live`),
  preventing stale/dangling host or extra window pointers (e.g. `accSelect`/`accState`/
  `accName` after close). `win32.ch` calls it on primary teardown and extra destroy.
- `win32_a11y.ch` BSTR conversion now sizes dynamically instead of silently truncating
  names/values over 1023 UTF-16 units.

## Merge notes

- All work is uncommitted in the worktree; no commit/push/checkout.
- `lang/libs/ui_native/chemical.mod` adds `import core` (needed for `unsafe impl Zeroable for Win32AccessibleVtbl`) and sources `src/win32_a11y.ch if windows`.
- `win32_host_caps()` moved `partial_present`, `vsync`, `notifications`, `a11y` from constant false to real probes; `clipboard_images` remains false. Tests updated to assert probe parity rather than hard-coded false.
- `win32_host_render` / `win32_extra_render` no longer force full damage every frame; they use `force_full_present`/`ew.force_full` (set on reset, DPI change, debug highlight/inspector, focus/action paths) and presenter itself forces full on first frame/resize/empty/>64/full-rect. Multiwindow/IME/debug suites still pass.
- `a11y` COM init (`CoInitializeEx` STA) is done once at host start; LresultFromObject/provider objects use process-global tables. If merging with debug/other host work, keep `WM_GETOBJECT` hook before the shared window proc and keep `win32_a11y_init()` before window message loop.
