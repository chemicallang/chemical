# ui_cli — Chemical UI debug client

`ui_cli` is the real `chemical ui` debug client: a typed JSON-RPC/NDJSON client
(`lang/libs/ui_cli`) plus a self-built executable (`lang/tests/ui_cli`) compiled
by the normal `TCCCompiler`. It does not embed a second protocol parser or a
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

- `--pid N` — read `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` (fallback `/tmp`).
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

`run`, `hello`, `info`, `snapshot`/`tree`, `find`, `inspect`, `action`/`click`,
`type`, `key`, `screenshot`/`shot`, `audit`, `perf`/`bench`, `wait idle`,
`capture start|stop|replay`, `record`, `replay`, `log`, `events`, `shutdown`,
`capabilities`/`contract`.

`type`/`key` call the real `input.text`/`input.key` methods; the P5.1–P5.6
host does not implement them, so the CLI reports a typed `MethodNotFound`
failure (exit 4) instead of faking input.

## Test

```bash
scripts/ui-cli-probe.sh
scripts/ui-test.sh --tcc --filter cli
```

The probe launches the real debug app through the CLI and exercises
hello/snapshot/find/inspect/action/screenshot (PNG decoded + FNV hash
recomputed)/audit/perf/wait/capture/log/events/shutdown, plus bad-token and
missing-discovery failures.

## Remaining (P5.4b)

`mcp`, `relay`, `diff`, `state.snapshot/restore`, pointer/IME gestures, and
window targeting return typed `Unsupported` results for now.
