# Agent tools: `ui_cli`, `ui_test`, debug protocol, capture, audit

**Status:** current for native GTK3/Linux and Win32/Windows; full details are in
[`CLI.md`](CLI.md) and [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md). Normative
details: [`PROTOCOL.md`](PROTOCOL.md), [`HOST.md`](HOST.md), [`API.md`](API.md) §10.
Component guide: [`.agents/skills/ui/SKILL.md`](../../.agents/skills/ui/SKILL.md).

---

## 1. `ui_cli` — talk to a running app

Build (cached TCC):

```bash
scripts/ui-cli.sh build          # binary: lang/tests/ui/build/cli/ui_cli
```

On Windows the same flow is provided by `scripts/ui-cli-windows.ps1` (and
`scripts/ui-mcp-windows.ps1`, `scripts/ui-probe-windows.ps1`) using the LLVM
`Compiler.exe`; see [`CLI.md`](CLI.md).

Connect with exactly one selector:

```bash
scripts/ui-cli.sh --pid 1234 hello
scripts/ui-cli.sh --discovery /run/user/1000/chemical-ui-1234.json hello
scripts/ui-cli.sh --port 49152 --token <hex> hello
```

Launch and wait for the real discovery file + first `hello`:

```bash
scripts/ui-cli.sh run path/to/app --audit-fixture
```

Commands (JSON one-object-per-line by default; `--human` for a summary):

```bash
scripts/ui-cli.sh --pid 1234 hello
scripts/ui-cli.sh --pid 1234 info
scripts/ui-cli.sh --pid 1234 tree --json [--window w2:1]
scripts/ui-cli.sh --pid 1234 find --role button --name Save
scripts/ui-cli.sh --pid 1234 inspect test_id=save
scripts/ui-cli.sh --pid 1234 click test_id=save
scripts/ui-cli.sh --pid 1234 hover test_id=save
scripts/ui-cli.sh --pid 1234 drag test_id=slider --to 220,40
scripts/ui-cli.sh --pid 1234 scroll test_id=list --dy 240
scripts/ui-cli.sh --pid 1234 type test_id=name "Ada"
scripts/ui-cli.sh --pid 1234 key Ctrl+K
scripts/ui-cli.sh --pid 1234 frame step
scripts/ui-cli.sh --pid 1234 wait idle --timeout-ms 2000
scripts/ui-cli.sh --pid 1234 shot --out /tmp/ui.png [--window w2:1]
scripts/ui-cli.sh --pid 1234 audit --json [--window w2:1]
scripts/ui-cli.sh --pid 1234 perf --window 120     # perf --window is the sample-ring size
scripts/ui-cli.sh --pid 1234 capture start --path /tmp/ui-capture [--window w2:1]
scripts/ui-cli.sh --pid 1234 windows
scripts/ui-cli.sh --pid 1234 window list
scripts/ui-cli.sh --pid 1234 window focus w2:1
scripts/ui-cli.sh --pid 1234 window close w2:1
scripts/ui-cli.sh --pid 1234 capture stop
scripts/ui-cli.sh --pid 1234 record --out /tmp/ui-recording
scripts/ui-cli.sh --pid 1234 replay /tmp/ui-recording
scripts/ui-cli.sh --pid 1234 log --limit 20
scripts/ui-cli.sh --pid 1234 events --count 3
scripts/ui-cli.sh --pid 1234 diff a.png b.png --max-diff-pixels 0
scripts/ui-cli.sh --pid 1234 shutdown
```

MCP (real stdio server; stdout is protocol only):

```bash
scripts/ui-cli.sh mcp          # initialize/tools/list/tools/call over stdio
python3 scripts/ui-mcp.py --cli lang/tests/ui/build/cli/ui_cli --help
```

Exit codes (CLI): `0` success · `2` usage · `3` not found (discovery/node) ·
`4` app/protocol/error or typed `Unsupported` · `5` timeout · `6` gate failure
(`audit` with `errors > 0`). The wrapper additionally exits `1` on a build
failure.

Implemented native methods: `hello`, `app.info`, `tree.snapshot`, `tree.find`,
`node.inspect`, `action.invoke` (press), `input.click/double_click/move/press/
release/drag/scroll/key/text/ime`, `input.status`, `frame.step`, `wait.idle`,
`clock.*`, `animation.*`, `screenshot`, `inspector.set/get`,
`capture.start/stop/replay`, `state.snapshot/restore`, `theme.set`,
`density.set`, `scale.set`, `audit.run`, `perf.stats`, `log.tail`,
`events.subscribe/unsubscribe`, `window.list/focus/close` (`window.open` is
typed `Unsupported`), `shutdown`. Window targeting is additive via
`--window w<index>:<generation>` (or a live index); omitted means the primary
window. It is supported on tree/find/inspect, screenshot, audit, capture.start,
all `input.*` verbs and state snapshot/restore. Client-side P5.4b: `diff` (real PNG pixel diff) and `mcp` (real MCP
stdio adapter). P5.7 adds `scripts/ui-cli.sh state snapshot [--out FILE]` and
`state restore FILE` and `scripts/ui-watch.sh` for bounded rebuild/restart with
state restore. Not implemented by the native server (typed `Unsupported`,
exit 4): WebSocket/WASM relay, `window.open` (app-owned content),
GPU/font/catalog RPCs, non-press `action.invoke`.

### Screenshot

```bash
scripts/ui-cli.sh --pid 1234 shot --out /tmp/ui.png --scale 2
```

The server returns `png_base64`, `width`, `height`, `frame`, and an FNV-1a
`hash`; the CLI decodes and writes a real PNG. Verify the decoded bytes/hash
instead of trusting a path. Overlays are opt-in (`--overlay`); region/scale are
bounded.

### Inspector

```bash
scripts/ui-cli.sh --pid 1234 inspector get
scripts/ui-cli.sh --pid 1234 inspector on --layers all --select debug-action
scripts/ui-cli.sh --pid 1234 inspector set --layers boxes,panel --no-pick
scripts/ui-cli.sh --pid 1234 inspector off
```

The inspector is composited into the live frame (not the screenshot copy). F12
toggles it and Escape closes it; both shortcuts are consumed only for the
inspector. With `pick` on, a click selects the live semantics node under the
pointer and is consumed, so app buttons do not fire. `inspector.get` returns
the selected node's key (16 hex chars) and exact `test_id` for copying, plus
the real layer mask/pick/panel/revision. The live panel shows key/tag/id, test
id, role, name, bounds, states/actions, parent/children and focus path, real
foreground/background swatches, recent bounded host log lines, and a real
frame-time graph. Use `inspector.get` rather than reading pixels to assert the
selection.

### Capture / replay

```bash
scripts/ui-cli.sh --pid 1234 capture start --path /tmp/cap --fps 30 --max-frames 120
scripts/ui-cli.sh --pid 1234 capture stop
scripts/ui-cli.sh --pid 1234 replay /tmp/cap
```

Capture writes a bounded frame/input manifest and PNGs under the configured
root (canonicalized, no symlinks). Replay is deterministic for the supported
action/press subset; pointer/key/text replay is not claimed complete.

### Audit / perf / logs

```bash
scripts/ui-cli.sh --pid 1234 audit --json     # exit 6 if errors > 0
scripts/ui-cli.sh --pid 1234 perf --window 120   # sample ring, not a UI window
scripts/ui-cli.sh --pid 1234 audit --window w2:1 # per-window viewport
scripts/ui-cli.sh --pid 1234 log --limit 50
```

`audit.run` rebuilds the published semantics tree on the server thread and runs
the same `semantics_audit` used by tests. It reports only facts the tree carries
(raw-token checks stay in `ui_lint`). `perf.stats` keeps at most 120 published
frames and returns nearest-rank p50/p95/p99. Rings are in-memory.

---

## 2. `ui_test` — headless harness

Use the real harness (`lang/libs/ui_test`), not a model stub:

```chemical
var h_r = make_harness(&mut app, options())   // generic make_harness
if(h_r is Result.Err) { return }
var Ok(h) = h_r else return
var _ = h.settle()                            // bounded; no sleeps
var _ = h.frame()                             // one real frame

var Some(n) = h.find_test_id("save") else return
var _ = h.click(n)
var _ = h.type_text("Ada")
var _ = h.key(KeyCode.Tab, Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false})
var _ = h.assert_semantics(&ComponentSpec.make().with_role(Role.Button).with_name("Save"))
var _ = h.assert_no_overflow()
var rep = h.audit()                            // rep.errors / warnings / findings
var shot = h.screenshot("out.png")             // real PNG + FNV hash
```

It drives view → reconcile → layout → display → semantics and routes input
through the real `UiEvent` path. Queries are scoped/stale-checked; `wait_for`
is frame-budgeted.

Run suites:

```bash
scripts/ui-test.sh --tcc --filter uitest
scripts/ui-test.sh --tcc --filter kit
scripts/ui-test.sh --llvm --filter forms
scripts/ui-test.sh --tcc --filter eval        # P5.8 agent eval
scripts/ui-test.sh --tcc --filter lint
```

Exit codes: `0` pass · `1` test/build failure · `2` usage · `3` blocked (no
display/sanitizer runtime).

Agent eval (two real suites: 12 single-screen scenes + 12 multi-screen app
scenarios over the four example apps):

```bash
scripts/ui-eval.sh              # both suites
scripts/ui-eval.sh --scenes     # single-screen scenes only
scripts/ui-eval.sh --apps       # multi-screen app scenarios only
scripts/ui-eval.sh --backend llvm
scripts/ui-eval.sh --no-build
```

Results: `lang/tests/ui_eval/results/` (scenes) and
`lang/tests/ui_eval_apps/results/` (apps), each with `results.json`, `run.log`,
and real `*.png` files. The app runner enables contrast in `audit()` and
requires zero errors.

---

## 3. Debug protocol (native subset)

- Transport: newline-delimited JSON-RPC 2.0 over `127.0.0.1` TCP; one request
  and one response per line. One client at a time today.
- Discovery: `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` (fallback `/tmp`), mode
  `0600`, removed on clean exit. It contains pid, port, token, protocol
  (`ui.debug.v1`), protocol_version, started_ms.
- Auth: every request carries `token` (constant-time compare). A missing env
  token generates a 128-bit token; the server never runs unauthenticated.
- Redaction: secure text is `"••••"` in every method unless the app started with
  `--ui-reveal-secrets`.
- Threading: socket parses/enqueues; tree/surface work runs on the UI thread.
  Bounded request/response sizes, depth 64, 100 req/s, 5 s/request.
- Errors: JSON-RPC error object with `data.ui_code` (`InvalidArgument`,
  `NotFound`, `Unsupported`, `Timeout`, `Unauthorized`, ...).

Discovery is asynchronous: wait until `hello` succeeds (the CLI `run` does this)
before sending other methods.

`node.highlight` draws an exact live node outline/fill into the next real frame
(not a screenshot copy), bounded to 1..60000 ms (default 1500). `{clear:true}`
removes it. `node.inspect`/`tree.snapshot` publish real `component` /
`component_root` / `component_stack` metadata from `ViewBuilder`; `source` is
explicit `null` because the UI tree carries no compiler file/line/column.

---

## 3.1 MCP stdio tools

`scripts/ui-mcp.py` is a stdlib-only MCP server. It speaks newline-delimited
JSON-RPC on stdin/stdout; logs go to stderr. Tool results are JSON text blocks
(the CLI envelope plus `exit_code`/`error`), and `ui_screenshot` can add a real
PNG `image` content block. Tool errors set `isError:true`; a failed audit (exit
6) is a failed tool result with the real findings, not a fake pass.

| Tool | Args / purpose |
|------|----------------|
| `ui_launch` | `{app, app_args?, debug_port?}` → real `ui_cli run`; stores pid |
| `ui_attach` | `{pid?|discovery?|port+token?}` → real `hello`; stores target |
| `ui_capabilities` | CLI contract advertisement |
| `ui_snapshot` / `ui_find` / `ui_inspect` | snapshot, query, inspect |
| `ui_highlight` | `{selector/test_id/node_id, duration_ms?, color?, layer?}` or `{clear:true}` → real live `node.highlight` |
| `ui_act` | `{action:click|hover|drag|scroll|type|key|action|press, selector/test_id/node_id, …}` |
| `ui_wait` | `{timeout_ms}` → real `wait.idle` |
| `ui_clock` | `{action:get|pause|resume|step|set|animation_*}` |
| `ui_inspector` | `{action:get|set|on|off, layers?, pick?, panel?, select?, clear?}` → live inspector state/selection |
| `ui_screenshot` | `{out?, scale?, overlay?, include_image?, window?}` |
| `ui_capture` | `{action:start|stop|replay, path?, fps?, max_frames?, window?, …}` |
| `ui_audit` | real findings; `exit_code:6` when the gate fails; `{window?}` |
| `ui_perf` / `ui_log` / `ui_events` | perf ring, log ring, event subscription |
| `ui_diff` | `{a,b,max_diff_pixels?}` → real pixel diff |
| `ui_shutdown` | shutdown + discovery removal |
| `ui_state` | `{action:"snapshot"|"restore", file?, window?}` → real `state.snapshot/restore` (host-owned focus/theme/density/text-scale/reduced-motion/windows/scroll/active edit buffer + opt-in app hook) |
| `ui_window_list` / `ui_window_focus` / `ui_window_close` | real registry, focus/raise, close extra (`{window}` required for focus/close) |
| `ui_window_open` | typed `Unsupported` (only the app can supply a new window's content) |
| `ui_relay`, `ui_gpu`, `ui_fonts`, `ui_catalog` | typed `Unsupported` (native server has no such RPC/transport) |

`ui_state` performs exact state capture/restore; stale/forged keys are typed
`NotFound`, malformed values `InvalidArgument`, and app payloads without a
registered typed `StateHook` are `Unsupported`. `ui_window_*` drive the real
multi-window registry; focus/close wait for the published registry to change,
stale ids are `NotFound`, and primary close is typed `Unsupported` because it
quits the app. Focus raises the real toplevel and updates the registry flag;
some compositors may still deny keyboard focus under their focus-stealing
policy. `ui_relay` needs a WASM debug host; the native hosts (GTK3/Win32) have
no relay.

Probe: `scripts/ui-mcp-probe.sh` launches the adapter as a subprocess and does
a real MCP initialize/tools/list/tools/call flow (launch, snapshot, click/type/
key/drag/scroll, screenshot+diff, audit, perf, capture, log/events, typed
failures, shutdown). `scripts/ui-test.sh --tcc --filter mcp` runs it.

---

## 4. Rules that keep results real

- A suite that did not run is not a pass; record the exact command and log.
- Do not synthesize audit findings, screenshots, hashes, or scores.
- Exit code 6 from `audit` means real errors; fix the screen or document the
  reviewed exception.
- `ui_lint` is source-level; `audit.run` is live semantics. They are different
  gates and both matter.
- After changing components, regenerate with `scripts/ui-catalog.sh` and run
  `--check`, `ui-api-index.sh --check`, `ui-lint.sh`, and the narrow test filter.

---

## 5. Update feed and diagnostics probes (P8.2b)

There is no production `chemical update`/`chemical crash` command yet. The
packet ships two real probe apps and one test driver:

```bash
scripts/ui-p82b-test.sh --tcc
scripts/ui-p82b-test.sh --llvm
scripts/ui-p82b-test.sh --both --asan
scripts/ui-test.sh --tcc --filter p82b
scripts/ui-test.sh --llvm --filter p82b
```

Probe CLIs (built by the driver; also usable directly):

```bash
# Signed manifest: real OpenSSL Ed25519 key + detached signature.
lang/tests/update_feed/src/main.ch
  update_feed_probe canonical <manifest.json>
  update_feed_probe check <manifest.json> <pubkey-hex> <app> <channel> <current>
  update_feed_probe download <manifest.json> <pubkey-hex> <app> <channel> <current> <dest>
  update_feed_probe download-http <manifest.json> <pubkey-hex> <app> <channel> <current> <dest>

# Real SIGSEGV/SIGFPE/SIGILL bundle and non-crash report.
lang/tests/diagnostics/src/main.ch
  diagnostics_probe report <root> <app> <version> <backend> <target> [screenshot]
  diagnostics_probe crash-segv|crash-fpe|crash-ill <root> <app> <version> <backend> <target> [screenshot]
```

`update_feed_probe download-http` starts from a signed manifest whose `url` is
`http://127.0.0.1:<port>/...`; the driver starts a local Python HTTP server and
then verifies the downloaded bytes. Crash probes exit 139/136/132 after writing
the bundle; that is the expected signal status, not a test error.
