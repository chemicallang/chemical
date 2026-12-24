# P5 Windows UI CLI / MCP / probe port

**State:** implemented and verified on a real Windows 11 host (uncommitted work
in worktree `C:\Users\ACER\AppData\Local\Temp\opencode\wt-win32-cli`, branch
`ui/windows-cli-probes`, based on main `764aaf6b7`).
**End-to-end log:** `logs/windows-probe-summary.log`
(`WINDOWS UI CLI/MCP PROBE PASS`, exit 0).
**Probe logs:** `logs/ui-cli-probe.log` (`checks=117 calls=70`),
`logs/ui-cli-probe-temp.log` (`checks=113 calls=69`, `%TEMP%` discovery
fallback), `logs/ui-mcp-probe.log` (`checks=147 tools=29`),
`logs/ui-windows-debug-probe.log` (`WINDOWS DEBUG PROBE PASS (218 checks)` +
`WINDOWS DEBUG FALLBACK PASS`).
**Static gates:** `logs/lint.log`, `logs/chemical-only.log`,
`logs/api-index.log`, `logs/git-diff-check.log` (all exit 0).
**MCP wrapper handshake:** `logs/ui-mcp-wrapper.log` (`tool_count 29`,
`capabilities_ok True`, exit 0).
**Real artifacts:** `artifacts/win-before.png`, `win-after.png`,
`win-extra.png`, `win-state.json`, `smoke-capture-manifest.json`,
`logs/diff.log` (real PNG diff: 2524 changed pixels,
`hash_a=32b05badac13ebab`, `hash_b=aa83aaeec152398c`), plus
`raw/win32-primary.png`, `raw/capture-manifest.json`, `raw/discovery.json`
(token redacted).

## What changed

### `ui_cli` library (Windows discovery + launcher)

- `lang/libs/ui_cli/chemical.mod`: imports `cstd` for the Win32 wide
  environment/UTF-8 helpers and direct launcher.
- `lang/libs/ui_cli/src/client.ch`:
  - Windows `runtime_dir()`/`discovery_dir()` now match `ui_debug`:
    `%LOCALAPPDATA%` (read through wide `GetEnvironmentVariableW` so non-ASCII
    profile paths survive), then `%TEMP%` / `%TMP%` / `GetTempPathW`, then
    `C:/Windows/Temp`. Backslashes are normalized to forward slashes and the
    drive letter uppercased, matching the debug host's discovery path.
  - POSIX `XDG_RUNTIME_DIR` / `/tmp` path and `--window` command surface are
    unchanged.
  - `discovery_path_for(pid)`, `load_discovery`, `find_discovery` and
    `discover_default` (including the default single-record lookup) were
    verified over real `%LOCALAPPDATA%` and `%TEMP%` discovery records.
- `lang/libs/ui_cli/src/process_win.ch` (new, `if windows`):
  - Direct `CreateProcessA` launcher used by `ui_cli run` on Windows:
    `bInheritHandles=FALSE`, `CREATE_NO_WINDOW`, explicit `lpApplicationName`,
    Windows argv quoting, real child pid, `WaitForSingleObject` /
    `GetExitCodeProcess` / `TerminateProcess`.
  - Why: the shared `lang/libs/process/win/win.ch` helper wraps every command
    in `cmd /c` and spawns with `bInheritHandles=1`. On Windows that made
    `process::child_pid` return the intermediate `cmd.exe` pid instead of the
    debug app pid, and leaked the CLI's stdout pipe handle into the debug app
    (blocking pipe-captured `ui_cli run` until the app exited). The shared
    process library was **not** edited; the fix is confined to `ui_cli`.
- `lang/tests/ui_cli/src/main.ch`:
  - `run` dispatches to the Windows direct launcher via
    `cmd_run_windows`/`spawn_detached`; non-Windows `cmd_run` is unchanged.
  - Windows `run` kills a spawned app if it never publishes discovery or the
    debug server is not ready, and reports the real app pid.
- `lang/libs/ui_cli/README.md`: documents Windows discovery, PowerShell
  wrappers, `--compiler`/`--resources`, and the `--inherit` POSIX-only limit.

### Python probes and MCP adapter (Windows branches, Linux preserved)

- `scripts/ui_cli_probe.py`:
  - `discovery_dir(env)` mirrors `ui_debug` (Windows `LOCALAPPDATA` then
    `TEMP`/`TMP`; POSIX `XDG_RUNTIME_DIR`/`/tmp`).
  - Skips the `DISPLAY`/`WAYLAND_DISPLAY` block on Windows; resolves `.exe`
    names; accepts `.ps1`/`.cmd` wrappers for `--diff-cli`; kills leaked apps
    with `taskkill /PID /T /F` on Windows (POSIX still `SIGKILL`).
  - Isolates discovery in a temp `LOCALAPPDATA` (leaving the nested target
    absent so the host creates it) and adds `--discovery-mode temp` to exercise
    the `%TEMP%` fallback.
  - Sets `CHEMICAL_UI_DEBUG_TOKEN` and verifies `run` honors it; uses temp
    files instead of PIPE for Windows commands as an extra guard around
    long-lived `run` children.
  - All existing P5.4a/P5.4b/P5.4c checks are preserved.
- `scripts/ui-mcp-probe.py`: same Windows discovery/executable/display/
  cleanup/temp-LOCALAPPDATA branches; verifies `ui_launch` honors
  `CHEMICAL_UI_DEBUG_TOKEN`; hotfixes temp state files under the probe root so
  cleanup is complete.
- `scripts/ui-mcp.py`:
  - Default CLI name is `ui_cli.exe` on Windows; default artifact directory uses
    `tempfile.gettempdir()` instead of `/tmp`.
  - `ui_launch` accepts an app path without `.exe` when the `.exe` exists.
  - `_run_proc` captures `ui_cli` output through temp files on Windows (avoiding
    inherited-pipe hangs for `run`), preserving `CompletedProcess` shape.
- `scripts/ui_debug_probe.py` (portability only, not claimed as full Windows
  probe): Windows discovery path helper, skips `DISPLAY` check on Windows,
  accepts `.exe`, adds `--skip-bench` for apps without `--snapshot-bench`,
  uses `C:/Windows/Temp/...` as the outside capture path on Windows, taskkills
  its child tree, and puts capture corpus fallback in `tempfile.gettempdir()`.
- `scripts/ui-diff.py`: no code change required; stdlib PNG decode/pixel diff
  works unchanged on Windows and is used by both `ui-cli-windows.ps1 diff` and
  the MCP `ui_diff` tool. Verified over real evidence PNGs in `logs/diff.log`.

### New Windows PowerShell wrappers

- `scripts/ui-cli-windows.ps1`: build-cached `ui_cli.exe` via a temp compiler
  shim (`Compiler.exe` + `libtcc.dll` copy + `libs` junction to this worktree's
  `lang/libs`, `--res` auto-detected from the compiler checkout or passed with
  `--resources`), `build`, `diff` -> `scripts/ui-diff.py`, `mcp` ->
  `scripts/ui-mcp.py`, and pass-through of all CLI commands/args. Compiler
  diagnostics go to stderr; stdout is reserved for CLI/MCP JSON.
- `scripts/ui-mcp-windows.ps1`: builds/reuses `ui_cli.exe` (build diagnostics
  to stderr), then runs the MCP adapter with `--cli`; `--version` skips build.
- `scripts/ui-probe-windows.ps1`: end-to-end orchestrator that builds/uses the
  CLI and real `lang/tests/ui_windows_debug` app, runs:
  1. an explicit smoke flow launching the app with `CHEMICAL_UI_DEBUG_TOKEN` +
     `--ui-debug-port=N`, waiting for `%LOCALAPPDATA%\chemical-ui-<pid>.json`,
     checking discovery schema/token/port, running real `ui_cli` commands
     (`hello`, default discovery `hello`, `info`, `snapshot`, `find`,
     `inspect`, `action`, `frame step`, `wait idle`, `screenshot`, `click`,
     `type`, `key`, `audit` gate exit 6, `perf`, `capture start/stop`,
     `state snapshot/restore`, `windows`, `window focus/close`,
     window-targeted `screenshot`, `log`, `events`, `shutdown`), and performing
     real PNG diff (`scripts/ui-diff.py`) over before/after screenshots;
  2. `ui_cli_probe.py` with `--diff-cli scripts/ui-cli-windows.ps1`, plus
     optional `-WithTempDiscovery` `%TEMP%` fallback run;
  3. `ui-mcp-probe.py` (full MCP `initialize` / `tools/list` / `tools/call`
     probe);
  4. optional `-WithRawProbe` `lang/tests/ui_windows_debug/probe.py`.

## Exact commands and results

Build/verify compiler shim (manual baseline check):

```powershell
# shim had Compiler.exe + libtcc.dll + libs junction -> worktree lang\libs
Compiler.exe lang\tests\ui_cli\chemical.mod -o lang\tests\ui\build\cli\ui_cli.exe `
  --mode debug_quick --no-cache --res D:\Programming\Chemical\chemical\out\host\lib\clang\22
# exit 0

Compiler.exe lang\tests\ui_windows_debug\chemical.mod `
  -o lang\tests\ui\build\win-probe\ui_windows_debug_app.exe `
  --mode debug_quick --no-cache --res D:\Programming\Chemical\chemical\out\host\lib\clang\22
# exit 0
```

End-to-end Windows probe (final run, logs in `logs/` and `artifacts/`):

```powershell
scripts\ui-probe-windows.ps1 `
  -Compiler D:\Programming\Chemical\chemical\cmake-build-debug\Compiler.exe `
  -ArtifactDir lang\docs\ui\evidence\P5-win32\cli-mcp `
  -Timeout 30 -WithTempDiscovery -WithRawProbe
# smoke: PASS (explicit token/port launch, ui_cli commands, ui-diff over real PNGs, shutdown)
# ui-cli-probe.log: PASS ui-cli PASS checks=117 calls=70
# ui-cli-probe-temp.log: PASS ui-cli PASS checks=113 calls=69
# ui-mcp-probe.log: PASS ui-mcp PASS checks=147 tools=29
# ui-windows-debug-probe.log: PASS WINDOWS DEBUG PROBE PASS (218 checks)
# WINDOWS UI CLI/MCP PROBE PASS
# exit 0
```

Wrapper checks:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui-cli-windows.ps1 build
# ui-cli: built ...\lang\tests\ui\build\cli\ui_cli.exe   (exit 0)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui-cli-windows.ps1 capabilities
# {"ok":true,"command":"capabilities",...}             (exit 0)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui-mcp-windows.ps1 --version
# chemical-ui-mcp 0.1.0                                (exit 0)
# MCP stdio handshake through powershell -File scripts\ui-mcp-windows.ps1:
#   serverInfo chemical-ui-mcp 0.1.0, ping {}, tool_count=29, capabilities_ok=True, exit 0
#   (stdout contained only MCP JSON; build line on stderr)
```

Static gates:

```powershell
python scripts\ui_lint.py              # pass (0 findings; UI-PANIC-003 30 hits, 30 whitelisted) exit 0
python scripts\ui_chemical_only.py     # PASS (18 trees, 0 forbidden, 0 link c) exit 0
python scripts\ui_api_index.py --check # OK (index matches baseline) exit 0
git diff --check                       # no output, exit 0
```

Linux source-path sanity check (worktree compiler cross-target; no Linux
linker installed on this Windows host):

```powershell
Compiler.exe lang\tests\ui_cli\chemical.mod -o <temp>\ui_cli_linux.o `
  --mode debug_quick --no-cache --target x86_64-unknown-linux-gnu --res <clang-22>
# all 15 modules compiled/emitted; only the linker step failed (i386pep/i386pe
# COFF linker does not support x86_64-linux output), confirming the POSIX
# branches still typecheck/emit.
```

## Self-review / cleanup

- Real `%LOCALAPPDATA%` and `%TEMP%` were checked after the run: no
  `chemical-ui-*.json` discovery files left behind and no
  `ui_cli`/`ui_windows_debug`/`wt-win32-cli-app` processes running.
- Probes isolate discovery/capture under temp dirs and `shutil.rmtree`/smoke
  cleanup removes them (`%TEMP%\chem-win-ui-debug-*` dirs are from the
  pre-existing raw `lang/tests/ui_windows_debug/probe.py` behavior, not from
  new script leftovers).
- No existing `lang/docs/ui/evidence/P5-win32/` files were modified; all new
  evidence is under `cli-mcp/`.
- No commit/push/checkout was performed; edits remain uncommitted.

## Remaining gaps / merge notes

- **Shared `process` Windows bug remains (out of owned scope):**
  `lang/libs/process/win/win.ch` spawns via `cmd /c` with
  `bInheritHandles=TRUE`, so `process::child_pid` returns `cmd.exe`'s pid and
  children inherit unrelated inheritable handles. `ui_cli` now works around
  this with a direct `CreateProcessA` launcher, and the Python probes also use
  temp-file capture on Windows. Other `process::Command` users on Windows are
  still affected; a proper fix belongs in the process library
  (direct `CreateProcess`, `bInheritHandles=FALSE` or a handle whitelist, and
  returning the real app pid).
- `ui_cli run --inherit` is currently POSIX-only on Windows: the Windows
  direct launcher uses `bInheritHandles=FALSE`; `--inherit` is accepted but
  does not forward app stdio on Windows.
- `CreateProcessA` in `ui_cli` uses the ANSI code page for the app path/args
  (matching the shared process library). Discovery `%LOCALAPPDATA%`/`%TEMP%`
  are wide/UTF-8 safe; non-ASCII **app executable paths** were not exercised.
- `lang/libs/ui_cli/src/client.ch` still treats every non-Linux `pid_alive` as
  alive; on Windows a stale discovery file from a crashed process is not
  pruned before `discover_default` checks for multiple records. `--pid` and
  clean shutdown paths are verified; crash-stale default discovery is untested.
- `scripts/ui_debug_probe.py` was made Windows-portable for discovery/display/
  cleanup/paths and got `--skip-bench`, but it still targets the POSIX
  `lang/tests/ui/debug_app` fixture expectations (e.g. `--snapshot-bench`,
  `audit-wide`/`audit-raw`) and is **not** claimed as a full Windows pass.
  The real Win32 raw-server pass is `lang/tests/ui_windows_debug/probe.py`
  (218 checks + fallback, re-run here from the worktree).
- `scripts/ui-mcp.py` still describes some typed-unsupported tools
  (`ui_gpu`/`ui_fonts`/`ui_catalog`/`ui_relay`) as GTK/native-host limits in
  their messages/descriptions; behavior on Win32 is still the intended typed
  `Unsupported` failure (verified by `ui-mcp-probe.py`).
- `ui_cli` gained public Windows-only helpers `SpawnedApp`/`spawn_detached`
  used by `ui_cli run`. `lang/docs/ui/API.md` was not edited (outside this
  slice); `ui_api_index.py --check` remains clean against the existing index.
- No `ui_debug`/`ui_native` library or `lang/tests/ui_windows_debug` test app
  files were modified.
