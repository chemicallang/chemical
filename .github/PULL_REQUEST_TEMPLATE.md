<!--
Chemical pull-request template — binding proof & release policy.
Read AGENTS.md "Benchmark proof & drastic-change rules" and load the
`bench_proof` skill before filling this out. No claim without a validated
same-host receipt; never delete/weaken losses, benchmarks, tests, or targets.
-->

## Summary

<!-- What changed and why. Keep it factual; no unmeasured numbers. -->

## Required classification

- **Change class** (select one or more): `bugfix` / `internal` / `feature` / `perf` / `size` / `compile` / `safety`
- **Release target**: `A` (`v0.7.0`, non-breaking) / `B` (`v1.0.0`, one-time breaking bundle) / `post-B` (minor additive only)
- **No-breaking classification**: `non-breaking` / `breaking (Release B only)` / `N/A internal-only`
  - Why this is non-breaking (or why it must wait for Release B):
  - Compatibility evidence (pre-change corpus compile/run output, API snapshot diff, ABI/`sizeof`/`offsetof` snapshot, `@repr("C")` / FFI check, behavior-preserving tests, links):
- **Owner approval**: `not required` / `required`
  - For any Release B / drastic change / deletion / plan exception, link the recorded entry in `docs/memory-safety-owner-decisions.md` (ID, scope, date, answer):
  - If no owner approval is recorded: stop — do not implement/merge removal or reshape.

## Benchmark proof (mandatory for `feature`, `perf`, `size`, `compile`, `safety`)

- **Claim type(s)**: `feature` / `perf` / `size` / `compile` / `safety` / `none (explain why)`
- **Claim wording (exact sentence, if any; no unmeasured adjectives)**:
- **Suites required / suites run** (core 12 as applicable; Goose included, Bend excluded from runtime/RSS/binary-size):
- **Base commit / head commit**:
- **Pinned rival/toolchain versions** (`bench/competitive/pins.toml`):
- **Commands run** (e.g. `./scripts/bench-prove.sh doctor/build/run/validate/gate/report/self-test`):
- **Receipt paths** (`bench/competitive/results/<version>/<suite>/<workload>-<variant>.json`):
- **Target bars met** (`bench/competitive/targets.json`; state which rows pass/fail):
- **Losses / honest gaps / unavailable rivals** (must be published; `unavailable` is never zero; no cross-host claims):
- **Parity / A/A / ABBA / pinning / load / host fingerprint evidence**:
- **`scripts/bench-prove.sh report` + `gen_report.py --check`** result (README/release tables generated from receipts only):
- **TIER CHECK**: claim-grade (pinned host, checks on, ≥10 runs, parity before timing) / exploratory only (never a claim)

## Negative, safety, sanitizer, runtime, and layout evidence

- **Negative (compile-fail) tests added/updated + stable `SAFE-*`/`REMOVED-*` code** (paths):
- **Positive regression tests**:
- **Sanitizers / TSAN / ASAN / UBSAN / LLVM parity results** (list commands):
- **Whole-tree audits**: `./scripts/safety-audit.sh` / `python3 scripts/safety-raw-surface-audit.py` / `./scripts/safety-sharpen-api-audit.sh` results:
- **Zero-runtime audit** (no hidden VM/heap manager/GC/RC/effect runtime/scheduler/unwinder/interpreter; `par for` explicit threading only; symbols/linked libs audited):
- **API snapshot diff** (additive-only for A; versioned/breaking only for B with migration, path):
- **Compiler size gate**: `./scripts/safety-sharpen-metrics.sh` result — release `TCCCompiler` ≤4 MB goal / 5 MB hard ceiling (current baseline ~4.0 MB, not stale 91.9 MB debug):
- **Binary size / RSS / startup impact** if claimed (receipt link):

## Rollback plan

- **Rollback procedure** (revert commit(s) / feature-flag internal path / keep legacy accepted / A `v0.7.x` rollback target / Release B reverts as a whole):
- **Data/cache/receipt impact** (compiler-version/target/mode/policy cache keys; invalidate receipts on binary hash change; mark superseded in report if publication rolled back):

## Deletion-gate evidence (required only when removing or reshaping a feature/default)

- [ ] Replacement exists and is accepted **alongside** the legacy feature
- [ ] 100% of first-party Chemical code (`lang/libs/**`, `std`, examples, apps, tests, benches, probes, scripts) migrated while legacy still works
- [ ] New probes/apps exercise the replacement; all libraries/apps compile on **TCC + LLVM**
- [ ] Mechanical zero-usage audit passes (e.g. `--deny-legacy-lifetimes` / `--deny-legacy-modes` / `scripts/feature-usage-audit.py`) outside enumerated negative/migration fixtures
- [ ] Migration tool + golden corpus (`lang/tests/migration/**`) + parity/benchmark receipts are green
- [ ] Explicit owner approval recorded in `docs/memory-safety-owner-decisions.md` (ID/date/scope/rollback)
- [ ] Ran `cd chemical && ./scripts/deletion-gate.sh --feature <feature> --root .. --chemical . --dry-run` (or `--json --report <path>`) and it exited **0** with `verdict: READY`; report attached (see `docs/memory-safety-deletion-gate.md`):
- **No bypass:** there is no `--owner-decision` flag or environment-variable override; passing tests, silence, pending/rejected/deferred/blank ledger rows, any legacy use outside the enumerated `lang/tests/negative` / `lang/tests/migration` fixtures, or missing/stale/placeholder evidence all fail closed (`NOT READY`, nonzero exit).
- Evidence links / gate report path:

## Final checklist

- [ ] No claim without a validated same-host receipt; exploratory data is not used for claims
- [ ] Safe-tier benchmark source has zero `unsafe` tokens/ops; zero-runtime audit clean; Bend excluded from runtime claims
- [ ] Losses/unavailable rivals published; no benchmarks, tests, baselines, targets, or receipts deleted/weakened/edited
- [ ] Existing valid programs/API/ABI/layout remain compatible unless Release B + owner-approved + migration path included
- [ ] `docs/` scope/migration notes and `CHANGELOG.md` updated with receipt links (no hand-entered unmeasured numbers)
