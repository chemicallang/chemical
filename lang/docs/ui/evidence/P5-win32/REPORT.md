# P5 Windows runtime debug server integration

**State:** implemented and verified on a real Windows host (uncommitted work in
`C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-debug`, branch
`ui/windows-debug`, based on `552f6fbd2`).
**Raw probe output:** `logs/probe-run.log` (`WINDOWS DEBUG PROBE PASS (218 checks)`
and `WINDOWS DEBUG FALLBACK PASS`, exit 0).
**Regression/static logs:** `logs/ui_win32-run.log`, `logs/lint.log`,
`logs/chemical-only.log`, `logs/api-index.log`, `logs/summary.log`.

## What changed

- `lang/libs/ui_debug/src/debug.ch`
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
- `lang/libs/ui_native/src/win32.ch`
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
- `lang/libs/ui_native/src/win32_debug.ch` (new, `if windows`)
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
    (`--audit-fixture`) and an opt-in `StateHook`.
  - `probe.py`: real localhost TCP JSON-RPC probe (no mock) launching the app
    with `CHEMICAL_UI_DEBUG_TOKEN`, `CHEMICAL_UI_CAPTURE_ROOT`,
    `--ui-debug-port=N` and a `%LOCALAPPDATA%` override (also tests the
    `%TEMP%` fallback with `LOCALAPPDATA` unset).
- `lang/docs/ui/PROTOCOL.md`
  - Documented the real Windows LocalAppData/TEMP discovery and Win32 debug
    host/inspector support (removed stale “future work”/GTK-only claims).
- `lang/docs/ui/evidence/P5-win32/`
  - This report, probe/static/regression logs, discovery record (token
    redacted), and a real capture manifest.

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

## Exact commands and results

Build the probe app (temp compiler shim with `libs` junction -> this worktree):

```powershell
C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-debug-compiler\Compiler.exe `
  lang\tests\ui_windows_debug\chemical.mod `
  -o C:\Users\ACER\AppData\Local\Temp\opencode\ui_windows_debug_app.exe `
  --mode debug_quick --no-cache
# exit 0
```

Run the real socket probe (218 checks + fallback):

```powershell
python lang\tests\ui_windows_debug\probe.py `
  --exe C:\Users\ACER\AppData\Local\Temp\opencode\ui_windows_debug_app.exe `
  --artifact-dir C:\Users\ACER\AppData\Local\Temp\opencode\ui_debug_artifacts
# WINDOWS DEBUG PROBE PASS (218 checks)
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
  window-targeted extra capture frames at extra device size and input window
  index;
- `log.tail` real frame/error records, `events.subscribe` real frame + real
  `PermissionDenied` host error notifications, unsubscribe;
- `window.list` primary + real extra window ids/titles/mapped/device,
  `window.focus` primary/extra, extra screenshot dims/hash distinct from
  primary, window-targeted input, `window.close` extra + stale `NotFound`,
  `window.open`/primary close typed `Unsupported`;
- live inspector: F12 toggles real presented pixels, pointer pick selects the
  live node, Escape closes and restores exact baseline frame hash;
- clean `shutdown` result, process exit 0, discovery removed.

Regression and static gates:

```powershell
# existing standalone Win32 suite (compiled against this worktree's libs)
Compiler.exe lang\tests\ui_win32\chemical.mod -o <temp>\ui_win32_tests.exe --mode debug_quick --no-cache
<temp>\ui_win32_tests.exe
# ui_win32 headless PASS
# ui_win32 smoke-click PASS ...
# ui_win32 smoke-close PASS ...
# ui_win32 multiwindow PASS ...
# ui_win32 ime PASS ...
# ui_win32 shell PASS ...
# ui_win32 ALL PASS (exit 0)

python scripts\ui_lint.py                  # pass, 0 findings, 30/30 whitelisted
python scripts\ui_lint.py --fixtures       # PASS
python scripts\ui_chemical_only.py         # PASS (18 trees, 0 forbidden, 0 link c)
python scripts\ui_api_index.py --check     # OK (matches baseline)

# cross-translate POSIX app (no Linux linker installed on this host)
Compiler.exe lang\tests\ui\debug_app\chemical.mod -o <temp>\cross-linux.o `
  --mode debug_quick --no-cache --target x86_64-unknown-linux-gnu
# all modules typechecked/emitted to the link step; only linker failed (no Linux linker)
```

## Remaining gaps / scope honesty

- **Windows accessibility (UIA)** is not implemented; `HostCaps.a11y` remains
  `false` and no fake a11y mirror/events are emitted on Win32.
- **Live system IME composition** from a physical keyboard was not exercised in
  this slice; the Win32 host's Imm32 bridge is wired and the debug edit-model
  IME verbs (`preedit/commit/cancel`) and focus/blur path were exercised, with
  unsupported cases typed `Unsupported`.
- **MCP adapter / `ui_cli` Windows probes** are not ported/tested here; only the
  raw TCP/JSON-RPC endpoint and Python probe were driven on Windows.
- **Capture replay** (`capture.replay`) was not exercised on Win32 (capture
  start/stop/manifest/frame PNG hashes/inputs were verified); the replay server
  logic is shared with GTK.
- **Real OS keyboard/mouse event injection** recording into capture was wired
  in the host event paths; the probe's capture input records came from the real
  debug input dispatch path, not from synthesized `PostMessage` OS events.
- Window open/close debug events are emitted by the Win32 host; the probe tested
  `window.list/focus/close` and targeted input/screenshot/audit/capture, but not
  the `events.event` kind `window` subscription.
- WebSocket/WASM relay, macOS, and GPU debug parity remain outside this slice.
