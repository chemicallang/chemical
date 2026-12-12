# P8.1c — Release gate re-audit (Chemical UI v1, CPU/Linux)

**State:** **`blocked`** — every executable gate was re-run on the current tree; the
TCC binary, GTK PSS, full-frame, and TCC-startup budgets still miss. No budget
was lowered and no test was deleted.
**Date:** 2026-12-12
**Branch / HEAD:** `main` / `7a8a1342b` (`ui-P7.9b-1-g7a8a1342b`; working tree
clean at audit start, dirty only with this audit's fixes/evidence)
**Host:** AMD Ryzen 5 7430U, 12 threads, 14 GB RAM, Linux 7.0.0-44-generic
x86_64, `DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0`, AT-SPI available.
**Private examples repo:** `chemicallang/ui-examples`, **private**, HEAD
`cf6c6ef3fd87975b5bd0c56aa4aa4ed6ded44322`, pushed `2026-12-11T18:30:33Z`.
**Manifest:** `lang/docs/ui/packets/P8.1.json` (state stays `blocked`).

Scope note: this audit re-runs the **UI release gate**. The non-UI main suites
(parent-reported on this tree: 2496/2496 TCC, 2494/2494 LLVM, libs 978/978)
were not re-run here and are not claimed as re-verified by P8.1c.

The audit fixes/evidence are committed at `bf2e54daf`; no tag, merge, or push. `ui-examples` was not published or modified.

---

## 0. Verdict

| Gate | Result |
|---|---|
| Full TCC UI suite `--filter '*'` | **PASS** (7:52.70, max RSS 269,656 KB) |
| Full LLVM UI suite `--filter '*'` | **PASS** (9:23.69, max RSS 662,976 KB) |
| 273-scene golden corpus `--check` TCC | **PASS** (11:13.68) |
| 273-scene golden corpus `--check` LLVM | **PASS** (12:22.34) |
| Bench counter gate `release_fast` both | **PASS 14/14**, `failures: []` |
| Four apps TCC + LLVM build | **PASS** (sizes below) |
| Hello TCC / LLVM | **PASS** (sizes below) |
| `TCCCompiler` ≤5 MB hard | **PASS** 4,001,592 B |
| GTK PSS ≤12/24 MB | **FAIL** 77,145–79,008 kB |
| Full-frame budgets | **MIXED**: list-100k now PASS; static-1k p50 / components-1k FAIL |
| TCC cold start ≤250 ms p50 | **FAIL** 510–650 ms |
| Bundles 4/4 + installed asset launch | **PASS** |
| A11y automation TCC + LLVM | **PASS** |
| Real Orca walk TCC + LLVM | **PASS** |
| Keyboard-only traversal TCC + LLVM | **PASS** |
| Runtime 200% wide/narrow TCC + LLVM | **PASS** |
| Docs / catalog / API / lint / panic / verify | **PASS** |
| P8.2b update/crash probes | **PASS 94/94** |
| `gh repo view` private | **PASS** (PRIVATE) |

**P8.1 remains `blocked`.** See §9 for the exact remaining list.

---

## 1. Regressions found and fixed (no gate weakened)

### 1.1 Suite-order `text_pipeline` failure (global style store leak)

- First full TCC `*` run stopped at `text_pipeline FAIL png`; the isolated
  `--filter text_pipeline` passed.
- Reproduction: `safety_tests::run()` then `text_pipeline` in one process →
  `FAIL png` (diagnostic log `logs/seq-diag-tcc.log`).
- Root cause: the thread-local 512-entry `STYLE_STORE` is process-global and
  is not reset by `text_pipeline`. After `view`/`safety` it is full, so
  `style_intern()` silently returns style id 0. The root `Surface` background
  is not painted (71,950/72,000 pixels transparent against the golden).
- Fix: `ui_internal::style_store_reset()` at the start of
  `text_pipeline_tests::run_scene` (`lang/tests/ui/src/text_pipeline.ch`).

### 1.2 Suite-order `chat` audit failure (same leak)

- Second full TCC `*` run stopped at `chat FAIL audit-errors` with two
  `UI-A11Y-005` “interactive target below 24px”; isolated `--filter chat`
  passed with 0 errors.
- Root cause: `dashboard_checks()` left `STYLE_STORE` full before
  `chat_checks()`; dropped padding/height styles shrank control bounds.
- Fix: `style_store_reset()` at the start of `dashboard_checks`,
  `chat_checks`, and `media_checks` (`lang/tests/ui/src/main.ch`).

### 1.3 Stale goldens after P6.6b's real clip-intersection fix

- Isolated `kit` failed `nav_640_light_2x` and isolated `patterns` failed
  `dashboard_light_text200_1x`.
- P6.6b replaced the corner-only clip cull with a real rect-intersection test
  in `lang/libs/ui/src/display.ch`; selected sidebar/pattern rows that were
  previously culled are now visible.
- Diff is confined to the selected-row highlight (white → `Selection`), not a
  layout or renderer regression. Exactly **15** fixtures changed (12 nav 2x +
  3 patterns text200); 100 other kit/patterns files were re-encoded
  pixel-identically. Exact per-file counts/bboxes:
  `logs/golden-diff-summary.txt`.
- Fix: re-synced those 15 fixtures, updated their hardcoded FNV hashes in
  `kit.ch`/`patterns.ch`, rebuilt `corpus.json`, report, gallery, and
  optimized the PNGs (`logs/golden-optimize.log`).

### 1.4 CI filter-list drift

- `ui-ci-check.sh --check` failed because it parses the `ui-test.sh` usage
  line, which omitted `headless/uitest/semantics/audit/gtk/a11y` even though
  the script supports them.
- Fix: added those filters to the usage line. `ui-ci-check.sh --check` now
  **PASS** (`logs/ci-check.log`). No workflow or gate was changed.

Pre-fix failure transcript: `logs/pre-fix-failures.txt`.

---

## 2. Full suites and golden corpus

```text
./scripts/ui-test.sh --tcc --filter '*'        -> ui-test: PASS (tcc, filter=*)
./scripts/ui-test.sh --llvm --filter '*'       -> ui-test: PASS (llvm, filter=*)
./scripts/ui-goldens.sh --check --tcc          -> ui-goldens: PASS
./scripts/ui-goldens.sh --check --llvm         -> ui-goldens: PASS
```

- The TCC full run did **not** SIGKILL on this host this time; it completed.
- Golden corpus is **273 scenes** (P7.4c added 2 to the 271 in P8.1), with
  file+pixel hashes and a 273-thumbnail gallery. Conservative coverage is
  still **0/73 state-complete components** (a corpus limit, not a CLI failure).
- Logs: `logs/full-tcc.log`, `logs/full-llvm.log`,
  `logs/goldens-check-tcc.log`, `logs/goldens-check-llvm.log`,
  `logs/golden-filters-tcc.log`, `logs/golden-optimize.log`.

---

## 3. Bench counter and wall-clock (`release_fast`, this host, CPU raster)

`./scripts/ui-bench.sh --all --both --mode release_fast --compare --report --json`

Counter gate: **`status: pass`, `failures: []`, 14/14 profiles.**
`logs/bench-release-both.log`; generated report
`lang/tests/ui_bench/build/report/report.md`.

| Scene | LLVM p50 / p95 / p99 µs | TCC p50 / p95 / p99 µs |
|---|---|---|
| empty | 232 / 232 / 232 | 2,965 / 2,965 / 2,965 |
| static-1k | 5,376 / 5,917 / 5,948 | 51,253 / 53,364 / 53,595 |
| components-1k | 19,342 / 24,195 / 24,195 | 158,874 / 161,455 / 161,455 |
| list-100k | 3,120 / 3,380 / 3,446 | 43,346 / 43,527 / 43,633 |
| chart-10k | 2,302 / 2,778 / 2,781 | 25,476 / 26,543 / 27,096 |
| chat-10k | 1,385 / 1,637 / 1,679 | 21,988 / 22,446 / 22,711 |
| media-grid | 3,186 / 3,554 / 3,571 | 44,107 / 44,590 / 44,879 |

**Frozen frame budgets (LLVM only; TCC has no frame-p99 gate):**

| Budget | Frozen gate | Current | Verdict |
|---|---|---|---|
| 1k-node dashboard full repaint (`static-1k`) | ≤3 ms p50 / ≤6 ms p99 | 5.376 / 5.917 / 5.948 ms | **p50 FAIL, p99 PASS** |
| 1k components full repaint (`components-1k`) | ≤3 ms p50 / ≤6 ms p99 | 19.342 / 24.195 / 24.195 ms | **FAIL** |
| 10k-row virtual list scrolling (`list-100k`) | ≤4 ms p50 / ≤8 ms p99 | 3.120 / 3.380 / 3.446 ms | **PASS** |
| 10k chat (`chat-10k`) | p99 ≤8 ms | 1.679 ms p99 | **PASS** |
| media grid (`media-grid`) | p99 ≤8 ms | 3.571 ms p99 | **PASS** |

**Previously failing budgets that now pass:** `list-100k` full-frame scrolling
(P8.1: 13.0/14.3 ms → 3.12/3.38/3.45 ms), and `static-1k` p99 (P8.1: 33.7 ms
→ 5.95 ms) while `static-1k` p50 still misses. `chat-10k`/`media-grid` p99
also pass. `components-1k` still misses both.

---

## 4. App / hello builds and binary sizes

Built with `--mode release_fast --no-cache` on the current tree. Decimal MB
(1,000,000 B); sizes are the shipped binaries (stripped copies are shown where
stripping is the gate).

| Artifact | Bytes | Decimal MB | Gate |
|---|---:|---:|---|
| `cmake-build-release/TCCCompiler` | 4,001,592 | 4.002 | **PASS ≤5 MB hard**; 1,592 B over a decimal 4 MB goal, under 4 MiB |
| Hello TCC | 5,133,132 | 5.133 | **FAIL ≤4.0 MB** |
| Hello LLVM stripped | 3,249,736 | 3.250 | hard PASS ≤3.5 MB; target ≤2.5 MB miss |
| Settings TCC | 5,431,980 | 5.432 | **FAIL ≤4.0 MB** |
| Dashboard TCC | 5,544,668 | 5.545 | **FAIL ≤4.0 MB** |
| Chat TCC | 5,455,452 | 5.455 | **FAIL ≤4.0 MB** |
| Media TCC | 5,455,996 | 5.456 | **FAIL ≤4.0 MB** |
| Settings LLVM stripped | 3,438,232 | 3.438 | hard PASS ≤3.5 MB; target miss |
| Dashboard LLVM stripped | 3,499,688 | 3.500 | hard PASS by 312 B; target miss |
| Chat LLVM stripped | 3,442,368 | 3.442 | hard PASS ≤3.5 MB; target miss |
| Media LLVM stripped | 3,450,560 | 3.451 | hard PASS ≤3.5 MB; target miss |

Exact list: `logs/sizes.txt`; build logs: `logs/app-*-{tcc,llvm}-build.log`,
`logs/hello-{tcc,llvm}-build.log`.

> The TCC hello/app sizes grew again since P8.1-cleanup (hello 4.66 → 5.13 MB;
> apps 4.96–5.06 → 5.43–5.54 MB). No size gate was changed.

---

## 5. GTK PSS, startup, full-frame

### 5.1 GTK PSS (`/proc/<pid>/smaps_rollup`, 5 s after launch, TCC release apps)

| App | PSS kB | RSS kB | Private_Dirty kB |
|---|---:|---:|---:|
| Settings | 77,214 | 131,376 | 54,000 |
| Dashboard | 79,008 | 133,344 | 55,652 |
| Chat | 77,145 | 131,264 | 53,964 |
| Media | 77,259 | 131,548 | 54,096 |

**FAIL** the ≤12 MB (960×640) / ≤24 MB (1080p) empty-window gate. Two
full-size buffers plus GTK/Pango/fontconfig dominate; unchanged in class from
P7.5. LLVM release apps are the same class: Settings 76,005 kB, Dashboard
78,048 kB, Chat 75,939 kB, Media 76,339 kB (75.9–78.0 MB). Logs:
`logs/pss-tcc.txt`, `logs/pss-llvm.txt`.

### 5.2 Startup (headless first frame, `/usr/bin/time`, 3 medians)

| App | LLVM | TCC |
|---|---:|---:|
| Settings | 150 ms | 580 ms |
| Dashboard | 160 ms | 650 ms |
| Chat | 140 ms | 510 ms |
| Media | 150 ms | 550 ms |

LLVM is inside ≤220/350 ms; **TCC 510–650 ms misses ≤250 ms p50**. This is
the same `--ui-headless` first-frame methodology as the committed
`bench.json`. The GTK host does not expose `options.debug` startup in the
example runner, so no separate GTK-first-present number is claimed beyond the
P1.14/P7.1 committed class. Log: `logs/startup.txt`.

### 5.3 Example full-frame benches (release_fast, 5 runs; p50/p99 µs)

| App | LLVM | TCC |
|---|---:|---:|
| Settings | 68,337 / 92,191 | 489,433 / 511,979 |
| Dashboard overview | 116,897 / 128,284 | 705,767 / 711,355 |
| Dashboard table | 73,500 / 74,118 | 530,187 / 530,554 |
| Chat | 65,391 / 91,534 | 468,584 / 497,272 |
| Media | 49,419 / 51,224 | 184,347 / 186,721 |

Event paths reproduce: dashboard scroll 0 µs, chat scroll/keystroke 0 µs,
Media visualizer 10/15/24 µs, Media image cache exactly 6 covers / 294,912 B.
Logs: `logs/bench-ui_*-{llvm,tcc}.txt`.

---

## 6. Bundles and assets

`./scripts/ui-bundle-test.sh --all` → **PASS (4 apps)** in 1:19.

```text
settings  PASS    installed run rc=0, tar run rc=0
dashboard PASS    installed run rc=0, tar run rc=0
chat      PASS    installed run rc=0, tar run rc=0
media     PASS    installed run rc=0, tar run rc=0
```

Covers: `.deb` control/contents, relocatable tar, temp-prefix install, run from
an unrelated CWD, manifest SHA-256, launcher `CHEMICAL_UI_ASSETS`, Media six
covers, missing-asset typed placeholder, no developer absolute path.
Log: `logs/bundle-test.log`.

---

## 7. Accessibility: automated, Orca, keyboard, 200%

### 7.1 AT-SPI automation (`scripts/ui-a11y.sh`), TCC = LLVM

```text
a11y-examples PASS app=settings  nodes=51  buttons=4  entries=5 action=Appearance
a11y-examples PASS app=dashboard nodes=129 buttons=7  entries=1 action=Refresh
a11y-examples PASS app=chat      nodes=57  buttons=4  entries=2 action=Channel
a11y-examples PASS app=media     nodes=72  buttons=16 entries=1 action=Play
KEYBOARD-AUTO PASS names-roles interactive=5 buttons=4 entries=1
A11Y_MIRROR mirrored=7 total=7 clipped=0 cap=512 truncated=0 active=1
ui semantics PASS
```

Logs: `logs/a11y-tcc.log`, `logs/a11y-llvm.log`.

### 7.2 Real Orca walk (`scripts/ui-orca-probe.sh`)

| App | TCC speech lines | LLVM speech lines |
|---|---:|---:|
| Settings | 20 | 20 |
| Dashboard | 23 | 23 |
| Chat | 31 | 31 |
| Media | 25 | 25 |

Both **PASS** on verbatim `SPEECH OUTPUT:` lines and expected labels.
Logs: `logs/orca-tcc.log`, `logs/orca-llvm.log`.

### 7.3 Keyboard-only traversal (`scripts/ui_keyboard_probe.py`)

TCC and LLVM **PASS**: Settings 13, Dashboard 27, Chat 17, Media 19 focusables
reached, semantic focus ↔ AT-SPI FOCUSED round-trip, Shift+Tab/Escape/arrows/
Enter/Space. Logs: `logs/keyboard-tcc.log`, `logs/keyboard-llvm.log`.

### 7.4 Runtime 200% (`scripts/ui_text200_live.py`)

TCC and LLVM **PASS** for all four apps at wide and narrow: text_scale 2.00,
audit_errors 0, overflow 0, theme toggle 1, focus round-trip. Logs:
`logs/text200-tcc.log`, `logs/text200-llvm.log`.

---

## 8. Docs, API, catalog, lint, panic, P8.2b, privacy

- `scripts/ui-docs-check.sh --full`: PASS — 13 files, 330 links, 20 command
  paths; catalog **73 components / 78 files**; API index **527 declarations**,
  0 identical duplicates, matches baseline; `ui-verify --self-test` 119
  manifests; STATUS.json matches STATUS.md. Log: `logs/docs-check.log`.
- `scripts/ui-lint.sh`: 0 findings; `UI-PANIC-003` 31 hits, **31/31
  whitelisted**. `--fixtures`: clean pass + 17 bad fixtures fail as expected;
  multi-rule fixture catches 5 rules. Logs: `logs/lint.log`,
  `logs/lint-fixtures.log`.
- `scripts/ui-ci-check.sh --check`: PASS (7 Linux jobs implemented; blocked/
  not-applicable targets explicit). Log: `logs/ci-check.log`.
- `scripts/ui-p82b-test.sh --both`: **PASS=94 FAIL=0**. Probe binaries:
  `update_feed` TCC 5,149,664 B / LLVM 2,216,792 B; `diagnostics` TCC
  1,883,344 B / LLVM 470,048 B. Log: `logs/p82b-both.log`.
- `gh repo view chemicallang/ui-examples`: `visibility=PRIVATE`,
  `isPrivate=true`, pushed `2026-12-11T18:30:33Z`. Log:
  `logs/gh-repo-view.json`.

---

## 9. Remaining blockers (precise)

1. **TCC binary budgets** — Hello TCC 5,133,132 B and the four example TCC
   binaries 5,431,980–5,544,668 B vs **≤4.0 MB**. Needs a TCC linker/backend
   with section GC or a parent-approved gate amendment. `TCCCompiler` passes
   the 5 MB hard ceiling at 4,001,592 B.
2. **GTK PSS** — 77,145–79,008 kB vs **≤12 MB (960×640) / ≤24 MB (1080p)**.
   Needs the buffer/present redesign (P7.5-class) or an approved amendment.
3. **Full-frame** — `static-1k` p50 5.376 ms (>3 ms; p99 5.948 ms now passes)
   and `components-1k` 19.342/24.195 ms (>3/6 ms). `list-100k`, `chat-10k`,
   `media-grid` now pass; no damage-only full-frame path exists.
4. **TCC cold start** — 510–650 ms p50 vs **≤250 ms**.
5. **Public `ui-examples`** — still private by instruction; public promotion
   waits on the budgets above. Repo content is refreshed at `cf6c6ef`.
6. **Comparison (P6.7)** — no full same-machine multi-toolkit matrix
   (egui/iced/Qt/Flutter toolchains absent); the P6.7 GTK/PyGObject snapshot
   is not a complete comparison report.
7. **Corpus coverage** — 0/73 state-complete components (conservative corpus
   limit; not a CLI failure).
8. **Platform scope** — Windows/macOS/WASM/GPU/manual system IME remain out of
   this CPU/Linux slice.

No budget or gate was edited. P8.1 stays **`blocked`** until items 1–4 (and the
parent's publication/comparison decision) are resolved.
