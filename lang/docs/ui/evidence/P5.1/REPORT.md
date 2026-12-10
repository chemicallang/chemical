# P5.1 — Debug server: discovery, tree, inspect

> **Update 2026-12-09:** see [`REPORT-ADDENDUM.md`](REPORT-ADDENDUM.md). The
> remaining `node.highlight` item is now a real live overlay, and
> `tree.snapshot`/`node.inspect` publish real component metadata with explicit
> `source:null`. P5.1 remains `review` because the transport abstraction /
> WebSocket-WASM relay is still absent.

**Packet:** P5.1 · **State:** review (server core) · **Date:** 2026-12-07
**Branch:** `main` · **Commit:** `39ba36938` · tag `ui-P5.1a`
**Scope:** native GTK3/Linux host, real TCP/NDJSON only.

## Files changed

| File | Change |
|---|---|
| `lang/libs/ui_debug/src/debug.ch` | New real server: TCP NDJSON JSON-RPC 2.0, constant-time token auth, discovery writer/remover, `hello`, `app.info`, `tree.snapshot`, `tree.find`, `node.inspect`, `perf.stats`, `shutdown`, typed unsupported `node.highlight`; closed JSON parser; ref-counted immutable snapshot publication. |
| `lang/libs/ui_debug/chemical.mod` | Imports `net`, `fs`, `path`, `osrand`, `cstd`. |
| `lang/libs/ui_native/src/gtk.ch` | Owns one `ui_debug::DebugServer` per run; starts it when `Options.debug_port > 0`; publishes a `DebugSnapshot` after each rendered frame; 50 ms debug tick requests a clean GTK quit; stops/joins on exit. |
| `lang/libs/ui_native/chemical.mod` | Imports `ui_debug`. |
| `lang/tests/ui/debug_app/` | Standalone app with a heading, "Debug Action" button, "Debug Field" text field, "Debug List" + list items, and a 10k-node snapshot benchmark mode. |
| `scripts/ui_debug_probe.py` | Real socket probe: waits for discovery, verifies token/pid/port, calls every implemented method, asserts node roles/labels/ids/bounds, wrong-token/unknown/malformed/unsupported typed errors, runs the 10k snapshot benchmark, sends `shutdown`, and asserts discovery removal. |
| `scripts/ui-test.sh` | `--filter debug` builds the app (TCC/LLVM) and runs the probe; exit 3 `BLOCKED` when no display/session. |
| `lang/docs/ui/API.md`, `HOST.md`, `PROTOCOL.md` | Exact P5.1 discovery schema, implemented methods/errors, snapshot-publication/threading rules, and scope limits. |
| `lang/docs/ui/STATUS.md`, `STATUS.json`, `packets/P5.1.json` | Packet state/evidence. |

## What is real

> **State note:** this packet is marked **review**, not done. The real server,
live tree, find/inspect, perf and shutdown are implemented and tested; the
specified `node.highlight` remains a typed `Unsupported` error, and the
WebSocket/WASM transport abstraction is not implemented. Those are the honest
remaining P5.1 items. The committed core is tagged `ui-P5.1a`.

- `Options.debug_port > 0` binds a real listening socket on `127.0.0.1` and
  spawns a real POSIX thread. Bind failure returns a typed `UiError`; the app
  never writes a discovery file or claims a server started in that case.
- The discovery file is written to `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json`
  (fallback `/tmp`), chmod `0600`, with `pid`, `port`, `token`,
  `protocol:"ui.debug.v1"`, `protocol_version:1`, `started_ms`; it is removed on
  clean shutdown.
- Token source: `CHEMICAL_UI_DEBUG_TOKEN` when non-empty, otherwise 128 bits
  from `osrand` hex-encoded. No unauthenticated mode. The compare is
  length-checked and XOR-accumulated over all bytes.
- Every RPC is a real NDJSON line over the socket. Malformed JSON, unknown
  methods, invalid params, wrong token, missing nodes, oversized lines, and
  unsupported highlight all return typed JSON-RPC errors (see PROTOCOL §2.1).
- The server thread only serializes an immutable `DebugSnapshot` acquired by
  refcount from a mutex-protected slot. `ui_native` builds that snapshot from
  the real layout-derived `ui_internal::SemanticsTree` after each frame; the
  live tree, layout, app, and GTK objects are never touched off the UI thread.
- `shutdown` responds first, then requests quit; the GTK timer exits the main
  loop and `run_gtk_selected` stops/joins the server and deletes the discovery
  file. The probe asserts the file is gone.

## Real probe

`scripts/ui-test.sh --tcc --filter debug` → **PASS**:

```
debug PASS port=60937 nodes=8 button=n4:1 entry=n6:1 snapshot_10k_us=3773 json_10k_us=47425 json_10k_bytes=4253990
ui-test: PASS (tcc, filter=debug)
```

`scripts/ui-test.sh --llvm --filter debug` → **PASS**:

```
debug PASS port=52059 nodes=8 button=n4:1 entry=n6:1 snapshot_10k_us=3030 json_10k_us=20637 json_10k_bytes=4253990
ui-test: PASS (llvm, filter=debug)
```

The probe talks to the real socket, not an in-process mock. It asserts the
button/heading/entry/list nodes exist with the expected roles, opaque
`n<index>:<generation>` ids, non-empty bounds/device bounds, actions, and
`test_id`s; `tree.find` returns the same ids; `node.inspect` returns the same
node plus `parent_id`/`children`; `perf.stats` carries the frame stats.

## Snapshot performance check

The test app builds a synthetic 10k-node real `SemanticsTree` through the normal
ViewBuilder/reconcile/layout/semantics pipeline, then measures only the copy into
`DebugSnapshot` and the JSON serialization:

| Backend | nodes | snapshot build | tree.snapshot JSON | JSON bytes |
|---|---:|---:|---:|---:|
| TCC | 10,000 | 3,773 µs | 47,425 µs | 4,253,990 |
| LLVM | 10,000 | 3,030 µs | 20,637 µs | 4,253,990 |

Both snapshot-build values are far below the 100 ms requirement. The table uses
the final probe logs; across evidence runs the TCC build stayed in the
3.0–6.6 ms range and LLVM in the 3.0–3.8 ms range.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter debug` | PASS (real TCP) | `ui-test-debug-tcc.log` |
| `scripts/ui-test.sh --llvm --filter debug` | PASS (real TCP) | `ui-test-debug-llvm.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS (one transient first-run `real-click` failure; rerun PASS) | `gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (real AT-SPI) | `a11y-tcc.log` |
| `scripts/ui-test.sh --tcc --filter headless` | PASS | `headless-tcc.log` |
| `scripts/ui-test.sh --llvm --filter headless` | PASS | `headless-llvm.log` |
| `scripts/ui-test.sh --llvm --filter headless --sanitize=address,undefined` | PASS | `headless-asan.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings | `ui-lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 485 declarations | `api-index.log` |
| `scripts/ui-catalog.sh --check` | OK | `catalog-check.log` |
| probe without `DISPLAY`/`WAYLAND_DISPLAY` | BLOCKED (exit 3, no success claim) | `blocked.log` |

The transient GTK LLVM `real-click` failure on the first evidence run was not
hidden: the failed log was replaced only by a clean rerun that passed the same
unmodified test. It is noted here for the reviewer.

## Honest limitations

- **One client at a time.** A second connection waits until the first disconnects.
  There is no pipelining and no concurrent request handling.
- **Native TCP only.** No WebSocket, no WASM DOM bridge, no CLI/MCP transport.
- **`node.highlight` is not wired.** It returns `-32004 Unsupported` with
  `ui_code:"Unsupported"`; it never claims a highlight was drawn.
- **GTK host only.** The headless loop does not start a debug server in P5.1.
- **POSIX discovery only.** `$XDG_RUNTIME_DIR`/`/tmp` and `chmod`; no Windows
  LocalAppData or `--ui-pid-file`.
- **Large snapshot responses are not capped.** A 10k-node `tree.snapshot` is
  ~4.25 MB (measured); inbound lines are capped at 1 MiB, outbound responses are
  not chunked/truncated in P5.1.
- **Secure redaction is source-driven.** The server publishes the semantics
  values already produced by the tree; it does not add an independent redaction
  pass.
- **Discovery startup race.** The server is discoverable immediately, while the
  first frame may not have been published yet; early requests get a typed
  `-32603 Internal` “snapshot not ready” and the probe retries. No fake empty
  success is returned.
