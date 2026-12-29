# Benchmark methodology and fairness contract

Binding on every receipt and claim in `bench/competitive/`. This mirrors the
execution plan §3–§4 and research §9.2/§9.9/§9.10. If a measurement does not
follow this contract, it is `exploratory`/`unavailable`, never a claim.

## 1. Fairness contract

1. **Same host, same batch.** Both arms run on the identical host fingerprint,
   kernel, CPU, vCPU set and OS. No cross-machine comparisons. No copying a
   rival's published number into a Chemical receipt; re-run the rival binary
   same-host.
2. **Same scenario / same work.**
   - Same algorithm/input sizes/data, precision, thread count, construction and
     teardown scope as the workload contract (`bench.toml`/`targets.json`).
   - CLBG is single-threaded whole-process; Goose is whole-process including
     construction/teardown.
   - Changing inputs or omitting teardown/startup to win is a gate failure.
   - If a rival's scope differs (e.g. parse-only vs parse+print), the receipt
     records the scope and the tiers/scopes are never mixed in one row.
3. **Same compiler/toolchain policy where possible.**
   - Claim-grade C reference: clang-23 `-O3 -march=x86-64-v3`; record FMA policy.
     Host clang 21.1.8 is a labelled exploratory fallback (`clang-21`), never
     recorded as clang-23.
   - Record all compiler/rival versions and hashes, linker, libc/allocator,
     overflow policy, flags. No hidden benchmark-specific compiler flags or
     name/input special cases.
   - Safe tier keeps bounds/overflow/validity checks on; `unchecked-internal`
     is benchmark-only and never a win claim.
   - Native libraries (libpng/libdeflate/liblz4/yyjson/simdjson/...) are
     labelled as native-library tiers (unsafe inside) and never mixed into the
     Chemical safe tier.
4. **Same hardware placement.**
   - CPU pinning: harness uses `sched_setaffinity` (`taskset` equivalent)
     on the same chosen allowed CPU for both arms and A/A copies; the chosen
     CPU/allowed set is recorded in `config`. If affinity is unavailable/no-pin
     is used, `config.pinned=false` blocks claim-grade.
   - Load gate: sample 1-minute load before/between/after runs; default
     `max_load_1m=0.5`. Exceeding it sets `config.load_ok=false` (exploratory
     receipt still valid as evidence, claim blocked).
   - Record governor, SMT state, steal jiffies, vCPU count in `environment`.
5. **Memory/size fairness.**
   - Peak RSS from `wait4(2)` `ru_maxrss` per run (KiB converted to MiB); record
     median and peak (max) RSS.
   - Binary size: original binary bytes and stripped bytes (a stripped copy is
     produced with `strip --strip-all`); same link mode must be disclosed.
   - Compile-time receipts record wall compile ms, cold-cache isolation policy,
     output/DWARF-off/linker policy and peak RSS.
6. **Faustian details recorded, not hidden:** allocator class (glibc/slab/arena),
   FMA policy, linker, sanitizer/assertion flags, overflow policy, thread count,
   input/fixture hashes and source tree hashes. `source_sha256` covers Chemical
   source, rival source and workload inputs (`bench.toml` + fixtures).

## 2. ABBA / randomized interleaving

- Default `--order ABBA`: balanced interleaved blocks `A B B A` then `B A A B`
  alternating (A=Chemical, B=rival), with any odd tail balanced one-for-one.
  The exact executed sequence is stored in `config.executed_order`.
- `--order random`: balanced list (`runs` A + `runs` B) shuffled with a recorded
  seed (`config.random_seed`); validator checks balance/length.
- Both arms use the same CPU pin, environment (except declared scrub/thread
  settings), warmup count, run count and measurement method.
- Warmup runs (default 3 per arm) are not included in the measured samples.
- **No cherry-picking:** all measured samples are retained in `raw_runs`;
  no best-of selection, no dropping outliers. Median + bootstrap CI95 + MAD are
  reported and all samples are in the raw artifact.

## 3. A/A control

- Every measured batch runs an A/A control: two copies of the same Chemical
  binary measured under the same interleaved order/pinning as the real arms.
- `aa_control` records both sample lists, medians, ratio and bootstrap CI95.
- A/A passes only when its 95% CI includes 1.0 and its ratio is within
  [0.9, 1.1]; otherwise `aa_control.ok=false` and no claim is possible.
- A failing/absent A/A control fails validation for a claim-grade receipt.

## 4. Parity first

- Before any timing, each arm runs once (optionally with the scrub hook env,
  e.g. `BLOOD_RT_SCRUB=1`-equivalent via `bench.toml` `scrub_env` or
  `--scrub-env K=V`).
- Parity requires: both exit 0, exact stdout SHA-256 equality between arms, and
  (if `bench.toml` declares one) equality with `expected_sha256`/expected
  fixture digest. Output byte length is recorded.
- A parity mismatch skips timing, writes an `error` receipt (no measurements)
  and exits 3. Validation fails closed on missing/failed parity.
- Every timed run is also checked against the parity digest and exit code.
- Pixel/image parity uses documented `max_diff=0`/exact digest per fixture;
  parse/print scope is recorded.

## 5. Statistics and verdict

- 1,200-resample bootstrap (deterministic seed derived from the sample values so
  `run` and `validate` recompute identically); percentile interpolation for
  CI95.
- `ratio = median(Chemical) / median(rival)` (lower is faster). Ratio CI95 is a
  paired bootstrap over sample index positions.
- Verdict:
  - `faster` iff parity passes and ratio CI95 upper bound < 1.0;
  - `slower` iff parity passes and ratio CI95 lower bound > 1.0;
  - `inconclusive` otherwise.
- Validator recomputes median, CI95, MAD, ratio and verdict from raw runs and
  rejects inconsistent receipts.
- A claimed "beat" requires parity ok, A/A ok, ratio verdict `faster`, target
  bar met, safe-tier zero unsafe, clean zero-runtime audit, pinned CPU, load
  gate, ≥10 runs, ≥3 warmup, clean commit, non-exploratory tier, and retained
  raw runs. Noise/inconclusive → block claim and publish the gap.

## 6. Claims policy / target evaluation

- `targets.json` is authoritative for bars (targets, not measured results).
  Values are evaluated per workload from receipt measurements:
  median ms ≤ target, peak RSS ≤ limit, stripped size ≤ limit,
  required speedup vs C and optional ratio limits. Every check is recorded in
  `target_evaluation.checks`; any failed check is a loss in `claim.losses`.
- `claim.targets_met` is true only for non-exploratory, non-self-test receipts
  where all checks pass; `claim.claimed` is never auto-set by the harness.
- Validator rejects: `claimed=true` without all claim-grade gates, `targets_met=true`
  on exploratory/self-test or unmet/non-ok receipts, verdict inconsistent with
  CI/parity, failed A/A/parity/unsafe/runtime audits, host mismatch, missing raw
  runs, bad schema.
- A failed bar is never hidden or weakened mid-PR: fix the implementation, fix
  fairness, remove the claim, or publish the loss. Re-pinning/re-targeting is a
  release-boundary owner-reviewed change.

## 7. Unavailable rivals/tools

- A missing compiler/rival/toolchain/library is `unavailable`: receipts record
  the probe/reason and exact minimum install commands, and contain **no**
  timing/size/RSS (never zero).
- `run` writes a `status=unavailable` receipt when the Chemical compiler or
  rival compiler is missing, or when a workload config is a placeholder
  (`checked-overflow` until P0.5).
- `gate` fails a requested suite that has only unavailable receipts. Missing
  evidence never silently passes.
- Host fallbacks (clang 21, gcc 15, rustc 1.96) are labelled exploratory; they
  cannot satisfy a pinned clang-23/Blood/Go/Goose claim.
- `pins.toml` records actual SHA-256 for locally available assets (Goose
  archive/binary, local compiler binaries), and literal `unavailable` for
  not-yet-provisioned assets with install commands. `scripts/bench-provision.sh`
  verifies SHA-256 where possible and never installs BendRT.

## 8. Safety-tier and zero-runtime audits

1. **Source token audit:** safe-tier benchmark sources (`.ch`, `.mod`, C
   reference separately) are scanned with comments and string literals stripped:
   - `unsafe` tokens must be 0;
   - `@extern`/`extern func/var`, raw pointer (`&raw`, `*mut`, `*const`) and
     `asm(` tokens must be 0 in strict/idiomatic-safe Chemical source. FFI/libc
     use must come through `import std` or a disclosed native library tier.
   - Per-file counts and hashes are stored in `safety.source_audit`.
2. **Zero-runtime binary audit:** `audit-runtime` inspects the produced Chemical
   binary with `readelf`, `nm`, `strings`, `ldd`:
   - forbidden symbol classes: GC (`gc_*`/`Boehm`/`GC_malloc`),
     scheduler/work-stealing/thread-pool/event-loop, BendRT, reference-count
     runtime, exception unwinder (`__cxa_throw`/`_Unwind_*`/personality), hidden
     VM/runtime (`Py_Initialize`, `JNI_CreateJavaVM`, `wasm_runtime`,
     Go runtime, bytecode VM);
   - compiler-emitted abort trap stubs `__chc_*` are explicitly allowed;
   - allowed libraries: `libc`, `libm`, loader/vDSO; `libpthread`/pthread
     symbols only with explicit `--allow-pthread` / `bench.toml
     explicit_threads=true`; any other linked library fails;
   - forbidden strings markers (e.g. `BendRT`, `GC_malloc`, `libgc.so`) fail.
   - The audit result (linked libs, unexpected libs, forbidden symbols/strings,
     reasons, symbol count) is stored in `safety.runtime_audit`.
3. **Compiler safety-report hook:** `safety.compiler_safety_audit` is recorded;
   the current harness performs the source token scan and records the compiler
   `--safety-report json` hook as unavailable unless enabled by the later
   P0.5/P0.9 tooling. It never fabricates zero counts for an unavailable hook.
4. **Negative/safety suites** are correctness gates separate from speed
   receipts; receipts record their status as evidence added by CI/PR gates.

## 9. Anti-cheat rules (enforced by validator/gate/review)

1. No `unsafe`/FFI/raw/asm workaround in safe-tier benchmark source.
2. No disabling bounds/overflow/validity checks in headline builds;
   `unchecked-internal` is benchmark-only and labelled.
3. No hidden flags/special cases; all flags/pins/allocator/FMA/thread counts
   recorded. No benchmark-name special-casing in compiler or harness.
4. No workload/input tampering; same scope/sizes/precision/teardown as rival.
5. No receipt forgery/hand edits; raw runs retained with SHA-256, statistics
   recomputed from raw data; failures reject the receipt.
6. No cherry-picking/outlier deletion; all samples retained.
7. No cross-machine/cross-version claims; fingerprints/commits must match.
8. No copying incompatible rival sources; record provenance; drivers may be
   pinned binaries or faithful reimplementations.
9. No test/gate weakening or baseline deletion.
10. No hidden runtime/scheduler/GC/refcount/unwinder; par/thread code must be
    explicit and audited; Bend excluded from runtime comparison.
11. No market claim from exploratory/self-test/unavailable/error receipts or
    from a report with invalid/missing evidence (`report` refuses to render).
12. No README/release number without a linked receipt; tables are generated by
    `report` from validated receipts and checked with `--check`.

## 10. Gate and report behavior

- `validate` is fail-closed: schema, required fields, host fingerprint
  (recomputed + current-host by default), parity, raw-run retention, recomputed
  statistics/verdict, A/A, safety/runtime audits, target evaluation and claim
  consistency. Error/unavailable receipts do not validate as claim evidence;
  unavailable receipts validate only as honest unavailability records.
- `gate --suite <s>` / `--all` requires at least one accepted receipt per
  requested suite. By default it accepts only claim-grade evidence (valid,
  non-exploratory, clean commit, ≥10 runs/≥3 warmup, pinned, load ok, parity/A/A
  ok, audits clean, target met; perf claims require `verdict=faster`).
  `--allow-exploratory` accepts valid exploratory receipt evidence for local
  smoke/self-test but prints clearly that no claim is awarded. Missing,
  unavailable-only, invalid, or failed receipts exit nonzero.
- `report` refuses to render if any input receipt is invalid or if a Bend
  runtime row would be included; it renders losses and unavailable rows, labels
  exploratory/self-test rows, and `--check` fails on stale/missing reports.
- `self-test` runs a synthetic C self-test workload (both arms identical C,
  explicitly `self_test=true`, `suite=harness-smoke`) to exercise ABBA/A-A/
  parity/audits without pretending to be a Chemical measurement, plus negative
  cases proving the validator and runtime audit reject missing parity, host
  mismatch, unsafe tokens, hidden runtime, false claims, bad A/A, stale/invalid
  report evidence. Its output under `results/harness-smoke/` is labelled
  `exploratory`/`self-test` and is never a market claim.

## 11. Limitations and open gaps (honest)

- The pinned host now has exact locally provisioned clang-23 (23.1.9) and
  Rust/Cargo 1.100.1 resolved explicitly from `pins.toml` (sha256/version
  verified); host clang-21/rustc-1.96 and any PATH defaults remain claim-
  ineligible. No Go, Blood, Goose, UI or pinned native libraries are
  provisioned (out-of-scope/unavailable). Local exploratory receipts remain
  exploratory until a clean, idle, quiesced claim run same-host. Release A
  scope is fail-closed (`gate --scope release-a`); JSON is correctness-only
  (C-reference synthetic fixture, excluded from rival perf claims);
  zlib/lz4/image/compile-scale are suite-local documented separately.
- Micro `hello` measures spawn-to-exit process wall time including fork/exec
  overhead, which is suitable for the ≤5 ms startup target but not a pure
  `main()` benchmark. Record the actual scope; never compare to a different
  startup scope such as Goose's JIT floor.
- Perf counters depend on `perf_event_paranoid`; when denied, `instructions`/
  `cycles` are `null` with a reason, never zero.
- The harness compiles Chemical with the provided compiler binary; it does not
  build the compiler itself except via `scripts/bench-prove.sh build` invoking
  `scripts/build.sh`.
- UI comparison must go through `bench/ui-compare/` and its claims policy; this
  harness only links/validates its receipts if integrated later.
