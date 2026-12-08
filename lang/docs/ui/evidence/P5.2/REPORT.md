# P5.2 — Input, action, frame, clock and animation control

**Packet:** P5.2 · **State:** done · **Date:** 2026-12-08
**Branch:** `main` · **Commit:** `d7e022f32` · tag `ui-P5.2` · **Scope:** GTK3 native host / `ui.debug.v1`.

## What is real

### Input queue → UI thread → normal dispatch

The socket thread validates each gesture against the published snapshot and
enqueues a typed `DebugInputCmd` in `DebugShared` (capacity 256). The GTK 50 ms
debug tick drains at most 32 records per pass in FIFO order, resolves the live
semantics bounds **on the UI thread**, and dispatches through
`headless_dispatch_event` (the same hit-test/focus/command path used by native
GTK events). No app callback is invoked from the socket thread and no second
routing path exists. Every generated press/release/move/key/text event is also
recorded in the P5.3 capture stream when a capture is active.

Implemented methods:

| Method | Behaviour |
|---|---|
| `input.click` / `input.double_click` | real press/release; double-click is two real sequences 120 ms apart in virtual event time |
| `input.move` / `input.hover` | real `PointerMove` hit-test/hover update |
| `input.press` / `input.release` | real press/release without an implicit click |
| `input.drag` | press, four interpolated moves, release at the end point |
| `input.scroll` | real `Scroll` event with `dx`/`dy` at the target |
| `input.pointer` | generic alias: `type` = `down`/`up`/`move`/`click`/`double_click`/`drag`/`scroll` |
| `input.key` | `down`/`up`/`tap`; `code`/`key`/`keycode` names (`Tab`, `Enter`, arrows, `F1..F24`, printable characters, `Ctrl/Shift/Alt/Meta` chords), optional text; printable input also emits `TextInput` for the edit model |
| `input.text` | focuses the target (real press/release) and dispatches `TextInput` |
| `input.ime` | `preedit`/`commit`/`cancel` on the real `UiCtx` edit model; `focus`/`blur` on the GTK IM bridge; typed `Unsupported` when no active edit/bridge exists |
| `input.touch` | typed `Unsupported` (`-32004`) — this GTK host has no touch source |
| `input.status` | typed completion by `seq` from a bounded 64-result ring |

Targets: `node_id`, `test_id`, `key` (decimal identity hash from `node.key.hash`
or `tag:id`), or explicit logical `x`/`y` (`to_x`/`to_y` for drag). A target is
re-resolved against the live tree at dispatch time; stale targets return typed
`NotFound` and are never redirected. Coordinates are scaled by the host scale.

Result: `{accepted,queued,completed,seq,frame,status,waited_ms}` with
`status = applied|pending|not_found|invalid|unsupported`. A full queue returns
typed `Busy`; invalid params `InvalidArgument`.

### `frame.step` and `wait.idle`

- `frame.step` sets `dirty` + full-present on the UI thread and marks completion
  at the next real present: `{accepted,queued,completed,seq,frame,waited_ms}`.
- `wait.idle` waits on a host `Condvar` (notified by publish, input completion,
  host latch and action consumption) until the input queue is empty, no action
  is pending, no animation is progressing, no frame step is outstanding and the
  last render is not dirty. It returns
  `{frame,stable,pending,waited_ms,anim_active,dirty,input_completed_seq}`.
  A timeout returns `stable:false`, not a fabricated success.

### Clock and animation

The native host time is the deterministic virtual frame clock: `now_ms`
advances 16 ms per rendered frame (or stays 0 with `--ui-fixed-time`). P5.2 adds
real pause/resume/seek/step over that timeline:

- `clock.get`/`clock.state` → `{source:"host-virtual-clock", time_ms, paused, rate, applied, completed, frame, seq}`.
- `clock.pause`/`clock.resume` freeze/resume the timeline and render once.
- `clock.step {advance_ms}` and `clock.set {time_ms, rate?}` seek/advance and
  render.
- `animation.state` → `{source, time_ms, paused, rate, active, entries, frame}`
  from the live `AnimationState`.
- `animation.pause`/`resume`/`seek`/`step` control the same timeline the
  animation core samples (the core deliberately has no separate clock). They are
  real time control, not fabricated animation state.

Pausing stops animation frame scheduling (`gtk_anim_timer` no-ops while paused);
resuming re-dirties and reschedules through the normal draw path.

## Probe evidence

`scripts/ui_debug_probe.py` now exercises the real gestures and asserts app
state through snapshots:

- `wait.idle` settles; `frame.step` advances the published frame.
- `input.click`/`double_click`/`move`/`press`/`release`/`drag`/`scroll` on the
  `debug-gesture` pad change the app's observable counters (`clicks`, `doubles`,
  `moves`, `scrolls`, `presses`, `releases`) in `debug-status`; the generic
  `input.pointer {type:"click"}` alias is exercised too.
- `input.text` changes the editable field (`debug-entry`) and status text;
  `input.key Backspace` changes text and increments `keys`; `keycode:Enter`
  works; `input.ime` preedit/cancel/commit drive the real edit model (`Z` lands
  in the field); focus returns applied/typed-Unsupported (never fake).
- explicit logical coordinates and `key` (identity hash) targeting both reach
  the app.
- `input.touch` returns typed `Unsupported`; a stale node returns `NotFound`;
  a missing target returns `InvalidArgument`.
- `clock.get/pause/resume/step/set` move the virtual timeline; `animation.state`
  reports real state and pause/resume/seek/step apply.

Latest probe line (TCC):

```
debug PASS ... nodes=19 ... input_clicks=1 input_keys=1 frame_steps=1 clock=1
capture_frames=2 inputs=2 replay_exact=2 replay_review=False
```

`scripts/ui_cli_probe.py` exercises the CLI end-to-end: `click`, `type`, `key`,
`hover`/`drag`/`scroll`, `frame step`, `wait idle`, `clock`, `animation`; it
inspects `debug-status`/`debug-entry` and requires the observable state to
change. Latest: `ui-cli PASS checks=71 calls=44`.

`action.invoke` press behaviour from P5.2a is unchanged and still requires the
app's `DEBUG_ACTION` output. P5.3 capture/replay remains exact-hash deterministic
because the gesture counters are scoped to the gesture pad and action presses on
`debug-action` do not change pixels.

## Verification

| Command | Result |
|---|---|
| `--tcc --filter debug` | PASS (real TCP + input/frame/clock + P5.1/P5.3/P5.6) |
| `--llvm --filter debug` | PASS |
| LLVM ASAN (`detect_leaks=0`) debug probe | PASS |
| `--tcc --filter cli` | PASS (71 checks) |
| `--llvm --filter cli` | PASS (71 checks) |
| `--tcc --filter gtk` | PASS |
| `--llvm --filter gtk` | PASS |
| `--tcc --filter headless` | PASS |
| `--llvm --filter headless` | PASS |
| `--tcc --filter uitest` | PASS |
| `--llvm --filter uitest` | PASS |
| `--tcc --filter a11y` | PASS (real AT-SPI) |
| `scripts/ui-lint.sh` | PASS (0 findings) |
| `scripts/ui-api-index.sh --check` | PASS (baseline regenerated for doc line shifts) |
| `scripts/ui-catalog.sh --check` | PASS |
| `scripts/ui-verify.sh --packet P5.2` | PASS |

`ui_api_index.json` was regenerated because inserting the P5.2 API text shifted
the declaration line numbers; no public signature changed.

ASAN note: the default LeakSanitizer at exit stalls while inspecting the
process-lifetime debug-server `Arc`/snapshot allocations; the full probe passes
with `ASAN_OPTIONS=detect_leaks=0` and reports no address/UB findings. This is a
pre-existing debug-server lifetime pattern, not a P5.2 allocation bug.

## Honest limits

- `action.invoke` remains press-only; focus/set_value/scroll_into_view/expand/
  collapse/increment/decrement still return typed `Unsupported` (P5.2a scope is
  preserved).
- `input.touch` is typed `Unsupported`: the GTK host has no touch source.
- IME composition requires an active `UiCtx` edit model; focus/blur require the
  GTK IM bridge. Otherwise the result is typed `Unsupported`, never synthetic.
- `clock.*`/`animation.*` share the deterministic virtual frame clock. There is
  no wall-clock control and the animation core exposes no independent
  pause/seek API, so animation control is real only through that timeline.
- Input is drained at most 32 records per 50 ms debug tick (bounded, FIFO); a
  burst can take multiple ticks. One client at a time; native TCP only.
- The debug server is wired to the GTK host only; the headless loop does not
  start it.
