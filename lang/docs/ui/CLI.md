# ui_cli — Chemical UI debug client

`ui_cli` is the real `chemical ui` debug client: a typed JSON-RPC/NDJSON client
(`lang/libs/ui_cli`) plus a self-built executable (`lang/tests/ui_cli`) compiled
by the normal compiler (`TCCCompiler` on POSIX; the Windows PowerShell wrapper
uses the LLVM `Compiler.exe`). It does not embed a second protocol parser or a
second compiler.

## Build and run

```bash
scripts/ui-cli.sh build
scripts/ui-cli.sh --pid 1234 snapshot
scripts/ui-cli.sh run path/to/app --audit-fixture
```

`scripts/ui-cli.sh` reuses the cached TCC build and only rebuilds when
`lang/libs/ui_cli` or `lang/tests/ui_cli` sources changed. The binary lands at
`lang/tests/ui/build/cli/ui_cli` (override with `CHEMICAL_UI_CLI_EXE`).

## Connection

- `--pid N` — read `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` (fallback `/tmp`)
  on POSIX; on Windows `%LOCALAPPDATA%\chemical-ui-<pid>.json` with `%TEMP%`
  fallback (matching `ui_debug`).
- `--discovery FILE` — read an explicit discovery record.
- `--port N --token T` — bypass discovery.
- No selector — use the only discovery record; refuse to guess when several
  exist.

`run <app>` launches the app, adds `--ui-debug-port=<free port>` unless the app
already received one, waits for the discovery file **and** a successful
`hello` (published frame), then prints the real record. The CLI exits 5 if the
app never becomes discoverable and 4 if it exits early.

## Output and exit codes

Every command prints one JSON object per line by default:

```json
{"ok":true,"command":"snapshot","result":{...}}
{"ok":false,"command":"hello","error":{"code":"Unauthorized","message":"...","detail":"...","jsonrpc_code":-32001},"exit_code":4}
```

`--human` prints a short summary instead. Exit codes: `0` success, `2` usage,
`3` not found (discovery/node), `4` app/protocol/unsupported, `5` timeout,
`6` gate failure (`audit` with `errors > 0`).

## Implemented P5.4a commands

`run`, `hello`, `info`, `snapshot`/`tree`, `find`, `inspect`, `highlight`,
`action`/`click`, `type`, `key`, `screenshot`/`shot`, `inspector get|set|on|off`,
`audit`, `perf`/`bench`, `wait idle`, `capture start|stop|replay`, `record`,
`replay`, `log`, `events`, `state snapshot [--out FILE] [--window ID]`,
`state restore FILE [--window ID]`, `windows`, `window list|focus ID|close ID|open`,
`shutdown`, `capabilities`/`contract`. `--window ID` also targets
snapshot/find/inspect/screenshot/audit/capture-start/input verbs.

`state snapshot` prints/returns the real versioned `{version,frame,hash,state}`
from the host (focus, theme, density, text scale, reduced motion, windows,
scroll, active non-secure edit buffer, opt-in app payload). `state restore`
validates and applies it; stale/forged keys are typed not found and malformed
values are typed invalid arguments. `scripts/ui-watch.sh` uses these to rebuild,
restart, restore, and verify a TCC app on source changes.

`highlight` drives the real live `node.highlight` overlay: exact node bounds in
the next published frame, bounded duration (`--duration-ms`, default 1500),
`--color`/`--layer`, and `--clear`. It is independent from the inspector
selection and never sends input or mutates app state.

`inspector` drives the live in-app overlay/panel: F12-equivalent on/off,
layer masks, pick mode, and selection by node id or test id. `inspector get`
returns the real selected key/test id plus the layer state; see
`lang/docs/ui/PROTOCOL.md` §2.4.

`type`/`key` call the real `input.text`/`input.key` methods. P5.2+ hosts
implement them; an older host reports typed `MethodNotFound` (exit 4) instead
of a fake success.

`diff` is provided by `scripts/ui-cli.sh diff` → `scripts/ui-diff.py`: it
decodes two real PNGs (stdlib zlib, 8-bit non-interlaced), compares RGBA
pixels, reports the changed count/bbox plus per-image FNV-1a hashes (the same
seed as `screenshot.hash`), and exits 6 when `--max-diff-pixels` is exceeded.

`mcp` is provided by `scripts/ui-cli.sh mcp` → `scripts/ui-mcp.py`, a real MCP
stdio server (newline JSON-RPC) driving this CLI. Build output is redirected to
stderr so it cannot contaminate the MCP stream; tool failures are typed and
`isError:true`, never fake success. See `lang/docs/ui/AGENT-TOOLS.md` §3.1.

## Windows

On Windows the same build/run flow is provided by PowerShell wrappers:

```powershell
scripts/ui-cli-windows.ps1 build
scripts/ui-cli-windows.ps1 hello --pid 1234
scripts/ui-cli-windows.ps1 diff A.png B.png
scripts/ui-mcp-windows.ps1 --artifact-dir out\mcp
scripts/ui-probe-windows.ps1 -WithTempDiscovery
```

Set `CHEMICAL_UI_COMPILER` (or pass `--compiler PATH`) when the compiler lives
under another checkout; `--resources DIR` overrides the clang resource directory.
`run` uses a direct `CreateProcessA` launcher on Windows (`bInheritHandles=FALSE`)
so the reported pid is the real app pid and stdio pipes are not inherited by the
debug app. `--inherit` is currently POSIX-only.

## Test

```bash
scripts/ui-cli-probe.sh
scripts/ui-test.sh --tcc --filter cli
```

```powershell
scripts/ui-probe-windows.ps1 -Compiler <path\to\Compiler.exe>
```

The probe launches the real debug app through the CLI and exercises
hello/snapshot/find/inspect/action/screenshot (PNG decoded + FNV hash
recomputed)/audit/perf/wait/capture/log/events/shutdown, plus bad-token and
missing-discovery failures.

## Remaining limits

The native debug server (GTK3 on Linux, Win32 on Windows) still has no WASM
WebSocket relay and no GPU/font/catalog live RPCs; those commands/tools return a
typed `Unsupported` result (exit 4) with a precise reason. `window.open` is also typed
`Unsupported` because only the app can supply a new window's content, and
closing the primary window is typed `Unsupported` because it quits the app.
`window.list/focus/close`, window-targeted input/screenshot/audit/capture/state,
`state.snapshot/restore`, `diff` and `mcp` are real. The watch rebuild is
measured in seconds on this host; see `lang/docs/ui/evidence/P5.7/REPORT.md`.
