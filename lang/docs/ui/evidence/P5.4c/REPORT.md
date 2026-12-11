# P5.4c — Real window registry and window-targeted RPC/CLI/MCP

**State:** done (window list/focus/close + screenshot/input/audit/capture
targeting are real and covered by real GTK tests). WASM relay, GPU/font/catalog
live RPCs remain explicitly outside this packet.

**Branch:** `main` · **Commit:** `ba1b3ed06` · **Tag:** `ui-P5.4c`

## What is real

### Native host registry (`window.list`, `window.focus`, `window.close`)

- `window.list` reads the P3.6a `UiCtx` registry and the real GTK toplevels:
  stable `w<index>:<generation>` id, title, `primary`, `mapped`, `focused`,
  `scale`, logical `bounds` and the native `device` allocation. `app.info.window`
  now also reports the real primary id/title/focus instead of hard-coded
  `w1:1`.
- `window.focus` queues a UI-thread command, calls the same `UiCtx.focus_window`
  path the native focus-in signal uses, raises the real `GtkWindow` with
  `gtk_window_present`, and waits until the published registry reports the
  target focused.
- `window.close` closes an extra window through the existing native close path
  (`ctx.close_window` + `host_sync_windows` destroys the real toplevel). The
  command waits until the published registry no longer contains the id, so the
  next RPC observes the close. The stale id then returns typed `NotFound`.
- `window.open` is typed `Unsupported`: only the app can supply a new
  `WindowSpec`/content. Closing the primary is typed `Unsupported` because it
  quits the app (the native primary/last close path is unchanged and still
  quits). IDs/types are validated on the socket thread against the latest
  published registry; malformed ids are `InvalidArgument`, stale ids `NotFound`.
- The GTK tick applies the command; no callback runs on the socket thread.

### Window-targeted RPCs (additive; omitted = primary)

- `tree.snapshot`, `tree.find`, `node.inspect`: accept `window`/`window_id`,
  validate it, and add `target_window` metadata. The tree itself is shared in
  v1 (documented).
- `screenshot`: `window` selects the target. An extra window is captured at its
  real device allocation (the same primary-frame pixels the native host scales
  into that toplevel), so dimensions and pixels differ from the primary.
- `audit.run`: `window` selects the extra window's logical viewport over the
  shared semantics tree and reports the target window object.
- `capture.start`: `window` selects extra-device frames for the whole capture;
  `capture.stop` echoes the target; manifest frames have the extra device size.
- `input.*`: `window` is carried through `DebugInputCmd`; the UI thread
  re-checks the live window, dispatches with `event.window = target`, and a
  command derived from that input keeps the same window id (`Command` events
  previously dropped it). Extra IME is typed `Unsupported` because extras have
  no GtkIMContext; per-window a11y/damage remains primary-only in v1.
- `state.snapshot` / `state.restore`: an optional `window` target is validated;
  state itself is process-global and already includes the window registry
  (P5.7).

### CLI and MCP

- `ui_cli windows` and `ui_cli window list|focus <id>|close <id>|open`.
- `--window <id>` on `snapshot|tree`, `find`, `inspect`, `screenshot|shot`,
  `audit`, `capture start`, `click|hover|drag|scroll`, `type`, `key`, and
  `state snapshot|restore`. `perf --window N` intentionally remains the
  sample-ring size (not a UI window).
- MCP tools `ui_window_list`, `ui_window_focus`, `ui_window_close`,
  `ui_window_open`, plus `window` arguments on `ui_act`, `ui_screenshot`,
  `ui_audit`, `ui_capture`, `ui_state`, `ui_snapshot`, `ui_find`, `ui_inspect`.
  `ui_window` remains an action alias.
- PROTOCOL/AGENT-TOOLS and `contracts/protocol.json` updated.

## Test evidence (exact commands, this host)

| Command | Result |
|---|---|
| `scripts/ui-test.sh --tcc --filter debug` | PASS (debug server/state/a11y/capture/input) |
| `scripts/ui-test.sh --llvm --filter debug` | PASS |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS |
| `scripts/ui-test.sh --tcc --filter windows` | PASS |
| `scripts/ui-test.sh --llvm --filter windows` | PASS |
| `scripts/ui-test.sh --tcc --filter state` | PASS (`STATE_BENCH capture_us=7 apply_us=4`) |
| `scripts/ui-test.sh --llvm --filter state` | PASS (`capture_us=5 apply_us=6`) |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (`A11Y_MIRROR mirrored=7`) |
| `scripts/ui-test.sh --llvm --filter a11y` | PASS |
| `scripts/ui-test.sh --tcc --filter headless` | PASS |
| `scripts/ui-test.sh --llvm --filter headless` | PASS |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS |
| `scripts/ui-test.sh --llvm --filter uitest` | PASS |
| `scripts/ui-test.sh --tcc --filter cli` | **PASS checks=115 calls=70** |
| `scripts/ui-test.sh --llvm --filter cli` | **PASS checks=115 calls=70** |
| `scripts/ui-test.sh --tcc --filter mcp` | **PASS checks=146 tools=29** |
| `scripts/ui-test.sh --llvm --filter mcp` | **PASS checks=146 tools=29** |
| `scripts/ui-test.sh --tcc --filter contract` | PASS |
| `scripts/ui-test.sh --tcc --filter scaffold` | PASS |
| `ASAN_OPTIONS=detect_leaks=0 cmake-build-debug/Compiler lang/tests/ui/debug_app/chemical.mod -o /tmp/ui_debug_app_asan --sanitize=address --mode debug_quick && ASAN_OPTIONS=detect_leaks=0 python3 scripts/ui_debug_probe.py --exe /tmp/ui_debug_app_asan --timeout 35` | **ASAN probe PASS** (`state_capture_ms=7.86 state_restore_ms=24.92`) |
| `scripts/ui-lint.sh` | PASS (0 findings) |
| `scripts/ui-api-index.sh --check` | PASS |
| `scripts/ui-catalog.sh` | PASS |
| `scripts/ui-docs-check.sh` | PASS |
| `scripts/ui-verify.sh --packet P5.4c` | PASS |
| `scripts/ui-verify.sh --self-test` | PASS |

Logs are in this directory (`tcc-*.log`, `llvm-*.log`, `llvm-asan-*.log`,
`lint.log`, `api-index.log`, `catalog.log`, `docs.log`, `verify*.log`).

### Real two-window probe specifics

Both `scripts/ui-cli-probe.sh` and `scripts/ui-mcp-probe.sh` now launch
`lang/tests/ui/debug_app --extra-window` (a real second app-owned `WindowId`)
and assert:

- `window.list` shows exactly two windows: primary `w1:1` and `Debug Extra
  w2:1`, both mapped, with logical bounds and device sizes.
- `window.focus` flips the published focused id to the target and back.
- A targeted extra screenshot returns the extra's device size (observed
  **720x480** at host scale 2 vs primary **1469x832**) and pixels distinct from
  the primary; the decoded PNG hash matches the server hash.
- Targeted audit returns exit 6 on the deliberately bad fixture, reports the
  extra window id, and uses its 360x240 logical viewport.
- A targeted click reaches the app: the opt-in `StateHook` counter
  `extra_commands` increments only for `event.window == extra` (verified through
  `state.snapshot --window w2:1`).
- A targeted capture records frames at **720x480** and input records whose
  `window` field is the extra index.
- `window.close w2:1` is real; a later targeted screenshot/audit/capture with
  that id returns typed `NotFound`; `window.list` then has one window.
- `window.close w1:1` (primary) is typed `Unsupported`; the existing native GTK
  multi-window test still covers primary/last-window close quitting the app.

## Limits (documented, not hidden)

- `window.open` is unsupported by design (app-owned content).
- Extra windows share the primary app tree/content in v1. Tree/find/inspect
  return the same nodes annotated with the target window.
- Per-window accessibility and IME are primary-only. Extra-window IME input is
  typed `Unsupported`; the AT-SPI mirror/damage tracking remain primary-only.
- Targeted screenshots and captures are host-side resamples of the real shared
  frame into the extra toplevel's device allocation; they are not independent
  compositor captures of each native surface.
- The native debug server remains single-client TCP; MCP still invokes `ui_cli`
  per tool call.
- Window RPCs belong to the native-GTK debug host. Headless runs keep the
  `UiCtx` window registry but do not start the TCP server, so they expose no
  `window.*` RPC (the headless suite covers the registry itself).
- WASM DOM bridge/WebSocket relay and GPU/font/catalog live RPCs remain typed
  `Unsupported` and are outside this packet.
- `perf.stats`' `window` parameter remains the performance-ring size; use the
  new UI-window targeting only on the verbs listed above.

## Files changed

- `lang/libs/ui_debug/src/debug.ch` — registry JSON, window command queue,
  target parsing/validation, targeted screenshot/capture/audit/tree/state,
  input window propagation.
- `lang/libs/ui_native/src/gtk.ch` — publish real window facts, focus/raise and
  close application, targeted grab/capture scaling.
- `lang/libs/ui/src/app.ch` — command events keep the originating window id.
- `lang/tests/ui/debug_app/src/main.ch` — optional real second window and
  window-specific app counter.
- `lang/tests/ui_cli/src/main.ch` — `windows`/`window` commands and `--window`.
- `scripts/ui_cli_probe.py`, `scripts/ui-mcp.py`, `scripts/ui-mcp-probe.py` —
  real two-window probes/tools.
- `lang/docs/ui/{PROTOCOL.md,AGENT-TOOLS.md,STATUS.md,STATUS.json}`,
  `lang/docs/ui/contracts/protocol.json`, `lang/docs/ui/packets/P5.4b.json`,
  `lang/docs/ui/packets/P5.4c.json`, and the P5.4b evidence note.
