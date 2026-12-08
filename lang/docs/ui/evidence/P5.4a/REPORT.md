# P5.4a — Self-built `ui_cli` (real end-to-end)

**State:** done core (P5.4b remains separate).
**Commit:** `3d47f2892` · tag `ui-P5.4a`.

## What shipped

- `lang/libs/ui_cli` — typed JSON-RPC 2.0 / NDJSON client for `ui.debug.v1`:
  discovery parsing (`$XDG_RUNTIME_DIR/chemical-ui-<pid>.json`, `/tmp`
  fallback), `--pid`/`--discovery`/explicit `--port --token`, constant-time
  server auth, monotonic request ids, per-request timeouts, typed errors, line
  reads, and subscription notification reads. `wait_ready` retries the real
  `hello` while the host reports `-32603 Internal` (no frame published yet).
- `lang/tests/ui_cli` — self-built executable, compiled by the normal
  `TCCCompiler`. Commands: `run`, `hello`, `info`, `snapshot`/`tree`, `find`,
  `inspect`, `action`/`click`, `type`, `key`, `screenshot`/`shot`, `audit`,
  `perf`/`bench`, `wait idle`, `capture start|stop|replay`, `record`, `replay`,
  `log`, `events`, `shutdown`, `capabilities`/`contract`.
- `scripts/ui-cli.sh` — cached TCC build + launcher; rebuilds only when
  `lang/libs/ui_cli` or `lang/tests/ui_cli` changes. No second compiler binary.
- `scripts/ui-cli-probe.sh` + `scripts/ui_cli_probe.py` — real probe.
- `scripts/ui-test.sh --filter cli` — suite entry point.

Binary size: **3,381,817 bytes** (< 4 MB goal, < 5 MB hard ceiling).

## Real end-to-end evidence

`./scripts/ui-cli-probe.sh --tcc --timeout 25` (log:
`probe-tcc.log`): **`ui-cli PASS checks=59 calls=23`**.

The probe launches `lang/tests/ui/debug_app` *through the CLI* (`run`), reads the
real discovery record (`pid/port/token/protocol/started_ms`), then verifies:

- `hello` protocol/pid/capabilities; `app.info` viewport/frame_count.
- `tree.snapshot` node ids are opaque `n<index>:<generation>`, `debug-action`
  has `press`, real bounds; `tree.find`; `node.inspect`; `action.invoke`
  (`queued:true`, id matches snapshot).
- `screenshot --out FILE`: decodes the returned PNG with zlib, checks
  width/height/`png_bytes`, and recomputes the FNV-1a hash over the RGBA rows —
  it must equal the advertised `hash`.
- `audit` on `--audit-fixture`: exit **6**, `passed:false`, `errors>0`, real
  `UI-A11Y-007` (contrast) and `UI-A11Y-005` (target size) findings.
- `perf.stats`: real count and `summary.frame_us`.
- `wait idle`: `stable:true` (CLI polls `app.info`; the server has no
  `wait.idle` method).
- `log.tail`: real records; `events.subscribe` + notification read.
- `capture.start`/`stop`: after a real action publishes a frame, `frames>=1`,
  `png_files>=1`, `manifest.json` + `inputs.jsonl` exist on disk.
- `type`/`key`: real `input.text`/`input.key` calls return typed
  `MethodNotFound` (exit 4); no fake input.
- Bad token: exit 4, `Unauthorized`. Missing discovery: exit 3,
  `DiscoveryNotFound`.
- `capabilities` checked against `contracts/protocol.json` (methods subset,
  required commands, exit codes).
- `shutdown`: discovery file removed.

TCC and LLVM debug-app runs both pass the same probe:
`ui-test-cli-tcc.log`, `ui-test-cli-llvm.log`. The LLVM/ASAN debug app also
passes the probe (`cli-asan-llvm.log`).

## Commands run (all exit 0 unless noted)

```text
scripts/ui-cli-probe.sh --tcc --timeout 25                       -> 0 (59 checks)
scripts/ui-test.sh --tcc --filter cli                            -> 0
scripts/ui-test.sh --llvm --filter cli                           -> 0
ASAN debug app + scripts/ui_cli_probe.py --no-build             -> 0 (59 checks)
scripts/ui-test.sh --tcc --filter debug                          -> 0
scripts/ui-test.sh --tcc --filter headless                       -> 0
scripts/ui-test.sh --tcc --filter a11y                           -> 0
scripts/ui-test.sh --tcc --filter uitest                         -> 0
scripts/ui-test.sh --tcc --filter gtk                            -> 0
scripts/ui-lint.sh                                               -> 0 (0 findings)
scripts/ui-api-index.sh --check                                  -> 0
scripts/ui-catalog.sh                                            -> 0
scripts/ui-verify.sh --packet P5.4a                              -> see verify.log
```

## Contract shape

This packet uses the typed-client + contract-check option from the task rather
than generating code from `contracts/protocol.json`: the client types live in
`lang/libs/ui_cli`, and `ui_cli capabilities` advertises the method/command/
exit-code set that `scripts/ui_cli_probe.py` validates against the frozen JSON
contract. No second protocol parser exists.

## Intentionally not done (P5.4b)

`mcp` (MCP stdio adapter), `relay` (WASM WebSocket bridge), visual `diff`,
`state.snapshot/restore`, pointer/IME gestures, and window targeting return a
typed `Unsupported` failure (exit 4). `type`/`key` are wired to the real
`input.*` methods but the current P5.1–P5.6 host does not implement them.

## Limits

- CLI `wait idle` is a real client-side poll of `app.info` frame counters, not
  the frozen `wait.idle` RPC (the server side is still open).
- Only one client at a time (server limitation); commands connect per
  invocation.
- Screenshot hash verification is done by the probe (PNG decode), not inside
  the CLI.
- `run` injects `--ui-debug-port=<free port>` unless the app already has one;
  an app that does not understand the flag will time out (exit 5).
