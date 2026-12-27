# A1.15 cache — exploratory compile-scale receipts (M1a)

**Labels: `exploratory`, `not-a-claim`, `small-scale`, `M1a-whole-job-only`.**
No target bar is claimed met. This is a small-scale (50 packages, 21k LOC)
sanity receipt for the whole-job `--check` content-addressed cache (M1a),
not a claim-grade benchmark.

- Generated with `bench/competitive/suites/compile-scale/generator.py`
  (`--language chemical --scale small --salt compile-baseline-v1`), manifest
  copy in `manifest-small.json`.
- Compiler: `cmake-build-debug/TCCCompiler` (v0.6.10, debug TCC build),
  sha256 `81f8ae0c510f5ab45ff2e3277e1b8da204ec8c341b9c756101989fae7d1c45f1`,
  115,722,232 bytes.
- Host: AMD/12 vCPUs, Linux 7.0.0-48-generic, load1 1.59 start / 1.72 end
  (shared host; load above 0.5 — noisy exploratory run, not CPU-pinned).
- Harness: `bench_a115.py` (in this directory); raw logs under `raw/`, full
  per-sample JSON/counters/parity in `summary.json`.
- Sequence: **ABBAABBA**, 4 samples per arm (cache-on vs
  `CHEM_DISABLE_INCREMENTAL_CACHE=1` cache-off) per workflow.
- Command: `TCCCompiler app/chemical.mod --check -o out/check.bin`,
  `FILE_ORDER_SEED=1`, isolated `HOME`/`TMPDIR`/`XDG_*` per sample.
- Warm/edit/signature samples start from a fixed workspace with one unmeasured
  cache-on setup check; the edited source file and the incremental cache dir
  are reset per sample (other source inodes/ctimes stay stable so the stat
  hash memo is exercised faithfully). Cold samples remove all build dirs.

## Results (wall time, ms; 4 samples/arm)

| Workflow | cache on median (min–max) | cache off median (min–max) | on/off | on RSS MiB | off RSS MiB | parity |
|---|---:|---:|---:|---:|---:|---|
| cold-check | 1511.4 (1481.9–1531.3) | 1441.4 (1391.7–1470.9) | 1.049 | 47.5 | 47.6 | normalized ok |
| warm-noop-check | **46.2** (46.1–48.2) | 850.3 (826.4–876.2) | 0.054 | 13.8 | 35.9 | raw ok |
| comment-edit-check | 866.6 (855.3–886.8) | 856.4 (836.3–856.5) | 1.012 | 36.2 | 36.1 | raw ok |
| leaf-body-edit-check | 896.7 (875.9–938.1) | 871.3 (865.5–876.8) | 1.029 | 36.5 | 36.2 | raw ok |
| mid-body-edit-check | 917.4 (895.8–927.6) | 897.2 (875.2–916.8) | 1.023 | 36.3 | 36.0 | raw ok |
| signature-break-check | 650.1 (644.4–655.7) | 639.6 (633.8–655.8) | 1.016 | 34.0 | 33.7 | raw ok |

### Counters / cache state (cache-on first sample per workflow)

| Workflow | entries hit/miss/written/corrupt | modules full/cache_hit | diagnostics count/formatted/blob_hits | hashes stat_reused/recomputed | cache bytes / files / entries / diag |
|---|---|---|---:|---:|---|
| cold-check | 0/1/1/0 | 54/0 | 2 / 4¹ / 0 | 0 / 266 | 51,847 / 3 / 1 / 1 |
| warm-noop-check | 1/0/0/0 | 0/54 | 2 / 0 / 1 | 266 / 0 | 51,847 / 3 / 1 / 1 |
| comment-edit-check | 0/1/1/0 | 54/0 | 2 / 2 / 0 | 265 / 1 | 54,676 / 4 / 2 / 1 |
| leaf-body-edit-check | 0/1/1/0 | 54/0 | 2 / 2 / 0 | 265 / 1 | 54,676 / 4 / 2 / 1 |
| mid-body-edit-check | 0/1/1/0 | 54/0 | 2 / 2 / 0 | 265 / 1 | 54,676 / 4 / 2 / 1 |
| signature-break-check | 0/1/1/0 | 30/0 | 3 / 3 / 0 | 265 / 1 | 54,795 / 5 / 2 / 2 |

¹ Cold cache-on counts process-wide `Diagnoser` formatting, including the
pre-existing `build.lab` JIT compile diagnostics (same as cache-off; the
cached job entry itself holds only the 2 post-build-script warnings). Warm
cache-on reports `diagnostics.formatted = 0` and replays stored bytes without
formatting.

Cache-on edit entries share the same content-addressed `diag/<sha>.diag` blob
as the warm entry (`diag_blobs` stays 1) because the warnings are identical.
Cache-off runs report `enabled: false`, `reason: disabled-by-env`, and never
read/write the incremental cache (the warm template's cache dir remains
present but untouched).

## Honest observations / losses

- **Warm no-op win:** 850.3 → 46.2 ms (18.4×) and RSS 35.9 → 13.8 MiB on
  this small debug corpus; 54/54 modules skipped with zero diagnostics
  formatted and stat-hash memo fully reused (266/266).
- **Cold overhead:** +4.9% median / +5.1% mean on the tiny 1.4 s cold check
  (content hashing + canonical token hashing + cache/object sidecar writes).
  This is near the 5% regression gate, measured on a loaded shared host; the
  cache translation units are compiled with `-O2` even in Debug builds to
  keep this overhead bounded. Larger corpora amortize it over more parsing.
- **Edits are not accelerated in M1a:** any source edit — including a
  comment or whitespace edit — changes the whole-job key and triggers a full
  check (comment/leaf/mid are 1.2–2.9% slower than cache-off due to key
  hashing + entry write). M1b per-module cache + declaration materialization
  is deferred (see design/report); no unrelated-module reuse or 60 ms claim
  is made.
- **Signature failure:** failure entries + diagnostic blobs are stored and
  replay byte-identically; the measured first-run signature-break sample is
  still a full check (+1.6% overhead). The integration tests separately prove
  a cached second run replays with `formatted=0`, `full_checked=0`.
- **Parity:** raw stdout/stderr/exit match across arms and samples for
  warm/edit/signature workflows. Cold raw stdout differs run-to-run because of
  pre-existing TCC `build.lab.o` JIT warnings (`<string>:line: ...`) whose
  line numbers vary in Debug builds; normalized parity (dropping only those
  pre-existing `<string>:` lines) matches exit code and all `[lab]`/diagnostic
  output.
- **No M1b / no target claim:** leaf/mid/comment bars (60/60/35 ms) are not
  approached by M1a; they remain open for M1b/M3.
