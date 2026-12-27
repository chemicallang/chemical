# A1.20 Goose 4 evaluations suite (exploratory)

Safe-tier Chemical ports for the four Goose evaluation names in
`bench/competitive/targets.json` (`suites.goose-evaluations.workloads`):
`ninja-build-graph`, `yaml-tree`, `jq-core`, `json-tree`.

Everything here is **exploratory, not-a-claim**: Goose v2026.6 and the recorded
expert rivals (`n2`, `rapidyaml`, `jaq`, `yyjson`) are unavailable on this host
(probe records `unavailable` with minimum install commands), the fixtures are
deterministic synthetic representative workloads rather than the real-world
ninja/YAML/jq/JSON corpora, and the host is shared/not claim-grade. No target
bar is claimed met and no rival timing/RSS/size is fabricated.

## Files and layout

| Path | Purpose |
|---|---|
| `bench.toml` | Suite manifest: target bars copied from `targets.json` for all 4 workloads, labels, commands. |
| `README.md` | This file: coverage, fixture caveats, safety/audit, commands, limitations. |
| `scripts/generate_suite.py` | Deterministic fixture generator + workload scaffolding (`chemical.mod`, `src/main.ch`, `src/common.ch`, per-workload `bench.toml`, `fixtures/manifest.json`). |
| `scripts/oracle.py` | Independent CPython-stdlib correctness oracle for all 4 exact output contracts. **Not a rival timing claim.** |
| `runner.py` | Sequential build with one copied `TCCCompiler`, exact parity preflight, whole-process timing (`wait4` wall/RSS), strip/binary size, source/runtime audits, rival probe, JSON/Markdown results. |
| `rivals/probe.py` + `rivals/README.md` | Probes Goose and `n2`/`rapidyaml`/`jaq`/`yyjson`; records `unavailable` with probe output and minimum install commands. |
| `templates/common.ch`, `templates/kernels/{ninja,yaml,jq_core,json_tree}.ch` | Canonical safe-tier Chemical sources (copied into each workload's `chemical/src/`). |
| `fixtures/<workload>.{ninja,yaml,json}`, `fixtures/manifest.json` | Generated deterministic fixtures with SHA-256 and oracle-expected stdout. |
| `<workload>/bench.toml`, `<workload>/chemical/` | Per-workload config, `chemical.mod`, `src/main.ch`, `src/common.ch`. |

Results are written under
`bench/competitive/results/a1.20-goose/goose-evaluations/`.

## Workload coverage (4/4 targets.json evaluation names)

| Workload | Chemical kernel scope | Fixture (synthetic deterministic) | Note |
|---|---|---|---|
| `ninja-build-graph` | parse Ninja-like `rule`/`build`/`default` subset, build dependency graph, Kahn topological sort + index/name digest | 4,000 build edges / 8,794 target deps / 4,000 source inputs | Real subset parser; not full Ninja syntax |
| `yaml-tree` | indentation-based YAML subset parser into a safe `vector<YNode>` arena (maps/sequences/scalars), preorder digest | ~60 KiB, 500 services + labels + limits | Subset (no anchors/multiline/flow), not full YAML |
| `jq-core` | safe `json` std DOM parse + core `select`/projection/reduce pipeline (`active==true && score>=50`) over `items[]` | ~188 KiB JSON, 1,400 items + nested tags/user | Fixed jq-core subset, not a general jq language parser |
| `json-tree` | safe `json` std DOM parse + full recursive traversal/digest of every value/key/raw number | ~193 KiB nested JSON, 900 records, 22,064 DOM nodes | Parse + traversal + digest |

Target bars in `bench.toml` and per-workload `bench.toml` files are copied from
`targets.json` as **goals, not measurements**. The fixtures are synthetic and
smaller/different from the real-world evaluation corpora, so measured ms/RSS
are **not comparable** to the Goose/expert target bars; `targets_met=false` and
`claim_eligible=false` everywhere.

## Fixture / corpus caveats

No upstream Goose evaluation sources/corpora or expert rival binaries are
present. `scripts/generate_suite.py` deterministically generates four synthetic
representative fixtures with a version-stable 64-bit generator and records their
sizes/SHA-256/expected stdout in `fixtures/manifest.json`. The JSON fixtures
include nested objects/arrays, booleans, nulls, negative numbers, quote/backslash/
newline escapes and one literal non-ASCII UTF-8 string (`café`) to exercise the
safe JSON parser; expected digests use decoded UTF-8/raw-number-token rules
matching the Chemical DOM parser.

## Parity and oracles

`scripts/oracle.py` independently implements all four output contracts in
CPython stdlib (including a separate indentation parser for the YAML subset and
a Kahn topological sort for the ninja graph) and is used by the runner to verify
every preflight and timing run byte-for-byte. The oracle is a **correctness
reference only**, never a rival performance claim. No C/Python rival driver is
built; no rival timing/RSS/size is fabricated.

## Build / run flags, allocator and safety

- Compiler: one copied `TCCCompiler` (`/var/tmp/chem-bin-a1.20-goose/TCCCompiler`
  for A1.20 runs) plus required `libtcc.so` beside it; worktree compiler is not
  rebuilt. Mode `release_fast`, `--no-cache`, build dirs under
  `/var/tmp/chem-work-a1.20-goose/`; compilations sequential.
- Allocator: glibc via safe Chemical `vector`/`string`/`fs`/`path`/`json` APIs;
  single-threaded; system linker; integer kernels (no FMA/float).
- Whole-process scope: spawn-to-exit wall time including fixture read and stdout
  write; peak RSS from `wait4(2)`; CPU pin via `sched_setaffinity` in forked
  child; stripped copy via `strip --strip-all`.
- **Safe tier**: all benchmark Chemical sources have **0 `unsafe`, 0 FFI, 0 raw,
  0 asm tokens** (and 0 raw-text `unsafe` occurrences). `import
  std/core/fs/path/environment` (plus `json` for DOM workloads) links unused
  `pthread_create`/`pthread_join` symbols; no threads are spawned, workloads
  declare `explicit_threads=false`, and the zero-runtime audit is run with
  explicit `--allow-pthread` disclosure (strict audit output also recorded).

## Rivals: unavailable (never zero)

`rivals/probe.py` records Goose v2026.6 and `n2`, `rapidyaml`, `jaq`, `yyjson`
as `unavailable` with probe output and minimum install commands when absent,
and never fabricates timings. Host tool availability (if any) is marked
`available-not-measured` unless a faithful same-scope pinned driver exists.

## Commands

```bash
cd /home/wakaztahir/work/Chemical/chemical

mkdir -p /var/tmp/chem-bin-a1.20-goose
cp cmake-build-debug/TCCCompiler /var/tmp/chem-bin-a1.20-goose/TCCCompiler
cp cmake-build-debug/libtcc.so /var/tmp/chem-bin-a1.20-goose/libtcc.so

python3 bench/competitive/suites/goose-evaluations/scripts/generate_suite.py
python3 bench/competitive/suites/goose-evaluations/rivals/probe.py --json
python3 bench/competitive/suites/goose-evaluations/runner.py \
  --compiler /var/tmp/chem-bin-a1.20-goose/TCCCompiler \
  --runs 3 --warmup 1 \
  --out-dir bench/competitive/results/a1.20-goose/goose-evaluations

# Per-workload oracle check:
python3 bench/competitive/suites/goose-evaluations/scripts/oracle.py \
  --workload ninja-build-graph \
  --fixture bench/competitive/suites/goose-evaluations/fixtures/ninja-build-graph.ninja
```

The harness `bench-prove.sh run` path is not used because unavailable rivals
would produce an unavailable-only receipt with no Chemical measurements; the
suite-local exploratory results JSON records raw commands, samples, parity,
audits and honest unavailable rows. No claim-grade receipt is produced.
