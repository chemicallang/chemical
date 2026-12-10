# P5.7 — State snapshot/restore and fast watch/restart

Status: **review** (real snapshot/restore and watch restore are implemented and
measured; the TCC watch rebuild target ≤300 ms is **not** met — measured
~2.13 s). Committed as `5195d9310` (review), tag `ui-P5.7`. The unrelated uncommitted
`lang/libs/page/src/minify.ch` was not touched.

## What is real

### Host-owned state (`lang/libs/ui/src/state.ch`)

`UiState` captures and applies the live `UiCtx`:

- focused `Key` (durable hash/tag/id identity) + test id
- theme mode, density, text scale, reduced motion
- viewport size
- window registry (`WindowId` index/generation, title, size, focused)
- scroll offsets for non-zero scroll containers
- the single active **non-secure** edit model (text, anchor, caret, read-only, max length)
- selection/expanded flags are reported from live semantics for verification;
  selection remains app-owned and is not forced by the host

The app opts in to app-owned state with the typed `StateHook` interface and
`options.state_hook = app_state_hook(&mut app)`. If no hook is registered the
snapshot publishes `app_implemented:false` and contains host state only. The
host never invents app state.

### Protocol (`lang/libs/ui_debug/src/debug.ch`, `lang/libs/ui_native/src/gtk.ch`)

`state.snapshot` returns versioned JSON:

```json
{"version":1,"frame":10,"hash":2188...,"state":{
  "focus":{"hash":...,"tag":0,"id":0,"test_id":"debug-entry"},
  "theme":"dark","density":"compact","text_scale":1.25,"reduced_motion":false,
  "viewport":{"w":734.5,"h":397.5},"app_implemented":true,
  "windows":[{"index":1,"generation":1,"title":"Window","w":640.0,"h":900.0,"focused":true}],
  "scroll":[{"key":{"hash":...,"tag":0,"id":0,"test_id":"debug-scroll"},"x":0.0,"y":40.0}],
  "texts":[{"key":{...},"value":"...","anchor":17,"caret":17,"secure":false,"read_only":false,"max_len":64}],
  "selections":[...],
  "app":{"saved":2}
}}
```

`hash` is FNV-1a over the canonical `state` JSON. `state.restore` accepts the
same object under `{version:1,state}`. The socket thread validates
version/types/numeric bounds/UTF-8 and **every** focus/scroll/text/window key
against the immutable published snapshot before queueing; the UI thread parses
and applies. The app hook runs first, so a rejecting app leaves host state
untouched. Stale/forged keys → typed `NotFound` (`-32002`); malformed fields →
`InvalidArgument` (`-32602`); app payload without a registered hook →
`Unsupported` (`-32004`). Limits: state ≤1 MiB, app ≤256 KiB, title ≤1024 B,
text ≤64 KiB, scroll ≤4096, windows ≤16, |x|,|y| ≤1e7, text scale 0.5–4.

`theme.set`, `density.set`, and `scale.set` are real UI-thread host setters
used by the tests.

### CLI / MCP / watch

- `scripts/ui-cli.sh state snapshot [--out FILE]`
- `scripts/ui-cli.sh state restore FILE`
- MCP `ui_state {action:"snapshot"|"restore", file?}` (real, not Unsupported)
- `scripts/ui-watch.sh` rebuilds a TCC app on watched source changes, restarts
  it, restores the snapshot, and snapshots again to **verify** the restore.
  It is opt-in, bounded (`--max-restarts`), kills its child on exit, and has no
  daemon.

## Measurements (this host, Linux/Wayland, GTK3)

| Measurement | TCC | LLVM |
|---|---|---|
| Headless `capture_state` | 6–9 µs | 6–10 µs |
| Headless `restore_state` apply | 5 µs | 6–11 µs |
| Headless restore + settle | 200–297 µs | 123–203 µs |
| GTK `state.snapshot` round-trip | 4.82–6.04 ms | 5.33–5.88 ms |
| GTK `state.restore` round-trip | 2.12–33.38 ms | 2.63–2.70 ms |
| GTK layout signature after restore | exact | exact |
| GTK pixel delta after restore | 1298 / 1,167,855 = 0.1062% | 0.1062% |

Watch probe (real TCC build/restart/restore, verified state):

| Measurement | Value |
|---|---|
| rebuild | 2.07–2.55 s (last 2089.25 ms) |
| restart (discovery + first frame + `wait.idle`) | 0.38–0.51 s (last 396.46 ms) |
| snapshot CLI round-trip | 28.5–269.5 ms (last 35.02 ms) |
| restore CLI round-trip | 29.6–53.6 ms (last 47.32 ms) |
| restore verified | 1 |

The 50 ms restore target is met by the GTK `state.restore` round-trip
(2.12–33.38 ms across final runs; 2.10–33.69 ms across loading conditions) and
by the CLI round-trip in most runs (~30–50 ms), but process-start/scheduler
variance can push a CLI run slightly over 50 ms (53.6 ms observed). The **rebuild ≤300 ms** target is not met: TCCCompiler rebuilds all modules (~2.1 s); there is
no incremental object cache.

The residual GTK pixel delta (≤0.2%) is a text-scale-transition antialias
delta localized to text glyphs; state, semantics, layout signature, scroll,
focus, theme, density, text scale, window registry, and app state compare
exactly.

## Tests / evidence

| Log | Result |
|---|---|
| `tcc-state.log` | PASS (headless state: theme/density/scale/reduced/focus/scroll/app + invalid version; capture 9 µs, apply 5 µs, settle 297 µs) |
| `llvm-state.log` | PASS |
| `tcc-watch.log` | PASS (real TCC rebuild/restart/restore, verified) |
| `tcc-debug.log` / `llvm-debug.log` | PASS (real TCP probe; state app/scroll/bad/layout/pixel) |
| `tcc-gtk.log` / `llvm-gtk.log` | PASS |
| `tcc-a11y.log` | PASS |
| `tcc-headless.log` / `llvm-headless.log` | PASS |
| `tcc-uitest.log` / `llvm-uitest.log` | PASS |
| `tcc-semantics.log` | PASS |
| `tcc-contract.log` | PASS |
| `tcc-cli.log` | PASS (87 checks) |
| `tcc-mcp.log` | PASS (125 checks, 25 tools, real `ui_state`) |
| `lint.log` | PASS (0 findings; UI-PANIC-003 39/39 whitelisted) |
| `api-index.log` | PASS (486 declarations) |
| `catalog-check.log` | PASS (73 components, 78 files) |
| `verify.log` | PASS |

## Limits / honest gaps

- Watch rebuild is ~2.07–2.55 s, not ≤300 ms (TCCCompiler rebuilds all modules).
- The watch script monitors the app module directory by default; use repeated
  `--root` for library/UI roots. It does not detect changes to arbitrary
  transitive dependencies unless their roots are watched.
- `selection`/`expanded` are reported (capped at 4096 entries) but remain
  app-owned; the host does not force them.
- Secure text buffers are never captured or restored; only the single active
  non-secure edit model is snapshotted.
- GTK restore pixel identity is ≤0.2% (measured 0.1062%), not byte-identical,
  when the text scale changes across the snapshot; the probe reports the exact
  changed-pixel count and accepts only that bounded text-antialias region.
- App-state hooks are explicit (typed `StateHook`); an app without a hook has
  no app state in the snapshot (`app_implemented:false`).
