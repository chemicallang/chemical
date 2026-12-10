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
