# A1.20 Goose 16-workload suite (exploratory)

Safe-tier Chemical ports for the 16 Goose workload names in
`bench/competitive/targets.json` (`suites.goose.workloads`). Everything here is
**exploratory, not-a-claim**: Goose v2026.6 is absent from this host (probe
records `unavailable` with minimum install commands), the fixtures are
deterministic synthetic representative workloads rather than upstream Goose
inputs, and the host is shared (load gate not met / no claim-grade receipt).
No target bar is claimed met and no rival timing/RSS/size is fabricated.

## Files and layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: target bars copied from `targets.json` for all 16 workloads, gates, labels, commands. |
| `README.md` | This file: coverage, fixture caveats, safety/audit, commands, limitations. |
| `scripts/generate_suite.py` | Deterministic fixture generator + workload scaffolding (`chemical.mod`, `src/main.ch`, `src/common.ch`, per-workload `bench.toml`, `fixtures/manifest.json`). |
| `scripts/oracle.py` | Independent CPython-stdlib correctness oracle for all 16 exact output contracts. **Not a rival timing claim.** |
| `runner.py` | Sequential build with one copied `TCCCompiler`, exact parity preflight, whole-process timing (`wait4` wall/RSS), strip/binary size, source/runtime audits, rival probe, JSON/Markdown results. |
| `rivals/probe.py` + `rivals/README.md` | Probes `which goose`, `GOOSE_BIN`, local `/tmp/opencode/goose/...` candidate and pinned cache; records `unavailable` with probe output and minimum install commands when absent. |
| `templates/common.ch`, `templates/kernels/<workload>.ch` | Canonical safe-tier Chemical sources (copied into each workload's `chemical/src/`). |
| `fixtures/<workload>.{txt,bin}`, `fixtures/manifest.json` | Generated deterministic fixtures with SHA-256 and oracle-expected stdout. |
| `<workload>/bench.toml`, `<workload>/chemical/` | Per-workload config, `chemical.mod`, `src/main.ch`, `src/common.ch`. |

Results are written by the runner under
`bench/competitive/results/a1.20-goose/goose/`.

## Workload coverage (16/16 targets.json Goose names)

All 16 names in `targets.json` have a real safe Chemical kernel with exact
stdout parity against the Python oracle over a deterministic fixture.
The kernels are representative implementations of the named workload families,
not line-for-line/scale ports of upstream Goose programs.

| Workload | Chemical kernel scope | Fixture (synthetic deterministic) |
|---|---|---|
| `sum` | parse signed decimal stream, count/sum/min/max/xor/FNV | 120,000 signed integers |
| `push` | build `vector<i64>` and compute sum/weighted sum/FNV | 100,000 integers |
| `strlist` | split lines into `vector<string>` and digest lengths/bytes | 60,000 words |
| `records` | parse fixed 32-byte records into `vector<Record>` and aggregate | 20,000 records |
| `tree` | binary search tree in a safe `vector<TreeNode>` arena + in-order walk | 80,000 keys |
| `interp` | stack bytecode interpreter (PUSH/ADD/SUB/MUL/LOAD/STORE/DUP) | 120,000 ops (15,000 blocks) |
| `graph` | CSR adjacency build from binary edges + deterministic BFS | 6,000 nodes / 60,000 edges |
| `words` | lowercase word frequency using `ordered_map<string, Counter>` | ~411 KiB prose-like text |
| `particles` | fixed-point particle integration/wrap with 40 steps | 16,000 particles |
| `sexp` | S-expression parser into `vector<SNode>` arena + preorder digest | ~420 KiB S-expression |
| `lru` | array-backed hash table + doubly-linked LRU cache simulation | capacity 1024, 200,000 accesses |
| `scene` | 2D fixed-point scene-graph world-transform pass | 12,000 nodes, 8 roots |
| `calc` | recursive-descent integer calculator (`+ - *`, parens, unary `-`) | 15,000 expressions |
| `bintrees` | build/check complete binary trees in a `vector<TNode>` arena | depth/repeat tasks (total 228,851 nodes) |
| `respond` | stream HTTP/1.1 response framing + header/body-length validation | 20,000 request records |
| `blur` | two-pass integer box blur (radius 3, clamp edges) | 480x360 grayscale image |

Target bars in `bench.toml` and per-workload `bench.toml` files are copied from
`targets.json` as **goals, not measurements**. Because fixtures are synthetic
and much smaller than the recorded Goose large-workload runs, measured ms/RSS
are **not comparable** to the Goose target bars; `targets_met=false` and
`claim_eligible=false` everywhere.

## Fixture / corpus caveats

No upstream Goose benchmark sources, inputs or corpora exist in this repo, and
the pinned Goose binary is absent. `scripts/generate_suite.py` deterministically
generates all 16 fixtures with a version-stable 64-bit generator (not Python
`random`). They are clearly labelled synthetic representative fixtures; do not
present them as Goose's own inputs or as Silesia/Goose-corpus results.
`fixtures/manifest.json` records fixture bytes, SHA-256, expected stdout and
source file hashes.

## Parity and oracles

`scripts/oracle.py` independently implements every workload's exact output
contract in CPython stdlib. The runner verifies fixture hashes, re-renders each
expected stdout through the oracle, checks exact stdout byte equality on the
preflight and on every warmup/timing run, and records the stdout SHA-256.
The oracle is a **correctness reference only**, never a rival timing/RSS/size
claim. A C/Python reference driver was not added; the Python oracle covers
exact parity.

## Build / run flags, allocator and safety

- Compiler: one copied `TCCCompiler` (`/var/tmp/chem-bin-a1.20-goose/TCCCompiler`
  for A1.20 runs) plus required `libtcc.so` beside it; the worktree compiler is
  not rebuilt. Mode `release_fast`, `--no-cache`, working build dir under
  `/var/tmp/chem-work-a1.20-goose/`. Compilations are sequential (one compiler
  invocation at a time).
- Allocator: glibc via safe Chemical `vector`/`string`/`fs`/`path` APIs;
  single-threaded; system linker; integer kernels (no FMA/float).
- Whole-process scope: spawn-to-exit wall time including fixture file read and
  stdout write; peak RSS from `wait4(2)` `ru_maxrss`; pinned CPU via
  `sched_setaffinity` in forked child; stripped copy via `strip --strip-all`.
- **Safe tier**: benchmark Chemical sources contain **0 `unsafe`, 0 FFI, 0 raw,
  0 asm tokens** under comments/strings-stripped audit (and 0 raw-text `unsafe`
  occurrences). All accesses use safe `std` APIs (`vector.at/set/push`,
  `string.at/append`, `fs::read`, `ordered_map`, etc.). `import
  std/core/fs/path/environment` links unused `pthread_create`/`pthread_join`
  symbols; workloads spawn no threads, declare `explicit_threads=false`, and the
  zero-runtime audit is run with explicit `--allow-pthread` disclosure. Strict
  audit output is also recorded.

## Rivals: unavailable (never zero)

`rivals/probe.py` checks `which goose`, `GOOSE_BIN`, and local candidate
paths including `/tmp/opencode/goose/goose-v2026.6-linux-x64/goose`; it records
`unavailable` with probe output and minimum install commands when absent (pinned
Goose v2026.6 binary SHA-256
`cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade`, archive
SHA-256 `76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b`
from `bench/competitive/pins.toml`). No Goose/Rust/C++ rival timing, RSS or size
is fabricated.

## Commands

```bash
cd /home/wakaztahir/work/Chemical/chemical

mkdir -p /var/tmp/chem-bin-a1.20-goose
cp cmake-build-debug/TCCCompiler /var/tmp/chem-bin-a1.20-goose/TCCCompiler
cp cmake-build-debug/libtcc.so /var/tmp/chem-bin-a1.20-goose/libtcc.so

python3 bench/competitive/suites/goose/scripts/generate_suite.py
python3 bench/competitive/suites/goose/rivals/probe.py --json
python3 bench/competitive/suites/goose/runner.py \
  --compiler /var/tmp/chem-bin-a1.20-goose/TCCCompiler \
  --runs 3 --warmup 1 \
  --out-dir bench/competitive/results/a1.20-goose/goose

# Per-workload oracle check:
python3 bench/competitive/suites/goose/scripts/oracle.py \
  --workload sum --fixture bench/competitive/suites/goose/fixtures/sum.txt
```

The harness `bench-prove.sh run` path is not used because unavailable rivals
would produce an unavailable-only receipt with no Chemical measurements; the
suite-local results JSON records raw commands, samples, parity, audits and
honest unavailable rows. No claim-grade receipt is produced.
