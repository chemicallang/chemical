# P5.2a — Debug `action.invoke` through the real host path

**Packet:** P5.2 · **State:** review (input/clock/frame/animation remain) · **Date:** 2026-12-07
**Branch:** `main` · **Commit:** `fdda59df8` · tag `ui-P5.2a` · **Scope:** GTK Linux debug server.

## What is real

- `action.invoke {node_id}` validates the live node from the published semantic
  snapshot, requires the node's `press` action, and queues the stable mirror
  index in the debug server's mutex-protected shared state.
- The UI thread consumes the queue from `gtk_debug_tick`; it finds the mirrored
  widget, then calls `gtk_host_activate_semantic`, which dispatches Press and
  Release at the semantic center through the **normal**
  `headless_dispatch_event` hit-test/focus/command path.
- The debug probe invokes `action.invoke` on the "Debug Action" button and
  requires the app's command callback to print `DEBUG_ACTION`; a queued-but-not-
  executed action fails.
- AT-SPI `Action` activation uses the same corrected semantic activation path
  (device-space center dispatch), and the P3.8 probe still passes.

## Probe results

```
debug PASS port=... nodes=8 button=n4:1 entry=n6:1 snapshot_10k_us=... json_10k_us=...
ui-test: PASS (tcc, filter=debug)
```

TCC and LLVM both pass; the debug action probe waits for the real
`DEBUG_ACTION` output.

## Verification

| Command | Result |
|---|---|
| `--tcc --filter debug` | PASS (real TCP + action dispatch) |
| `--llvm --filter debug` | PASS |
| `--tcc --filter a11y` | PASS (real AT-SPI) |
| `--tcc --filter gtk` | PASS |

## Honest limits (why review)

- Only `press` is implemented. `set_value`, `focus`, `scroll`, expand/collapse
  and increment/decrement are exposed as node actions in the snapshot but
  `action.invoke` returns typed `Unsupported` for them.
- `input.*`, `clock.*`, `frame.step`, `animation.*` and `wait.idle` are not
  implemented; P5.2 remains open.
- One client at a time; native TCP only; no WebSocket/WASM transport.
- GTK primary window only.
