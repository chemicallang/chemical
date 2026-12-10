# P5.1 addendum — real `node.highlight`, source/component metadata

**Packet:** P5.1 · **State:** review (not done) · **Date:** 2026-12-09
**Branch:** `main` · changes uncommitted · no commit/tag/push.

This addendum records the remaining feasible P5.1 work. P5.1 stays `review`:
the native TCP server is real, but the cross-platform transport abstraction
(WebSocket/WASM DOM relay) is still absent and was not faked.

## Implemented

### 1. `node.highlight` is a real live overlay

- Params: `node_id`, `duration_ms` (1..60000, default 1500), `color`
  (`[r,g,b(,a)]` or `#rrggbb`, default `#ff4040`), `layer`
  (`outline|fill|both`, default `both`), or `{clear:true}`.
- The socket thread resolves the published `node_id`, copies its durable `Key`
  + snapshot index, queues the request, and asks for one render. It never
  touches GTK state.
- `gtk_debug_tick` notices queued work/expiry and schedules a real draw. In
  `host_render`, `highlight_prepare` resolves the durable key against the fresh
  semantics tree, then `highlight_draw` paints the exact `device_bounds` into
  the real RGBA `ColorBuffer` after the underlay (and after the P5.5 inspector,
  when enabled), before `present`. The host forces one full present for the draw
  and for the expiry-clear frame.
- Expiry is wall-clock bounded. The next UI tick after expiry schedules the
  clean frame that removes the pixels. No input/focus/state/layout path is
  touched; the inspector selection is independent.
- Results are real UI-thread outcomes: `applied`, `queued` (accepted but no
  frame completed inside the bounded wait — never a fake success), `expired`,
  `not_found`, or `cleared`, with `seq`, `node_id`, `frame`, logical/device
  bounds, `duration_ms`, `expires_in_ms`, `active`, `layer`, `color`.
- Stale snapshot ids return typed JSON-RPC `NotFound` (`-32002`); malformed
  params return `InvalidArgument` (`-32602`). If the node disappears between
  the snapshot and the UI-thread draw, the result says `not_found`.

### 2. Real component metadata; source stays explicit null

Inspected `SemanticsNode`, `Semantics`, `ViewBuilder` meta, and source plumbing:

- `Semantics`/`SemanticsNode` had no source location and `AuditFinding.source`
  is always `None<SourceLocation>`; compiler locations are not carried into the
  UI tree. No file/line/column is invented: every node record publishes
  `"source":null` and `node.inspect` documents it as unavailable.
- `ViewBuilder` really carries `component_root` and (for a component root)
  the author-visible component name in `slot_name`. `SemanticsNode` now carries
  `component` + `component_root`, populated while visiting the real view
  hierarchy. `DebugNode` publishes `component`/`component_root`, and
  `node.inspect` publishes `component_stack` (distinct names outermost-first).
- `test_id` was already real and remains published unchanged.
- The debug probe app now wraps its action button in a real
  `ViewBuilder.component("DebugPanel")` + slot; the probe asserts
  `node.inspect.component == "DebugPanel"` and
  `component_stack == ["DebugPanel"]`.

### 3. `ui_cli` / MCP

- `ui_cli highlight <selector> [--duration-ms N] [--color HEX]
  [--layer outline|fill|both]` and `ui_cli highlight --clear` call the real RPC
  and keep typed failures.
- MCP tool `ui_highlight` wraps the same CLI verb.
- Capability/contract advertisements include `node.highlight`, `highlight`, and
  `ui_highlight`.

## Pixel evidence (real sockets, decoded PNGs)

Both backends produced the same deterministic result on the real frame:

| Backend | Node/frame | Device bounds | Changed pixels | Changed inside bounds | Baseline hash | Highlight hash |
|---|---|---|---:|---:|---|---|
| TCC | `n6:47` / 49 | `{x:32,y:120,w:360,h:88}` | 31680 | 31680 | `5209ad55f9102839` | `bc43069f79becc20` |
| LLVM | `n6:53` / 55 | `{x:32,y:120,w:360,h:88}` | 31680 | 31680 | `5209ad55f9102839` | `bc43069f79becc20` |

After `{clear:true}` and after the 120 ms expiry frame, both backends restored
exactly `5209ad55f9102839` (logged in `p51-highlight-{tcc,llvm}.log`). No changed
pixel fell outside the reported node bounds (6 px tolerance for the 3 px
stroke); the highlight did not change the whole frame. The probe falls back to a
region comparison (zero changed pixels inside the node bounds) if an unrelated
caret/focus transition changes pixels elsewhere between the baseline and the
clear frame; it never accepts leftover highlight pixels.

## Verification

| Command | Result | Log |
|---|---|---|
| `ui-test.sh --tcc --filter debug` | PASS | `p51-debug-tcc.log` |
| `ui-test.sh --llvm --filter debug` | PASS | `p51-debug-llvm.log` |
| direct `ui_debug_probe.py` TCC | PASS + pixel hashes above | `p51-highlight-tcc.log` |
| direct `ui_debug_probe.py` LLVM | PASS + pixel hashes above | `p51-highlight-llvm.log` |
| `ui-test.sh --tcc --filter semantics` | PASS | `semantics-tcc.log` |
| `ui-test.sh --llvm --filter semantics` | PASS | `semantics-llvm.log` |
| `ui-test.sh --tcc --filter cli` | PASS (87 checks) | `cli-tcc.log` |
| `ui-test.sh --tcc --filter mcp` | PASS (122 checks, 25 tools) | `mcp-tcc.log` |
| `ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc-p51.log` |
| `ui-test.sh --llvm --filter gtk` | PASS | `gtk-llvm-p51.log` |
| `ui-test.sh --tcc --filter a11y` | PASS | `a11y-tcc-p51.log` |
| `ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `ui-test.sh --llvm --filter uitest` | PASS | `uitest-llvm.log` |
| `ui-test.sh --tcc --contract-check-only --filter contract` | PASS | `contract-tcc.log` |
| `ui-test.sh --llvm --contract-check-only --filter contract` | PASS | `contract-llvm.log` |
| `ui-lint.sh` | PASS (0 findings) | `lint-p51.log` |
| `ui-api-index.sh --check` | PASS (486 decls) | `api-index-p51.log` |
| `ui-catalog.sh --check` | PASS (73 components) | `catalog-check-p51.log` |
| `ui-verify.sh --self-test` | PASS (107 manifests) | `verify-p51.log` |
| `ui-docs-check.sh` | PASS | `docs-check-p51.log` |

The debug probe also re-checked P5.3 screenshots/overlay/capture/replay and
P5.5 inspector toggles/pick/restore in the same run; no regressions were
observed (one LLVM P5.5 hash flake occurred once and passed on an immediate
rerun; the status already documents that host flakiness).

## Snapshot benchmark

The 10k synthetic tree now serializes the additional real metadata:
`component`, `component_root`, and `source` (null). Measured on this machine:
TCC `snapshot 6.6–10.9 ms`, JSON `48–150 ms` for `6,923,990` bytes; LLVM
`snapshot 5.5–7.8 ms`, JSON `47–53 ms` for the same bytes. The status bench
field is updated with the measured range. The tree response remains uncapped
(a real limit; documented, not changed here).

## Remaining / limits (why P5.1 is still review)

- No WebSocket/WASM/DOM transport abstraction and no WASM relay; native TCP
  only. Not faked.
- GTK/Linux host only; headless does not start the server.
- One live highlight at a time, one node, bounded 1..60000 ms.
- No compiler source locations in the UI tree; `source` is explicitly null.
- 10k tree response is still uncapped.
