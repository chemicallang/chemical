# Changelog

All notable changes to Chemical are documented here. This file is part of the
binding proof policy in [`AGENTS.md`](AGENTS.md): **no performance, size,
safety, or comparison claim is listed without a validated same-host receipt**
under `bench/competitive/results/<version>/` and a generated report
(`scripts/bench-prove.sh report` / `gen_report.py --check`). Never paste
unmeasured rival numbers, never include Bend in runtime/RSS/binary-size rows,
and never delete a loss or unavailable-rival note.

**Status of this file (2026-12-25): scaffolding only.** Sections for Release A
and Release B are templates with explicit placeholders. Nothing below is
implemented, measured, approved, or released unless a checked item links a
merged change and a validated receipt. Owner decisions remain pending in the
workspace ledger `docs/memory-safety-owner-decisions.md`.

Format per release: `Breaking`, `Added (opt-in)`, `Safety rules/tests`,
`Performance (receipt links)`, `Bug fixes`, `Migration`, `Honest gaps/losses`.
Scope/version contract: `docs/memory-safety-release-scope.md`; checklists:
`docs/memory-safety-release-checklist.md`; plan:
`docs/memory-safety-execution-plan.md` §2.5/§6.

---

## v0.6.9 — Baseline (pre-Release-A)

**Status:** baseline release at the start of the two-release memory-safety
program; not a new safety/performance claim.

- Reference baseline version: `v0.6.9` (see `CMakeLists.txt`; execution plan
  §2.5/§7). Historical safety notes remain in
  [`lang/docs/safety-sharpen/RELEASE_NOTES.md`](lang/docs/safety-sharpen/RELEASE_NOTES.md).
- Compiler size baseline recorded for planning (not a new claim): release
  `TCCCompiler` **4,001,592 B** measured in this checkout, and **3,989,304 B**
  recorded in `lang/docs/safety-sharpen/metrics.json`. The 91.9 MB figure in
  `lang/docs/safety/perf-baseline.json` is stale debug-era data.
- Fresh baseline test counts, host fingerprint, and receipts are pending Phase 0
  (`docs/memory-safety-baseline.md`, plan P0.1/P0.2); do not cite old counts as
  current.
- No new features, breaking changes, or benchmark claims in this baseline entry.

---

## v0.7.0 — Release A (template — PLACEHOLDER, not released)

**Status:** **PLACEHOLDER — pending implementation, validation, and release.**
Release A is strictly **non-breaking**: additive/opt-in features, internal
improvements, and documented bug fixes only. Existing valid source must keep
compiling with the same observable semantics except explicitly listed bug fixes;
legacy release defaults (`release_fast`/current default), public APIs, and
ABI/layout for existing code remain unchanged. No Release B item may slip in
(lifetime removal, checked-default, linear std resources, public layout/niche
default, caps default-deny, call-mode enforcement, closure default rejection).

### Added (opt-in)

> Placeholders from plan §2.1 (A1–A22). Replace `PENDING` with the merged PR and
> docs link only when implemented and tested; keep every item explicitly opt-in
> or additive. No invented API names or behavior.

- PENDING — A1: competitive benchmark harness, receipt schema, CI/PR gates.
- PENDING — A2: opt-in checked-release profile/flag, `@overflow(wrap)`/wrapping
  ops, bounds-check coverage audit (default release semantics unchanged).
- PENDING — A3: origin inference accepted alongside explicit lifetimes, default
  union return origin, optional `@from(...)`, MIR origin-mask summaries
  alongside existing regions.
- PENDING — A4: optional explicit call-site `move`/`mut` syntax acceptance and
  diagnostics (no enforcement change).
- PENDING — A5: opt-in `linear` type modifier and MIR must-consume analysis for
  new/opt-in linear types only (existing std resources not retagged).
- PENDING — A6: `Arena`/`GenArena`/`Handle` library types after soundness
  design review.
- PENDING — A7: disjoint mutable access APIs (`split_at_mut`,
  `get_disjoint_mut`, disjoint iterators, `get_many_mut`).
- PENDING — A8: local non-escaping closure analysis/stack/inline optimization
  and escape diagnostics (no default rejection).
- PENDING — A9: layout solver + `MIRLayout`/`MIRFacts` facts; non-null refs
  where already guaranteed; opt-in/new niched types (public defaults unchanged).
- PENDING — A10: alias metadata (`noalias`, `readonly`, `nonnull`,
  `dereferenceable`, `range`, `noundef`), cold trap blocks, move/copy elision,
  drop-flag/dead-drop tightening.
- PENDING — A11: guaranteed construct-in-destination / no construct-then-copy.
- PENDING — A12: MIR range/difference analysis, BCE, `--bce-report`/
  `--check-report`, `@checkfree`.
- PENDING — A13: effect bits `[no_alloc]`, `[no_unsafe]`, `[no_blocking]`,
  `[pure]`, module policy defaults, `[no_panic]` propagation completion.
- PENDING — A14: optional capability manifest fields (`caps`) and opt-in
  enforcement.
- PENDING — A15: content-addressed incremental compiler/cache and stable hashes.
- PENDING — A16: parallel parse/check/type/instantiate and worker-local arenas.
- PENDING — A17: additive `par for` / `simd for` / `par simd for` with
  independence checks and `distinct` parameters (zero-runtime guard).
- PENDING — A18: opt-in compact library types (`CompactVec<T>`, `VarString`,
  optional opt-in layout types) — never default layout changes.
- PENDING — A19: scoped threads/structured concurrency APIs (`scope`, linear
  `Task`, cancel/join).
- PENDING — A20: wrapper escape summaries and narrow audited `@trusted`-style
  annotations.
- PENDING — A21: additive std ergonomics (`Option`/`Result` combinators,
  `&[N]T -> &[T]` coercion if safe, `try_*` annotations, opt-in `@pure_drop`).
- PENDING — A22: documentation, skills, diagnostics, tests, changelog,
  migration-tool scaffolding.

### Safety rules/tests

- PENDING — every new safety rule/feature has a compile-fail negative test with
  a stable `SAFE-*` code plus a positive regression. List rule codes and test
  paths after implementation (do not invent codes).
- PENDING — whole-tree `safety-audit.sh`, raw-surface audit, API audit, and
  size metrics results.
- PENDING — bug-fix exception list (e.g. any stricter `[no_panic]` rejections
  must enumerate every newly rejected shape with before/after tests; if not
  accepted, move to Release B per plan §1.4.4).

### Performance (receipt links)

> No hand-entered numbers. Generate tables with `scripts/bench-prove.sh report`
> from committed receipts only; include losses and unavailable rivals.

| Claim | Suite / workload | Receipt path | Status |
|---|---|---|---|
| PENDING | PENDING | PENDING | PENDING — no validated receipt |

### Bug fixes

- PENDING — list documented behavior fixes with before/after tests. No silent
  semantic changes.

### Migration

- None required for Release A (opt-in/additive only). Existing valid programs
  must compile with the same observable semantics except documented bug fixes;
  old lifetime syntax and legacy release defaults remain accepted and unchanged.
- New probes/apps/migration scaffolding for Release B land in A while legacy
  features continue to work (see `docs/memory-safety-release-scope.md`).

### Honest gaps/losses

- PENDING — list every failed target, losing row, unavailable rival/toolchain,
  exploratory-only result, and remaining implementation gap. Never hide a loss
  or weaken a target to claim a win.

---

## v1.0.0 — Release B (template — PLACEHOLDER, not released)

**Status:** **PLACEHOLDER — pending Release A, explicit owner approval, and the
deletion readiness gate.** Release B is the **single one-time breaking bundle**
(v1.0.0 per plan §2.5 unless owner decides otherwise). No B item may land
without its owner decision recorded in `docs/memory-safety-owner-decisions.md`,
full migration tooling/diagnostics, and (for removals) all deletion-gate
conditions met. If any condition is unmet, that legacy feature stays accepted
and the removal slips out of Release B.

### Breaking

> Placeholders from plan §2.2 (B1–B10). Every entry requires owner approval and
> migration evidence; B2 lifetime removal is **pending — no approval given** and
> waits until replacement/migration/probes/apps/benchmarks complete first.

- PENDING — B1: default checked bounds/overflow/div/shift/validity in release
  builds; checked release default; unchecked modes renamed/deprecated; explicit
  `@overflow(wrap)` opt-outs.
- PENDING — B2: lifetime syntax/HRTB removal (ONLY after deletion gate §2.4 and
  recorded owner approval); origin inference default/only surface; direct-ref
  loan fix. **Current decision: pending — no approval given.**
- PENDING — B3: enforce call-site `move`/`mut` (conditional on owner approval;
  recommendation keeps `&T`/`&mut T` type sigils).
- PENDING — B4: linear std resources list post-owner approval (`Fd`, `DirFd`,
  `Task`, `Shared<T>`, lock guards, `FutureHandle`, FFI handles) and consuming
  APIs.
- PENDING — B5: public niche/layout defaults and non-null reference ABI if
  approved after layout audit; `@repr("C")`/FFI layouts unchanged.
- PENDING — B6: non-escaping closures default (conditional on P0.6 audit and
  owner approval); escaping via explicit `std::function`/owned container.
- PENDING — B7: default-deny capability policy for downloaded dependencies
  (conditional on approval; local packages explicit).
- PENDING — B8: raw-surface offenders become `unsafe func` or checked view
  parameters (checked alternatives and callers migrated).
- PENDING — B9: any approved default enum/`vector`/`string`/`str` layout
  change (only if owner approves; versioned ABI/migration).
- PENDING — B10: removal/deprecation of legacy safe APIs if explicitly decided
  (prefer additive; none required by default).

### Migration

- PENDING — migration tool/diagnostics (`scripts/migrate-to-1.0.py` or
  `chemical migrate`) with dry-run default, diff, idempotence, comment/format
  preservation, stable diagnostic codes, and golden corpus under
  `lang/tests/migration/**` (before/after compile+run parity).
- PENDING — per-breaking-item migration notes and manual-review cases; do not
  mark migration complete until all first-party libraries/apps/examples/tests/
  benches/probes are migrated while legacy still worked in A.

### Rollback

- PENDING — Release A (`v0.7.x`) remains the stable rollback target until B
  migration is complete; B reverts as a whole branch if a soundness/ABI
  regression is found (no partial B). Caches are keyed by compiler
  version/target/mode/policy so rollback cannot reuse incompatible artifacts;
  receipts are invalidated on binary hash change and superseded claims are
  marked in generated reports.

### Performance (receipt links)

> Full core-12 fresh same-host claim-grade receipts only; failed targets fixed or
> claim removed; losses published; Bend excluded from runtime tables.

| Claim | Suite / workload | Receipt path | Status |
|---|---|---|---|
| PENDING | PENDING | PENDING | PENDING — no validated receipt |

### Honest gaps/losses

- PENDING — list all failed targets, losses, unavailable rivals, unapproved or
  deferred B items, and migration caveats.

---

## Post-B policy (v1.x)

After `v1.0.0`, normal **minor releases (`v1.x`) only**: stability, additive
improvements, performance work, and small bug fixes. No repeated breaking waves
and no default semantic/ABI/layout/API breaks. Any unavoidable break requires
explicit owner approval via a new major-version process, never a routine
release. Every feature/perf/size/safety claim still requires fresh validated
same-host receipts and the `bench_proof` gates; competitor pins and receipts are
refreshed per release; losses remain published.
