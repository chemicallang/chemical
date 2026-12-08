# P5.6 — Debug audit, perf ring, structured logs, event subscription

**Packet:** P5.6 · **State:** done · **Date:** 2026-12-08
**Branch:** `main` · **Commit:** `ae933c229` · tag `ui-P5.6` · **Scope:** native GTK3/Linux host, real TCP/NDJSON.

## Files changed

| File | Change |
|---|---|
| `lang/libs/ui_debug/src/debug.ch` | `audit.run`, bounded 120-frame perf ring + p50/p95/p99 `window`, bounded 256-record `log.tail`, bounded 256-event `events.subscribe`/`events.unsubscribe`, real host note APIs (`note_error/window/a11y/log/debug`), published node colours/text size/clip/scroll ancestry, server-thread reconstruction of the published semantics tree, typed errors. |
| `lang/libs/ui/src/semantics.ch` | `SemanticsNode` now publishes inherited clip and scroll ancestry; new real `UI-A11Y-013` overflow rule (visible node escaping its clip/viewport, scroll descendants excluded). |
| `lang/libs/ui/src/arena.ch`, `keys.ch` | Additive read-only id/key reconstruction for debug snapshots (`node_id_make`, `Key.hash`). |
| `lang/libs/ui_native/src/gtk.ch` | Real build/layout/paint/present timing, command/layout/node/damage stats; publishes after present; mirrors real error episodes, window create/destroy and a11y-mirror changes into the rings; no UI-thread re-entry. |
| `lang/tests/ui/debug_app/src/main.ch` | `--audit-fixture` deliberately bad screen (low contrast, 10×10 target, missing name, 900px overflow, skipped heading, raw-token source fixture); real error command 78; `request_view` after command. |
| `scripts/ui_debug_probe.py` | Real-socket assertions for all P5.6 methods, audit rule ids/test ids, perf window/percentiles/bounds, log records/since, live id refresh, subscription frame + real error, opt-out silence; existing P5.1/P5.2 assertions retained. Keeps the 10k snapshot benchmark. |
| `lang/docs/ui/PROTOCOL.md`, `API.md`, `HOST.md`, `contracts/protocol.json` | Exact P5.6 schemas/errors, threading/ring rules, method list. |

## What is real

- **`audit.run`** rebuilds the published `DebugNode` records into a real
  `ui_internal::SemanticsTree` on the server thread and calls the same
  `ui_internal::semantics_audit` used by headless tests. It never invents a
  finding: on the deliberately bad fixture the live probe observed exactly
  `UI-A11Y-001` (missing name), `UI-A11Y-005` (24px minimum), `UI-A11Y-007`
  (contrast), `UI-A11Y-010` (heading order) and `UI-A11Y-013` (overflow), with
  `test_id`s `audit-noname`, `audit-small`, `audit-low`, `audit-heading`,
  `audit-wide`. Passing `contrast:false` removes `UI-A11Y-007`; `min_target:8`
  removes `UI-A11Y-005`, proving the params drive the real rule evaluation.
- **`perf.stats`** keeps the last 120 *published* frames under the snapshot
  mutex. Each sample carries the host's real `build/layout/paint/present` clock
  deltas, command count, layout/node counts, damaged pixels and full/partial
  present flags. `window` is validated to `1..120`; percentiles are computed
  nearest-rank over the selected ring slice. `latest`/`stats` stay for P5.1
  compatibility.
- **`log.tail`** serves a bounded 256-record ring. Records come from real
  producers: every published `frame.present`, one record per real host
  `UiError` episode, extra-window create/destroy, a11y-mirror signature changes,
  and debug-server start/stop. `since` is an exclusive sequence cursor.
- **`events.subscribe`** streams real NDJSON `events.event` notifications from a
  bounded 256-record ring over the existing socket thread. The probe receives a
  real frame event, invokes the real error command, receives the host
  `PermissionDenied` / `deliberate debug error` event, then
  `events.unsubscribe` returns `{subscribed:false,...}` and no further
  notifications arrive. Delivery appends under a short mutex and never runs on
  or re-enters the GTK loop.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter debug` | PASS (real TCP) | `debug-tcc.log` |
| `scripts/ui-test.sh --llvm --filter debug` | PASS (real TCP) | `debug-llvm.log` |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS | `semantics-tcc.log` |
| `scripts/ui-test.sh --tcc --filter contract` | PASS | `contract-tcc.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --filter headless` | PASS | `headless-tcc.log` |
| `scripts/ui-test.sh --llvm --filter headless` | PASS | `headless-llvm.log` |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (real AT-SPI) | `a11y-tcc.log` |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `scripts/ui-test.sh --llvm --filter uitest` | PASS | `uitest-llvm.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings | `lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 486 declarations | `api-index.log` |
| `scripts/ui-catalog.sh --check` | PASS | `catalog-check.log` |
| `scripts/ui-verify.sh --packet P5.6` | PASS | `verify.log` |

Final probe lines:

```
debug PASS ... audit_codes=UI-A11Y-001,UI-A11Y-005,UI-A11Y-007,UI-A11Y-010,UI-A11Y-013 perf_count=2 ... log_records=5 events=frame+error
debug PASS ... audit_codes=UI-A11Y-001,UI-A11Y-005,UI-A11Y-007,UI-A11Y-010,UI-A11Y-013 perf_count=4 ... log_records=8 events=frame+error
```

(First line TCC, second LLVM. `perf_count` varies with real frame pacing; the
ring is capped at 120 and the probe asserts `1 <= count <= 120` plus p50 ≤ p95 ≤
p99.)

## Honest limitations

- **One client at a time; native TCP only.** This preserves P5.1/P5.2 behavior;
  no WebSocket/WASM relay or concurrent clients.
- **Rings are in-memory.** The perf log/event rings reset with the process. Event
  overflow emits one `events.dropped {count,next_seq}` notification and resumes
  from the oldest retained event.
- **Raw token fixture is lint-only.** The live `audit.run` reports only facts the
  semantics tree actually carries. A raw colour/px token is enforced by
  `ui_lint` (`UI-RAW-001`) at source level; P5.6 does not fabricate a live
  finding for data the tree does not carry.
- **One subscription per connection.** `events.subscribe` replaces any previous
  subscription on that client; `events.unsubscribe`/socket close ends it.
- **`present_us` is the host's real CPU present clock.** It is captured during
  `host_present`; the snapshot is published immediately after present. The
  initial full frame dominates p99 in short probe runs.
