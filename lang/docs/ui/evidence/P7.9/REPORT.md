# P7.9 — publish `chemicallang/ui-examples`

**Status:** private repo created and pushed. **Date:** 2026-12-03.

- Repository: https://github.com/chemicallang/ui-examples
- Visibility: **private** (public promotion remains P8.1)
- Branch: `main`
- Initial commit: `051056c`; current HEAD: `54f38e6` (nested `lang/examples` layout)
- Contents: Settings, Analytics Dashboard, Chat, Media Library; per-app
  `app/`, `bench/`, `README.md`, `bench.json`, screenshots; root `README.md`,
  `BENCHMARKS.md`, `MACHINE.md`, `SCREENSHOTS.md`, `LICENSE`, `.gitignore`.
- Build model: the apps live at `lang/examples/ui_*` and import the first-party
  UI packages from a matching Chemical checkout; clone/place this repo at
  `lang/examples` of Chemical, build `Compiler`/`TCCCompiler`, then run the
  commands in the root README.
- Verification: repository view confirms private/main; no build artifacts or
  absolute host paths are committed; 44 deterministic screenshots and measured
  `bench.json` files are included.
- No public announcement or release claim is made. Windows/macOS host work and
  P8.1 release audit remain open.

## Refresh — 2026-12-10

**Status:** the private repository was refreshed from the current Chemical tree
and pushed. Visibility is still **private**; public promotion remains gated by
P8.1. The main-repo docs/evidence record is committed at `f543b5b3a` (tag `ui-P7.9a`); the examples repo commit is `317630a`.

- Repository: https://github.com/chemicallang/ui-examples
- Previous HEAD: `54f38e6` (2026-12-03); new HEAD:
  `317630a75faba9d6330bd131f4c46e7d5e4e758d`
- `gh repo view --json visibility,nameWithOwner,defaultBranchRef`:
  `{"visibility":"PRIVATE","nameWithOwner":"chemicallang/ui-examples","defaultBranchRef":{"name":"main"}}`
- Layout unchanged: `lang/examples/ui_{settings,dashboard,chat,media}`.
- Contents updated: app/library sources, per-app `assets/manifest.json` (Media
  lists six hashed CC0 covers), `bench.json`, 48 deterministic screenshots,
  root `README.md`, `THIRD_PARTY.md`, `LICENSE`, `BENCHMARKS.md`, `MACHINE.md`,
  `SCREENSHOTS.md`, `docs/`, and reproducible `scripts/`.
- No build artifacts or absolute host paths are committed. The example tree
  imports the UI stack from a Chemical checkout; the repo carries no vendored
  UI libraries.

### Reproducible scripts

`scripts/build.sh`, `run.sh`, `bench.sh`, `tour.sh`, and `verify.sh` accept
`--chemical-root` or `CHEMICAL_ROOT`, support TCC/LLVM, and work from an
unrelated CWD. They pass `--build-dir` so no build directory appears under
`lang/examples`. `tour.sh` requires `<checkout>/lang/examples` to point at this
repository's `lang/examples` directory (or a copy); bundles are still produced
by the Chemical repo script and are not committed here.

### Verification (real logs in `logs/`)

Performed from `/tmp/ui-examples-refresh` with CWD `/tmp`. Build, run and bench
used `CHEMICAL_ROOT=/home/wakaztahir/work/Chemical/chemical`; the tours used a
checkout-shaped temporary root whose `lang/examples` symlinked this clone
(the main checkout already has its own examples directory) and the real
checkout's `ui-test.sh`:

- **Build + headless run:** 8/8 binaries built and exited 0 — Settings,
  Dashboard, Chat, Media on both TCC and LLVM (`verify-tcc-llvm.log`).
- **Assets:** Media resolved all six covers through `ui_assets` with
  `CHEMICAL_UI_ASSETS` on both backends (`assets-trace-{tcc,llvm}.log`).
- **Screenshots:** all four tours passed (`tour-*.log`) and regenerated 48 PNGs
  byte-identical to the current `lang/examples` screenshots (`diff -rq` empty).
- **Benchmarks:** 8/8 bench runners exited 0 (`bench-all.log`). This run's
  wall-clock values were higher than the committed baselines under the loaded
  host, so `bench.json` was not changed. Example frame p50/p99 (µs):

  | app | TCC | LLVM |
  |---|---:|---:|
  | Settings | 694,812 / 706,796 | 109,524 / 113,592 |
  | Dashboard overview | 944,775 / 953,536 | 133,770 / 147,376 |
  | Dashboard table | 776,078 / 781,752 | 99,064 / 102,102 |
  | Chat | 666,255 / 688,841 | 93,697 / 112,209 |
  | Media | 806,576 / 818,940 | 117,323 / 123,590 |

  Scroll/keystroke updates stayed at 0 µs (below timer resolution) on both
  backends; Media image cache reported 6 entries / 294,912 B / 50 hits /
  6 misses.
- Evidence files: `logs/refresh-summary.txt`, `logs/commit.txt`,
  `logs/file-tree.txt`, `logs/repo-view.json`, and the logs above.

### Remaining blockers

Public promotion still waits on P8.1: TCC binary budgets, PSS/full-frame
budgets, and the comparison report/P8.2b remain open. Windows/macOS host parity
is unchanged. Refreshing the private repo does not lower any P8.1 gate.

## Refresh 2 — 2026-12-11 (after P7.4c/P6.6b/P2.5d/P8.2b)

**Status:** the private repository was refreshed from Chemical `main` at
`1f31e5f8f` (P8.2b docs) and pushed. The main-repo evidence/golden sync is
committed at `10131876b` · tag `ui-P7.9b`. Visibility is still **private**; public
promotion remains gated by P8.1.

- Repository: https://github.com/chemicallang/ui-examples
- Previous HEAD: `317630a75faba9d6330bd131f4c46e7d5e4e758d`
- New HEAD: `cf6c6ef3fd87975b5bd0c56aa4aa4ed6ded44322`
- `gh repo view --json visibility,nameWithOwner,defaultBranchRef`:
  `{"defaultBranchRef":{"name":"main"},"nameWithOwner":"chemicallang/ui-examples","visibility":"PRIVATE"}`
- Layout unchanged: `lang/examples/ui_{settings,dashboard,chat,media}`.
- Contents: app/library sources, per-app `assets/manifest.json` (six hashed
  Media covers), `bench.json`, 48 deterministic screenshots, root `README.md`,
  `THIRD_PARTY.md`, `LICENSE`, `BENCHMARKS.md`, `MACHINE.md`,
  `SCREENSHOTS.md`, `docs/`, and reproducible `scripts/`. 111 tracked files.
- No build artifacts or absolute host paths are tracked. The example tree
  imports the UI stack from a Chemical checkout; the repo vendors no libraries.

### Commands and results (logs in `logs/`)

Performed from `/tmp/ui-examples-refresh2` with CWD `/tmp`:

- **Build + headless run:** 8/8 binaries built and exited 0 — Settings,
  Dashboard, Chat, Media on TCC and LLVM (`verify-tcc-llvm-refresh2.log`).
- **Assets:** Media resolved all six covers through `ui_assets` with
  `CHEMICAL_UI_ASSETS` on both backends
  (`assets-trace-{tcc,llvm}-refresh2.log`).
- **Screenshots/tours:** the real checkout `scripts/ui-test.sh --tcc` ran
  all four tours under a checkout-shaped root whose `lang/examples` pointed at
  this clone (`tour-all-refresh2.log`, per-app excerpts). A second update run
  and byte-level compare were identical (deterministic).
- **Benchmarks:** 8/8 bench runners exited 0 (`bench-all-refresh2.log`). This
  run's wall-clock values were higher than the committed baselines on the
  loaded host, so `bench.json` was not changed. Example frame p50/p99 (µs):

  | app | TCC | LLVM |
  |---|---:|---:|
  | Settings | 491,862 / 517,933 | 69,841 / 96,368 |
  | Dashboard overview | 694,812 / 700,937 | 118,454 / 127,888 |
  | Dashboard table | 529,495 / 535,634 | 74,915 / 75,490 |
  | Chat | 473,678 / 502,996 | 66,371 / 93,508 |
  | Media | 537,079 / 587,617 | 101,349 / 106,204 |

  Scroll/keystroke updates stayed at 0 µs (below timer resolution) on both
  backends; Media image cache reported 6 entries / 294,912 B / 50 hits /
  6 misses. Current TCC app binaries measured 5,432,140–5,546,092 B and LLVM
  app binaries 4,186,936–4,260,264 B (`binaries-refresh2.txt`); these are
  larger than the stale `bench.json` size fields and keep the P8.1 size
  discussion open.

### Crash fix required by the refresh

The LLVM `release_fast` Dashboard binary initially SIGSEGV'd in
`TableSelection.is_selected`: `table_row_selected` called a method directly on
the payload of `Option<&TableSelection>` bound by `Some(sel)`, and the backend
passed the address of the binding instead of the borrow. TCC produced wrong
selection ranges instead of crashing. The root cause was fixed in the MIR
receiver lowering (`compiler/mir/MIRLowerCall.cpp`): a pattern-bound
reference/pointer payload now loads the pointer value instead of taking the
address of the payload slot. A regression test
(`destructure_reference_receiver_uses_the_pointer`) covers switch and var
bindings on both backends; TCC/LLVM main suites are green (2496/2494 tests).
The earlier one-function helper is not needed and was removed. The main
checkout's Dashboard screenshots were regenerated from the corrected output;
they match the private repo's screenshots pixel-for-pixel.

### Screenshot changes

Compared with the previous private commit, 14 of 48 PNGs changed; the rest are
byte-identical. Exact old/new SHA-256, dimensions and decoded pixel-diff counts
are in `screenshot-changes-refresh2.txt`:

- Dashboard: 11 captures (selection/pinned table, 640/1024 layouts, compact
  200%); overview captures change by 384–6,356 pixels, `releases_table` by
  72,627 and `releases_100k` by 36,455.
- Chat, Settings, Media: only the `compact_200.png` capture in each app,
  reflecting the P6.6b/P7.4c 200% reflow.
- Hash/dimension/size evidence for all 48 committed files is regenerated in
  the repo's `SCREENSHOTS.md`.

### Remaining blockers

Public promotion still waits on P8.1: TCC binary budgets, PSS/full-frame
budgets, and the comparison report/P8.2b remain open. Windows/macOS host parity
is unchanged. Refreshing the private repo does not lower any P8.1 gate. The
private refresh is not a public release claim.

## Refresh 3 — 2026-12-12 (after P5.8b/P6.1b/P3.6c/P3.5/P2.3c)

**Status:** the private repository was refreshed from Chemical `main` at
`b0f6aa5c5` (clean and pushed) and pushed again. Visibility is still **private**;
public promotion remains gated by P8.1. This refresh task made **no main-repo
commit/tag/push**; the evidence below is left for the parent to review.

- Repository: https://github.com/chemicallang/ui-examples
- Previous HEAD: `cf6c6ef3fd87975b5bd0c56aa4aa4ed6ded44322`
- New HEAD: `36f88a118abf5ca5cb5a12042a70251891837382`
- `gh repo view --json visibility,nameWithOwner,defaultBranchRef`:
  `{"defaultBranchRef":{"name":"main"},"nameWithOwner":"chemicallang/ui-examples","visibility":"PRIVATE"}`
- Remote `refs/heads/main` and `HEAD` both resolve to `36f88a1`.
- Layout unchanged: `lang/examples/ui_{settings,dashboard,chat,media}`; 111
  tracked files and 48 committed screenshots.

### Source delta and verification

The four app trees, asset manifests/covers, `bench.json` and screenshots were
compared with the current Chemical tree. The only source delta from `cf6c6ef`
is the P5.8b Settings saved-status colour in
`ui_settings/src/settings.ch` (`ColorToken.Success` → `ColorToken.OnSurface`);
the per-app READMEs keep this repository's `CHEMICAL_ROOT`/wrapper wording.
`TCCCompiler` and `Compiler` were rebuilt from `b0f6aa5c5` before testing.

Performed from the fresh clone `/tmp/ui-examples-refresh3` with CWD `/tmp`:

- **Build + headless run:** 8/8 binaries built and exited 0 — Settings,
  Dashboard, Chat, Media on TCC and LLVM (`verify-tcc-llvm-refresh3.log`).
- **Assets:** Media resolved all six covers through `ui_assets` with
  `CHEMICAL_UI_ASSETS` on both backends
  (`assets-trace-{tcc,llvm}-refresh3.log`). Manifest sizes and SHA-256 values
  match all six committed PNGs.
- **Screenshots/tours:** the real checkout `scripts/ui-test.sh --tcc` ran all
  four tours from a checkout-shaped temporary root whose `lang/examples` pointed
  at this clone. All 4/4 passed against the committed golden hashes before any
  regeneration (`tour-all-check-refresh3.log`). A regeneration with
  `CHEMICAL_UI_UPDATE_GOLDENS=1` wrote 48 raw PNGs whose decoded pixels are
  **identical** to the committed files (0 differing pixels, same dimensions);
  only the lossless PNG encoding differs. A repeat regeneration was
  byte-identical (`tour-all-refresh3.log`, `tour-all-repeat-refresh3.log`,
  `screenshot-changes-refresh3.txt`). The optimized committed screenshots were
  therefore retained: **0 screenshot changes** and no main golden churn. The
  main corpus still verifies unchanged (`python3 scripts/ui_goldens.py check`,
  275 entries, hashes and gallery complete).
- **Benchmarks:** 8/8 bench runners exited 0
  (`bench-all-refresh3.log`). This single run was on a loaded host and was not a
  justified baseline refresh, so `bench.json` was left unchanged. Frame
  p50/p99 (µs):

  | app | TCC | LLVM |
  |---|---:|---:|
  | Settings | 356,221 / 369,874 | 50,574 / 65,456 |
  | Dashboard overview | 491,597 / 494,965 | 86,064 / 87,056 |
  | Dashboard table | 383,901 / 388,805 | 70,658 / 71,259 |
  | Chat | 354,438 / 366,705 | 65,112 / 65,783 |
  | Media | 373,317 / 406,804 | 69,501 / 71,873 |

  Scroll/keystroke updates stayed at 0 µs (below timer resolution) on both
  backends; Media image cache reported 6 entries / 294,912 B / 50 hits /
  6 misses / 50 dedup. Dashboard chart-10k p99 was 3,376 µs TCC and 425 µs LLVM.
- **Binary sizes:** TCC 5,591,852–5,704,268 B; LLVM 4,373,632–4,446,960 B
  (`binaries-refresh3.txt`). These remain above the stale `bench.json` size
  fields and keep the P8.1 size discussion open.
- **Tracked tree:** no build outputs, `out/`, `dist/`, executables or absolute
  host paths are tracked (`file-tree-refresh3.txt`); build products live only in
  the clone's ignored `build/`.

### Remaining blockers

Public promotion still waits on P8.1: TCC binary budgets, GTK PSS/full-frame
budgets, and the comparison report/P8.2b remain open. Refreshing the private
repository does not lower any P8.1 gate. The private refresh is not a public
release claim.
