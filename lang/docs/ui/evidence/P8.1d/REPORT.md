# P8.1d — Release gate re-audit (Chemical UI v1, CPU/Linux)

**State:** **`blocked`** — every gate named for this audit was re-run on
`main` at `ddfdea495`. The TCC hello/app binary budgets, GTK PSS, the full-frame p50 budgets, and
TCC startup still miss. The LLVM ≤3.5 MB hard ceiling is a hello-world budget
and passes; example-app LLVM sizes are recorded informationally below. No budget was lowered, no test was deleted, and no gate was skipped.

**Date:** 2026-12-12
**Branch / HEAD:** `main` / `ddfdea4956477294881587f13d901141028f330a`
(**clean** at audit start; dirty only with this audit's evidence/notes)
**Host:** AMD Ryzen 5 7430U, 12 threads, 14 GB RAM, Linux
`7.0.0-48-generic` x86_64, `DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0`.
**Private examples repo:** `chemicallang/ui-examples`, **PRIVATE**, default
branch `main`, last push `2026-12-12T16:42:19Z` (refresh-3 `36f88a1`).
**Manifest:** `lang/docs/ui/packets/P8.1.json` (state stays `blocked`).

Scope note: this audit re-runs the **UI release gate named in the P8.1d task**.
The non-UI main suites (parent-reported on this tree) and the P8.1
fresh-examples/comparison/dependency probes were not re-run here and are not
claimed as re-verified by P8.1d.

Evidence committed at `865f3719d`; no tag/merge/push. `ui-examples` was not modified or published.

---

## 0. Verdict

| Gate | Result |
|---|---|
| Full TCC UI suite `--filter '*'` | **PASS** (5:22.24, max RSS 454,476 KB) |
| Full LLVM UI suite `--filter '*'` | **PASS** (6:07.25, max RSS 675,404 KB) |
| 275-scene golden corpus `--check` TCC | **PASS** (7:17.47) |
| 275-scene golden corpus `--check` LLVM | **PASS** (7:53.84) |
| Bench counter gate `release_fast` both | **PASS 14/14**, `failures: []` |
| Four apps TCC + LLVM build | **PASS** (sizes below) |
| Hello TCC / LLVM build | **PASS** (sizes below) |
| `TCCCompiler` ≤5 MB hard | **PASS** 4,001,592 B |
| Hello TCC ≤4.0 MB | **FAIL** 5,292,972 B |
| Four apps TCC ≤4.0 MB | **FAIL** 5,591,836–5,704,492 B |
| Hello LLVM stripped ≤3.5 MB hard | **PASS** 3,417,736 B |
| Four apps LLVM stripped (informational; hello is the ≤3.5 MB gate) | 3,606,232–3,667,696 B |
| GTK PSS ≤12/24 MB | **FAIL** 75,473–88,855 kB |
| `static-1k` full repaint ≤3/6 ms | **MIXED**: p50 3.333 ms FAIL, p99 3.478 ms PASS |
| `components-1k` full repaint ≤3/6 ms | **FAIL** 12.421 / 12.728 ms |
| `list-100k` scrolling ≤4/8 ms | **PASS** 2.074 / 2.282 ms |
| `chat-10k` p99 ≤8 ms | **PASS** 1.009 ms |
| `media-grid` p99 ≤8 ms | **PASS** 2.219 ms |
| TCC cold start ≤250 ms p50 | **FAIL overall** (Settings 680, Dashboard 760, Chat 340; Media 160 PASS) |
| Bundles 4/4 + installed asset launch | **PASS** |
| A11y automation TCC + LLVM | **PASS** |
| Real Orca walk TCC + LLVM | **PASS** |
| Keyboard-only traversal TCC + LLVM | **PASS** |
| Runtime 200% wide/narrow TCC + LLVM | **PASS** |
| Docs / catalog / API / lint / panic / verify / CI | **PASS** |
| P8.2b update/crash probes | **PASS 94/94** |
| `gh repo view` private | **PASS** (PRIVATE) |

**P8.1 remains `blocked`.** See §9 for the exact remaining list.

---

## 1. Commands and logs

All commands ran from the repository root; logs are under
`lang/docs/ui/evidence/P8.1d/logs/`. The C++ sources are older than both
debug compiler binaries (verified with `find -newer`), so no debug rebuild was
needed; `./scripts/build.sh --tcc` reported the target already built. The
release `TCCCompiler` was rebuilt with `cmake --build cmake-build-release
--target TCCCompiler -j 12` (still 4,001,592 B).

```text
./scripts/ui-test.sh --tcc --filter '*'            -> PASS (tcc, filter=*)
./scripts/ui-test.sh --llvm --filter '*'           -> PASS (llvm, filter=*)
./scripts/ui-goldens.sh --check --tcc              -> PASS (275 scenes)
./scripts/ui-goldens.sh --check --llvm             -> PASS (275 scenes)
./scripts/ui-bench.sh --all --both --mode release_fast --compare --report --json
                                                    -> status pass, failures []
# example bench/ runners (observational, §5.3), release_fast, CHEMICAL_UI_ASSETS_DEV=1
TCCCompiler|Compiler lang/examples/ui_<app>/bench/chemical.mod -o <tmp> \
    --mode release_fast --no-cache && <tmp>             -> frame/update metrics
./scripts/ui-bundle-test.sh --all                  -> PASS (4 apps)
./scripts/ui-a11y.sh --tcc                         -> PASS (automated portions)
./scripts/ui-a11y.sh --llvm                        -> PASS (automated portions)
./scripts/ui-orca-probe.sh --tcc                   -> PASS (real SPEECH OUTPUT)
./scripts/ui-orca-probe.sh --llvm                  -> PASS (real SPEECH OUTPUT)
python3 scripts/ui_keyboard_probe.py --backend tcc -> PASS
python3 scripts/ui_keyboard_probe.py --backend llvm-> PASS
python3 scripts/ui_text200_live.py --backend tcc   -> PASS
python3 scripts/ui_text200_live.py --backend llvm  -> PASS
./scripts/ui-p82b-test.sh --both                   -> PASS=94 FAIL=0
./scripts/ui-docs-check.sh --full                  -> PASS
./scripts/ui-lint.sh [--fixtures]                  -> PASS
./scripts/ui-ci-check.sh --check                   -> PASS
gh repo view chemicallang/ui-examples --json ...   -> PRIVATE
```

App/hello sizes were built with `--mode release_fast --no-cache` and stripped
copies made with `strip`; GTK PSS was read from `/proc/<pid>/smaps_rollup`
5–10 s after launch; startup used `/usr/bin/time` around `--ui-headless`.

Log files: `full-tcc.log`, `full-llvm.log`, `goldens-check-tcc.log`,
`goldens-check-llvm.log`, `bench-release-both.log`, `bench-report.{md,json}`,
`bench-results/`, `sizes.txt`, `pss-{tcc,llvm}.txt`, `pss-tcc-rerun.txt`,
`startup.txt`, `bundle-test.log`, `a11y-{tcc,llvm}.log`,
`orca-{tcc,llvm}.log`, `keyboard-{tcc,llvm}.log`,
`text200-{tcc,llvm}.log`, `p82b-both.log`, `docs-check.log`, `lint.log`,
`lint-fixtures.log`, `ci-check.log`, `gh-repo-view.json`, `host-info.txt`.

---

## 2. Full suites and golden corpus

- Full TCC `*`: **PASS**, 5:22.24, max RSS 454,476 KB.
- Full LLVM `*`: **PASS**, 6:07.25, max RSS 675,404 KB.
- Both full runs completed; neither SIGKILLed on this host, so no documented
  filter fallback was needed.
- Golden corpus is **275 scenes** (P8.1c's 273 plus P2.3c's
  `rich_style_1x`/`rich_style_2x`), file+pixel hashes and 275 thumbnails.
  TCC and LLVM both PASS. Conservative coverage remains **0/73 state-complete
  components** (a corpus limit, not a gate failure).
- No suite-order STYLE_STORE leak or golden drift reproduced; the P8.1c
  resets and resynced fixtures remain sufficient on this tree.

---

## 3. Bench counters and wall-clock (`release_fast`, CPU raster)

`./scripts/ui-bench.sh --all --both --mode release_fast --compare --report --json`

Counter gate: **`status: pass`, `failures: []`, 14/14 profiles.**
Generated report: `logs/bench-report.md`, `logs/bench-report.json`.

| Scene | LLVM p50 / p95 / p99 µs | TCC p50 / p95 / p99 µs |
|---|---|---|
| empty | 183 / 183 / 183 | 2,221 / 2,221 / 2,221 |
| static-1k | 3,333 / 3,433 / 3,478 | 33,226 / 33,797 / 34,100 |
| components-1k | 12,421 / 12,728 / 12,728 | 107,621 / 108,366 / 108,366 |
| list-100k | 2,074 / 2,160 / 2,282 | 28,722 / 29,186 / 29,394 |
| chart-10k | 1,561 / 1,874 / 1,963 | 16,648 / 17,014 / 17,034 |
| chat-10k | 901 / 957 / 1,009 | 15,199 / 15,312 / 15,320 |
| media-grid | 2,107 / 2,198 / 2,219 | 29,041 / 29,400 / 29,590 |

**Frozen frame budgets (LLVM only; TCC has no frame-p99 gate):**

| Budget | Frozen gate | Current (p50/p95/p99) | Verdict |
|---|---|---|---|
| 1k-node dashboard full repaint (`static-1k`) | ≤3 ms p50 / ≤6 ms p99 | 3.333 / 3.433 / 3.478 ms | **p50 FAIL, p99 PASS** |
| 1k components full repaint (`components-1k`) | ≤3 ms p50 / ≤6 ms p99 | 12.421 / 12.728 / 12.728 ms | **FAIL** |
| 10k-row virtual list scrolling (`list-100k`) | ≤4 ms p50 / ≤8 ms p99 | 2.074 / 2.160 / 2.282 ms | **PASS** |
| 10k chat (`chat-10k`) | p99 ≤8 ms | 1.009 ms p99 | **PASS** |
| media grid (`media-grid`) | p99 ≤8 ms | 2.219 ms p99 | **PASS** |

Both remaining full-frame misses improved substantially versus P8.1c
(`static-1k` 5.376 → 3.333 ms p50; `components-1k` 19.342 → 12.421 ms p50),
but neither p50 meets the frozen 3 ms budget.

---

## 4. App / hello builds and binary sizes

Built with `--mode release_fast --no-cache`; decimal MB (1,000,000 B).
Stripped copies are shown where stripping is the gate.

| Artifact | Bytes | Decimal MB | Gate |
|---|---:|---:|---|
| `cmake-build-release/TCCCompiler` | 4,001,592 | 4.002 | **PASS ≤5 MB hard**; 1,592 B over the decimal 4 MB goal |
| Hello TCC | 5,292,972 | 5.293 | **FAIL ≤4.0 MB** |
| Hello LLVM stripped | 3,417,736 | 3.418 | **PASS ≤3.5 MB hard**; target ≤2.5 MB miss |
| Settings TCC | 5,591,836 | 5.592 | **FAIL ≤4.0 MB** |
| Dashboard TCC | 5,704,492 | 5.704 | **FAIL ≤4.0 MB** |
| Chat TCC | 5,615,292 | 5.615 | **FAIL ≤4.0 MB** |
| Media TCC | 5,615,868 | 5.616 | **FAIL ≤4.0 MB** |
| Settings LLVM stripped (informational) | 3,606,232 | 3.606 | informational |
| Dashboard LLVM stripped (informational) | 3,667,696 | 3.668 | informational |
| Chat LLVM stripped (informational) | 3,610,368 | 3.610 | informational |
| Media LLVM stripped (informational) | 3,622,672 | 3.623 | informational |

Exact list: `logs/sizes.txt`; build logs:
`logs/app-ui_*-{tcc,llvm}-build.log`, `logs/hello-{tcc,llvm}-build.log`.

> **New hard miss:** P3.6c's independent per-window content/a11y/IME/damage
> code grew every LLVM app by ~170–180 KB. P8.1c had all four stripped LLVM
> the example apps grew by ~168–172 KB (3.438–3.500 → 3.606–3.668 MB). The
> frozen ≤3.5 MB hard ceiling is for the hello-world binary; Hello LLVM still
> passes at 3.418 MB. App sizes are recorded informationally and do not by
> themselves change the gate.
> The TCC sizes also grew (hello 5.133 → 5.293 MB; apps 5.432–5.545 →
> 5.592–5.704 MB) but TCC was already failing the ≤4 MB gate. No gate was
> changed.

---

## 5. GTK PSS, startup, full-frame

### 5.1 GTK PSS (`/proc/<pid>/smaps_rollup`, 5–10 s after launch)

| App | TCC PSS kB | LLVM PSS kB |
|---|---:|---:|
| Settings | 82,829–84,815 | 83,174 |
| Dashboard | 86,981–88,855 | 87,499 |
| Chat | 85,316–87,232 | 85,921 |
| Media | 75,473–77,069 | 76,033 |

**FAIL** the ≤12 MB (960×640) / ≤24 MB (1080p) empty-window gate. This is the
same P7.5-class buffer/GTK/Pango limitation; the measured band is slightly
wider than P8.1c (TCC 77,145–79,008 kB, LLVM 75,939–78,048 kB). Logs:
`logs/pss-tcc.txt`, `logs/pss-tcc-rerun.txt`, `logs/pss-llvm.txt`.

### 5.2 Startup (headless first frame, `/usr/bin/time`, one warmup + 5 medians)

| App | LLVM | TCC (warm) | TCC (first runs, cold cache) |
|---|---:|---:|---:|
| Settings | 100 ms | 680 ms | 690–710 ms |
| Dashboard | 110 ms | 760 ms | 770–790 ms |
| Chat | 100 ms | 340 ms | 580–600 ms |
| Media | 70 ms | **160 ms** | 180–200 ms |

LLVM is inside ≤220/350 ms. TCC **Media now passes** at 160 ms p50; Settings,
Dashboard, and Chat still miss ≤250 ms p50, so the TCC startup gate remains
**FAIL**. Log: `logs/startup.txt`.

### 5.3 Example full-frame benches (release_fast, 5 runs, p50/p99 µs)

These are the committed example `bench/` runners, rebuilt and re-run with
`CHEMICAL_UI_ASSETS_DEV=1` (Media loads its six covers). They are
observational view-gate numbers; the frozen full-frame budgets in §3 use the
`ui_bench` scenes.

| App | LLVM p50 / p99 | TCC p50 / p99 |
|---|---|---|
| Settings | 54,377 / 73,397 | 313,594 / 330,366 |
| Dashboard overview | 95,891 / 99,893 | 519,608 / 523,288 |
| Dashboard table | 75,627 / 76,985 | 407,071 / 407,753 |
| Chat | 73,054 / 75,268 | 388,262 / 388,604 |
| Media | 123,799 / 129,796 | 621,979 / 673,433 |

Event paths reproduce: dashboard scroll 0 µs, chat scroll/keystroke 0 µs,
Media visualizer 16–32 µs TCC / 6–15 µs LLVM, Media image cache exactly
6 covers / 294,912 B. Logs: `logs/bench-ui_*-{llvm,tcc}.txt`.

---

## 6. Bundles and assets

`./scripts/ui-bundle-test.sh --all` → **PASS (4 apps)**.

```text
settings  PASS    installed run rc=0, tar run rc=0
dashboard PASS    installed run rc=0, tar run rc=0
chat      PASS    installed run rc=0, tar run rc=0
media     PASS    installed run rc=0, tar run rc=0
```

Covers: `.deb` control/contents, relocatable tar, temp-prefix install, run
from an unrelated CWD, manifest SHA-256, launcher `CHEMICAL_UI_ASSETS`,
Media six covers, missing-asset typed placeholder, no developer absolute
path. Log: `logs/bundle-test.log`.

---

## 7. Accessibility, docs, API, catalog, lint, CI, P8.2b, privacy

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
| Chat | 30 | 29 |
| Media | 25 | 25 |

Both **PASS** on verbatim `SPEECH OUTPUT:` lines and expected labels.
Logs: `logs/orca-tcc.log`, `logs/orca-llvm.log`.

### 7.3 Keyboard-only traversal (`scripts/ui_keyboard_probe.py`)

TCC and LLVM **PASS**: Settings 13, Dashboard 27, Chat 17, Media 19
focusables reached, semantic focus ↔ AT-SPI FOCUSED round-trip,
Shift+Tab/Escape/arrows/Enter/Space. Logs: `logs/keyboard-tcc.log`,
`logs/keyboard-llvm.log`.

### 7.4 Runtime 200% (`scripts/ui_text200_live.py`)

TCC and LLVM **PASS** for all four apps at wide and narrow: text_scale 2.00,
audit_errors 0, overflow 0, theme toggle 1, focus round-trip. Logs:
`logs/text200-tcc.log`, `logs/text200-llvm.log`.

### 7.5 Docs / API / catalog / lint / panic / CI / verify

- `scripts/ui-docs-check.sh --full`: **PASS** — 13 files, 330 links, 20
  command paths; catalog **73 components / 78 files**; API index **543
  declarations**, 0 identical duplicates, matches baseline; `ui-verify
  --self-test` **145 STATUS entries**, **123 manifests** valid, STATUS.json
  matches STATUS.md. Log: `logs/docs-check.log`.
- `scripts/ui-lint.sh`: **0 findings**; `UI-PANIC-003` 31 hits, **31/31
  whitelisted**. `--fixtures`: clean pass + 17 bad fixtures fail as expected;
  multi-rule fixture catches 5 rules. Logs: `logs/lint.log`,
  `logs/lint-fixtures.log`.
- `scripts/ui-ci-check.sh --check`: **PASS** (7 Linux jobs implemented;
  blocked/not-applicable targets explicit). Log: `logs/ci-check.log`.
- `scripts/ui-p82b-test.sh --both`: **PASS=94 FAIL=0**. Probe binaries:
  `update_feed` TCC 5,149,328 B / LLVM 2,216,792 B; `diagnostics` TCC
  1,883,456 B / LLVM 470,048 B. Log: `logs/p82b-both.log`.
- `gh repo view chemicallang/ui-examples`: `visibility=PRIVATE`,
  `isPrivate=true`, pushed `2026-12-12T16:42:19Z`. Log:
  `logs/gh-repo-view.json`.

---

## 8. Changes from P8.1c

| Metric | P8.1c | P8.1d | Change |
|---|---|---|---|
| Full TCC `*` | PASS 7:52.70 | PASS 5:22.24 | faster (warm build cache) |
| Full LLVM `*` | PASS 9:23.69 | PASS 6:07.25 | faster (warm build cache) |
| Goldens | 273 PASS both | 275 PASS both | +2 scenes |
| Bench counters | 14/14 PASS | 14/14 PASS | unchanged |
| `static-1k` p50/p99 | 5.376 / 5.948 ms | 3.333 / 3.478 ms | improved; p50 still misses |
| `components-1k` p50/p99 | 19.342 / 24.195 ms | 12.421 / 12.728 ms | improved; still misses |
| `list-100k` p50/p99 | 3.120 / 3.446 ms | 2.074 / 2.282 ms | improved; PASS |
| `chat-10k` p99 | 1.679 ms | 1.009 ms | improved; PASS |
| `media-grid` p99 | 3.571 ms | 2.219 ms | improved; PASS |
| Hello TCC | 5,133,132 B | 5,292,972 B | +159,840 B |
| Settings TCC | 5,431,980 B | 5,591,836 B | +159,856 B |
| Dashboard TCC | 5,544,668 B | 5,704,492 B | +159,824 B |
| Chat TCC | 5,455,452 B | 5,615,292 B | +159,840 B |
| Media TCC | 5,455,996 B | 5,615,868 B | +159,872 B |
| Settings LLVM stripped | 3,438,232 B | 3,606,232 B | +168,000 B (informational) |
| Dashboard LLVM stripped | 3,499,688 B | 3,667,696 B | +168,008 B (informational) |
| Chat LLVM stripped | 3,442,368 B | 3,610,368 B | +168,000 B (informational) |
| Media LLVM stripped | 3,450,560 B | 3,622,672 B | +172,112 B (informational) |
| GTK PSS TCC | 77,145–79,008 kB | 75,473–88,855 kB | band widened, still FAIL |
| TCC startup | 510–650 ms | 160–760 ms (warm) | Media passes; others FAIL |
| API index | 527 declarations | 543 declarations | +16 (P3.5/P3.6c/P5.8b) |
| STATUS/verify | 119 manifests | 145 entries / 123 manifests | + entries |

**Newly passes:** TCC Media startup (160 ms) now meets ≤250 ms p50.
**Newly misses:** all four LLVM app binaries now exceed the ≤3.5 MB hard
ceiling after P3.6c. Overall `static-1k`, `components-1k`, TCC startup, TCC
binary size, and GTK PSS remain misses; no frozen budget newly passes at the
gate level.

---

## 9. Remaining blockers (precise)

1. **TCC binary budgets** — Hello TCC 5,292,972 B and the four example TCC
   binaries 5,591,836–5,704,492 B vs **≤4.0 MB**. Needs a TCC linker/backend
   with section GC or a parent-approved gate amendment. `TCCCompiler` passes
   the 5 MB hard ceiling at 4,001,592 B.
2. **Informational:** LLVM app binaries grew by ~168–172 KB from P3.6c
   (Settings/Dashboard/Chat/Media 3,606,232–3,667,696 B). The frozen
   hello-world ≤3.5 MB hard ceiling still passes at 3,417,736 B; app binaries
   are not the hello gate.
3. **GTK PSS** — 75,473–88,855 kB vs **≤12 MB (960×640) / ≤24 MB (1080p)**.
   Needs the buffer/present redesign (P7.5-class) or an approved amendment.
4. **Full-frame** — `static-1k` p50 3.333 ms (>3 ms; p99 3.478 ms passes) and
   `components-1k` 12.421/12.728 ms (>3/6 ms). `list-100k`, `chat-10k`, and
   `media-grid` pass; no damage-only full-frame path exists.
5. **TCC cold start** — Settings 680 ms, Dashboard 760 ms, Chat 340 ms vs
   **≤250 ms p50** (Media now 160 ms). The first runs on a cold cache were
   690–790/580/180 ms.
6. **Public `ui-examples`** — still private by instruction; public promotion
   waits on the budgets above. The repo was not modified in P8.1d.
7. **Comparison (P6.7)** — no full same-machine multi-toolkit matrix
   (egui/iced/Qt/Flutter toolchains absent); not re-run here.
8. **Corpus coverage** — 0/73 state-complete components (conservative corpus
   limit; not a CLI failure).
9. **Platform scope** — Windows/macOS/WASM/GPU/manual system IME remain out of
   this CPU/Linux slice.

No budget or gate was edited. P8.1 stays **`blocked`** until items 1–5 (and
the parent's publication/comparison decision) are resolved.
