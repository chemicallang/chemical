# P8.1 blockers (machine-actionable)

State: **blocked**. Do not publish `chemicallang/ui-examples` until these are
resolved or explicitly accepted by the parent with a documented gate amendment.

**P8.1-cleanup (2026-12-09):** B1, B5, B6 and B7 are fixed in the working tree
and verified; B2/B3 remain budget blockers, B4 requires the parent to refresh the
examples repo, B8 remains comparison/deferred work. Details and logs:
`../P8.1-cleanup/REPORT.md`.

## B1 — Media a11y automation regression (P8.2a) — **FIXED**

- **Symptom:** `scripts/ui-a11y.sh --tcc` failed `a11y-examples app=media`
  (14 nodes, no entry, missing now-playing/Play/track). All other apps passed.
- **Cause:** P8.2a moved Media covers to `ui_assets` with a dev-only fallback;
  `scripts/ui-test.sh` exported `CHEMICAL_UI_ASSETS_DEV=1` but `ui-a11y.sh` did
  not, so the a11y-launched Media binary resolved no covers.
- **Fix:** `scripts/ui-a11y.sh` now exports `CHEMICAL_UI_ASSETS_DEV=1` for
  repository-built examples.
- **After:** `ui-a11y.sh --tcc` and `--llvm` PASS all four (Media 52 nodes / 19
  buttons / entry / Play); fixture + semantics PASS on both. Logs:
  `../P8.1-cleanup/logs/a11y-{tcc,llvm}.log`.
- **Not fixed:** manual Orca/keyboard-only/runtime-200 % are unperformed and
  must not be claimed.

## B2 — TCC binary budgets — **STILL BLOCKED**

- Hello TCC `release_fast` = **4,660,028 B** after cleanup (4,650,012 before)
  vs **≤4.0 MB** gate (+10 KB is the new capture/discovery confinement code).
- Example TCC apps = **4,958,588–5,063,468 B** (before: 4,944,812–5,048,444).
- `TCCCompiler` release = 4,001,592 B (passes the 5 MB hard ceiling; 1,592 B
  over a decimal 4 MB goal).
- **Investigated:** strip is *larger*; TinyCC has no `--gc-sections`, and
  `TCCCompiler` does not embed Clang. Diagnostic system-cc + section GC reduces
  hello to 753,432 B, proving dead/unoptimized code is the bulk, but that is not
  the shipped TCC path. Exact measurements: `../P8.1-cleanup/logs/budget-investigation.txt`.
- **Minimum fix:** a TCC linker/backend with section GC or a parent-approved gate
  amendment. Do not silently lower the budget.

## B3 — PSS / full-frame budgets — **STILL BLOCKED / unchanged**

- Empty-window PSS is **~75 MB** vs **≤12 MB** (960×640) / **≤24 MB** (1080p)
  since P1.14; documented but not met.
- LLVM `release_fast`: `static-1k` 31.5/33.7 ms, `components-1k` 122.2/128.9 ms,
  `list-100k` 13.0/14.3 ms vs the 3/6 ms and 4/8 ms budgets. TCC has no frame-p99
  gate; LLVM does.
- Cleanup made no host/damage/font-cache/budget change. Requires P7.5 or a
  parent-approved amendment with the trade-off documented.

## B4 — Stale `ui-examples` — **STILL BLOCKED (parent)**

- Private repo HEAD `54f38e6a222df00d28f776eeb3bab03f9b182e1e`, 2026-12-03,
  predates P8.2a. It has no `THIRD_PARTY.md`, `setup-examples.sh`, asset
  manifests, or CI.
- The tree now contains `THIRD_PARTY.md` (root + `lang/examples`) and cover
  provenance, but the private repo was **not** updated or published here.
- **Minimum fix:** parent refreshes the repo from current `lang/examples`,
  regenerates screenshots/bench JSON, re-clones, builds all four on TCC+LLVM,
  then publishes.

## B5 — License/attribution gaps — **FIXED in this tree**

- Added root `THIRD_PARTY.md` and `lang/examples/THIRD_PARTY.md`.
- Added `lang/examples/ui_media/assets/covers/README.md` with per-file SHA-256
  and provenance: six original synthetic gradient/orb PNGs, CC0-1.0, no
  third-party imagery.
- `lang/libs/ui_icons/LICENSES.md` now says surrounding source is MIT (matching
  root `LICENSE`) and icon paths are CC0-1.0.
- Font provenance remains complete (`LiberationSans-OFL.txt` + `fonts.json`,
  OFL-1.1). Evidence: `../P8.1-cleanup/logs/license-audit.log`.

## B6 — Debug server limitations — **FIXED**

- Capture confinement is now real: lexical containment + `lstat` per component
  (reject symlink/non-directory) + `realpath` re-check against the canonical
  root; existing symlinked capture/manifest/frames destinations are refused;
  files are created `O_NOFOLLOW` (Linux) with 0600.
- `/tmp` discovery fallback now creates `O_EXCL|O_NOFOLLOW` 0600 and refuses
  symlink/non-regular paths; a stale regular file is retried once.
- `PROTOCOL.md` now states the implemented limits (1 MiB line, one client, no
  rate limit/concurrency, no 4 MiB truncation/cursor) and the real confinement.
- **After:** real socket probe denies symlink dir, outside absolute path, and
  pre-planted manifest/frames symlinks; normal capture works; discovery is
  removed on shutdown. Passes TCC, LLVM and `XDG_RUNTIME_DIR=` `/tmp` fallback.
  Logs: `../P8.1-cleanup/logs/debug-security-probe-*.log`.

## B7 — Checkout portability — **FIXED**

- `lang/tests/ui/src/main.ch` no longer contains absolute checkout paths. Golden
  fixture/build paths derive from `CHEMICAL_UI_REPO_ROOT`, then cwd;
  `scripts/ui-test.sh` exports the resolved repo root.
- **After:** golden filter passes from a copied checkout
  (`/tmp/p81-cleanup-checkout`) and from `/tmp` with `CHEMICAL_UI_REPO_ROOT`
  set. Logs: `../P8.1-cleanup/logs/golden-*.log`.

## B8 — Comparison / P8.2b — **STILL BLOCKED / DEFERRED**

- P6.7 comparison is `todo`; Qt/Flutter/egui/iced toolchains/deps are absent.
  No comparison numbers are produced.
- P8.2b update feed/crash reporter are **deferred**; v1 updates/crash claim
  removed.
