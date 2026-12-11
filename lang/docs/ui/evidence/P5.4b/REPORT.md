# P5.4b — MCP stdio adapter, real diff, typed client-side extras

**Commit:** `17b373e2f` · tag `ui-P5.4b`
**State:** review (MCP core; relay/restore/window remain) (real MCP + real tool calls + real pixel diff).
**Scope:** MCP stdio adapter; client-side visual diff; typed Unsupported for
features the native server genuinely cannot provide (state restore, window
selection, WASM relay, GPU/font/catalog RPCs).

## State note

MCP stdio, 23 real tools and pixel diff are implemented and probe-tested. P5.4b also named state.snapshot/restore and window selection; P5.7 implemented state snapshot/restore and P5.4c implemented real window list/focus/close plus window-targeted input/screenshot/audit/capture. The WASM relay/DOM bridge is still typed Unsupported, so this packet remains `review`, not `done`. Tag `ui-P5.4b` records the core.

## What shipped

### `scripts/ui-mcp.py` — real MCP stdio server

- Newline-delimited JSON-RPC 2.0 on stdin/stdout; diagnostics only to stderr.
- Real MCP handshake: `initialize` (protocol versions `2024-11-05`,
  `2025-03-26`, `2025-06-18`; capabilities `{tools:{listChanged:false},logging:{}}`),
  `notifications/initialized`, `ping`, `tools/list`, `tools/call`,
  `logging/setLevel`. Unknown methods return `-32601`; malformed params return
  `-32602`; malformed JSON returns `-32700`.
- Python standard library only (no `mcp` package installed or required) and the
  real built `ui_cli`. Every tool shells out to a real CLI command, which owns a
  real TCP/NDJSON connection to the debug host.
- Session target: `ui_launch` uses `ui_cli run` (discovery + first published
  frame) and retains the returned pid; `ui_attach` verifies with a real `hello`.
  Per-call pid/discovery/port+token overrides are supported.
- Tool results are a text JSON block containing the CLI envelope plus
  `exit_code`/`error`; `isError:true` for non-zero/typed failures. Audit exit 6
  is a failed tool result carrying the real findings. `ui_screenshot` can add a
  real PNG MCP image block. No UI result is synthesized.
- Tools (23): `ui_launch`, `ui_attach`, `ui_capabilities`, `ui_snapshot`,
  `ui_find`, `ui_inspect`, `ui_act`, `ui_wait`, `ui_clock`, `ui_screenshot`,
  `ui_capture`, `ui_audit`, `ui_perf`, `ui_log`, `ui_events`, `ui_diff`,
  `ui_state`, `ui_window`, `ui_relay`, `ui_gpu`, `ui_fonts`, `ui_catalog`,
  `ui_shutdown`. `ui_act` covers click/hover/drag/scroll/type/key/action.
- `scripts/ui-cli.sh mcp` builds the CLI with stdout redirected to stderr, then
  execs the adapter, so build output can never contaminate the MCP stream.

### `scripts/ui-diff.py` — real pixel diff

- `scripts/ui-cli.sh diff A.png B.png [--max-diff-pixels N]`.
- Decodes real PNG pixels with stdlib `zlib`, reconstructs all five PNG filters,
  expands to RGBA, and compares every pixel. Reports width/height, original
  channels, total/changed pixels, changed ratio, max channel delta,
  `changed_bbox`, `identical`, and per-image FNV-1a hashes.
- The FNV seed is the same UI seed used by the screenshot server
  (`lang/libs/ui_debug/src/debug.ch`), so `hash_a` matches `screenshot.hash`
  for a server PNG. `--max-diff-pixels` is a real gate: exit 6 when exceeded.
- No perceptual score, file-size guess, or metadata short-circuit.

### CLI/docs/contracts

- `ui_cli capabilities` now advertises `diff` and `mcp`; relay/state/window
  remain explicit `remaining` gaps.
- `log --since` added (the server already supported `since`).
- `diff`/`mcp` invoked through the binary directly return a typed
  `Unsupported` with the wrapper command to use; the wrapper implements both.
- PROTOCOL §3.1–§3.3, AGENT-TOOLS §1/§3.1, `ui_cli/README.md`,
  `contracts/protocol.json` document the adapter, diff format, and typed gaps.

## Real end-to-end evidence

`scripts/ui-test.sh --tcc --filter mcp` → **`ui-mcp PASS checks=105 tools=23`**
(`ui-test-mcp-tcc.log`). The probe starts the adapter as a subprocess and:

- performs a real `initialize`/`notifications initialized`/`ping`/`tools/list`
  and verifies schemas/capabilities;
- launches `lang/tests/ui/debug_app --audit-fixture` via `ui_launch`, verifies
  pid/port/token/protocol and the discovery file;
- verifies `ui_capabilities`, `ui_snapshot`, `ui_find`, `ui_inspect`;
- takes a real screenshot and verifies the PNG file, the MCP image content
  block, and that `ui_diff` of the file is identical with `hash_a` equal to the
  server screenshot hash;
- drives real input (`click`, `type`, `key`, `drag`, `scroll`), `ui_wait`, and
  verifies changed app labels/counters through fresh snapshots;
- takes a second real screenshot and requires a real `ui_diff` change count and
  bbox;
- requires the audit fixture to return exit 6 with real `UI-A11Y-007` and
  `UI-A11Y-005` findings;
- reads real `perf.stats`, `log.tail`, event notifications;
- starts a real capture, invokes an action, stops it, checks `frames >= 1`,
  `png_files >= 1`, `manifest.json` + `inputs.jsonl` on disk, and replays it;
- verifies typed `Unsupported` for state/window/relay/gpu and typed `NotFound`
  for a missing selector; unknown tool → JSON-RPC `-32602`;
- shuts down, waits for discovery removal, and asserts every stdout line was
  valid JSON and the adapter exited 0.

Same probe on LLVM: `ui-test-mcp-llvm.log` → `ui-mcp PASS checks=105 tools=23`.

CLI probe with a real CLI diff check:

- `scripts/ui-test.sh --tcc --filter cli` → `ui-cli PASS checks=75 calls=45`.
- `scripts/ui-test.sh --llvm --filter cli` → same.
- The probe takes a real server screenshot, runs CLI `diff` on the same file
  (identical, hash matches `screenshot.hash`), takes a real screenshot after a
  click, and requires non-zero changed pixels + a valid bbox.

Direct diff (`diff.log`), two real GTK screenshots:

```text
changed_pixels=12780  bbox={x:0,y:0,w:160,h:80}
hash_a=f4724de8a32bb053
--max-diff-pixels 0 → exit 6
```

## Commands run

```text
scripts/ui-test.sh --tcc --filter mcp                       -> 0 (105 checks)
scripts/ui-test.sh --llvm --filter mcp                      -> 0 (105 checks)
scripts/ui-test.sh --tcc --filter cli                       -> 0 (75 checks)
scripts/ui-test.sh --llvm --filter cli                      -> 0 (75 checks)
scripts/ui-mcp-probe.sh --tcc --timeout 30                  -> 0
scripts/ui-cli-probe.sh --tcc --timeout 25                  -> 0
scripts/ui-cli.sh diff before.png after_click.png           -> 0 (real pixels)
scripts/ui-cli.sh diff ... --max-diff-pixels 0              -> 6 (gate)
scripts/ui-test.sh --tcc --filter debug                     -> 0
scripts/ui-test.sh --tcc --filter headless                  -> 0
scripts/ui-test.sh --tcc --filter a11y                      -> 0
scripts/ui-test.sh --tcc --filter uitest                    -> 0
scripts/ui-test.sh --tcc --filter gtk                       -> 0
scripts/ui-test.sh --tcc --filter contract                  -> 0
scripts/ui-test.sh --tcc --filter scaffold                  -> 0
scripts/ui-lint.sh                                          -> 0 (0 findings)
scripts/ui-api-index.sh --check                             -> 0
scripts/ui-catalog.sh                                       -> 0
scripts/ui-verify.sh --packet P5.4b                         -> 0
scripts/ui-verify.sh --self-test                            -> 0 (100 manifests; STATUS.json matches)
```

## Dependencies

- Python 3 standard library only (`json`, `zlib`, `subprocess`, `struct`); no
  MCP SDK package.
- A built `ui_cli` executable (the wrapper builds it; `scripts/ui-mcp.py --cli`
  can point at an existing one) and the normal GTK/display session for the app.
- `ui-diff.py` next to the adapter supplies the real PNG diff.

## Limits / typed Unsupported (not faked)

- `ui_state` / `state.snapshot|restore`: implemented by P5.7 (versioned
  focus/theme/density/text-scale/reduced-motion/window-registry/scroll/edit
  state plus an opt-in app `StateHook`); no longer a typed Unsupported.
- `ui_window` / window targeting: real `window.list/focus/close` and
  window-scoped input/screenshot/audit/capture/state targeting are implemented
  by P5.4c. `window.open` remains typed `Unsupported` (app-owned content) and
  primary close is typed `Unsupported` (it quits the app).
- `ui_relay`: the native GTK host has no WASM DOM bridge or WebSocket relay
  transport; relay requires a WASM build with `--ui-debug`.
- `ui_gpu`, `ui_fonts`, `ui_catalog`: the native debug server has no
  `gpu.info/gpu.set`, `fonts.*`, or `catalog.get/tokens.get` RPC. Use the
  offline generators for catalog/fonts; live RPCs are typed `Unsupported`.
- `diff` supports 8-bit non-interlaced PNG (the server emits 8-bit RGBA,
  non-interlaced). Other depths/interlacing return a typed `Unsupported`.
- The MCP adapter invokes `ui_cli` per tool call; the debug host remains
  single-client, so calls are serialized by the CLI process lifetime.
- No IME CLI verb and no non-press `action.invoke` were added in this packet.
