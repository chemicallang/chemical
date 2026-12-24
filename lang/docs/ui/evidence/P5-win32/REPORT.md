# P5 Windows runtime debug server integration

**State:** implemented and verified on a real Windows host (uncommitted work in
`C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-debug2`, branch
`ui/windows-debug-gaps`, based on `764aaf6b7`).
**Raw probe output:** `logs/probe-run.log` (`WINDOWS DEBUG PROBE PASS (266 checks)`
and `WINDOWS DEBUG FALLBACK PASS`, exit 0).
**Regression/static logs:** `logs/ui_win32-run.log` (prior slice baseline; this
slice's rebuild attempt stalled in the compiler, see below), `logs/lint.log`,
`logs/chemical-only.log`, `logs/api-index.log`, `logs/summary.log`.

## What changed

- `lang/libs/ui_debug/src/debug.ch` (this slice: `CHEMICAL_UI_CAPTURE_ROOT` on
  Windows is read through `win_env_utf8`/`GetEnvironmentVariableW` and converted
  UTF-16 to UTF-8, so non-ASCII capture roots work; the POSIX `std::get_env`
  branch is unchanged)
  - Removed the Windows `start()` `Unsupported` guard; the existing real TCP
    NDJSON server now starts on Win32 (Winsock `try_listen_addr`, nonblocking
    accept loop, 100 ms recv timeout, `CreateThread`/`WaitForSingleObject`/
    `CloseHandle` join, discovery removal on stop).
  - Windows discovery: `%LOCALAPPDATA%\chemical-ui-<pid>.json` (created through
    the wide `GetEnvironmentVariableW` API so non-ASCII profile paths survive),
    falling back to `%TEMP%` / `%TMP%` / `GetTempPathW` when `LOCALAPPDATA` is
    absent or empty. The directory is created/validated as a real non-reparse
    directory. Discovery is always written with `CREATE_NEW` + `FILE_FLAG_OPEN_REPARSE_POINT`
    and a bounded stale-regular-file retry; a symlink/reparse point or
    non-regular target is never followed or replaced.
  - Windows capture/destination file writes use `CreateFileW` +
    `FILE_FLAG_OPEN_REPARSE_POINT` (plus the existing lstat-style reparse
    rejection) and `WriteFile`, with exclusive create for discovery.
  - Windows path confinement: drive-letter and UNC absolute-path recognition;
    pure-Chemical `\`-normalizing component canonicalization that resolves `.`
    and `..` while keeping the drive/UNC root; `..` rejected with either
    separator in requests; `realpath()` implemented with
    `CreateFileW` + `GetFinalPathNameByHandleW` (strips `\\?\`, normalizes
    slashes); junction/reparse components and regular-file destinations rejected;
    `confined_path`/`path_starts_with` handle drive roots. POSIX `/`, `0600`,
    `O_NOFOLLOW`, `/tmp` fallback and canonical checks are unchanged (guarded by
    `comptime if(def.windows)`).
  - Fixed `window.focus`/`window.close` stale-id handling order so an unknown
    closed id returns typed `NotFound` (`-32002`) before the missing-id check
    (this also fixes the shared GTK path).
- `lang/libs/net/src/raw.ch`
  - Windows `try_listen_addr` uses `SO_EXCLUSIVEADDRUSE` (-5) instead of
    `SO_REUSEADDR`; on Windows `SO_REUSEADDR` allows hijacking/multiplexing a
    live listening port. A second process binding the same debug port now fails
    honestly instead of creating a second discovery entry. POSIX
    `SO_REUSEADDR` is unchanged.
- `lang/libs/ui_native/src/win32.ch` (this slice: minimal focus-event edit only)
  - Real primary/extra focus transitions now emit a `window` debug event
    (`code:"window.focus"`, `message:"w<index>:<generation>"`) so
    `events.subscribe {kinds:["window"]}` delivers focus changes alongside
    open/close.
  - `Win32Host`/`Win32ExtraWindow` gained real per-window `SemanticsTree`,
    `DebugServer`, inspector cache and error-log state; primary initial title is
    published into the `UiCtx` registry so `window.list`/`app.info.window.title`
    matches the native toplevel.
  - Wired semantic-tree build per rendered frame, live inspector/highlight
    compositing before present, snapshot publication after present, debug tick
    from the 16 ms Win32 timer, debug start before `ShowWindow` and stop after
    `window_run()` (before native teardown).
  - Real input recording from Win32 text/wheel/pointer/key/command paths; extra
    window open/close log/events; `F12`/`Escape` raw-key interception and
    pick-mode pointer consumption; extra-window paint refreshes the primary
    published snapshot.
- `lang/libs/ui_native/src/win32_debug.ch` (new, `if windows`; this slice marks
  `windows_dirty` after debug input/action dispatch so an app command invoked
  through the debug RPC that opens a window gets a real native toplevel sync)
  - Full Win32 host debug bridge: lifecycle, `snapshot_from_tree` publication
    including extra-window nodes/layout/damage, screenshot grabs/capture buffers,
    input command dispatch through the normal `headless_dispatch_event` path
    (click/double_click/move/drag/scroll/press/release/key/text/IME), action
    invocation via semantic center press/release, clock/animation controls,
    theme/density/text-scale UI commands, state snapshot/restore, window
    focus/close command service, perf/log/event/error hooks, live inspector
    state refresh and pointer pick. All functions that can be reached from the
    public generic Win32 entry are `@retained`.
- `lang/libs/ui_native/chemical.mod`
  - Sources `src/win32_debug.ch` when `windows`.
- `lang/tests/ui_windows_debug/` (new)
  - `chemical.mod` + `src/main.ch`: normal Win32 app with heading/button/
    editable field/list/scroll/gesture pad/error button, optional second
    app-owned window (`--extra-window`), optional audit fixture
    (`--audit-fixture`) and an opt-in `StateHook`; this slice adds a pixel-stable
    command target (`debug-stable`) for capture.replay and a runtime app-owned
    window opener (`debug-open`) for real `window.open`.
  - `probe.py`: real localhost TCP JSON-RPC probe (no mock) launching the app
    with `CHEMICAL_UI_DEBUG_TOKEN`, `CHEMICAL_UI_CAPTURE_ROOT` pointing at a
    non-ASCII temp directory (`captures-ü`), `--ui-debug-port=N` and a
    `%LOCALAPPDATA%` override (also tests the `%TEMP%` fallback with
    `LOCALAPPDATA` unset). This slice adds capture.replay, non-ASCII subdir
    capture, real Win32 `PostMessageW` OS input injection during capture
    (DPI-awareness context set so posted client coordinates are not
    virtualized), and `events.subscribe` `window`-kind filtering plus real
    focus/open/close event checks.
- `lang/docs/ui/PROTOCOL.md`
  - Documented the real Windows LocalAppData/TEMP discovery, Win32 debug
    host/inspector support, wide capture-root env lookup and Win32
    `window.focus` event delivery.
- `lang/docs/ui/evidence/P5-win32/`
  - This report, probe/static/regression logs, discovery record (token
    redacted), real capture/replay manifests and real OS-input capture records.

## Deliberate behavior / security notes

- `%LOCALAPPDATA%` and `%TEMP%` are per-user Windows directories; discovery/
  capture files inherit the user-profile/temp directory ACL. There is no POSIX
  `0600` chmod equivalent applied (Windows has no mode bits); the file is still
  created exclusively, never through a reparse point, and removed on clean stop.
- Discovery is written in a single `WriteFile` and closed immediately; clients
  should tolerate the short create/write window (the probe retries open/parse,
  as POSIX clients already must handle an empty pre-write file).
- Capture confinement is enforced on Windows (`..`, absolute outside root,
  planted directory junction/reparse component, regular-file destination all
  rejected; `GetFinalPathNameByHandleW` real-path containment checked).
- No C shims were added; all code is pure Chemical using existing `cstd`/`fs`/
  `std` extern declarations and the shared `net::raw` APIs.
- The probe's OS-input check sets a per-monitor DPI awareness context on its own
  thread around `PostMessageW` so a DPI-unaware Python process does not have
  mouse coordinates virtualized by Windows before they reach the HWND. The host
  event path records the raw client coordinates and maps left mouse (window
  library `MOUSE_LEFT == 0`) normally; debug input clicks continue to use the
  UI's 1..3 button numbering.

## Exact commands and results

Build the probe app (temp compiler shim with `libs` junction -> this worktree
and `--res` pointing at the rebuilt LLVM clang resource tree):

```powershell
C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-debug2-compiler\Compiler.exe `
  lang\tests\ui_windows_debug\chemical.mod `
  -o C:\Users\ACER\AppData\Local\Temp\opencode\ui_windows_debug_gaps.exe `
  --mode debug_quick --no-cache `
  --res D:\Programming\Chemical\chemical\out\host\lib\clang\22
# exit 0
```

Run the real socket probe (266 checks + fallback):

```powershell
$env:PYTHONIOENCODING='utf-8'
python lang\tests\ui_windows_debug\probe.py `
  --exe C:\Users\ACER\AppData\Local\Temp\opencode\ui_windows_debug_gaps.exe `
  --artifact-dir C:\Users\ACER\AppData\Local\Temp\opencode\ui_debug_artifacts_gaps
# WINDOWS DEBUG PROBE PASS (266 checks)
# WINDOWS DEBUG FALLBACK PASS
# exit 0
```

The probe verified, over real TCP and real files:

- discovery schema/pid/port/token/protocol/started_ms; directory created when
  `LOCALAPPDATA` target does not exist; `%TEMP%` fallback with `LOCALAPPDATA`
  unset; clean shutdown removes discovery; second process cannot bind the
  already-owned port and still exits cleanly;
- wrong-token `-32001`, unknown method `-32601`, malformed JSON `-32700`;
  `hello` (`backend: win32`, honest caps), `app.info`;
- `tree.snapshot`/`tree.find`/`node.inspect` (ids, roles, bounds, component
  stack, actions, parent/children, source null); `perf.stats` bounded ring and
  summary; `audit.run` real findings on the audit fixture and real extra-window
  targeted audit finding;
- `screenshot` PNG signature/dimensions/FNV hash/png_bytes, region clipping,
  region `scale:2`, non-uniform pixels; screenshot overlay changes only the copy
  and restores exact baseline hash; `node.highlight` applied live in the
  presented frame with changed pixels strictly inside node bounds, clear
  restores exact baseline hash;
- `input.click`/`double_click`/`move`/`drag`/`scroll`/`press`/`release`/
  `text`/`key`/`ime` (edit-model commit/preedit/cancel/focus), `action.invoke`
  command execution, input status, stale target `-32002`, `input.touch`
  Unsupported;
- `clock.get/pause/resume/step/set`, `animation.state/pause/resume/seek/step`,
  `frame.step`, `wait.idle`;
- `theme.set`/`density.set`/`scale.set` + `state.snapshot` real host/app hook
  payload + `state.restore` roundtrip (theme/density/text scale/reduced motion/
  windows/scroll/texts/app), live scroll restore `y=40`, stale focus `-32002`,
  bad version `-32602`;
- capture root confinement (traversal, absolute outside, Windows directory
  junction/reparse point, regular-file destination rejected), real capture
  frames/PNGs/manifest/inputs with hash verification, Busy second capture,
  non-ASCII `CHEMICAL_UI_CAPTURE_ROOT` + non-ASCII capture subdir writing real
  manifest/inputs/frames under temp, window-targeted extra capture frames at
  extra device size and input window index;
- `capture.replay` on Win32: retained real action record (`debug-stable`,
  test_id + result_hash), replayed exact deterministic frame hash equal to the
  captured manifest hash, zero mismatch/skip/review, unknown capture_id typed
  NotFound, state.snapshot unchanged;
- real Win32 OS input injection (`PostMessageW` WM_MOUSEMOVE/LBUTTONDOWN/UP,
  WM_KEYDOWN/WM_CHAR/WM_KEYUP to the real primary HWND during capture) recorded
  as move/press/release/key_down/text/key_up inputs with matching HWND
  coordinates, real key code/text, result frame hashes, decoded PNG hashes and
  app state changes;
- `log.tail` real frame/error records, `events.subscribe {kinds:["window"]}`
  filtering out frame notifications and delivering real `window.focus`
  (primary/extra/app-created extra), `window.open` (runtime app-owned extra) and
  `window.close` events, plus `frame`/`error` notifications and unsubscribe;
- `window.list` primary + real extra window ids/titles/mapped/device,
  `window.focus` primary/extra, extra screenshot dims/hash distinct from
  primary, window-targeted input, `window.close` extra + stale `NotFound`,
  `window.open`/primary close typed `Unsupported`;
- live inspector: F12 toggles real presented pixels, pointer pick selects the
  live node, Escape closes and restores exact baseline frame hash;
- clean `shutdown` result, process exit 0, discovery removed.

Regression and static gates (this slice):

```powershell
python scripts\ui_lint.py                  # pass, 0 findings, 30/30 whitelisted
python scripts\ui_chemical_only.py         # PASS (18 trees, 0 forbidden, 0 link c)
python scripts\ui_api_index.py --check     # OK (matches baseline)
git diff --check                           # clean
```

The prior slice's `ui_win32` suite log (`logs/ui_win32-run.log`, ALL PASS)
remains in this evidence directory. Rebuilding that suite in this worktree this
slice was attempted with `wt-win32-debug2-compiler\Compiler.exe` (with and
without `FILE_ORDER_SEED`); the compiler stalled indefinitely while building the
unrelated `ui_gpu` module (0-byte `object.o`), so that rebuild was terminated
and is not reported as a pass here. The probe app built and exercised the same
`ui_native`/`win32.ch`/`win32_debug.ch` sources instead.

## Remaining gaps / scope honesty

- **Windows accessibility (UIA)** is not implemented; `HostCaps.a11y` remains
  `false` and no fake a11y mirror/events are emitted on Win32.
- **Live system IME composition** from a physical keyboard was not exercised in
  this slice; the Win32 host's Imm32 bridge is wired and the debug edit-model
  IME verbs (`preedit/commit/cancel`) and focus/blur path were exercised, with
  unsupported cases typed `Unsupported`.
- **MCP adapter / `ui_cli` Windows probes** are not ported/tested here; only the
  raw TCP/JSON-RPC endpoint and Python probe were driven on Windows.
- `capture.replay` exactness is verified for the deterministic action subset
  (`action.invoke` on a pixel-stable node). Pointer/key/text records without a
  stable replayable action target are still reported as `skipped` by the shared
  protocol contract, not fabricated as exact.
- GTK/Linux runtime behavior was preserved in source (POSIX capture-root branch
  unchanged; GTK focus event semantics unchanged), but no Linux runtime probe was
  run on this Windows host; the `win32.ch` focus event addition is Win32-specific.
- The `ui_win32` regression suite was not re-run in this slice because the
  compiler stalled on the unrelated `ui_gpu` module (see Regression above).
- WebSocket/WASM relay, macOS, and GPU debug parity remain outside this slice.
