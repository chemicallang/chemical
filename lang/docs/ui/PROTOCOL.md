# Chemical UI — debug protocol and CLI

**Status:** normative, v1 (`ui.debug.v1`) · **Date:** 2026-12-08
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
  is created atomically with mode `0600` (`open(O_CREAT, 0600)` + `fchmod`, no
  chmod-after window) and removed on clean exit. The `/tmp` fallback additionally
  uses `O_EXCL` (and `O_NOFOLLOW` on Linux) so a pre-created path cannot redirect
  the token; a stale regular file is removed and retried once, a symlink or
  non-regular path is never followed or replaced.
  Contents (exact P5.1 schema):
  `{"pid":<int>,"port":<u16>,"token":"<hex>","protocol":"ui.debug.v1","protocol_version":1,"started_ms":<unix-ms>}`.
  A missing `CHEMICAL_UI_DEBUG_TOKEN` generates a 128-bit token; the server
  never runs unauthenticated. On Windows discovery is
  `%LOCALAPPDATA%\chemical-ui-<pid>.json` (wide `GetEnvironmentVariableW`
  lookup), falling back to `%TEMP%`/`%TMP%`/`GetTempPathW` when `LOCALAPPDATA`
  is absent or empty. Windows creates the file exclusively with
  `CreateFileW(CREATE_NEW)` + `FILE_FLAG_OPEN_REPARSE_POINT` (stale regular
  file retried once, symlink/reparse point or non-regular path never followed)
  and validates the parent as a real non-reparse directory; files inherit the
  per-user profile/temp directory ACL (no POSIX mode bits). `--ui-pid-file`
  remains future work.
- Auth: every request includes `"token"` (constant-time compare). `hello`
  carries it and returns capabilities; there is no unauthenticated method. WASM
  DOM bridge uses a page-scoped token injected at creation.
- Limits: max **1 MiB** request line (P5.1), max JSON depth 64, one client at a
  time. There is **no rate limit** and no concurrency beyond the single client;
  responses are not truncated or paged (the 4 MiB/100 req/s/64 client values are
  not implemented and must not be claimed). Screenshots are bounded at 16 MiB
  Base64.
- No `eval`, no arbitrary filesystem writes outside the configured capture root.
  Capture confinement is real: the root must be an absolute path; the requested
  path is lexically contained under it (no `..`), every existing component is
  checked with `lstat` and a symlink or non-directory intermediate component is
  rejected, and the created directory is re-resolved with `realpath()` and must
  still be under the `realpath()` of the root. Capture files are created with
  `O_NOFOLLOW` (Linux) and mode `0600`, and existing symlink/non-regular
  destinations are refused. No network.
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
| `window.list` | `{}` | `{windows:[{id,index,generation,title,primary,mapped,focused,scale,bounds,device}],primary,focused}` |
| `window.focus` | `{window:"w<index>:<generation>"}` | `{applied,window,focused,closed}` |
| `window.close` | `{window}` | `{applied,window,focused,closed}` (extra windows only; primary is typed `Unsupported`) |
| `window.open` | `{}` | typed `Unsupported`: only the app can supply a new `WindowSpec`/content |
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
| `screenshot` | `{region?,scale?,background?,at_time?,include_overlay?,window?}` | `{png_base64,width,height,frame,hash,window}` |
| `inspector.set` | `{enabled?,layers?,pick?,panel?,select?,clear_selection?}` | `{enabled,mask,layers,pick,panel,revision,selected,key,test_id}` |
| `inspector.get` | `{}` | `{enabled,mask,layers,pick,panel,revision,selected,key,test_id}` |
| `node.highlight` | `{node_id,duration_ms?,color?,layer?}` / `{clear:true}` | `{status,node_id,bounds,device_bounds,frame,duration_ms,expires_in_ms,active,layer,color}` |
| `capture.start` | `{path, fps?, max_frames?, include_input?, include_screenshots?}` | `{capture_id}` |
| `state.snapshot` / `state.restore` | `{}` / `{version:1,state}` | `{version:1,frame,hash,state}` / `{}` |
| `theme.set` / `density.set` / `scale.set` | `{mode}` / `{density}` / `{scale}` | `{}` |

`tree.snapshot` node fields: `node_id`, `key`, `test_id`, `role`, `name`,
`description`, `value` (redacted), `states`, `actions`, `bounds`, `source
{file,line,col}`, `component`, `slots`, `children`. `node.inspect` adds props,
resolved tokens, style, layout constraints, focus, hit path, component stack,
animations, image/font states.

`tree.find` supports `role`, `name` (substring/regex), `key`, `test_id`, `text`,
`component`, `state`, `within` (node_id), `all` (bool), `limit`.

`state.snapshot` returns `{version:1, frame, hash, state}`. `state` contains
`focus` (null or `{hash,tag,id,test_id}`), `theme`, `density`, `text_scale`,
`reduced_motion`, `viewport`, `windows` (`{index,generation,title,w,h,focused}`),
`scroll` (`key` + `x,y`), `texts` (active non-secure edit model only),
`selections` (reported for verification; app-owned), `app` (opaque opt-in hook
JSON or null), and `app_implemented`. `state.restore` accepts the same shape,
validates version/types/bounds, checks every focus/scroll/text/window key
against the live published tree, and only then applies on the UI thread. Stale
or forged keys are typed `NotFound`; malformed values return
`InvalidArgument`; an app payload without a registered hook returns
`Unsupported`. The app hook runs first so a rejecting app leaves host state
untouched. Limits: state ≤1 MiB, app ≤256 KiB, text ≤64 KiB, scroll ≤4096
entries, windows ≤16. `theme.set`, `density.set`, and `scale.set` are real
UI-thread host-state setters used by the state tests.

---

## 2.1 P5.1 implemented native subset

`Options.debug_port > 0` enables one local TCP server per running host (GTK3 on
Linux, Win32 on Windows); `0` disables it. P5.1 is deliberately
smaller than the full v1 surface above; the methods below are real and covered by
`scripts/ui_debug_probe.py` on GTK/Linux and
`lang/tests/ui_windows_debug/probe.py` on Win32, everything else returns
`-32601 MethodNotFound`.

| Method | Params | Result |
|--------|--------|--------|
| `hello` | `{}` (token required) | `{protocol:"ui.debug.v1", protocol_version:1, pid, backend, frame, capabilities}` |
| `app.info` | `{}` | `{host:{backend,scale,monitors,caps}, viewport:{w,h}, scale, frame, frame_count, focus, window:{id,title,focused}}` |
| `tree.snapshot` | `{}` | `{frame, frame_count, viewport:{w,h}, scale, nodes:[node]}` |
| `tree.find` | `{role?, name?, label?, test_id?}` | `{count, nodes:[{id, role, name, test_id, bounds}]}`; at least one filter required |
| `node.inspect` | `{node_id:"n<index>:<generation>"}` | full node record + `parent_id`, `children:[id]` |
| `perf.stats` | `{window?:1..120}` | `{frame, frame_count, window, capacity:120, count, latest, stats, host, summary:{...p50/p95/p99...}, samples:[...]}` |
| `audit.run` | `{min_target?, preferred_target?, contrast?, headings?}` | `{passed, errors, warnings, infos, count, options, findings:[{code, severity, node, key, test_id, message, fix}]}` |
| `log.tail` | `{limit?:1..256, since?:seq}` | `{count, capacity:256, dropped, latest_seq, records:[{seq, ts_ms, level, code, message, frame?, node?}]}` |
| `events.subscribe` | `{kinds?:["frame","error","window","a11y","log"]}` | `{subscribed:true, kinds, since}` then `events.event` notifications |
| `events.unsubscribe` / `events.close` | `{}` | `{subscribed:false, was_subscribed, delivered}` |
| `node.highlight` | `{node_id, duration_ms?, color?, layer?}` or `{clear:true}` | `{status:"applied"\|"queued"\|"expired"\|"not_found"\|"cleared", seq, node_id, frame, bounds, device_bounds, duration_ms, expires_in_ms, active, layer, color}`; the node is resolved on the UI thread and drawn into the next real frame |
| `shutdown` | `{}` | `{}` then clean host exit; used by the probe to verify discovery removal |

Every node record from `tree.snapshot` carries: `id`, `key:{tag,id,hash}`
(`hash` is a decimal string), `parent`, `depth`, `role`, `label`, `description`,
`value`, `test_id`, `component` (nearest real `ViewBuilder.component` name or
`null`), `component_root` (real component root node id or `null`), `source`
(always `null`: the UI tree does not carry compiler file/line/column), `bounds`,
`device_bounds`, `focusable`, `focused`, `disabled`, `checked`, `selected`,
`expanded`, `secure`, `clipped`, `actions:[press|focus|set_value|...]`, and
`scroll:{x,y}`. `secure` values are published as-is only when the host already
redacted them; P5.1 does not add a second redaction layer. `node.inspect` adds
`component_stack` (distinct real component names outermost-first) in addition
to `parent_id`/`children`; `source` is explicit `null` rather than an invented
path.

Every request other than transport-level parse failures must carry the token at
the top level. Auth is compared in constant time. P5.1 accepts one client at a
time, one request per line, and a maximum inbound line of 1 MiB. The server
thread parses/serializes; the UI thread only publishes an immutable snapshot
after each frame. The server never reads the live view/layout/semantics tree.

P5.1 error codes: `-32700 ParseError`, `-32600 InvalidRequest`,
`-32601 MethodNotFound`, `-32602 InvalidArgument`, `-32603 Internal`
(snapshot not ready), `-32001 Unauthorized`, `-32002 NotFound`,
`-32004 Unsupported`, `-32005 ResourceExhausted` (line too large).

### 2.1a `node.highlight`

`node.highlight` is a real live overlay, not a screenshot copy. The socket
thread resolves `node_id` against the published snapshot, queues the durable
key + bounds hint, and asks for one render. The UI thread resolves the node
again against that frame's live semantics tree, draws a 3px outline and/or a
translucent fill on its exact `device_bounds` into the real `ColorBuffer`
before `present`, and marks the request `applied` with the presented frame and
both logical/device bounds. It never sends input, changes focus, or mutates app
state/layout. It is independent of the P5.5 inspector selection and coexists
with the inspector layers.

Params: `node_id` (required unless clearing), `duration_ms` (1..60000, default
1500), `color` (`[r,g,b(,a)]` or `"#rrggbb"`, default `#ff4040`), `layer`
(`outline|fill|both`, default `both`). `{clear:true}` (or `node_id:"none"`)
clears the active highlight. A stale snapshot node returns typed `NotFound`
(`-32002`); malformed params return `InvalidArgument` (`-32602`).

Result `status` is the real UI-thread outcome: `applied` (drawn and presented),
`queued` (accepted but no frame completed before the bounded wait — no fake
success), `expired` (duration elapsed before the frame), `not_found` (the node
vanished before the UI-thread draw), or `cleared`. Expiry is wall-clock bounded
and the next UI tick forces one full present to erase the overlay. The GTK probe
takes baseline/after/clear/expiry screenshots, decodes the real PNGs, and
requires changed pixels inside the reported node bounds and the exact baseline
hash after clear/expiry.

### 2.2 P5.6 audit, perf ring, logs and event subscription

P5.6 keeps the same transport/auth/threading rules. All new payloads are built
from the immutable published snapshot plus host-owned bounded rings; no server
code reads the live app/tree and no ring grows without bound.

#### `audit.run`

Runs the real `ui_internal::semantics_audit` over a server-thread reconstruction
of the published semantics nodes (role/name/value/alt/level/states/actions,
bounds, clip, scroll ancestry, foreground/background, text size/weight). It does
not invent findings: a code appears only when the same rule fires on that data.

Params (all optional): `min_target` (>0), `preferred_target` (>0),
`contrast` (bool), `headings` (bool). Defaults are `24/44/true/true`.
Non-numeric/string or non-positive numeric values return `-32602
InvalidArgument`.

Result:

```json
{"passed":false,"errors":3,"warnings":2,"infos":0,"count":5,
 "options":{"min_target":24.0,"preferred_target":44.0,"contrast":true,"headings":true},
 "findings":[{"code":"UI-A11Y-007","severity":"error","node":"n12:1",
  "key":{"tag":0,"id":0},"test_id":"audit-low",
  "message":"text contrast is below the required ratio",
  "fix":"raise foreground/background contrast"}]}
```

Stable rule IDs: `UI-A11Y-001` missing accessible name, `-002` focusable without
role, `-003` focusable+disabled, `-004` clipped interactive target, `-005` below
minimum target, `-006` below preferred target, `-007` contrast, `-008` image
without alt/name, `-009` secure value leak, `-010` heading order, `-011`
duplicate key, `-012` duplicate test id, `-013` visible overflow of the inherited
clip/viewport (scroll descendants excluded). Severity is
`info|warning|error`; `passed` is true only when `errors == 0`.

#### `perf.stats` ring

The host keeps the last 120 real published frames under the same mutex as the
snapshot. `window` is an optional integer `1..120` (default 120); anything else
returns `-32602`.

```json
{"frame":42,"frame_count":43,"window":120,"capacity":120,"count":120,
 "latest":{...FrameStats...},"stats":{...same...},"host":{...},
 "summary":{"frame_us":{"p50":1.2,"p95":2.0,"p99":3.1},
            "render_us":{"p50":1.0,"p95":1.2,"p99":1.4},
            "present_us":{"p50":0.3,"p95":0.5,"p99":0.7},
            "layout_us":{"p50":0.1,"p95":0.2,"p99":0.3},
            "commands":{"p50":46,"p95":46,"p99":46},
            "damaged_pixels":{"p50":0,"p95":307200,"p99":307200}},
 "samples":[{"frame":42,"build_us":0.1,"layout_us":0.1,"paint_us":0.2,
   "present_us":0.3,"render_us":0.4,"frame_us":0.7,"commands":46,
   "layout_nodes":18,"nodes":18,"damaged_pixels":307200,
   "full_present":true,"partial_present":false}]}
```

`render_us = build+layout+paint`; `frame_us = render_us+present_us`;
`damaged_pixels = paint_bytes/4`; a partial present is a real paint with
`full_repaints == 0`. Percentiles are nearest-rank over the selected window.
The field names `latest` and `stats` are aliases for backward compatibility with
P5.1 clients.

#### `log.tail`

The host keeps the last 256 structured log records. `limit` is `1..256`
(default 50); `since` is an exclusive sequence number. Invalid values return
`-32602`. Levels are `trace|debug|info|warn|error`.

```json
{"count":2,"capacity":256,"dropped":0,"latest_seq":17,
 "records":[{"seq":16,"ts_ms":1765000000000,"level":"debug",
             "code":"frame.present","message":"frame presented","frame":42},
            {"seq":17,"ts_ms":1765000000001,"level":"error",
             "code":"PermissionDenied","message":"deliberate debug error","frame":43}]}
```

Real producers: every published frame (`frame.present`), each host error episode
(the actual `UiError` code/message, once), extra-window create/destroy,
accessibility-mirror signature changes, and debug-server start/stop. `node` is
present only for records with a real node id.

#### `events.subscribe`

One subscription per client connection. `kinds` defaults to all five categories
and must be a non-empty array of `frame|error|window|a11y|log`; unknown values
return `-32602`. The result is `{subscribed:true,kinds,since}`; `since` is the
cursor, which includes the latest queued event so a client sees current state
immediately. Notifications are newline-delimited JSON-RPC notifications:

```json
{"jsonrpc":"2.0","method":"events.event","params":{"seq":18,"kind":"frame",
 "frame":43,"code":"frame.present","build_us":0.1,"layout_us":0.1,
 "paint_us":0.2,"present_us":0.3,"render_us":0.4,"frame_us":0.7,
 "commands":46,"layout_nodes":18,"nodes":18,"damaged_pixels":0,
 "full_present":false,"partial_present":false}}
{"jsonrpc":"2.0","method":"events.event","params":{"seq":19,"kind":"error",
 "frame":43,"code":"PermissionDenied","message":"deliberate debug error"}}
```

`error` events carry the real host `UiError` code/message and a `node` only when
the host has one. `window` events carry `code` (`window.open|window.close`, plus
`window.focus` with the focused `w<index>:<generation>` as `message` on Win32)
and `message`; `a11y` events add `mirrored`/`total`; `log` events add `level`.
The event ring is bounded at 256. If a slow client misses entries, the server
emits one `events.dropped` notification `{count, next_seq}` and continues from
the oldest retained event. `events.unsubscribe` (alias `events.close`) returns
`{subscribed:false, was_subscribed, delivered}`; closing the socket also ends the
subscription. The socket thread streams/queues notifications; the host UI loop
only appends under a short mutex and is never re-entered by delivery.

### 2.2b P5.4c window selection and per-window targets

`window.list` reads the real host registry: stable `WindowId` strings
(`w<index>:<generation>`), title, `primary`, `mapped`, `focused`, logical
`bounds`, and the native `device` allocation. `window.focus` activates/raises a
live window and `window.close` closes an extra window (the host destroys its
real native toplevel); closing the primary quits the app, so that combination is
a typed `Unsupported` instead of an RPC that would kill the connection.
`window.open` is typed `Unsupported` because a new window needs app-provided
`WindowSpec`/content, not a host-invented empty toplevel. `window.focus` raises
the real native window and updates the host registry focused flag; on Win32 a
real primary/extra focus transition also emits a `window` event with code
`window.focus` and the focused window id as `message`; on GTK the
compositor may still choose not to hand keyboard focus to a background app on
some Wayland/X11 policies (the registry/event target is still deterministic).

Window targeting is additive: `window` (or `window_id`) accepts a stable
`w<index>:<generation>` string or a live index, and is supported by
`tree.snapshot`/`tree.find`/`node.inspect` (validates and annotates
`target_window`), `screenshot`, `audit.run`, `capture.start`, `input.*` and
`state.snapshot`/`state.restore` (validates the target; state itself is
process-global and already includes the registry). Omitted always means the
primary window. The socket thread validates the id against the latest published
registry; stale/closed ids are typed `NotFound`, malformed ids `InvalidArgument`,
and `window.focus/close` without an id `InvalidArgument`.

Extra-window trees and surfaces are host-specific. On GTK, extra windows share
the primary app tree/content in v1, so tree/find/inspect return the same nodes
(annotated with the target window's viewport/device); screenshot and capture of
an extra window resample the real primary frame to the extra toplevel's device
allocation, and audit uses the extra window's logical viewport over the shared
tree. On Win32, each extra window renders its own real semantics tree, layout
and `ColorBuffer`/DIB, so targeted tree/find/inspect/audit/screenshot/capture
and window-targeted input use that extra window's own state and device
allocation (capture of a missing/closed extra is typed `NotFound`/drops the
capture rather than substituting primary pixels). Input dispatches real events
with `event.window = target`; a command derived from that input keeps the same
window id. Per-window a11y is primary-only on both hosts (Win32 exposes no UIA
mirror and reports `a11y:false`). On GTK the IME bridge is primary-only, so IME
input targeting an extra is typed `Unsupported`; on Win32 IME bridge
focus/blur is per-window and edit-model preedit/commit/cancel require an active
edit model in the target window (otherwise typed `Unsupported`). Damage
tracking and screenshots are host-side frame data, not independent per-extra
compositor captures. These window RPCs are native debug-host features (GTK and
Win32): a headless run has the UiCtx registry but starts no TCP debug server,
so it exposes no window RPC.

### 2.3 P5.3 screenshot, overlay, capture and replay

P5.3 keeps the P5.1 transport/auth/one-client rules. Screenshot bytes come from
the host's real published `ColorBuffer`; the server thread only copies the
last published device frame. It never re-renders, runs layout, or mutates the
app. A screenshot waits (up to ~2.5s for pixels and ~900ms for the surface to
settle) and returns a typed `NotReady` error rather than a blank first frame.

#### `screenshot`

Params: `region?` (`[x,y,w,h]` or `{x,y,w,h}` in **device pixels**), `scale?`
(integer `1..4`, nearest-neighbour), `background?` (`[r,g,b(,a)]` or
`"#rrggbb"`, composites preserved alpha), `at_time?` (current frame time only;
historical times return `Unsupported`), `include_overlay?` (bool, default false).

Result fields: `png_base64` (valid PNG, standard Base64), `width`, `height`,
`frame` (the real frame the pixels came from), `hash` (FNV-1a 64-bit over the
output RGBA rows, 16 lowercase hex chars), `scale`, `overlay`, `png_bytes`.
Region is clipped to the surface; a region with no intersection returns
`InvalidArgument`; non-integer or out-of-range scale returns `InvalidArgument`.

Overlay pixels are drawn onto the screenshot copy only, so `include_overlay`
never changes the live buffer and the next screenshot without it returns the
original hash.

#### `overlay.set` / `overlay.get`

`overlay.set {kind, enabled, color?, alpha?}`. `kind` is one of `boxes`,
`layout`, `text`, `focus`, `damage`, `fps`, `semantics`, or `all`. `color` is
`[r,g,b(,a)]` or `"#rrggbb"`; `alpha` is `0..255`. Individual layers toggle
independently and the result echoes `{mask, layers, color}`. `overlay.get`
returns the current state. The overlay is a server-side drawing over real
published data: semantics/layout boxes, real layout baselines, focus/tab
order, real damage rects, real achieved fps, and semantics ids. It adds no GTK
widget, consumes no events, and does not alter layout or app state.

### 2.4 P5.5 live inspector overlay and panel

P5.3 `overlay.set` draws on the screenshot copy only. P5.5 adds a host-side
inspector that is composited into the **real** `ColorBuffer` before `present`,
so the live GTK frame, screenshots, and captures all contain the same overlay
pixels. `overlay.set`/`overlay.get` keep their P5.3 behaviour unchanged.

F12 toggles the inspector on the real GTK3 and Win32 hosts (macOS/WASM hosts
remain typed `Unsupported`). Escape closes it; both are consumed only while the
inspector owns them. When the inspector is enabled **and** `pick` is true, a
primary click selects the live semantics node under the pointer and is
consumed; the app receives no press/release for that gesture. When disabled
(or `pick:false`) input follows the normal host path with no interception.

Layers are a bit mask: `boxes` (semantic layout boxes), `layout` (real layout
rects), `text` (real baselines/metrics), `focus` (focus ring + focusable/tab
marks), `damage` (this frame's real damage rects), `fps` (achieved-fps bar),
`semantics` (node ids), `keys` (test ids), `tokens` (real theme/node colour
swatches), `clip` (inherited clip rects + clipped nodes), and `panel` (the live
inspector panel). The panel shows the selected node's key/tag/id, test id,
role, name, bounds, states, actions, parent/children, focus path, foreground/
background colours, the bounded host log ring, and a real frame-time graph; it
is drawn into the same RGBA frame with a built-in 5x7 raster font, not a second
widget tree or synthetic data.

The selection is stored by durable `Key` identity (hash/tag/id) with `test_id`
as the author fallback. A view rebuild that reissues `NodeId` generations keeps
the same selected node, and `inspector.get` reports the node resolved against
the current published snapshot.

#### `inspector.set`

Params: `enabled?` (bool), `layers?` (object of layer-name booleans, or
`"all"`/`"none"`), `pick?` (bool), `panel?` (bool), `select?` / `node_id?`
(node id `n<index>:<gen>` or exact test id), `select_test_id?`, `clear_selection?`
(bool), `color?` (`[r,g,b(,a)]` or `"#rrggbb"`), `alpha?` (`0..255`). Unknown
layers or a selection target absent from the live tree return `InvalidArgument`
(`-32602`). Any accepted change bumps a revision; the UI thread applies it on
the next debug tick and forces one clean full underlay raster before
compositing.

Result is the same shape as `inspector.get`: `{enabled, mask, layers, pick,
panel, revision, selected, key, test_id}`. `selected` is a real `node.inspect`-
shaped object extended with `child_count`, `focused`, the selected node's
`focus_path` (ancestors), the real focused-node `focus_chain`, and
`key_hash_hex`; it is `null` when nothing is selected. The top-level `key` is
16 lowercase hex characters (the same FNV identity the tree uses) and
`test_id` is the exact author test id, so an agent can copy either without
parsing the node object.

#### `inspector.get`

Returns the same shape. `frame`/`fps` are the real published frame and measured
achieved rate. No tree state is mutated by reading.

Capturing inspector evidence: the GTK probe runs the real app, toggles F12,
picks `debug-entry` by pointer, asserts the selected test id/key, steps a frame
to prove keyed selection survives, then closes with Escape and asserts the
underlay PNG hash is restored. `scripts/ui_debug_probe.py --artifact-dir DIR`
writes the real `inspector-on.png`, `inspector-picked.png`, and
`inspector-off.png` frames.

#### `capture.start` / `capture.stop`

`capture.start {path, fps?, max_frames?, include_input?, include_screenshots?}`.
Writes are confined to the configured root (`CHEMICAL_UI_CAPTURE_ROOT`, an
absolute path; on Windows read through the wide UTF-16 environment API so
non-ASCII directory names work). Relative paths are resolved under the root; absolute paths and
`..` segments must stay under it; escapes return `PermissionDenied`. Existing
symlink components (including the final capture/frames directory) are rejected
with `PermissionDenied`, and the created directory is re-checked with
`realpath()` against the canonical root. One capture at a time (`Busy`).
`max_frames` is `1..300` (default 16); memory is bounded at 128 MiB of real RGBA
and 4096 input records. `fps=0` (default) captures every published frame; the
frame stream includes frame index, wall time, device size, FNV-1a hash and
optional PNG.

`capture.stop {}` returns `{capture_id, stopped, path, frames, png_files,
inputs, dropped, input_dropped, manifest, inputs_file}` and writes:

- `manifest.json` — capture id, frame list (`seq, frame, ts_ms, width, height,
  hash, png`), input list, include flags, drop counts;
- `inputs.jsonl` — one input record per line;
- `frames/frame-<seq>.png` — real encoded RGBA frames (unless
  `include_screenshots:false`).

Input records carry `seq`, `ts_ms`, `frame`, `kind`
(`press|release|move|key_down|key_up|text|command|window|action`), coordinates,
button, key code, command id, window, text, `test_id`, node id, and the
`result_frame`/`result_hash` of the first new frame after the input. Secure text
is redacted by the host before it reaches this hook.

#### `capture.replay`

`capture.replay {capture_id?}` replays the retained input stream against the
same live app through the normal `action.invoke` path. Each replayable input
(`action`/`press` with a live `test_id`) is replayed, then the server waits for
the next published frame and hashes its real pixels. The comparison is exact
against the captured `result_hash`. Non-replayable inputs (pointer/key records
without a stable test id) are reported as `skipped` with a reason; any skip or
mismatch sets `review:true`. P5.3 never reports a fake equality: `exact` counts
only byte-hash matches, and `deterministic_subset == exact`.

P5.3 error codes add `-32006 NotReady` and `-32007 Busy`. Screenshots are
returned inline; responses are bounded at 16 MiB of Base64 (larger surfaces
return `ResourceExhausted`, and `png.chunk` remains future work).

### 2.4 P5.2 input, frame, clock and animation

The debug server validates and queues each gesture in `DebugShared`; the GTK
thread drains the bounded FIFO queue (32 records per 50 ms tick) and dispatches
through the **normal** `headless_dispatch_event` hit-test/focus/command path.
The server thread never calls an app callback and never dispatches an event.

#### Targets

Every `input.*` method accepts one of:

- `node_id`: an opaque `n<index>:<generation>` from a snapshot.
- `test_id`: a stable `test_id`; resolved again against the live semantics tree.
- `key`: the decimal identity hash from `node.key.hash`, or `"<tag>:<id>"`.
- explicit logical `x`,`y` (and `to_x`,`to_y` for drag).

A node target wins over explicit coordinates. The UI thread resolves the live
bounds at dispatch time (test_id first, then generation-checked index, then the
snapshot center/coordinates) and multiplies logical coordinates by the host
scale. A stale target returns typed `NotFound`; no event is fabricated.

Pointer methods: `input.click`, `input.double_click`, `input.move` (alias
`input.hover`), `input.press`, `input.release`, `input.drag`, `input.scroll`,
and the generic `input.pointer {type:"down|up|move|click|double_click|drag|scroll", ...}`
alias.
Params add `button` (`1..3`), `dx`/`dy` for scroll and `to_x`/`to_y` (or
`x2`/`y2`) for drag. Double-click emits two real press/click sequences with
explicit virtual event times (120 ms apart), so the state is a real
`DoubleClick`, not a fabricated flag.

`input.key {code|key|keycode, action?, text?, modifiers?}`: `action` is
`down|up|tap` (default tap); `code` accepts `Tab`, `Enter`, `Escape`, `Space`,
`Backspace`, `Delete`, arrows, `Home`, `End`, `PageUp/PageDown`, `F1..F24`, a
single printable character, and `Ctrl/Shift/Alt/Meta` chords. Printable input
also emits the real `TextInput` event so the edit model receives text.

`input.text {text}` focuses the target (via a real press/release) and dispatches
`TextInput`. `input.ime {action:"preedit"|"commit"|"cancel"|"focus"|"blur",
text?, caret?}` drives the real `UiCtx` edit model (preedit/commit/cancel) or
the host IME bridge (focus/blur). With no active edit model or bridge the result
is typed `Unsupported` (`-32004`), never a synthetic composition. `input.touch`
is typed `Unsupported` because the native GTK and Win32 hosts have no touch
source.

Result (input methods):

```json
{"accepted":true,"queued":true,"completed":true,"seq":7,"frame":42,
 "status":"applied","waited_ms":3}
```

`status` is `applied|pending|not_found|invalid|unsupported`. `completed:false`
means the gesture was accepted but the bounded wait elapsed. Invalid targets
return `-32602`, a stale node `-32002`, a full bounded queue (`256`) `-32007`
Busy, and unsupported sources `-32004`. `input.status {seq}` returns
`{seq,completed,status,frame}` from a bounded 64-result ring.

#### `frame.step`

`frame.step {}` requests exactly one render+present on the UI thread. The tick
sets `dirty`/full present and the next publish marks the request complete:

```json
{"accepted":true,"queued":true,"completed":true,"seq":3,"frame":43,"waited_ms":16}
```

`completed:false` means the present did not happen within the 2 s wait.

#### `wait.idle`

`wait.idle {timeout_ms?:1..10000}` waits on the host condition variable until:
the input queue is empty, no action is pending, no animation is progressing, no
frame step is outstanding, and the last render is not dirty. It returns
`{frame, stable, pending, waited_ms, anim_active, dirty, input_completed_seq}`.
`stable:false` is a timeout result, not an error; a busy loop is never used.

#### `clock.*` and `animation.*`

The native host's time is the deterministic **virtual** frame clock (`16 ms`
per rendered frame, or `0` with `--ui-fixed-time`). P5.2 controls that real
timeline; it does not claim wall-clock control.

- `clock.get` / `clock.state` → `{source:"host-virtual-clock", time_ms, paused,
  rate, applied, completed, frame, seq}`.
- `clock.pause` / `clock.resume` → freeze/resume the timeline and render once.
- `clock.step {advance_ms}` / `clock.set {time_ms, rate?}` → seek/advance the
  virtual time and render.
- `animation.state` → `{source, time_ms, paused, rate, active, entries, frame}`.
- `animation.pause|resume|seek|step` control the same host timeline that the
  animation core samples, because the core deliberately has no separate clock.
  They are real time control (not fabricated animation state); `animation.seek`
  is `clock.set` and `animation.step` is `clock.step`.

---

## 3. CLI

`chemical ui` is a self-built Chemical app (cached) launched by a tiny compiler
shim (`scripts/ui-cli.sh` builds `lang/tests/ui_cli` with the same
`TCCCompiler`; no second compiler binary). The frozen full command surface is:

| Command | Purpose |
|---------|---------|
| `run [app] [--watch] [--debug] [--headless] [--renderer=cpu\|gpu]` | build/run/attach |
| `tree [--json] [--depth N] [--window ID]` | snapshot |
| `inspect <key\|test_id\|node_id>` | node details |
| `click <selector> [--index N]` / `type <selector> "text"` / `key <chord>` | act |
| `hover/drag/scroll <selector> …` | gestures |
| `shot --out FILE [--frame N] [--at MS] [--scale F] [--theme …] [--window ID]` | screenshot |
| `windows` / `window list\|focus\|close\|open` | real window registry/targeting |
| `record --out DIR [--fps N] [--seconds S]` / `replay DIR` | capture |
| `diff A.png B.png [--max-diff-pixels N] [--yiq F]` | visual diff |
| `audit [--json]` / `bench [--json]` / `test [--filter]` | gates |
| `mcp` | MCP stdio adapter |
| `relay` | WASM WebSocket bridge |
| `catalog [--json] [--search Q]` / `tokens [--json]` | discoverability |
| `fonts add/list/remove` | cache management |

Selectors: `role=button name="Save"`, `test_id=save`, `key=action.save#12:0`,
`node=n12:3`, `within=...`. Exit codes: 0 success, 2 usage, 3 not found,
4 app/protocol error, 5 timeout, 6 gate failure. Every command prints exactly
one JSON object per line by default (`{"ok":true,"command":…,"result":…}` or
`{"ok":false,"command":…,"error":{…},"exit_code":N}`); `--human` selects a
short summary instead. Machine mode never logs to stdout.

### 3.1 P5.4a implemented CLI

The first CLI release is built and tested end-to-end against the real debug
server. `scripts/ui-cli.sh build` compiles `lang/tests/ui_cli` (TCC, cached) and
`scripts/ui-cli-probe.sh` / `scripts/ui-test.sh --filter cli` drive the real
`lang/tests/ui/debug_app`.

Implemented commands:

| Command | Real server method |
|---------|--------------------|
| `run <app> [app args]` | launches the app, discovers `chemical-ui-<pid>.json`, waits for `hello` to succeed (a published frame), prints `{pid,port,token,protocol,started_ms,exe}` |
| `hello`, `info` | `hello`, `app.info` |
| `snapshot` / `tree` | `tree.snapshot` |
| `find --role\|--name\|--label\|--test-id` | `tree.find` |
| `inspect <selector>`, `action <selector>` | `node.inspect`, `action.invoke` (press actions) |
| `click <selector> [--button N]` | `input.click` (real press/release through the host path) |
| `type <selector> <text>`, `key <chord>` | `input.text`, `input.key` |
| `hover <selector>`, `drag <selector> --to X,Y`, `scroll <selector> --dy N` | `input.move`, `input.drag`, `input.scroll` |
| `frame step` | `frame.step`; real render+present |
| `screenshot\|shot --out FILE [--scale 1..4] [--overlay]` | `screenshot`, Base64 decoded and written to a real PNG |
| `audit` | `audit.run`; exits 6 when `passed:false` |
| `perf` / `bench [--window N]` | `perf.stats` (perf `--window` remains the sample-ring size) |
| `windows`, `window list\|focus <id>\|close <id>\|open` | `window.list/focus/close/open` |
| `--window ID` on snapshot/find/inspect/screenshot/click/type/key/hover/drag/scroll/audit/capture/state | real window-targeted RPCs (omitted = primary) |
| `wait idle [--timeout-ms N]` | `wait.idle` (host settle, exits 5 on timeout) |
| `clock get\|pause\|resume\|step MS\|set MS` | `clock.*` (the host's real virtual timeline) |
| `animation state\|pause\|resume\|seek MS\|step MS` | `animation.*` |
| `capture start\|stop\|replay`, `record --out DIR` | `capture.start/stop/replay` |
| `log [--limit N] [--since SEQ]`, `events [--count N] [--wait-ms N]` | `log.tail`, `events.subscribe` + notification reads |
| `diff A.png B.png [--max-diff-pixels N]` | scripts/ui-diff.py; real decoded pixels, FNV-1a, changed count/bbox; exits 6 over the gate |
| `mcp` | scripts/ui-mcp.py; real MCP stdio server over `ui_cli` (see §3.2) |
| `shutdown` | `shutdown`; waits for discovery removal |
| `capabilities` / `contract` | local contract advertisement checked against `contracts/protocol.json` |

Common connection flags: `--pid N` (discovery by process), `--discovery FILE`,
or explicit `--port N --token T`; `--timeout-ms` (discovery/idle/shutdown) and
`--rpc-timeout-ms` (per request). With no selector, the CLI uses the only
discovery record and refuses to guess when several exist.

### 3.2 P5.4b MCP stdio adapter

`scripts/ui-cli.sh mcp` builds the CLI (build output goes to stderr) and starts
`scripts/ui-mcp.py`, a real MCP server over newline-delimited JSON-RPC on
stdin/stdout. It uses only the Python standard library and every tool drives
the real `ui_cli` process/socket. Stdout carries only MCP messages; diagnostics
go to stderr.

Handshake: `initialize` (protocol versions `2024-11-05`, `2025-03-26`,
`2025-06-18`; capabilities `{tools:{listChanged:false},logging:{}}`),
`notifications/initialized`, `ping`, `tools/list`, `tools/call`, and
`logging/setLevel`. Unknown methods return `-32601`; malformed params return
`-32602`. A tool failure is a normal MCP result with `isError:true` and a JSON
payload containing the CLI `exit_code` and typed `error.code`; it is never a
fabricated success.

Tools (high-level, not one per RPC):

| Tool | Real operation |
|------|----------------|
| `ui_launch`, `ui_attach`, `ui_capabilities` | `run` (discovery + first frame), `hello`, `capabilities` |
| `ui_snapshot`, `ui_find`, `ui_inspect` | `tree.snapshot`, `tree.find`, `node.inspect` |
| `ui_act` | `click`, `hover`, `drag`, `scroll`, `type`, `key`, `action` (real input path) |
| `ui_wait`, `ui_clock` | `wait.idle`, `clock.*`/`animation.*` |
| `ui_screenshot`, `ui_capture` | `screenshot` (optional MCP image block), `capture.start/stop/replay` |
| `ui_audit`, `ui_perf`, `ui_log`, `ui_events` | `audit.run` (exit 6 is a failed tool result), `perf.stats`, `log.tail`, `events.subscribe` |
| `ui_diff` | scripts/ui-diff.py over two real PNGs |
| `ui_shutdown` | `shutdown` + discovery removal |
| `ui_state`, `ui_window_list`, `ui_window_focus`, `ui_window_close`, `ui_window_open` | real `state.snapshot/restore` and `window.list/focus/close`; open is typed `Unsupported` (app-owned content) |
| `ui_relay`, `ui_gpu`, `ui_fonts`, `ui_catalog` | typed `Unsupported` with a precise reason |

`ui_state` is real (P5.7) and accepts an optional `window` target for
validation. `ui_window_list/focus/close` drive the real native registry;
`ui_window_open` remains typed `Unsupported` because the app must own the new
window's content. `ui_relay` is unsupported because the native GTK host has no
WASM DOM bridge or WebSocket relay transport. GPU/font/catalog RPCs are not
implemented by the native debug host.

### 3.3 `diff`

`diff A.png B.png [--max-diff-pixels N]` decodes both PNGs (stdlib zlib; 8-bit,
non-interlaced), expands them to RGBA, and compares every pixel. Output:

```json
{"width":640,"height":480,"channels_a":4,"channels_b":4,
 "total_pixels":307200,"changed_pixels":42,"changed_ratio":0.000137,
 "max_channel_delta":255,"identical":false,
 "changed_bbox":{"x":20,"y":30,"w":16,"h":12},
 "hash_a":"…","hash_b":"…"}
```

Hashes are the same UI FNV-1a seed the screenshot server uses, so `hash_a`
matches the `screenshot.hash` field for a server PNG. `--max-diff-pixels` is a
real gate: exit 6 when the changed count exceeds it. There is no perceptual or
metadata shortcut.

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

### 3.4 P5.4c window selection evidence

`scripts/ui-cli-probe.sh --tcc` and `scripts/ui-mcp-probe.sh --tcc` launch the
real debug app with `--extra-window`, then verify: `window.list` shows both
windows with stable ids/primary/mapped/focused/device bounds; `window.focus`
changes the published focused flag; a targeted screenshot of the extra window
returns its real device size and pixels distinct from the primary; audit uses
the extra viewport and reports the target id; window-targeted click reaches the
app (`extra_commands` in the opt-in `StateHook`) and a targeted capture records
extra-device frames plus input records carrying the extra window index; closing
the extra makes its id stale (`NotFound`); primary close is typed `Unsupported`;
opening is typed `Unsupported`. The existing native GTK multi-window test still
covers primary/last-window close quitting the app.
