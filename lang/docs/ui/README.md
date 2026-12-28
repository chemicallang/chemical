# Chemical UI — native, safe, AI-first UI toolkit

**Status:** draft plan, reviewed/corrected by six adversarial agents · **Date:** 2026-11-27
**Proposal:** [`../proposals/0016-native-ui.md`](../proposals/0016-native-ui.md)
**Execution:** [`EXECUTION.md`](EXECUTION.md) · **API freeze:** [`API.md`](API.md) · **Perf gates:** [`BENCHMARKS.md`](BENCHMARKS.md) · **Evidence:** [`RESEARCH.md`](RESEARCH.md)

This directory is the canonical plan for the `ui` family of libraries that ship
with the Chemical compiler (`lang/libs/ui*`). It is written to be executed by a
chain of coding agents, one **packet** at a time, with a parent agent reviewing,
validating, and committing each packet before the next one starts.

## Documents

| File | Purpose |
|------|---------|
| [`book/`](book/README.md) | Task-oriented user/agent book: getting started, architecture, gallery index, cookbook, debugging, agent guide, versioning, release stub. Start here to build. |
| [`PLAN.md`](PLAN.md) | One-page plan and the decisions that define the toolkit. |
| [`../proposals/0016-native-ui.md`](../proposals/0016-native-ui.md) | The design: goals, architecture, decisions, scope, risks, acceptance. |
| [`API.md`](API.md) | Frozen v1 public contracts (app model, keys, style, components, protocol). Read before writing code. |
| [`CONTRACTS.md`](CONTRACTS.md) | Normative freeze amendments: frame/window, keys, virtualization, events/lifetimes, layout pipeline, raster, errors/panic/OOM, limits, threads, images/fonts. |
| [`TEXT.md`](TEXT.md) | Text/font architecture: formats, shaping tiers, metrics, cache keys, bidi, IME, editing, WASM, determinism. |
| [`HOST.md`](HOST.md) | Host presenter/surface/units, frame trigger, input/IME, a11y, threading, macOS/WASM. |
| [`PROTOCOL.md`](PROTOCOL.md) | JSON-RPC schema, auth/limits/redaction, CLI commands, WASM bridge. |
| [`AGENT-TOOLS.md`](AGENT-TOOLS.md) | Exact `ui_cli`/`ui_test`/protocol/screenshot/capture/audit commands, exit codes, and result rules. |
| [`CLI.md`](CLI.md) | `ui_cli` debug client reference: connection/discovery, commands, exit codes, MCP, Windows wrappers, remaining limits. |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Internal rules for changing `lang/libs/ui`: invariants, component changes, keys/state, semantics, tests, debug protocol. |
| [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md) | Windows build/test commands, verified Win32 host/DirectWrite/Vulkan/debug status, platform limitations, and remaining Windows work. |
| [`ICONS-LICENSE.md`](ICONS-LICENSE.md) | `ui_icons` path-data provenance (original geometry, CC0-1.0 paths, MIT source). |
| [`DIAGNOSTICS.md`](DIAGNOSTICS.md) | `diagnostics` opt-in crash/error bundle library. |
| [`UPDATE-FEED.md`](UPDATE-FEED.md) | `update_feed` signed update manifest verification/install library. |
| [`UPDATE-FEED-HTTP.md`](UPDATE-FEED-HTTP.md) | `update_feed_http` optional HTTP(S) download transport. |
| [`components/`](components/README.md) | Generated per-component pages: props, usage, semantics, do/don't, test/golden reference. |
| [`CHARTS-PATTERNS.md`](CHARTS-PATTERNS.md) | `ui_charts` and `ui_patterns` v1 API, do/don't, and real fixtures. |
| [`llms.txt`](llms.txt) | Generated machine catalog for agents (props, examples, a11y, do/don't). |
| [`CATALOG.md`](CATALOG.md) | ComponentMeta schema, API index, data views, test harness, goldens, lint rules. |
| [`DESIGN.md`](DESIGN.md) | Exact v1 tokens: colors, spacing, type, elevation, motion, breakpoints, audit rules. |
| [`GUIDELINES.md`](GUIDELINES.md) | Page-pattern hierarchy, spacing/density, type, colour, responsive, motion, a11y and do/don't rules with gallery screenshots + snippets. |
| [`BENCHMARKS.md`](BENCHMARKS.md) | Hard performance budgets, scenarios, measurement method, CI gates, comparison policy. |
| [`CI.md`](CI.md) | P6.5 Linux + Windows CI job matrix, blocked/not-applicable targets, and the flake/no-silent-skip policy. |
| [`BUNDLES.md`](BUNDLES.md) | P8.2a Linux `.deb`/portable-tar bundles (Windows relocatable ZIP/`.cmd` in `WINDOWS_HANDOFF.md`), asset manifests/resolver, installed-prefix launcher. |
| [`EXECUTION.md`](EXECUTION.md) | The packet list, per-packet acceptance criteria, parent/subagent loop, anti-skip rules. |
| [`RESEARCH.md`](RESEARCH.md) | Condensed web/codebase research and the decisions it forced. |
| [`REVIEW_FINDINGS.md`](REVIEW_FINDINGS.md) | Six adversarial reviews and the resolution of every P0/P1 finding. |
| [`STATUS.md`](STATUS.md) | Live progress table; the parent updates it after every packet. |

## Non-negotiable summary

1. **Correctness is structural.** The runtime owns mutable UI state; app code
   owns the model and mutates it only in `update`. Cross-frame references are
   generational IDs, never pointers. Expected failures are typed `Result`s;
   panic is a reviewed last resort only when continuing would be unsafe, never a
   substitute for `Option`/`Result`. No `unwrap`-style API, no `unsafe` in the
   safe surface.
2. **Performance is a gate.** No per-frame tree allocation, no relayout of clean
   subtrees, no idle wakeups, deterministic counters in CI, and hard budgets in
   `BENCHMARKS.md`. Optimizations are kept only if a measurement proves them.
3. **Visual truth is testable.** A deterministic CPU renderer is the reference;
   an optional GPU backend consumes the same display list. Every component ships
   semantic, geometry, and golden-image tests across states, themes, DPI, and
   text scale. Goldens are bit-exact when a font is pinned; system-font runs use
   per-platform tolerance. Every visual packet produces a PNG a human/parent
   agent inspects.
4. **Agents can see and inspect everything.** A first-class semantic tree and a
   local JSON-RPC debug protocol (`snapshot`, `inspect`, `act`, `clock`,
   `screenshot`, `capture`, `audit`, `perf`) ship with the library, plus an MCP
   adapter and a `chemical ui` CLI. Screenshots are a fallback, not the only
   channel.
5. **Beauty is enforced, not hoped for.** A single high-quality design system,
   typed tokens, complete components, page patterns, and an `audit` command that
   fails on objective violations (contrast, spacing drift, missing accessible
   names, overflow, inconsistent radii, tap-target size, raw values in chrome).
6. **One source, every target.** Core is pure Chemical over a thin platform
   interface. v1 targets Linux (X11/Wayland through one host), Windows, macOS,
   and `wasm32-unknown-unknown` (canvas + DOM semantics); headless is a
   first-class target used by CI. Multi-window is v1; charts are v1 (`ui_charts`).
   GPU (Vulkan/Metal/WebGPU) ships as an optional v1.1 track, never a
   correctness dependency.
7. **No default font payload.** The theme uses the platform UI font stack. Apps
   can pin a file, download an OFL font into a cache, or embed a ~42 KB Latin
   subset; goldens pin a test font. The library never links a font into every
   app.
8. **APIs freeze before v1.** The contracts in `API.md` change only through an
   explicit, parent-approved amendment recorded in that file. No repeated
   redesign after implementation starts.
9. **Real apps prove it.** Four AI-written apps (settings, dashboard, chat,
   media) are built at the end, benchmarked on both TCC and LLVM (LLVM for
   numbers), visually reviewed, and pushed to `chemicallang/ui-examples` with
   `gh`.
