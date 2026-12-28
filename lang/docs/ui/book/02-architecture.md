# 2. Architecture

The Chemical UI stack is a **pure-Chemical core over thin platform hosts**. Apps
own their model; the runtime owns retained UI state; one pipeline produces
pixels, semantics, and debug facts from the same tree.

Normative specifications:

- [`../API.md`](../API.md) — public contracts (app model, keys, style, components, protocol).
- [`../CONTRACTS.md`](../CONTRACTS.md) — freeze amendments (layout/raster/limits/threads).
- [`../HOST.md`](../HOST.md) — presenter/surface, input, IME, a11y, threading.
- [`../PROTOCOL.md`](../PROTOCOL.md) — JSON-RPC/CLI debug surface.
- [`../TEXT.md`](../TEXT.md) — fonts, shaping, bidi, editing.
- [`../DESIGN.md`](../DESIGN.md) / [`../GUIDELINES.md`](../GUIDELINES.md) — tokens and page patterns.
- [`../../mir-design.md`](../../mir-design.md) and
  [`../../mir-implementation-plan.md`](../../mir-implementation-plan.md) — MIR.

## 2.1 The frame pipeline

```text
app model
   │  view(&self)  (pure)
   ▼
ViewBuilder ──► retained keyed tree ──► reconcile
   │                                      │
   │                                      ▼
   │                                   layout (flex/grid/wrap/scroll)
   │                                      │
   │                    ┌─────────────────┴─────────────────┐
   │                    ▼                                   ▼
   │                 display list                      semantic tree
   │                    │                                   │
   │             CPU rasterizer / GPU                 semantics_audit
   │                    │                                   │
   └──────────────► host presenter (GTK3/headless)     a11y mirror / debug protocol
```

| Stage | Source (real) | What it owns |
|---|---|---|
| View | [`view.ch`](../../../libs/ui/src/view.ch), [`view_types.ch`](../../../libs/ui/src/view_types.ch) | `ViewBuilder`, nodes, keys, styles, children/slots |
| Reconcile | [`reconcile.ch`](../../../libs/ui/src/reconcile.ch) | keyed diff, stable identity, state preservation, stale IDs |
| Layout | [`layout.ch`](../../../libs/ui/src/layout.ch), [`geometry.ch`](../../../libs/ui/src/geometry.ch) | box layout, wrap, grid, scroll, transforms, bounds |
| Display | [`display.ch`](../../../libs/ui/src/display.ch) | paint commands, clip/layers, damage rectangles |
| Raster | [`raster.ch`](../../../libs/ui/src/raster.ch), `raster_simd.c` | deterministic CPU reference, glyph/icon/image blits |
| Semantics | [`semantics.ch`](../../../libs/ui/src/semantics.ch) | roles, names, states, relations, actions, bounds |
| Audit | [`semantics.ch`](../../../libs/ui/src/semantics.ch) | contrast, target size, heading order, overflow, names |
| Input | [`input.ch`](../../../libs/ui/src/input.ch) | hit-testing, focus, events, commands |
| Animation | [`anim.ch`](../../../libs/ui/src/anim.ch) | deterministic frame clock, easing, reduced motion |
| Text/edit | [`text.ch`](../../../libs/ui/src/text.ch), [`edit.ch`](../../../libs/ui/src/edit.ch) | shaping, selection, caret, IME composition |
| Kit | [`component.ch`](../../../libs/ui_kit/src/component.ch) | 73 catalogued components over the core |

The app boundary is small and strict:

- `view(&self, ...)` is pure: no model mutation, no command dispatch, no I/O.
- `update(&mut self, ...)` mutates the model and handles typed commands/events.
- `paint(...)` draws only custom `Canvas` content via `Painter`; kit chrome is
  emitted by `view`.
- State lives in the app model (controlled inputs), not in hidden component
  fields. Cross-frame references are generational `NodeId`s, never pointers.

## 2.2 View, reconcile, layout

- Every node needs an explicit `Key`. Keyed lists must use stable identity (not
  array index alone when rows reorder). The reconciler preserves state by key.
- `NodeId` is generational; a stale ID fails closed instead of touching reused
  memory. This is the structural safety property behind the debug/test queries.
- Layout implements the semantics in [`../API.md`](../API.md) §4.2: fill/fixed/
  fraction/percent/auto sizing, gap/padding, wrap, grid tracks, split panes,
  scrolling, and responsive breakpoints (640/1024/1440).
- One layout pass feeds both paint and semantics, so a test assertion and a
  pixel come from the same bounds. Do not compute accessibility bounds in a
  second code path.

## 2.3 Display, raster, damage

- `display.ch` produces a display list of token-styled primitives (solid,
  rounded rect, path, text run, image, shadow, gradient). Hosts never see widget
  trees; they present a surface.
- The CPU rasterizer is the reference and always works. It is deterministic with
  a pinned font. The optional GPU track consumes the same display list; GPU
  failure must fall back to CPU rather than crash or change semantics.
- Damage tracking is conservative: a changed region repaints, a scroll may blit
  then repaint exposed strips. Full-frame numbers and damage-only numbers are
  reported separately in [`../BENCHMARKS.md`](../BENCHMARKS.md). Do not turn a
  full headless rebuild into a scroll claim.

## 2.4 Semantics and audit

- Components publish roles (`Button`, `TextField`, `Table`, `Dialog`, ...),
  names, states (disabled/checked/selected/busy/invalid), relations
  (`labelled_by`/`described_by`), and actions on the same node tree.
- `semantics_audit` is the live gate (`audit.run` over the protocol, `h.audit()`
  in tests). `ui_lint` is a separate source-level gate; they do not replace each
  other.
- Stable `test_id`s are the agent-facing find handles. Do not use pointer
  identity, locale text, or geometry as the primary selector.
- Accessibility is discussed in depth in [`../A11Y-CHECKLIST.md`](../A11Y-CHECKLIST.md).

## 2.5 Hosts and GTK

`ui_host::run` selects the deterministic headless loop (`--ui-headless`,
`Options.headless`) or the native host: Linux GTK3 on Linux, Win32 on Windows
(`if(def.windows)` in `lang/libs/ui_host/src/host.ch`). Hosts own only windowing,
surfaces, input/IME, clipboard, present, native menus/dialogs/notifications, and
the a11y bridge. They contain no widget logic.

| Target | State in this tree |
|---|---|
| Headless | Real, first-class CI target; deterministic frames and screenshots |
| Linux GTK3 (X11/Wayland via GTK) | Real window, input, menus/dialogs/notifications, AT-SPI mirror |
| Windows Win32 | Real native host: window/DIB/GDI present, input/Unicode text, multi-window, Imm32 IME, native popup menus + file/message dialogs, tray-balloon notifications, Unicode clipboard, DirectWrite shaper, MSAA `IAccessible`, Vulkan Win32 WSI, TCP debug server/inspector. Gaps: native UIA provider, touch, clipboard images/drop files, live physical IME automation, TCC-native linking/`vkCreateInstance` (use LLVM `Compiler.exe`) |
| macOS Cocoa | Typed `PlatformNotSupported` stubs; no host |
| WASM/browser | `ui_web` scaffold; not a shipped host |
| GPU | Vulkan primitives, scene compositor and DisplayList conversion; no full renderer wired to `select()`/presenter (`renderer_implemented=false`); CPU is the reference |

Linux GTK3 specifics:

- Multi-window exists (P3.6c): extra windows own independent per-window
  tree/layout/display/buffer, damage, AT-SPI mirror and IME, so distinct content
  and targeted audit/screenshot/capture work per window.
- The P3.8 accessibility mirror is a zero-opacity, pass-through GTK overlay with
  a 512-node cap per window; entry mirrors are read-only. ATK focus routes back
  into `UiCtx` (P6.6b).
- GTK ASAN leak detection is blocked by GTK/Pango/fontconfig; behavior checks
  still run. Headless ASAN is the clean leak path.

Windows specifics: the Win32 host (selected by `def.windows` in `ui_host`) has
its own window, DIB present, multi-window, Imm32 IME, native popup menus/file and
message dialogs, `Shell_NotifyIconW` tray-balloon notifications, Unicode
`CF_UNICODETEXT` clipboard, DirectWrite shaper/font discovery, MSAA `IAccessible`
bridge, Vulkan Win32 WSI, and TCP debug server/inspector. It is verified on a
local Windows 11 host; native UIA provider, touch, clipboard images/drop files,
live physical IME automation and TCC-native UI binaries are not implemented or
claimed. See [`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md).

See [`../HOST.md`](../HOST.md) §3 for the host contract and known limits.

## 2.6 The MIR / no-AST backend rule

UI code is ordinary Chemical source in [`lang/libs/ui*`](../../../libs/); it is
not a compiler backend. The compiler rule still applies to every target:

> **No backend may read the AST — every backend works from MIR.** The AST is a
> front-end artifact. `MIREmitter` (C), `compiler/CodegenMir.cpp` (LLVM), and any
> JVM/JS/WASM backend later are dispatchers over MIR only. Facts a backend needs
> are added to MIR, never fetched from source nodes.

That is why a new target is a thin dispatcher + printer rather than another
front end. Read [`../../../../AGENTS.md`](../../../../AGENTS.md) (the MIR rule),
[`../../../../compiler/mir/README.md`](../../../../compiler/mir/README.md), and
the [`mir` skill](../../../../.agents/skills/mir/SKILL.md) before touching
lowering or codegen. UI hosts are Chemical libraries, so this rule constrains
the compiler code they use, not widget structure.

## 2.7 Async, IME, a11y, and debug protocol

**Async.** UI work uses the normal Chemical async runtime; the frame path itself
is synchronous/deterministic. Long I/O (font/image/network) must be cancellable
and must not re-enter the GTK loop on a worker thread. The async design and
remaining work are in [`../../async-await-design.md`](../../async-await-design.md)
and [`../../async-remaining-work.md`](../../async-remaining-work.md).

**IME.** `ui_native/src/ime_bridge.ch` (GTK) / `win32_ime.ch` (Win32) and
`text.ch`/`edit.ch` model preedit, commit, cancel, caret/anchor, replacement
range, and candidate rect. The GTK filter orders raw key/text events so IME text
is not duplicated; Win32 routes real `WM_IME_*` messages through Imm32 and an
edit model. P3.5 proves the GTK multicontext path and headless IME
deterministically; Windows has synthetic composition/commit/cancel +
`WM_IME_*` routing tests (`ui_win32`). A live ibus/fcitx daemon, live physical
Windows IME candidate UI, and macOS IME are **not** automated. See
[`../TEXT.md`](../TEXT.md), [`../HOST.md`](../HOST.md) §3/§4, and
[`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md).

**A11y.** The semantic tree is the source of truth; the Linux GTK mirror projects
it into AT-SPI widgets. Automated AT-SPI smoke covers the four examples; Orca,
full keyboard-only traversal, and runtime 200% reflow remain manual and are
reported as such by [`scripts/ui-a11y.sh`](../../../../scripts/ui-a11y.sh). On
Windows an MSAA `IAccessible` bridge is verified by a cross-process PowerShell
probe; native UI Automation (UIA) is not implemented, and macOS accessibility is
not implemented. See [`../A11Y-CHECKLIST.md`](../A11Y-CHECKLIST.md) and
[`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md).

**Debug protocol.** `ui_debug` is a real NDJSON JSON-RPC 2.0 server on
`127.0.0.1` with a discovery file and per-request token. It runs on a socket
thread and executes tree/snapshot/input/screenshot/capture/audit/perf work on the
UI thread. One native client at a time today. `ui_cli` is the reference client;
`ui-mcp.py` is a stdio MCP adapter. Both the GTK3 and Win32 hosts run the real
server; headless does not. `state.snapshot/restore`, `window.list/focus/close`,
window-targeted input/screenshot/audit/capture, and PNG `diff` are implemented;
typed `Unsupported` is returned for WebSocket/WASM relay, live GPU/font/catalog
RPCs, `window.open`, primary `window.close`, and non-press `action.invoke`. The
full method list, auth, limits, and redaction rules are in
[`../PROTOCOL.md`](../PROTOCOL.md) and [`../AGENT-TOOLS.md`](../AGENT-TOOLS.md).

## 2.8 Determinism and verification

- Virtual frame clock in headless/tests; no sleeps in the harness.
- Pinned test font for bit-exact goldens; system-font runs are tolerance-only.
- Semantic, geometry, golden, audit, lint, and benchmark gates are separate.
- Evidence lives next to the packet under [`../evidence/`](../evidence/); a
  command that did not run is not a pass. See the
  [`testing` skill](../../../../.agents/skills/testing/SKILL.md) and
  [`../CATALOG.md`](../CATALOG.md) §2 for the test/golden rules.
