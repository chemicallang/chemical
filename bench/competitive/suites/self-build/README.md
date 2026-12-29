# Release A self-build suite (bounded Chemical corpus, claim-grade path)

**Status:** implemented and validated by dry-run + tiny exploratory smoke only.
**No claim-grade receipts exist yet** (`results/v0.6.11` is reserved/empty).
Full claim runs require an idle/quiesced host, performance governor, clean
commit, and owner review.

## What "self" measures

The compiler itself is C++; a literal compiler self-host corpus is not
applicable. The Release A **self** arm is a bounded, reproducible first-party
Chemical library corpus snapshot: `corpus/` is a small Chemical application
importing `cstd`, `core`, `std`, `json`, `path`, `osrand`, `crypto` and
`encoding` (9 modules, 175 manifest-pinned source files, 33k+ lines). The
metadata/source snapshot is pinned by `corpus/manifest.json` (`files[]` +
`tree_sha256` + expected stdout SHA-256). Any drift in the corpus or imported
library sources fails the runner before timing (`--execute`); update the manifest
only with owner-reviewed changes and never during a claim run.

Two Chemical release compilers are paired as self arms:
- **chemical (subject):** `cmake-build-release/TCCCompiler` (pinned hot hash in `pins.toml`)
- **rival (Chemical self arm):** `cmake-build-release/Compiler` (LLVM; pinned hash in `pins.toml`)

There is **no external rival claim** here. Ratios are a diagnostic
TCC/LLVM self ratio; target bars are absolute compile-wall goals from the
existing `self-build-*` research rows (`targets.json` provenance noted).

## Workloads and methodology

| Workload | Method | Target bar (goal only) |
|---|---|---|
| `self-build-cold` | Each sample gets a fresh corpus workspace copy + isolated `HOME`/`TMPDIR`/`XDG_*`; compiler invoked with `--mode release_fast --no-cache`; wall/USR/SYS/RSS via fork/exec + `wait4`; built binary executed and stdout SHA-256 must equal manifest. | 60,000 ms (existing `self-build-cold-load` research bar) |
| `self-build-warm` | One unmeasured pristine setup build per arm populates workflow-local cache; each measured sample applies a commutative `u64` body edit (`a = a + b` -> `a = b + a`) in the workspace copy, rebuilds without `--no-cache`, executes binary for exact parity, then atomically restores pristine bytes+mtime and verifies SHA-256. | 100 ms (existing `self-build-body-edit-check` research bar) |

Both workloads run `runs=10` measured samples per arm, `warmup=3` per arm,
`order=ABBA`, CPU pinned (`--cpu 11`, `sched_setaffinity` in child), load gate
`max_load_1m=0.5` sampled before/after every compile, and a 10-run A/A control
(two independent workspaces/invocations of the subject TCC compiler). Perf
counters are `null` with reason on this host (`perf_event_paranoid=4`).
Metrics recorded: compile wall ms, user/sys ms, peak/median RSS MiB, built
binary bytes and stripped bytes, exact parity digest, loads, commands, logs,
raw runs. Receipts are `chemical-bench.v1` (suite `self-build`) and validate
with the shared harness; raw runs are emitted at `raw/self-build-<workload>.runs.json`.

## Commands

```bash
cd /home/wakaztahir/work/Chemical/chemical
# Dry-run (default): verifies snapshot/pins and prints exact commands; no timing
python3 bench/competitive/suites/self-build/runner.py --dry-run

# Tiny exploratory smoke only (never claim-grade; use a scratch/out dir)
python3 bench/competitive/suites/self-build/runner.py --execute --smoke \
  --out /var/tmp/chem-self-build-smoke --scratch /var/tmp/chem-self-build-smoke-scratch

# Claim-grade execution (ONLY when host idle/quiesced + preflight passes)
TMPDIR=/var/tmp/chem-pinned-prov/tmp python3 bench/competitive/suites/self-build/runner.py \
  --execute --out bench/competitive/results/v0.6.11/self-build \
  --runs 10 --warmup 3 --order ABBA --cpu 11 --max-load 0.5
./scripts/bench-prove.sh validate --receipts bench/competitive/results/v0.6.11/self-build --host-policy current
./scripts/bench-prove.sh gate --scope release-a --results bench/competitive/results/v0.6.11 --host-policy current
```

`--execute` refuses a populated output directory (only `README.md` may
pre-exist), refuses a dirty/snapshot-mismatched corpus, refuses chemical
compiler pin mismatch, and refuses timing when `load_1m > max_load`. Claims
remain `claimed=false`; owner review is required before publishing.
