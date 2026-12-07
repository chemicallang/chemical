# Chemical UI — debug protocol and CLI

**Status:** normative, v1 (`ui.debug.v1`) · **Date:** 2026-11-27
**Companions:** [`API.md`](API.md) §10, [`CONTRACTS.md`](CONTRACTS.md) §11,
[`HOST.md`](HOST.md) §5, [`EXECUTION.md`](EXECUTION.md) P5.1–P5.4.

The protocol is the primary agent interface. Screenshots are secondary. P5.1
must commit `protocol.schema.json` generated from this document; P5.4 must
conform to it.

---

## 1. Transport and security

- Native: newline-delimited JSON-RPC 2.0 over TCP on `127.0.0.1` (IPv4/IPv6
  loopback only). One request per line; one response per line.
- WASM: the bridge exists only with `--ui-debug`; expose
  `globalThis.__chemicalUi.call` behind a per-page token and `postMessage`
  origin/source check. In release, `shutdown`/`state.restore`/`capture` are
  disabled. Optional WebSocket relay to `chemical ui relay` (the CLI listens).
- Discovery (P5.1 native): `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json`, or
  `/tmp/chemical-ui-<pid>.json` when `XDG_RUNTIME_DIR` is unset/empty. The file
  is written with mode `0600` (POSIX `chmod`) and removed on clean exit.
  Contents (exact P5.1 schema):
  `{"pid":<int>,"port":<u16>,"token":"<hex>","protocol":"ui.debug.v1","protocol_version":1,"started_ms":<unix-ms>}`.
  A missing `CHEMICAL_UI_DEBUG_TOKEN` generates a 128-bit token; the server
  never runs unauthenticated. Windows/LocalAppData discovery and
  `--ui-pid-file` are future work.
- Auth: every request includes `"token"` (constant-time compare). `hello`
  carries it and returns capabilities; there is no unauthenticated method. WASM
  DOM bridge uses a page-scoped token injected at creation.
- Limits: max 4 MiB message, max depth 64, max 100 requests/s, 5 s per request,
  max 64 concurrent; screenshots chunked (`png.chunk {id, seq, data}`).
- No `eval`, no arbitrary filesystem writes outside the configured capture root
  (canonicalized, `O_NOFOLLOW`, 0700, atomic create), no network.
- Redaction: secure text values are `"••••"` in **every** method — snapshot,
  inspect props, subscribe deltas, capture input/frames, logs, a11y, and
  screenshots — unless the app started with `--ui-reveal-secrets`. The flag is
  reported in `hello`/`app.info` and can be scoped per request.
- Numeric bounds: `scale ∈ (0,4]`, region ∩ surface, `clock.rate ∈ (0,16]`,
  `advance/step` ≤ 10 s/600 frames, `log.tail n` ≤ ring size, `tree.depth` ≤ 64,
  `limit` ≤ 10k; responses over 4 MiB return `{"truncated":true}` with a cursor.
  `state.restore` keys/bytes bounded; invalid values return `InvalidArgument`.
- One capture per window; disk quota enforced; `screenshot` pixels ≤
  `Limits.max_screenshot_pixels`.
- The protocol thread parses and enqueues; all tree/surface work runs on the UI
  thread. A request that would block the UI beyond 5 s returns `Timeout`.

Error object:

```json
{"jsonrpc":"2.0","id":7,"error":{"code":-32602,"message":"invalid params","data":{"ui_code":"InvalidArgument","detail":"depth must be 0..64"}}}
```

`node_id` is an opaque string `"n<index>:<generation>"`; clients never parse it.
`key` is `"<label>#<id>:<tag>"` for display only; use `node_id`/`test_id` for
actions.

---

## 2. Methods (v1 minimum)

All methods from `API.md` §10, plus these mandatory additions:

| Method | Params | Returns |
|--------|--------|---------|
| `viewport.set` | `{w,h,scale?}` | `{}` (headless/real where supported) |
| `window.list` | `{}` | `[{window_id,title,size,scale,focused}]` |
| `window.open` / `window.close` | `{spec}` / `{window_id}` | `{window_id}` / `{}` |
| `theme.set` | `{mode:"light"\|"dark"\|"high_contrast"\|"system"}` | `{}` |
| `density.set` | `{density:"comfortable"\|"compact"}` | `{}` |
| `scale.set` | `{scale}` | `{}` |
| `hit_test` | `{x,y}` | `{node_id, chain:[node_id], clip, transform}` |
| `focus.get` | `{}` | `{node_id, chain}` |
| `focus.set` | `{node_id}` | `{}` |
| `scroll.get` / `scroll.set` | `{node_id}` / `{node_id, x, y}` | `{x,y,max_x,max_y}` / `{}` |
| `bounds.get` | `{node_id}` | `{x,y,w,h,clip}` |
| `tree.diff` | `{from_frame,to_frame?}` | added/removed/updated nodes |
| `wait.idle` | `{timeout_ms}` | `{frame, stable, pending}` |
| `error.list` | `{since?}` | `[{code,class,node_id,source,message,retry}]` |
| `fonts.coverage` | `{text,style?}` | `{missing:[codepoint], fallback:[family]}` |
| `fonts.request` | `{url,sha256}` | `{request_id}` (async) |
| `gpu.info` / `gpu.set` | `{}` / `{renderer,backend,prefer}` | `GpuInfo` / `{}` |
| `action.invoke` | `{node_id}` (P5.2a: `press` only) | `{queued, id}`; non-press actions return typed `Unsupported` |
| `screenshot` | `{region?,scale?,background?,at_time?,include_overlay?}` | `{png_base64,width,height,frame,hash}` |
| `capture.start` | `{path, fps?, max_frames?, include_input?, include_screenshots?}` | `{capture_id}` |
| `state.snapshot` / `state.restore` | `{}` / `{version,state}` | `{version,state}` / `{}` |

`tree.snapshot` node fields: `node_id`, `key`, `test_id`, `role`, `name`,
`description`, `value` (redacted), `states`, `actions`, `bounds`, `source
{file,line,col}`, `component`, `slots`, `children`. `node.inspect` adds props,
resolved tokens, style, layout constraints, focus, hit path, component stack,
animations, image/font states.

`tree.find` supports `role`, `name` (substring/regex), `key`, `test_id`, `text`,
`component`, `state`, `within` (node_id), `all` (bool), `limit`.

`state.snapshot` required fields: `version`, `focus`, `scroll` (key→x,y), `texts`
(key→value, secure redacted), `theme`, `density`, `windows`, and optional
`app` (opaque by app hook). `state.restore` validates version, bounds, keys;
unknown keys are ignored; invalid values return `InvalidArgument`.

---

## 2.1 P5.1 implemented native subset

`Options.debug_port > 0` enables one local TCP server per running host (GTK3);
`0` disables it. P5.1 is deliberately
smaller than the full v1 surface above; the methods below are real and covered by
`scripts/ui_debug_probe.py`, everything else returns `-32601 MethodNotFound`.

| Method | Params | Result |
|--------|--------|--------|
| `hello` | `{}` (token required) | `{protocol:"ui.debug.v1", protocol_version:1, pid, backend, frame, capabilities}` |
| `app.info` | `{}` | `{host:{backend,scale,monitors,caps}, viewport:{w,h}, scale, frame, frame_count, focus, window:{id,title,focused}}` |
| `tree.snapshot` | `{}` | `{frame, frame_count, viewport:{w,h}, scale, nodes:[node]}` |
| `tree.find` | `{role?, name?, label?, test_id?}` | `{count, nodes:[{id, role, name, test_id, bounds}]}`; at least one filter required |
| `node.inspect` | `{node_id:"n<index>:<generation>"}` | full node record + `parent_id`, `children:[id]` |
| `perf.stats` | `{}` | `{frame, frame_count, stats:{...FrameStats...}, host}` |
| `node.highlight` | `{node_id}` | **typed unsupported** (`-32004`, `Unsupported`); no fake highlight |
| `shutdown` | `{}` | `{}` then clean host exit; used by the probe to verify discovery removal |

Every node record from `tree.snapshot` carries: `id`, `key:{tag,id}`, `parent`,
`depth`, `role`, `label`, `description`, `value`, `test_id`, `bounds`,
`device_bounds`, `focusable`, `focused`, `disabled`, `checked`, `selected`,
`expanded`, `secure`, `clipped`, `actions:[press|focus|set_value|...]`, and
`scroll:{x,y}`. `secure` values are published as-is only when the host already
redacted them; P5.1 does not add a second redaction layer.

Every request other than transport-level parse failures must carry the token at
the top level. Auth is compared in constant time. P5.1 accepts one client at a
time, one request per line, and a maximum inbound line of 1 MiB. The server
thread parses/serializes; the UI thread only publishes an immutable snapshot
after each frame. The server never reads the live view/layout/semantics tree.

P5.1 error codes: `-32700 ParseError`, `-32600 InvalidRequest`,
`-32601 MethodNotFound`, `-32602 InvalidArgument`, `-32603 Internal`
(snapshot not ready), `-32001 Unauthorized`, `-32002 NotFound`,
`-32004 Unsupported`, `-32005 ResourceExhausted` (line too large).

---

## 3. CLI

`chemical ui` is a self-built Chemical app (cached) launched by a tiny compiler
shim. Commands:

| Command | Purpose |
|---------|---------|
| `run [app] [--watch] [--debug] [--headless] [--renderer=cpu\|gpu]` | build/run/attach |
| `tree [--json] [--depth N] [--window ID]` | snapshot |
| `inspect <key\|test_id\|node_id>` | node details |
| `click <selector> [--index N]` / `type <selector> "text"` / `key <chord>` | act |
| `hover/drag/scroll <selector> …` | gestures |
| `shot --out FILE [--frame N] [--at MS] [--scale F] [--theme …]` | screenshot |
| `record --out DIR [--fps N] [--seconds S]` / `replay DIR` | capture |
| `diff A.png B.png [--max-diff-pixels N] [--yiq F]` | visual diff |
| `audit [--json]` / `bench [--json]` / `test [--filter]` | gates |
| `mcp` | MCP stdio adapter |
| `relay` | WASM WebSocket bridge |
| `catalog [--json] [--search Q]` / `tokens [--json]` | discoverability |
| `fonts add/list/remove` | cache management |

Selectors: `role=button name="Save"`, `test_id=save`, `key=action.save#12:0`,
`node=n12:3`, `within=...`. Exit codes: 0 success, 2 usage, 3 not found,
4 app/protocol error, 5 timeout, 6 gate failure. `--json` prints one JSON object
per command (not a human table) and never logs to stdout.

MCP tools are high-level, not one per RPC: `ui_snapshot`, `ui_find`,
`ui_inspect`, `ui_act`, `ui_clock`, `ui_screenshot`, `ui_capture`, `ui_audit`,
`ui_perf`, `ui_gpu`, `ui_fonts`, `ui_catalog`. Each returns markdown + JSON and
points to artifacts; errors are actionable.

---

## 4. Conformance and tests

- `protocol.schema.json` committed; every request/response validated.
- Fuzz: malformed NDJSON, huge lines, deep JSON, invalid node ids, negative
  scroll, NaN/Inf, path traversal, capture flood, token brute force.
- Security tests: non-loopback bind refused, wrong token, symlink capture,
  password redaction, WASM bridge origin/token.
- Determinism: screenshot hash at a fixed clock/font/scale; `capture`/`replay`
  reproduces frame hashes.
- A request during view/layout/paint must wait, not race; TSAN test.
