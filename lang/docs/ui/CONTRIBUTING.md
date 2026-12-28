# Contributing to the `ui` library

Internal rules for changing `lang/libs/ui`. User-facing guidance lives in
[`.agents/skills/ui/SKILL.md`](../../../.agents/skills/ui/SKILL.md); contracts live in
[`lang/docs/ui/`](README.md).

## Non-negotiables

- **No backend may read the AST.** Codegen works from MIR; the UI library is
  Chemical source and must not depend on AST internals.
- **Safe by default.** The plain public name is the safe API. Raw-pointer/FFI
  forms live under `ui::raw` and are `unsafe func`; a raw-pointer parameter is a
  caller assertion. No `unsafe` in the safe surface.
- **No panics in the safe API.** Expected failures are typed `Result`/`Option`.
  Panics are allowed only at reviewed last-resort sites; extend
  `lang/docs/ui/PANIC_WHITELIST.md` with a same-function proof if you must.
- **One-way dependencies.** `ui` never imports a host, widget, or debug server.
  `ui_kit` never imports a host. Hosts contain no widget logic.
- **Contracts are frozen.** A public signature, semantic rule, or protocol
  method changes only by an explicit parent-approved amendment in `API.md`.
  Silent drift fails review.

## Component changes

1. Read `CATALOG.md` (schema + rules) and `API.md` §11.
2. Add/update the `Props` struct + component function in `ui_kit`, with
   `@make` constructors and current annotations. Keep props catalog-consistent.
3. Update the catalog metadata source in `scripts/ui_catalog.py` **and** the
   `ComponentMeta` entries; run `scripts/ui-catalog.sh` (it generates
   `catalog.json`, `llms.txt`, `catalog.generated.md`, and `components/*.md`).
4. Add a real test in `lang/tests/ui/src/` (metadata + semantics + golden where
   visual) and wire the filter in `lang/tests/ui/src/main.ch` and
   `scripts/ui-test.sh`.
5. Update `window`-level behavior (`lang/libs/ui_native`) only via host APIs;
   never branch into a platform host (GTK3 or Win32) from `ui`/`ui_kit`.

## Keys and state

- Every node gets a stable `Key`; keyed lists use stable identity, never a
  fresh index/random key when items reorder.
- Cross-frame references are generational `NodeId`s, not pointers.
- `view` is pure: no model mutation, no command dispatch, no I/O.
- App state is mutated in `update`; typed commands carry the intent.
- Durable state snapshot/restore lives in `src/state.ch`: host-owned focus,
  theme, density, text scale, reduced motion, windows, scroll, and the active
  non-secure edit model. Apps opt into their own state with the typed
  `StateHook` and `options.state_hook = app_state_hook(&mut app)`; never invent
  app state. `state.restore` validates every key/type/bound before the UI
  thread applies; stale keys are `NotFound`. Watch/restart is client-side
  (`scripts/ui-watch.sh`) and must verify the restored state.

## Semantics and accessibility

- Publish a real role, name, states, actions, and relations for every node.
- Form components emit `labelled_by`/`described_by`; interactive nodes are
  focusable and keyboard-activatable.
- Overlays own scrim, focus trap, focus restore, and Escape.
- Audit (`semantics_audit`) is the source of truth; do not special-case tests.
- Prefer 44px targets; 24px is the enforced minimum. Justify compact controls.

## Tests and budgets

- Run the narrow filter you changed, then `kit`, `semantics`, and `uitest`:
  `scripts/ui-test.sh --tcc --filter <group>`. On Windows use the LLVM compiler
  and `scripts/ui-test.ps1 -Compiler llvm -Filter <group>` (GTK-only filters
  report `BLOCKED` honestly; see `WINDOWS_HANDOFF.md`).
- Visual changes need a reviewed golden (1x/2x, light/dark, compact where
  relevant) and no unexplained golden churn.
- Also run `scripts/ui-lint.sh`, `scripts/ui-api-index.sh --check`,
  `scripts/ui-catalog.sh --check`, and `scripts/ui-verify.sh --packet <id>`.
- Do not regress compile time, peak memory, generated-code quality, or the
  benchmark gates in `BENCHMARKS.md`. Measure; do not claim.

## Debug and protocol

- `ui_debug` is a real TCP/NDJSON server; it must not run on the UI thread or
  re-enter the GTK loop. One client at a time today.
- Redact secure text in every method. Confine capture writes to the configured
  root. Return typed `Unsupported` for unimplemented verbs — never fake success.
- Protocol changes update `PROTOCOL.md`, `contracts/protocol.json`, and the
  probe (`scripts/ui_debug_probe.py`).

## Definition of done

Code + catalog/doc generation + tests + evidence. Record exact commands and
logs under `lang/docs/ui/evidence/<packet>/`; a suite that did not run is not a
pass. Update `STATUS.md`/`STATUS.json` only with real results.
