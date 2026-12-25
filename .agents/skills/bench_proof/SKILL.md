---
name: Benchmark Proof
description: Mandatory proof-by-benchmark workflow for Chemical agents — when a feature/perf/safety/size/compile claim needs evidence, exact `scripts/bench-prove.sh` commands, receipt schema, suite/target list (incl. Goose; Bend excluded), ABBA/A-A/parity/pinning/load/unavailable rules, safe-tier zero-unsafe and zero-runtime audits, required negative/safety tests, loss handling, README/report generation, anti-cheat rules, PR/CI gates, and the owner-confirmation/deletion-readiness gate.
---

# Benchmark Proof — Mandatory Agent Workflow

**Binding rule:** no claim without a validated **same-host** receipt. "Faster",
"smaller", "safer", "beats", "zero-cost", "no unsafe", and "no runtime" are
blocked unless the receipts and gates below pass. This skill implements
`docs/memory-safety-execution-plan.md` §2–§4 (workspace root; `../docs/` from
the `chemical` repo) and is required by `AGENTS.md`.

Related reading:

- `bench/competitive/README.md` — methodology, pins, target bars, claim policy.
- `bench/competitive/METHODOLOGY.md` — fairness contract.
- `bench/competitive/receipt.schema.json` — receipt schema enforced by the validator.
- `bench/competitive/targets.json`, `bench/competitive/pins.toml` — target bars and pinned rivals.
- `../docs/memory-safety-execution-plan.md` — §2 scope/deletion gate, §3 proof system, §4 benchmark program, §6 checklists, §8 owner decisions.
- `../docs/memory-safety-owner-decisions.md` — owner decision ledger (all pending until recorded).
- `../docs/memory-safety-release-scope.md`, `../docs/memory-safety-release-checklist.md`.
- `benchmark_dashboard` skill — dashboard analytics (gh-pages) vs the explicit main-branch receipt exception.

---

## 1. When proof is mandatory

Load this skill and run the proof workflow whenever a change:

- is labeled `feature`, `perf`, `size`, `compile`, or `safety`;
- touches `compiler/mir/`, `compiler/CodegenMir.cpp`, `compiler/mir/MIREmitter.cpp`,
  `compiler/preprocess/` (2c/C codegen), parser/AST/typecheck/symres,
  `lang/libs/std` containers/layout, benchmark sources, or safety annotations;
- adds or changes a safety rule (also requires a compile-fail negative test
  with a stable `SAFE-*` code plus a positive regression);
- changes compiler size, compile time, generated-code quality, binary size,
  RSS, startup, or benchmark/CI policy;
- updates README/release notes with any performance, size, safety, or
  comparison number;
- proposes removing/reshaping a language feature or default (see §10 — stop and
  ask the owner first).

**What counts as a claim:** any comparative or quantitative statement about
speed, memory/RSS, binary size, compile latency, safety overhead, check
elimination, or "no runtime" in a PR, README, changelog, release note, doc, or
commit message. Qualitative descriptions of new opt-in syntax are not claims,
but if the PR changes compiler/MIR/std/codegen paths it still needs the relevant
correctness and size gates.

**Classification:**

| Change class | Required evidence |
|---|---|
| `bugfix` (no claim) | Relevant negative/positive tests, sanitizer/audit gate; receipts only if the bug involved perf/size/safety behavior or paths listed above |
| `internal` | Build/tests + size gate; no claim language |
| `feature` | Negative/positive tests + receipts for affected suites + docs/README generated from receipts |
| `perf` | Claim-grade same-host ABBA/randomized receipts + A/A control + parity + benchmark gate |
| `size` | Binary-size/RSS/startup receipts + compiler size gate (`safety-sharpen-metrics.sh`) |
| `compile` | Compile-scale receipts (cold/warm/leaf/mid edit) + A/A + no regression gate |
| `safety` | Negative/safety suite + sanitizer evidence + zero-unsafe safe-tier audit + zero-runtime audit; speed is never a substitute for safety proof |

If you cannot produce claim-grade evidence, **make no claim** (or label the
receipt `exploratory` for diagnosis only). Never label exploratory data as a
claim.

---

## 2. Exact commands

Single agent-facing entry point: `scripts/bench-prove.sh`.

```bash
# 0. Environment/pin check. Missing rivals are recorded unavailable, never zero.
./scripts/bench-prove.sh doctor

# 1. Build base + head compilers cleanly; record source/compiler hashes.
./scripts/bench-prove.sh build --base <git-ref> --head HEAD --modes tcc,llvm

# 2. Run a suite: same-host ABBA/random, parity-first, A/A control, load gate,
#    wait4 peak RSS, binary size, safety/runtime audits.
./scripts/bench-prove.sh run \
  --base <git-ref> --head HEAD \
  --suite clbg-kernels --workloads all \
  --rivals clang,blood --runs 10 --order ABBA \
  --out bench/competitive/results/<version>/clbg-kernels

# 3. Validate an existing receipt set against schema, pins, hashes and targets.
./scripts/bench-prove.sh validate \
  --receipts bench/competitive/results/<version> \
  --targets bench/competitive/targets.json

# 4. Hard gate for a feature/perf/safety claim (blocks failed bars/noise/missing evidence).
./scripts/bench-prove.sh gate --pr <number> --base <git-ref> --head HEAD \
  --suites <required-suite-list> --claims feature,perf

# 5. Regenerate README/release tables and summaries from receipts only.
./scripts/bench-prove.sh report

# 6. Harness self-test (validator negatives + A/A smoke).
./scripts/bench-prove.sh self-test
```

The underlying harness lives in `bench/competitive/harness/` (`run`,
`validate`, `gen_report`, `audit_runtime`, `probe_env`). CI also runs
`bench/competitive/harness/gen_report.py --check` (via `report` in the
workflow) so committed tables cannot drift from receipts.

**No silent pass:** all commands fail closed. Do not use `continue-on-error`,
swallow errors, fill zeros, or hand-edit receipt JSON/tables. If the host is
noisy/shared, the run is `exploratory` at best and cannot satisfy a claim gate.

---

## 3. Core suites and targets

**Tiers — never mix in one row:**

- `strict-1to1`: same algorithm/line-for-line port; official reference drivers;
  rivals include clang-23 `-O3 -march=x86-64-v3` (record FMA policy), Blood
  release/thin (re-pin latest at claim time), and named C libraries.
- `idiomatic-safe`: safe Chemical std APIs, **zero `unsafe`** in benchmark
  source; rivals on their matching safe tier; native libraries are labelled by
  their own tier.
- `unchecked-internal`: benchmark-only build with checks removed to measure
  safety overhead; never shipped/headline, never a win claim.
- `exploratory`: noisy/shared host or mismatched scope/rivals; never used for a
  claim.

**Core 12 release-gate suites** (exact suite IDs in
`bench/competitive/targets.json`: `clbg-kernels`, `compile-scale`, `json`,
`zlib`, `lz4`, `image`, `safety-overhead`, `size-rss-startup`, `goose`,
`goose-evaluations`, `micro`, `ui`; details and target numbers in plan
§4.1–§4.2 and `bench/competitive/targets.json`):

1. CLBG 5 kernels — `binary-trees`, `fannkuch-redux`, `mandelbrot`, `nbody`,
   `spectral-norm` (strict 1:1 vs Blood/clang; parity exact, RSS/bin gates).
2. Compile-scale — 1.045M LOC / 50-package chain generator + real corpus
   (cold/warm/leaf/mid/signature/comment edits, dev/release builds, self-build).
3. JSON — streams/DOM/typed (vs yyjson/simdjson/Blood; exact parity digest).
4. zlib — Silesia-12 compress L1/L6/L9 + decompress (vs libdeflate/Blood).
5. lz4 — block/frame compress/decompress (vs liblz4/Blood).
6. Image — PNG/JPEG/WebP deterministic 4K fixtures (`max_diff=0` parity).
7. Safety-overhead — checked vs unchecked-internal same source; target ≤2%
   geomean slowdown, 0% where checks are proven redundant, never disable checks
   in headline.
8. Binary-size / RSS / startup — CLI hello, kernels, JSON/zlib/image/lz4,
   UI examples.
9. Goose — the 16 Goose workloads reimplemented in Chemical; target ≥5% faster
   than fastest recorded Goose row and best safe Rust/C++ row, ≤0.95× lowest
   recorded peak memory, whole-process construction+teardown inside timing,
   exact parity, re-run same-host (Goose published numbers are directional only).
10. Goose 4 real-world evaluations (`ninja`, YAML, `jq` core, JSON tree) —
    re-run same-host; publish losses (e.g. Goose JSON loss).
11. Micro / check-elimination / `@checkfree` — hello/startup/RSS/bin,
    alloc counters, zero surviving checks where proven, BCE reports.
12. UI — only via `bench/ui-compare` contracts when the rival toolkits are
    actually installed on the same host; label GTK runtime-fallback caveat; no
    universal UI claim.

**Bend is excluded from runtime/RSS/binary-size comparison.** Bend ships
BendRT (heap/refcount/scheduler/effect runtime), so it is not a runtime rival
and must never appear in runtime tables, HEADLINES, or the 12-suite release
gate. Use Bend only as design inspiration for static `linear`/`erased`/laws
checks. At most, a separately labelled checker/compile-time appendix is allowed
only if a comparable property/negative suite and non-runtime harness exist
(`checker-only`, same receipt schema minus runtime). If in doubt, skip Bend
entirely from claims.

**Pins:** pin exact rival/toolchain versions, asset checksums, host fingerprints,
and inputs. Re-pin at release boundaries only, with owner-reviewed
`pins.toml`/`targets.json` changes and rationale; never re-pin mid-PR to turn a
loss into a win. If a rival/toolchain is unavailable, record `unavailable` with
probe output and minimum install command — never zero and never another
machine's number.

### Adding a new suite/workload

1. **Own only your suite directory** (disjoint-writer rule):
   `bench/competitive/suites/<suite>/<workload>/` with the safe-tier Chemical
   source (`chemical/main.ch` or module layout), the rival driver/source
   (`c/main.c`, etc.), and a `bench.toml` declaring inputs (hashes/sizes),
   compiler/rival flags, parity digest/rule, scope (process/startup/RSS/threads),
   tier (`strict-1to1`/`idiomatic-safe`/`unchecked-internal`/`exploratory`), and
   pinned versions/provenance. Implementation is additive bench files only —
   never touch existing benchmarks or weaken targets.
2. **Safe tier = zero `unsafe`** in benchmark source; no FFI/asm/raw-pointer
   workaround; declare any std/native library use and label the tier honestly.
   Rival drivers may be pinned binaries or faithful spec reimplementations with
   provenance recorded (no incompatible source copying).
3. **Targets and pins:** add target bars in `targets.json` (and pins in
   `pins.toml`) only through owner-reviewed release-boundary changes with
   rationale; never add a Bend runtime suite or Bend row (excluded from
   runtime/RSS/binary-size). Existing target bars must not be weakened mid-PR.
4. **Parity first:** define the exact stdout/exit/pixel digest check in
   `bench.toml`; run parity on both arms before timing. Any mismatch rejects the
   receipt.
5. **Negative/harness tests:** add validator negative cases (missing parity, host
   mismatch, unsafe token, hidden runtime symbol, insufficient runs) in the
   harness self-test; add the paired safety tests from §7 for the feature area.
6. **Run + publish:** use `scripts/bench-prove.sh run --suite <suite>
   --workloads all`, output under `bench/competitive/results/<version>/<suite>/`
   (small redacted JSON + generated `summary.md`), validate with
   `scripts/bench-prove.sh validate`, update README/release tables only via
   `scripts/bench-prove.sh report` / `gen_report.py --check`, and publish any
   losses. `bench/competitive/suites/` changes are protected paths, so the PR
   gate requires receipts.

---

## 4. Receipt schema and validation

Schema path: `bench/competitive/receipt.schema.json`. Receipts are small,
redacted, deterministic JSON files committed under
`bench/competitive/results/<version>/<suite>/` (raw multi-GB logs/binaries stay
outside git; the receipt stores hashes/paths). Minimum fields (plan §3.3):

- `schema`, `suite`, `workload`, `tier`, `scope`, `chemical_version`
- `commit` (`base`, `head`, `head_dirty`), `compiler` hashes, `source_sha256`
- `pins` and `flags` (rival/compiler flags, overflow policy, runtime)
- `environment` (CPU, vCPUs, OS/kernel, governor, SMT, load, steal, host fingerprint)
- `config` (runs, warmup, order, pinned, load cap, seed)
- `parity` (`ok`, stdout SHA-256, output/pixel result, size)
- `measurements` for both arms (median, CI95, MAD, instructions/cycles,
  peak RSS, stripped bytes)
- `ratio` (median, CI95, verdict) and `aa_control` (`ok`, ratio, CI95)
- `safety` (`tier_unsafe_tokens`, compiler safety audit, negative tests,
  sanitizers, `runtime_audit` with forbidden runtime symbols and linked libs)
- `claim` (kind, `targets_met`, `losses` list) and `artifacts`

**Validator rules (fail closed):**

1. Source/compiler/binary/workload hashes match checked-out commits and pinned
   toolchains; no dirty tree unless `tier=exploratory` (never a claim).
2. All runs are listed (no cherry-picking); median/CI recomputed by validator;
   predeclared sample size; `aa_control.ok` passes.
3. Same host fingerprint both arms; CPU pinned; load gate; governor/SMT/steal/
   load recorded; missing rival = `unavailable`, never a claim.
4. Parity is verified **before** timing (`parity.ok=true`; exact stdout digest
   or documented pixel tolerance with `max_diff=0` for image fixtures).
5. Safe tier has **zero `unsafe` tokens/ops** (token scan + compiler safety
   report); any FFI/libc use is declared as std/native library and listed;
   `runtime_audit` has **zero forbidden runtime symbols**.
6. Flags/pins/policies recorded; headline claims use `checked` safety policy,
   never an unchecked-internal build.
7. Targets are evaluated strictly; ratio/CI must establish the claim. A failed
   bar, parity mismatch, failed A/A, missing receipt, or `inconclusive` result
   blocks the claim (it does not block an honest bugfix PR that makes no claim).

---

## 5. Running a claim-grade comparison

**One-time host prep:** run `./scripts/bench-prove.sh doctor`; provision pinned
toolchains with `scripts/bench-provision.sh` (pinned clang-23, Go, Blood, Goose,
native libs; do not provision BendRT for runtime comparison). Use a dedicated
pinned host; record missing tools as `unavailable`.

**Procedure for a claim:**

1. **Build** base and head cleanly (`build --base --head --modes tcc,llvm`) and
   record compiler/source hashes; no dirty tree.
2. **Doctor** to verify pins, CPU governor, load ceiling, and host fingerprint.
3. **Parity first:** compile/run both arms on identical inputs; verify exact
   parity (or documented pixel `max_diff=0`) before timing. Mismatch rejects the
   receipt.
4. **ABBA / randomized order:** predeclare `--runs` (≥10 for claims), warmup ≥3,
   interleave arms ABBA or predeclared randomized order. **A/A control** (same
   binary vs itself) must pass in every batch.
5. **Pinning/load:** pin CPU (`taskset`/affinity), record governor/SMT/steal,
   enforce load ceiling (≤0.5 load_1m max unless methodology says otherwise),
   record allocator/linker/FMA/thread count.
6. **Measure:** median/CI95/MAD, instructions/cycles where available, `wait4`
   peak RSS, stripped binary bytes; whole-process scope where the contract says
   so (Goose fairness).
7. **Safety/runtime audit:** zero unsafe tokens/ops in safe-tier source;
   positive/negative safety suites; ASAN/UBSAN/TSAN as mapped; `audit_runtime.py`
   proves there is no embedded runtime VM, heap manager, GC, RC runtime, effect
   runtime, scheduler, work-stealing runtime, exception unwinder, or interpreter
   in produced binaries. Allowed: libc/OS (`malloc`/`free`, `pthread` only when
   explicitly used), compiler trap stubs (`__chc_*_fail`), explicitly linked
   Chemical std code. `par for`/threads must be explicitly imported/linked and
   recorded; ordinary binaries must not gain scheduler symbols.
8. **Validate + gate:** `validate` the receipt set, then `gate` for the PR with
   required suites and claims. Never hand-edit JSON.

**"Beat rival" requires all of:** Chemical safe-tier build (checks on) vs the
named pinned rival on the **same host**/same batch, ≥10 runs (or predeclared
larger sample), warmup, pinned CPU, load cap, same allocator/linker/FMA/thread
scope (or documented justified difference); Chemical median lower than the
rival row and target bar met, paired 95% CI excluding 1.0 (or predeclared test);
A/A passes; parity exact; memory/binary gates met; safety/zero-runtime audit
clean; receipt generated by harness; any failure is published as a loss or the
claim is removed.

---

## 6. Safe-tier token audit and zero-runtime audit

- **Safe-tier token audit:** benchmark `.ch` source under `suites/**` must have
  **zero** `unsafe` tokens/ops (no raw pointers, no `unsafe { }`, no `unsafe(...)`,
  no FFI/asm workaround inside benchmark source). Allowed library use must be
  declared std/native and recorded; use of libc/native libraries puts that row
  in its proper labelled tier, not silent safe tier.
- **Zero-runtime audit:** inspect produced binaries/symbols/linked libs. Reject
  any embedded runtime VM, heap manager, GC, refcount runtime, effect runtime,
  scheduler, work-stealing runtime, exception unwinder, or interpreter. A hidden
  runtime auto-pulled into ordinary binaries is a release blocker. Allowed:
  libc/OS services (incl. `malloc`/`free`; `pthread` only for explicitly
  threaded programs), compiler trap stubs (`__chc_*_fail`), explicitly linked
  Chemical std library code.
- `par for`/`simd for`/`par simd for`: `par` lowers only to an explicit existing
  std/OS threading path (no auto-linked hidden scheduler); targets without
  threads fall back to sequential execution and document it; record extra
  runtime symbols and RSS. `simd` stays in-process/vectorized with no runtime.
- **Bend:** no runtime/RSS/binary-size rows; checker-only appendix only under
  the conditions in §3.

---

## 7. Negative and safety tests (paired with benchmarks)

Every safety rule/feature needs a **negative (compile-fail) test** in
`lang/tests/negative/src/*.ch` asserting the expected stable `SAFE-*` code (or
`REMOVED-*` for removed syntax) plus a **positive regression test** in the
relevant suite. The receipt records the related suite results. Never delete,
relax, or skip tests/baselines to pass.

| Change area | Required test / sanitizer gates |
|---|---|
| Borrow / origin / lifetime / closure / linear / move | `./scripts/test.sh --tcc --negative`, `--safety`, `--libs`, `--api`; LLVM parity; `./scripts/test.sh --tcc --mirtests` |
| MIR checks / range analysis / BCE / `@checkfree` / alias metadata | MIRTests; negative soundness cases proving checks are not elided when bounds/overflow/alias can fail; `--sanitize=address,undefined` on affected suites; differential checked/unchecked outputs; `@checkfree` proof tests |
| Parallel / SIMD / threads / async / channels | New race/independence negative tests; `./scripts/test.sh --llvm --thread-tsan`; TSAN async smoke; parity/determinism/fallback tests |
| Layout / ABI / FFI / niche | `sizeof`/`alignof`/`offsetof` assertions; C ABI/FFI tests; `--sanitize=undefined,address`; `@repr("C")` unchanged tests; API/layout snapshot |
| Effects / caps / unsafe boundaries | `python3 scripts/safety-raw-surface-audit.py`; `./scripts/safety-audit.sh`; `./scripts/safety-sharpen-api-audit.sh`; negative effect/cap tests |
| Compiler caching / parallelism | Stale-cache/invalidation tests; deterministic `--jobs 1`; ASAN/TSAN; compile-scale receipts |
| Every PR | Compiler size `./scripts/safety-sharpen-metrics.sh`; relevant GFM suite; no test deletion |

---

## 8. Handling losses, noise, unavailable rivals

- **Publish losses.** A failed target, losing row, or honest gap must appear in
  the receipt's `claim.losses`, generated `summary.md`, and README/release
  notes. Never delete a loss, hide a benchmark, change inputs to win, or weaken
  targets. Fix the implementation or remove the claim.
- **Noisy/inconclusive:** run the predeclared extra batches once; if still
  inconclusive, mark `inconclusive`, block the claim, and record the gap.
  Exploratory runs may be kept for diagnosis but never in headline claims.
- **Unavailable rival/toolchain:** record `unavailable` with probe output and
  minimum install command; that rival's claim is blocked. Never fill zero and
  never copy another machine's number.
- **Failed bar:** either improve the implementation, fix benchmark fairness, or
  remove the claim. Re-pinning a rival/target requires owner-reviewed
  `pins.toml`/`targets.json` change with rationale at a release boundary, never
  mid-PR.
- **Re-run needed if compiler/source hash changes:** receipts expire for a new
  head commit or changed compiler binary/toolchain. Old receipts are historical
  evidence only.

---

## 9. Updating README/release notes (`gen_report.py --check`) and anti-cheat

**Only generated tables from committed receipts may be cited in README/release
notes/changelog.** Use `./scripts/bench-prove.sh report` (which drives
`bench/competitive/harness/gen_report.py`); CI runs `gen_report.py --check` and
fails on stale/edited tables. Reports must link receipt paths and state host,
date, pinned versions, flags, scope, tier, and include "What this does and does
not claim" plus honest gaps/losses. Never paste unmeasured rival numbers, mix
tiers/scopes in one row, claim universal wins, or include Bend runtime rows.

**Anti-cheat rules (enforced by validator + review + CI):**

1. No `unsafe` cheating in safe tier (zero unsafe tokens/ops in benchmark source).
2. No disabling checks in headline builds; `unchecked-internal` is labelled
   benchmark-only and never a win claim; `@overflow(wrap)` only when matching a
   rival's documented semantics and recorded in flags.
3. No hidden flags/compiler special cases; record every flag/linker/allocator/
   FMA/thread count; no benchmark-name/input special cases; ratchet tests detect
   special-casing.
4. No workload tampering (same algorithm, inputs, sizes, thread count, precision,
   construction/teardown scope as the contract).
5. No receipt forgery/editing; validator recomputes statistics from raw runs;
   hashes must match; no hand-edited JSON; no deleting losses from results/README.
6. No cherry-picking/omitting runs; retain all runs in the raw artifact; A/A
   every batch; report outliers and all runs; no best-of unless predeclared.
7. No cross-machine/cross-version claims; host fingerprint match; re-pin per release.
8. No source-copying/license violation; record provenance for rivals/specs.
9. No test deletion/relaxation; negative/safety/API snapshots are extended, never
   weakened; lowering a gate needs owner sign-off with rationale.
10. No hidden runtime; `audit_runtime.py` rejects forbidden runtime symbols and
    extra linked libraries.

---

## 10. PR/CI gates and owner confirmation/deletion gate

**PR:** use `.github/PULL_REQUEST_TEMPLATE.md`; every claim-bearing PR records
change class, release target (`A`/`B`/`post-B`), no-breaking/compatibility
evidence, suites/runs/receipt paths, base/head commits, target bars met, losses,
negative/safety tests with stable codes, sanitizer/TSAN/ASAN results, runtime
audit, API/layout snapshot and size gate, rollback plan, and owner sign-off for
any B/drastic/deletion change. Debug or exploratory receipts are not claim
evidence.

**CI (`chemical/.github/workflows/bench-prove.yml`):**

- `docs-policy` — required policy/harness files, receipt schema, zero-runtime and
  Bend-exclusion checks, safe-tier unsafe-token scan, `self-test`, `report`
  freshness, committed receipt validation.
- `safety-tests` — path-filtered negative/safety/libs/api/MIRTests/audit suites;
  no `continue-on-error`.
- `bench-smoke` — hosted parity/A-A smoke only; **cannot** award claim-grade
  status; validates committed receipts and records unavailable rivals honestly.
- `bench-prove` — claim gate on claim-bearing PRs: requires new/changed
  receipts and runs `scripts/bench-prove.sh gate`; fails closed if evidence is
  missing/exploratory. Claim-grade execution requires a self-hosted pinned
  runner `[self-hosted, linux, x64, chemical-pinned]` with provisioned
  toolchains; no secret/runner is assumed, and a missing receipt fails rather
  than passing silently.
- `release-gate` — tag/release only, on the pinned runner: full core 12 suites
  fresh receipts, migration golden corpus, full safety matrix, zero-runtime
  audit, compiler size gate, generated report check. Failure blocks release.

**Owner confirmation gate (drastic changes):** stop and ask the owner **before**
removing/reshaping any existing feature/default (lifetime syntax, `&`/`&mut`
type sigils, default overflow/checked-release, linear std resources, public
layout/ABI, closure/caps defaults, removing std APIs). Record decision, date,
scope, affected syntax/API/ABI, evidence links, answer
(`approved`/`rejected`/`deferred`), and rollback in
`../docs/memory-safety-owner-decisions.md`. Silence/prior general approval is
not approval. Additive replacements, migration tooling, probes/apps, and
benchmarks proceed first without deletion approval.

**Deletion readiness gate (binding):** no feature removal until (a) replacement
exists alongside legacy and is accepted; (b) 100% of first-party Chemical code
— `lang/libs/**`, std, examples, apps, tests, benchmark sources, probes,
templates, build scripts — is migrated while legacy still works; (c) new
probes/apps exercise the replacement and all libraries/apps compile TCC+LLVM;
(d) mechanical zero-usage audit (`--deny-legacy-lifetimes`/`--deny-legacy-modes`
/ `scripts/feature-usage-audit.py`) passes outside enumerated negative/migration
fixtures; (e) migration tool + golden corpus (`lang/tests/migration/**`) +
parity/benchmark receipts are green; (f) explicit owner approval is recorded.
If any condition is unmet, legacy stays accepted in Release B and removal slips.
Migration/probes/apps/benchmarks/migration tooling all happen **before** Release
B while the legacy feature is still accepted.

---

## 11. Agent checklist (short form)

- [ ] Classified change (`bugfix|internal|feature|perf|size|compile|safety`) and release target (`A|B|post-B`).
- [ ] Loaded `bench_proof`; no claim language without receipts.
- [ ] `scripts/bench-prove.sh doctor` + `build` + `run` for affected suites;
      parity first; ABBA/random ≥10 runs; A/A pass; pinned CPU; load gate; ≥3 warmup.
- [ ] Receipts validated (`validate`) and gate passed (`gate`); hashes match
      base/head/compiler/toolchain; no dirty tree; claim-grade not exploratory.
- [ ] Safe-tier zero unsafe tokens; zero-runtime audit clean; no Bend runtime row.
- [ ] Negative test + stable `SAFE-*` code + positive regression; mapped
      sanitizers/TSAN/LLVM parity; audits + compiler size gate pass.
- [ ] Losses/unavailable rivals recorded honestly; no benchmarks/tests/targets deleted.
- [ ] `report` regenerated; `gen_report.py --check` clean; README/changelog
      numbers link receipts; no hand-edited tables.
- [ ] If removing/reshaping a feature/default: stopped and asked owner first;
      decision recorded; deletion gate fully met or removal deferred.
