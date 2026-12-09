# P5.5 — In-app inspector overlay

**Packet:** P5.5 · **State:** done · **Date:** 2026-12-09
**Branch:** `main` · **Commit:** `d5e2d0e66` · tag `ui-P5.5` · **Scope:** native
GTK3/Linux host, real TCP/NDJSON, real `ColorBuffer` pixels.

## What is real

- **Live overlay, not screenshot-only.** `ui_native` calls
  `DebugServer.render_live` after rasterisation and before `host_present`. The
  inspector pixels are drawn into the same RGBA `ColorBuffer` the GTK window
  presents, so the live frame, `screenshot`, and `capture` agree. While the
  inspector is on the host forces one clean full underlay raster per rendered
  frame (no ghosting from a previous overlay) and presents the full frame.
- **Layers** (real live data, mask exposed by `inspector.set/get`): semantic
  layout boxes, real layout rects, real text baselines/metrics, focus ring +
  focusable/tab-order marks, this frame's real damage rects, achieved-fps bar,
  node ids, author test ids, real theme/node foreground-background swatches,
  inherited clip rects and clipped-node marks, and the panel.
- **Panel.** A real right-side panel is drawn into the same frame with a
  built-in 5x7 raster font (no second GTK widget, no fake rows). It shows the
  selected node's key/tag/id, test id, role, name/value/description, bounds,
  states, actions, parent/child count, ancestor path and the real focused-node
  chain, foreground/background swatches, the last three real host log codes,
  and a real frame-time graph
  from the same bounded perf ring `perf.stats` reads.
- **Pick / highlight.** F12 toggles, Escape closes. With the inspector enabled
  and `pick` on, a primary click selects the deepest live semantics node whose
  bounds contain the pointer and is consumed (app receives no press/release);
  clicks on the panel are consumed without changing selection. Selection is
  painted as a magenta highlight on the live frame. With the inspector off or
  `pick:false`, input follows the existing host path with no interception.
- **Selection durability.** `inspector.get` resolves the stored
  `(key hash, tag, id)` against the current snapshot (test id fallback). A
  rebuild that reissues `NodeId` generations still reports the same key/test id.
- **Protocol.** `inspector.set {enabled?, layers?, pick?, panel?, select?,
  select_test_id?, clear_selection?, color?, alpha?}` and `inspector.get`
  return the real mask/layers/pick/panel/revision and the selected
  `node.inspect`-shaped object plus top-level `key` (16 hex chars) and exact
  `test_id`. Unknown layers and non-live select targets return `-32602`.
- **CLI / MCP.** `ui_cli inspector get|set|on|off` and the MCP `ui_inspector`
  tool drive the same real methods; `inspector get` prints the selected
  key/test id for copying.

## Real probe assertions

`scripts/ui_debug_probe.py` now (in addition to all P5.1/P5.2/P5.3/P5.6 checks):

1. `inspector.get` starts disabled with the full layer object.
2. `input.key code=F12` enables it (same transition as the raw GDK F12 filter).
3. A real screenshot after `wait.idle` has a different hash and real changed
   pixels versus the immediately preceding full baseline.
4. `tree.snapshot` gives `debug-entry` bounds; `input.click` at its centre
   selects it; `inspector.get` reports `test_id=debug-entry` and a non-empty
   key.
5. `frame.step` + `wait.idle` do not change the selected key/test id.
6. Escape disables it; a new full frame restores the exact baseline PNG hash.
7. `inspector.set` with a layer object, `pick:false` and `select=debug-action`
   applies the real mask and selects the node without F12.
8. Unknown layer and unknown selection return `-32602`.

Final probe line (TCC, artifacts written by the same run):

```
debug PASS ... screenshots=5 overlay_changes=1 ... inspector_toggles=2
inspector_picks=1 inspector_shots=4 ... replay_exact=2 replay_review=False
```

Real artifacts (`--artifact-dir lang/docs/ui/evidence/P5.5`):

| File | Size | UI-FNV | SHA-256 (first 16) |
|---|---|---|---|
| `inspector-on.png` | 1469×795 | `c823af2e011ee7e8` | `14ecd592d473890c` |
| `inspector-picked.png` | 1469×795 | `125821e8ac9cec81` | `8d052d88bb6523b2` |
| `inspector-off.png` | 1469×795 | `5209ad55f9102839` | `6cba4c64e396d164` |

The three hashes differ; `inspector-off` equals the probe's immediately
preceding full baseline, so the overlay is genuinely removed.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter debug` | PASS (real TCP/GTK) | `debug-tcc.log` |
| `scripts/ui-test.sh --llvm --filter debug` | PASS | `debug-llvm.log` |
| LLVM ASAN debug app + probe (`detect_leaks=0`) | PASS, no ASAN report | `debug-asan-llvm.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --filter headless` | PASS | `headless-tcc.log` |
| `scripts/ui-test.sh --llvm --filter headless` | PASS | `headless-llvm.log` |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `scripts/ui-test.sh --llvm --filter uitest` | PASS | `uitest-llvm.log` |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (real AT-SPI) | `a11y-tcc.log` |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS | `semantics-tcc.log` |
| `scripts/ui-test.sh --tcc --filter contract` | PASS | `contract-tcc.log` |
| `scripts/ui-test.sh --tcc --filter cli` | PASS, 81 checks | `cli-tcc.log` |
| `scripts/ui-test.sh --tcc --filter mcp` | PASS, 116 checks / 24 tools | `mcp-tcc.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings | `lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 486 declarations | `api-index.log` |
| `scripts/ui-catalog.sh --check` | PASS | `catalog-check.log` |
| `scripts/ui-verify.sh --packet P5.5` | PASS | `verify.log` |

## Honest limitations

- **GTK/Linux only.** Windows, macOS and WASM hosts remain typed `Unsupported`;
  no fake inspector is provided there.
- **Panel font is a built-in 5x7 ASCII bitmap**, not the app text shaper. It
  uppercases text and truncates long values at the panel edge; the real value
  remains available through `inspector.get`/`node.inspect`.
- **Cost model.** Inspector-on forces a full underlay raster per rendered
  frame to avoid stale overlay pixels. On the TCC `debug_quick` probe app the
  first enable measured ~1.3s (cold) and subsequent inspector frames ~60–130ms
  at the 1469×795 device surface; LLVM debug frames were materially faster
  (probe `frame_p99` ~0.5s for the same workload). No per-frame protocol state
  copy happens unless the revision changed; the panel/log/perf arrays are
  fixed-size stack copies. Per-frame layer drawing is capped at the first 2048
  nodes/layout rects and 512 id/test-id labels; the protocol still exposes the
  full published arrays.
- **No clipboard write.** The protocol response returns the selected key and
  exact test id so a caller can copy them; the host does not write the system
  clipboard on selection.
- **Selection is visual only.** P5.5 does not change the app's focus or command
  state when picking; the click is consumed. Focus-chain display is ancestry,
  not a tab-order list (the focus/tab layer shows live tab marks).
- **Single client / native TCP** remains the P5.1 transport limit.
