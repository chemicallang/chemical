# P8.1 — Release gate audit (Chemical UI v1, CPU/Linux slice)

**State:** `blocked` (P8.1-cleanup applied 2026-12-09; budgets/comparison/publication still block)
**Date:** 2026-12-09
**Branch / HEAD:** `main` / `ff38973ec` (working tree clean at audit start)
**Host:** AMD Ryzen 5 7430U, 12 threads, 14 GB RAM, Linux 7.0.0-44-generic x86_64,
`DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0`, fingerprint `1fc9ed4bdd651955`
(same class as the P6.4 reference host).
**Examples repo:** `chemicallang/ui-examples`, private, HEAD
`54f38e6a222df00d28f776eeb3bab03f9b182e1e` (2026-12-03), i.e. **stale**: it
predates P8.2a and the later UI packets. It was **not** published.

No commit, tag, merge, or push was made by this audit. The parent reviews the
working-tree evidence and decides on publishing.

---

## 0. Verdict

**Blocked.** The core CPU/Linux test, golden, bundle, docs, API, lint and panic
gates are green, but the release gate as written is not satisfied:

1. **Accessibility automation fails as shipped** for the Media example because
   `scripts/ui-a11y.sh` does not export the P8.2a `CHEMICAL_UI_ASSETS_DEV=1`
   opt-in; with that environment set, all four apps pass. Manual Orca/keyboard/
   200%-runtime checks were **not performed**.
2. **TCC binary budgets fail**: hello TCC is 4,650,012 B (>4.0 MB), and the four
   example TCC binaries are 4,944,812–5,048,444 B. The current
   `release_fast` `TCCCompiler` is 4,001,592 B, which passes the 5 MB hard
   ceiling and is at the 4 MB goal (3.816 MiB).
3. **Memory/frame budgets are not met on the GTK host**: empty-window PSS is
   ~75 MB vs the 12 MB gate (documented since P1.14), and full 1k-node /
   100k-row frames are far above the 3/6 ms and 4/8 ms budgets even though the
   event/damage paths are fast. TCC has no frame-p99 gate, but LLVM does.
4. **Fresh-clone examples cannot reproduce the current apps**: the private
   repo is stale, so a clone builds/runs all four on TCC and LLVM but is not
   the current P8.2a tree; it lacks `THIRD_PARTY.md`, `setup-examples.sh`,
   per-app asset manifests, and CI.
5. **License/attribution is incomplete**: the private examples repo has no
   `THIRD_PARTY.md` (P7.9 claimed one), and the six Media cover PNGs have no
   per-asset provenance/license note.
6. **`TCCCompiler` release**: PASS the 5 MB hard ceiling at 4,001,592 B
   (4.002 MB decimal / 3.816 MiB). It is 1,592 B over a decimal 4 MB goal and
   under a 4 MiB goal; both readings are recorded rather than rounding it green.
7. **Comparison report is blocked**: P6.7 is still `todo`; Qt/Flutter/egui/iced
   toolchains/deps are absent. No numbers were invented.
8. **Debug server is locally safe by default but has a real, already-documented
   symlink escape** in lexical capture-root confinement, and `PROTOCOL.md`
   overclaims `O_NOFOLLOW`/0700/atomic create, a 4 MiB request cap, 100 req/s and
   64 concurrent clients. Details in §5.
9. **Fresh-checkout test portability is broken** by five absolute
   `/home/wakaztahir/work/Chemical/chemical/...` paths in
   `lang/tests/ui/src/main.ch` (golden fixture/build paths), so the UI suite
   cannot run from a different checkout path.
10. **P8.2b updates/crash is deferred**, not implemented.

### P8.1-cleanup after (2026-12-09)

The machine-actionable cleanup was applied on `main` (uncommitted; parent
reviews). It fixes B1, B5, B6 and B7 completely, and improves the P8.1 report:

| Blocker | Before | After |
|---|---|---|
| B1 Media a11y env | `ui-a11y.sh --tcc` FAIL (Media 14 nodes) | **PASS TCC + LLVM**, all four apps (Media 52 nodes/19 buttons/entry/Play); `ui-a11y.sh` exports `CHEMICAL_UI_ASSETS_DEV=1` |
| B5 license/attribution | root/examples `THIRD_PARTY.md` missing; covers undocumented; icons said ISC | **PASS**: root + `lang/examples/THIRD_PARTY.md`, cover provenance/CC0 + hashes, icons MIT/CC0 clarified, font OFL unchanged |
| B6 debug confinement | lexical confinement; symlink escaped; PROTOCOL overclaimed O_NOFOLLOW/4 MiB/100 rps/64 clients | **PASS**: `realpath` + per-component `lstat` confinement, `O_NOFOLLOW`/0600 file create, `O_EXCL|O_NOFOLLOW` `/tmp` discovery; real socket probe denies symlink dir/manifest/frames and outside absolute paths; docs corrected to 1 MiB/single client/no rate limit |
| B7 checkout portability | 5 absolute `/home/...` paths; suite failed from another path | **PASS**: `CHEMICAL_UI_REPO_ROOT`/cwd resolution; golden filter passes from a copied checkout and from `/tmp` with the env; script exports the resolved root |
| B2 TCC binaries | hello 4,650,012 B; apps 4,944,812–5,048,444 B | **STILL FAIL** (not lowered): hello 4,660,028 B (+10 KB security helpers); apps 4,958,588–5,063,468 B. Strip and TinyCC link flags give no win; dead code is ~3.9 MB (system cc + `--gc-sections` = 753,432 B), but TinyCC has no section GC. Evidence: `evidence/P8.1-cleanup/logs/budget-investigation.txt` |
| B3 PSS/full-frame | ~75 MB PSS; LLVM full-frame misses | **STILL FAIL / unchanged**: no host/damage/font-cache/budget change was made; P7.5 or a parent amendment is required |
| B4 stale `ui-examples` | stale at `54f38e6`, no THIRD_PARTY/setup/CI | **STILL BLOCKED**: not updated/published here; the new `THIRD_PARTY.md` exists only in this tree and must be carried into the repo by the parent |
| B8 comparison / P8.2b | P6.7 todo, deps absent; updates/crash deferred | **STILL BLOCKED/DEFERRED** |

Full details and logs: `lang/docs/ui/evidence/P8.1-cleanup/REPORT.md`.
No gate or budget was lowered; no commit/tag/push was made.

---

## 1. Gate matrix

| # | P8.1 gate | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Full UI TCC suite (`--filter '*'`) | **PASS** | `logs/full-tcc.log` |
| 2 | Full UI LLVM suite (`--filter '*'`) | **PASS** | `logs/full-llvm.log` |
| 3 | Golden corpus + every golden-bearing filter | **PASS (TCC + LLVM)** | `logs/goldens-check-tcc.log`, `logs/goldens-check-llvm.log`, `logs/goldens-corpus-*.log` |
| 4 | Bench counter gate (`--all --both --mode release_fast --compare`) | **PASS** counters (see §3) | `logs/bench-release-both.log`, `lang/tests/ui_bench/build/report/` |
| 5 | A11y automation (four apps + P3.8 + semantics) | **PASS TCC + LLVM** (all four; manual still NOT PERFORMED) | `P8.1-cleanup/logs/a11y-tcc.log`, `a11y-llvm.log` |
| 6 | Linux bundle test (4 `.deb` + relocated tar, install/run) | **PASS** | `P8.1-cleanup/logs/bundle-test.log` |
| 7 | Docs book check (`--full`) | **PASS** (13 files, 327 links, 20 paths; catalog/API/lint/verify) | `P8.1-cleanup/logs/docs-check.log` |
| 8 | Debug server security review | **PASS with real confinement** (loopback, 0600 discovery, 128-bit token, 1 MiB cap; symlink dir/manifest/frames and outside absolute paths denied) | `P8.1-cleanup/logs/debug-security-probe-{tcc,llvm,tmp-fallback}.log` |
| 9 | API index freeze/diff | **PASS** (486 declarations, baseline match, 0 identical duplicates) | `P8.1-cleanup/logs/docs-check.log` |
| 10 | Deprecations | **PASS** (no `@deprecated` in `lang/libs/ui*`/examples); non-UI parser deprecation warnings in `lang/libs/json` | `logs/deprecations.log` |
| 11 | License/attribution (fonts/icons/assets/examples) | **PASS** (root + examples THIRD_PARTY, OFL font, CC0 icons, CC0 Media covers with provenance/hashes) | `P8.1-cleanup/logs/license-audit.log` |
| 12 | Panic whitelist | **PASS** (lint 0 findings; 39/39 whitelisted; fixtures 18/18) | `P8.1-cleanup/logs/docs-check.log` |
| 13 | Binary sizes + TCCCompiler ≤5 MB | **STILL FAIL** for TCC hello/examples (slightly larger after security fix); **PASS** TCCCompiler; LLVM hard pass/target miss | `P8.1-cleanup/logs/budget-investigation.txt` |
| 14 | Fresh-clone `ui-examples` (all four, TCC+LLVM) | **STILL BLOCKED/FAIL** (stale `54f38e6`; parent must refresh/publish; not done here) | `logs/fresh-examples-summary.txt` |
| 15 | Benchmark reproduction | **FAIL** (committed `bench.json` sizes are stale; current TCC binaries +~30 %; wall-clock budgets miss) | `logs/bench-release-both.log`, `lang/examples/*/bench.json` |
| 16 | v1/CPU budgets vs actual | **FAIL** (PSS, full-frame repaint/scrolling, TCC hello/app binary, TCC startup) | §12 |
| 17 | GPU budgets | **N/A / deferred** (no GPU renderer; P3.10 probe only) | STATUS P3.10 |
| 18 | Comparison report | **BLOCKED** (P6.7 `todo`; Qt/Flutter/egui/iced deps absent) | `logs/comparison-deps.log` |
| 19 | P8.2b updates/crash/final | **DEFERRED** | STATUS P8.2b |

---

## 2. Full suites and goldens

```text
./scripts/ui-test.sh --tcc --filter '*'      -> ui-test: PASS (tcc, filter=*)
./scripts/ui-test.sh --llvm --filter '*'     -> ui-test: PASS (llvm, filter=*)
./scripts/ui-goldens.sh --check --tcc        -> ui-goldens: PASS (corpus, tcc golden filters, report, gallery)
./scripts/ui-goldens.sh --check --llvm       -> ui-goldens: PASS (corpus, llvm golden filters, report, gallery)
```

- The TCC run covers scaffold/core/design/geometry/error/arena/keys/view/
  reconcile/golden/style/theme/text_metrics/layout/layout_v2/display/raster/
  damage/headless/input/semantics/uitest/fault/glyph/atlas/text/shaping/edit/
  ime/windows/native/kit/inputs/pickers/forms/overlays/dialogs/navigation/
  table/feedback/patterns/charts/four apps/shaper/bidi/icons/images/effects/
  animation/gpu-probe/media.
- The LLVM run used the same filter and rebuilt the LLVM test binary from the
  current tree (`ui_tests_llvm.exe`, fresh build) before running.
- GPU output is the real Vulkan probe (RADV RENOIR + llvmpipe). It is not a
  renderer/budget claim; P3.11/P3.15 remain open.
- The golden corpus is 271 scenes and the review gallery regenerates 271
  thumbnails; `corpus.json` hashes and pixel hashes verified. The conservative
  coverage number remains **0/73 state-complete components** (P6.2), which is a
  corpus limit, not a CLI failure.

The full runs logged GTK warnings (`no trigger event for menu popup`,
`gtk_widget_draw` assertion) during the native menu test; they did not fail the
suite. The Media AT-SPI issue is in §4.

---

## 3. Bench gate

`./scripts/ui-bench.sh --all --both --mode release_fast --compare --report --json`

- All 7 scenes validated; counters are identical to the committed
  per-profile baselines (2 % + floors). Counter gate verdict: see log.
- Wall-clock values are host/load sensitive and are not the CI gate. The
  `release_fast` LLVM scene numbers are the ones relevant to the v1 budgets;
  TCC has no frame-p99 gate.
- Current run numbers (release_fast, this host, CPU raster) are summarized in
  `logs/bench-release-both.log` and the generated
  `lang/tests/ui_bench/build/report/report.md`; raw JSON is under
  `lang/tests/ui_bench/build/results/`.

Current `release_fast` run (this host, CPU raster; µs):

| Scene | LLVM p50/p95/p99 | TCC p50/p95/p99 | Binary B |
|---|---|---|---|
| empty | 272 / 272 / 272 | 3,111 / 3,111 / 3,111 | 2,293,096 / 3,756,252 |
| static-1k | 31,530 / 33,414 / 33,651 | 396,773 / 405,591 / 409,926 | same |
| components-1k | 122,183 / 128,944 / 128,944 | 912,940 / 947,054 / 947,054 | same |
| list-100k | 13,023 / 14,326 / 14,334 | 102,329 / 111,955 / 112,010 | same |
| chart-10k | 4,188 / 4,445 / 4,877 | 37,218 / 38,613 / 39,169 | same |
| chat-10k | 15,840 / 17,885 / 18,509 | 117,591 / 124,043 / 124,853 | same |
| media-grid | 60,942 / 66,394 / 67,203 | 700,201 / 729,477 / 737,776 | same |

The counter gate verdict is **`status: pass`, `failures: []`** for all 14
TCC/LLVM scene profiles; every counter is identical to baseline. Wall-clock is
~1.6–1.8× slower than the P6.4 reference run on this loaded host
(`powersave` governor, 4.26 GHz current), which is exactly why the CI gate is
counter-based. The wall-clock budgets below are still missed regardless of the
load factor.

**Frame budget reading (LLVM release):**

| Budget | Gate | Measured | Verdict |
|---|---|---|---|
| 1k-node dashboard, full repaint | ≤3 ms p50 / ≤6 ms p99 | `static-1k` 31.5 ms p50/33.7 ms p99; `components-1k` 122.2 ms p50 (P6.4: 18.6/19.1 and 72.9) | **FAIL** |
| 10k-row virtual list, scrolling | ≤4 ms p50 / ≤8 ms p99 | `list-100k` 13.0 ms p50/14.3 ms p99 (P6.4: 7.9/9.3) | **FAIL** (event path <1 µs, full rebuild over) |
| 1k animated cards | ≤5/8 ms | P2.10 0.99/1.05 ms | PASS |
| Text-heavy 5k glyphs | ≤4/7 ms | P2.2b 5k text 4.35 ms / 1k text 11.38 ms | target miss/unverified |
| Paint 10k AA quads | ≤2.5 target / ≤6 hard | P1.9c 4.47/4.77 ms | hard PASS, target miss |
| Paint 10k solid | ≤1.2/2.0 ms | P1.9c 0.95/1.45 ms | PASS |
| Display build 10k commands | ≤3/7 ms | P1.8b 2.29/5.49 ms | PASS |
| Layout 10k simple/mixed | ≤2.5/4, ≤6/9 ms | P1.6 1.96 / 2.73 ms | PASS |
| Layout 10k wrap/grid/100k scroll | ≤8/12, ≤7/11, ≤80/100 ms | P1.7b 7.7/10.2, 6.1/9.3, 72.7/74.7 ms | PASS |
| View build 100k | ≤8/12 ms | P1.3c 6.2 ms | PASS |
| Shaping 1k cached / cold | ≤0.4 / ≤4 ms | P2.3b 0.010 ms cached; P2.3a 4.36 ms cold | cached PASS, cold target miss |
| Startup GTK (LLVM) | ≤220/350 ms | app bench.json 60–80 ms | PASS |
| TCC cold start | ≤250 ms p50 | P7.8b TCC headless 320–460 ms | **FAIL** |
| Empty-window PSS | ≤12 MB (960×640) / ≤24 MB (1080p) | P1.14 ~75 MB | **FAIL** (documented, not claimed) |
| 100k-row table PSS | ≤100 MB | P4.8 20.0 MB | PASS |
| Hello binary LLVM | ≤2.5 target / ≤3.5 hard | 2,958,592 B stripped (2.96 MB) | hard PASS, target miss |
| Hello binary TCC | ≤4.0 MB | 4,650,012 B (4.65 MB) | **FAIL** |
| Example TCC binaries | (TCC functional) | 4,944,812–5,048,444 B | **FAIL** vs 4 MB TCC binary gate |
| TCCCompiler | ≤5 MB hard / 4 MB goal | 4,001,592 B (4.002 MB decimal / 3.816 MiB) | PASS hard; 1,592 B over decimal 4 MB, under 4 MiB |
| Steady-state growth <0.5 MB/h | nightly | not measured (P7.6 open) | NOT VERIFIED |
| WASM bundle/first frame | ≤350 KB / ≤300 ms | no WASM backend | N/A/deferred |
| GPU budgets | optional | no renderer | N/A/deferred |

The `list-100k`/`components-1k` full-frame misses are explicitly documented in
P7.8b: there is no damage-only full-frame scroll path, so event-path numbers are
the claimed fast paths. The gate text is still a full-repaint/scroll budget, so
this audit records the miss rather than lowering the budget.

Rows without a P8.1 current-run measurement (animation, paint, display, layout,
view, shaping, startup, PSS, 100k table PSS) are quoted from their dated packet
evidence, not re-run in this audit; they are labelled with the packet in the
Measured column. The audited current-run rows are the two frame rows and the
binary rows.

---

## 4. Accessibility (automated + manual)

**Automated after cleanup — PASS TCC + LLVM, all four apps:**

```text
a11y-examples PASS app=settings nodes=51 buttons=7 entries=5 action=Appearance
a11y-examples PASS app=dashboard nodes=58 buttons=10 entries=1 action=Refresh
a11y-examples PASS app=chat nodes=62 buttons=7 entries=2 action=Channel
a11y-examples PASS app=media nodes=52 buttons=19 entries=1 action=Play
KEYBOARD-AUTO PASS names-roles interactive=5 buttons=4 entries=1
a11y PASS ... A11Y_MIRROR mirrored=7 total=7 active=1
ui semantics PASS
```

Root cause (fixed): P8.2a moved the Media covers to `ui_assets` with an explicit
**dev-only** fallback. `scripts/ui-test.sh` exported `CHEMICAL_UI_ASSETS_DEV=1`,
but `scripts/ui-a11y.sh` did not, so the a11y-launched Media binary resolved no
covers and published an empty semantics tree. `ui-a11y.sh` now exports the same
opt-in for repository-built examples. Evidence:
`P8.1-cleanup/logs/a11y-tcc.log`, `a11y-llvm.log`. The P3.8 fixture and
semantics/audit pass on both backends.

**Manual accessibility: NOT PERFORMED.** No Orca walkthrough, no full
keyboard-only traversal with a native injector, no runtime 200 % reflow, no
system IME/screen-reader pass. This audit does **not** claim an Orca pass.
`KEYBOARD-MANUAL`/`SCREEN-READER-MANUAL`/`TEXT200-MANUAL` are reported by the
script and remain required checklist items (P6.6/A11Y-CHECKLIST.md).

---

## 5. Debug server security review

**Positive controls (verified):**

- Bind is **127.0.0.1 only** (`ss`: `LISTEN 127.0.0.1:<port>`); no `0.0.0.0`.
- Discovery is `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` with mode **0600**;
  generated token is **128-bit** (32 hex chars), constant-time compared.
- A wrong token returns `-32001 Unauthorized`; every method requires the token.
- A request line > **1 MiB** returns `-32005 ResourceExhausted` and the server
  continues; JSON depth is capped at 64; screenshot pixels/Base64, capture
  memory (128 MiB), capture frames (300), inputs (4096), text (4096) and log
  limits are bounded.
- No eval, no log/event injection method (`log.tail` is read-only), no network
  beyond loopback.
- Traversal `../escape` and an absolute path outside the capture root are
  rejected with `PermissionDenied` (P5.3 probe + this audit).

**Findings — resolved by P8.1-cleanup:**

1. **Capture-root symlink escape — fixed.** Confinement is now real, not
   lexical. The requested directory is lexically contained, every existing
   component is checked with `lstat` and a symlink/non-directory intermediate is
   rejected, and the created directory is re-resolved with `realpath()` and must
   remain under the `realpath()` root. Capture files are opened with
   `O_NOFOLLOW` (Linux) + mode `0600`, and pre-existing symlink/non-regular
   destinations are refused. The real socket probe denies:
   `capture.start {"path":"link"}` where `link` is a symlink to `/tmp/...`
   (`PermissionDenied`, no outside write), an absolute path outside the root,
   a pre-planted `manifest.json` symlink (`manifest:false`, outside file
   absent), and a pre-planted `frames` symlink (`PermissionDenied`). Evidence:
   `P8.1-cleanup/logs/debug-security-probe-{tcc,llvm,tmp-fallback}.log`.
2. **`PROTOCOL.md` overclaims — fixed.** The protocol now states the implemented
   limits: 1 MiB request line, one client, no rate limit/concurrency beyond that,
   no 4 MiB truncation/cursor. It describes the real confinement
   (`lstat` components, `realpath` re-check, `O_NOFOLLOW`, 0600 files).
3. **`/tmp` discovery fallback race — fixed.** Discovery is created atomically
   with mode 0600 (`open(O_CREAT,0600)` + `fchmod`), no chmod-after window. The
   `/tmp` fallback uses `O_EXCL|O_NOFOLLOW` on Linux; a stale regular file is
   removed and retried once, while a symlink/non-regular path is never followed
   or replaced. Verified with `XDG_RUNTIME_DIR=` on a real socket.
4. `hello` requires a published snapshot, so a just-started app returns an
   internal "no frame" error until the first present; not a security issue, but
   clients must retry (the probe does).

The real-socket security probe passes on TCC, LLVM, and the `/tmp` fallback.
The standard `debug` probe is **host-flaky on both TCC and LLVM** here
(capture/replay frame timing, overlay hash, event delivery); an unmodified `HEAD`
baseline build flakes the same way (TCC 1/3, LLVM 1/3 sequential runs). This
cleanup did not change the frame/capture replay path. Evidence:
`P8.1-cleanup/logs/debug-baseline-head-*`.

---

## 6. Bundles, docs, API, lint, panic

- **Bundles:** `./scripts/ui-bundle-test.sh --all` PASS for Settings,
  Dashboard, Chat, Media: `.deb` + relocated `.tar.gz`, temp-prefix install,
  run from an unrelated CWD, manifest SHA-256, desktop validation, Media
  six-cover resolution, missing-asset typed placeholder, no developer path.
- **Docs:** `./scripts/ui-docs-check.sh --full` PASS (13 files, 327 links,
  20 command paths; catalog 73 components; API 486 declarations; lint 0
  findings; `ui-verify --self-test` 105 manifests including this packet).
- **API freeze:** `ui-api-index.sh --check` PASS, 486 declarations, 0 identical
  duplicates, matches the committed baseline. No API amendment was introduced
  by this audit.
- **Deprecations:** no `@deprecated` in `lang/libs/ui*` or examples. Build logs
  show unrelated `[Parser] warn: deprecated syntax` in
  `lang/libs/json/src/encode.ch` (pre-existing, non-UI).
- **License/attribution details (after cleanup):** `LICENSE` is MIT; the pinned
  test font has `LiberationSans-OFL.txt` + `fonts.json` (OFL-1.1, SHA-256,
  source); icons are original CC0 geometry with
  `lang/libs/ui_icons/LICENSES.md`, which now correctly says the surrounding
  source is MIT (the repository license). Added `THIRD_PARTY.md` at the root and
  `lang/examples/THIRD_PARTY.md`, plus
  `lang/examples/ui_media/assets/covers/README.md` with per-file SHA-256 and
  provenance: the six covers are original synthetic gradient/orb art dedicated
  to CC0-1.0, not third-party album art. Evidence:
  `P8.1-cleanup/logs/license-audit.log`.
- **Panic whitelist:** `ui-lint` 0 findings, 39/39 whitelisted panic sites;
  fixtures 18/18 (clean pass, every bad fixture fails). No new panic/unreachable
  was added.
- **Lint fixtures** confirm the rules still reject bad keys, unchecked access,
  panic, raw pointers, lists, a11y, OOM, theme, IO, duplicate keys, icons,
  tokens and safe APIs.

---

## 7. Binary sizes

Authoritative measurements before cleanup (`logs/sizes.txt`) and after cleanup
(`P8.1-cleanup/logs/budget-investigation.txt`):

| Artifact | Before (P8.1) | After (cleanup) | Gate |
|---|---:|---:|---|
| `cmake-build-release/TCCCompiler` (stripped) | 4,001,592 | 4,001,592 | ≤5 MB hard PASS; 1,592 B over a decimal 4 MB goal |
| Hello TCC (`release_fast`) | 4,650,012 | 4,660,028 (+10,016) | **FAIL** ≤4.0 MB |
| Hello TCC stripped copy | 4,651,656 | 4,661,648 | strip is *larger*; no win |
| Hello LLVM (`release_fast`, stripped) | 2,958,592 | unchanged | target 2.5 miss; hard 3.5 PASS |
| Example TCC Settings/Dashboard/Chat/Media | 4,944,812 / 5,048,444 / 4,966,188 / 4,953,820 | 4,958,588 / 5,063,468 / 4,976,188 / 4,979,116 | **FAIL** TCC binary gate |
| Example LLVM (stale clone, stripped) | 3,142,992 / 3,196,240 / 3,147,128 / 3,147,136 | unchanged | hard 3.5 PASS |

The +10–25 KB TCC growth is the real capture-confinement/discovery code compiled
into `ui_debug` (pulled in by `ui_native`/`ui_host`), not test data. No size gate
was changed. A diagnostic with the generated C + system compiler + section GC
reaches 753,432 B for hello, proving that dead/unoptimized code is the bulk of
the TCC binary; the shipped TinyCC linker has no `--gc-sections` and
`TCCCompiler` does not embed Clang, so this is not an in-scope cheap win. See
`P8.1-cleanup/logs/budget-investigation.txt`.

The four committed `lang/examples/*/bench.json` files still claim TCC release
binaries of 3,784,060–3,883,116 B and LLVM 2,927,248–2,989,064 B. Current TCC
measurements are ~4.96–5.06 MB (+27–30 %) and current LLVM stripped measurements
are ~3.14–3.20 MB (+7–8 %). The benchmark metadata has not been regenerated since
P8.2a. This is a **benchmark reproduction failure**, not a cosmetic diff.

---

## 8. Fresh-clone `ui-examples`

- Cloned the private repo to `/tmp/ui-examples`; HEAD
  `54f38e6a222df00d28f776eeb3bab03f9b182e1e`, pushed 2026-12-03.
- Built a fresh Chemical source archive at `/tmp/chem-fresh` from HEAD and placed
  the clone's `lang/examples` there.
- All four apps built and ran headless on **both** backends with the current
  compiler: TCC and LLVM, rc 0. Sizes in §7.
- **But the repo is stale.** It predates P8.2a: no `assets/manifest.json`, no
  `ui_assets` import, no `THIRD_PARTY.md`, no `setup-examples.sh`, no CI, and
  its `bench.json` sizes predate the current binaries. A fresh clone therefore
  **cannot** be claimed as reproducing the current P8.2a examples.
- The repo was **not** made public and no push/update was performed.

Minimum fix: update `ui-examples` from the current `lang/examples` (with
manifests, README/setup, THIRD_PARTY, current bench/screenshots), re-clone and
re-run all four on TCC+LLVM, regenerate bench JSON on this host, then let the
parent publish.

---

## 9. Benchmark reproduction

Per-app bench runners were built from the current tree (`release_fast`, LLVM)
and run on this host. Current run vs committed `bench.json`:

| App | Current frame p50/p99 (µs) | Committed `bench.json` p50/p99 | Current vs committed |
|---|---|---|---|
| Settings | 115,467 / 118,923 | 48,895 / 63,790 | 2.36× / 1.86× slower |
| Dashboard overview | 147,088 / 154,381 | 85,801 / 89,190 | 1.71× / 1.73× slower |
| Dashboard table | 95,064 / 97,638 | 55,478 / 56,402 | 1.71× / 1.73× slower |
| Chat | 87,987 / 115,041 | 45,937 / 60,370 | 1.91× / 1.91× slower |
| Media | 127,315 / 129,671 | 72,265 / 76,166 | 1.76× / 1.70× slower |

Event paths reproduce: dashboard 100k scroll p99 0 µs, chart 10k p99 717 µs,
combined p99 801 µs, chat scroll/keystroke 0 µs, Media visualizer p99 5 µs,
Media image cache exactly 6 entries / 294,912 B / 50 hits / 6 misses. The
committed JSON is a point-in-time measurement on a less-loaded run; the audit
does **not** call the wall-clock values reproduced.

The canonical counter gate is green, but wall-clock/binary reproduction is not:
the committed `bench.json` values are stale relative to current TCC/LLVM
binaries, and the full-frame targets are missed as described in §3. The
committed TCC `headless_startup_ms` values (320–460 ms) are above the TCC
250 ms gate; startup/RSS were not re-measured in this audit (only the app frame
runners were re-run), so that row is quoted from the committed JSON.

---

## 10. Comparison report

**Blocked. No numbers invented.** P6.7 is `todo`; the comparison suite
(`bench/ui-compare/`, `lang/tests/ui_compare`) does not exist. Dependency probe:

- `qmake`, `qmake6`, `flutter`: **missing**.
- `pkg-config gtk+-3.0` / `gtk4` / `Qt5Widgets` / `Qt6Widgets` / `egl` /
  `glfw3` / `wayland-client`: **missing** (GTK3 runtime is linked directly;
  no dev pkg-config/headers). `vulkan.h` and `wayland-client.h` are absent.
- `cargo`/`rustc` exist, but no egui/iced comparison project/crates are in the
  tree.

Evidence: `logs/comparison-deps.log`. A comparison report requires P6.7 and a
documented same-machine harness; it cannot be produced from this tree.

---

## 11. Deferred / known open (explicit, not omitted)

| Item | State |
|---|---|
| P8.2b updates feed, crash reporter, diagnostics bundle | **deferred** (not implemented; v1 claim removed) |
| Native Wayland host / `wayland-client` | blocked (no headers/pkg-config; GTK3/Wayland fallback) |
| Vulkan/GPU renderer (P3.11/P3.15) | deferred (P3.10 probe only; CPU fallback) |
| Windows/macOS hosts | blocked (no SDKs/runners) |
| System ibus/fcitx IME | not exercised (live GTK path tested only) |
| P3.6a shared-tree multiwindow | **review** (primary-only a11y/IME/damage) |
| P5.1 highlight/transport, P5.5 inspector, P5.7 state/watch | open |
| P5.4b relay/restore/window targeting | review (typed Unsupported) |
| P6.3 24 h fuzz, P6.5 cross-platform CI, P6.7 comparison | open |
| P7.4b selection/resize/200 % runtime, P7.5 full perf hardening, P7.6 safety long-run | open |
| P7.9 publish (public) | not done; parent decision |

---

## 12. Minimum fixes to make P8.1 pass

1. ~~**Fix the Media a11y harness regression**~~ — **DONE** (`ui-a11y.sh`
   exports `CHEMICAL_UI_ASSETS_DEV=1`; all four pass TCC+LLVM). Keep the manual
   checklist explicitly unperformed until a human does it.
2. **Bring TCC binaries under budget** or amend the TCC binary gate with parent
   approval: hello 4.66 MB and examples 4.96–5.06 MB vs 4.0 MB. `TCCCompiler`
   itself is fine (4.00 MB ≤5 MB). Cleanup made no budget amendment.
3. **Resolve the 12 MB/PSS and full-frame budgets**: either implement a lighter
   host/damage-only full-frame path and re-measure, or formally amend the
   budgets in `BENCHMARKS.md` with parent approval. Do not silently lower them.
4. **Refresh `ui-examples`** to the current P8.2a tree, add
   `THIRD_PARTY.md`/`setup-examples.sh`/CI, regenerate `bench.json` and
   screenshots, then re-clone and verify all four on TCC+LLVM. This was **not**
   done here (do not publish from a stale repo).
5. ~~**Fix checkout portability**~~ — **DONE**: golden paths derive from
   `CHEMICAL_UI_REPO_ROOT`/cwd; `ui-test.sh` exports the resolved root; verified
   from a copied checkout and from `/tmp`.
6. ~~**Security/doc**~~ — **DONE**: real `realpath` + `lstat` component
   confinement, `O_NOFOLLOW`/0600 capture files, `O_EXCL|O_NOFOLLOW` `/tmp`
   discovery, real socket probe, `PROTOCOL.md` corrected to implemented limits.
7. ~~**License**~~ — **DONE in this tree**: root + examples `THIRD_PARTY.md`,
   cover provenance/hashes, icon MIT/CC0 clarification. The private repo still
   needs the parent to carry these files forward before publishing.
8. **Unblock comparison**: implement P6.7 with a same-machine egui/iced/Qt/
   GTK/Flutter harness, or record it as an explicit release exclusion.
9. **P8.2b**: mark deferred in STATUS and remove any v1 "updates/crash" claim
   until implemented.

Only after 2–4 and the repo refresh are green can the parent consider publishing
`chemicallang/ui-examples`; this audit did not publish it.

---

## 13. Evidence index

All paths are under `lang/docs/ui/evidence/P8.1/logs/` unless noted.

| File | Contents |
|---|---|
| `BLOCKERS.md` | concise blocker list with minimum fixes |
| `full-tcc.log`, `full-llvm.log` | full `*` suite PASS lines |
| `goldens-check-tcc.log`, `goldens-check-llvm.log`, `goldens-corpus-tcc-norun.log`, `goldens-corpus-check-internal.log` | 271-scene corpus + 20 golden filters on both backends |
| `bench-release-both.log` | `ui-bench --all --both --mode release_fast --compare --json` |
| `bench-self-test.log` | bench gate self-test (17 checks) |
| `a11y-tcc.log` | as-shipped FAIL (Media) |
| `a11y-tcc-with-dev-assets.log` | automated PASS with the one-line env fix |
| `bundle-test.log` | 4/4 deb+tar install/run PASS |
| `docs-check.log` | docs/catalog/API/lint/verify PASS |
| `api-index.log`, `catalog-check.log`, `theme-check.log`, `design-check.log` | freeze/catalog/theme/design checks |
| `lint.log`, `lint-fixtures.log` | 0 findings, 39/39 whitelist, 18/18 fixtures |
| `debug-tcc.log`, `debug-llvm.log`, `debug-security-probe.log` | debug suite PASS (both backends) + targeted security probe |
| `bench-report.md`, `bench-report.json`, `golden-filters/`, `examples-bench-*-run.log`, `verify-packet.log`, `verify-self-test.log` | generated report, per-filter golden logs, per-app bench reproduction, packet verification |
| `hello-tcc-build.log`, `hello-llvm-build.log`, `release-tcc-build.log`, `sizes.txt` | binary sizes |
| `fresh-examples-summary.txt`, `ui_*-{tcc,llvm}-{build,run}.log` | stale private clone builds |
| `license-audit.log`, `deprecations.log`, `comparison-deps.log` | audits |
| `git-state.txt`, `host-info.txt` | HEAD, examples remote, host |
| `lang/tests/ui_bench/build/report/report.md`, `.../results/` | raw benchmark JSON/report |
| `../P8.1-cleanup/` | cleanup fixes B1/B5/B6/B7, real socket probe, copied-checkout run, budget investigation, before/after logs |

## 14. Self-review

- No test was deleted, weakened, skipped, or marked ignored. No golden was
  rewritten. No budget was changed. No commit/tag/push was made.
- P8.1's original full TCC/LLVM suites were genuinely run from the then-current
  tree. P8.1-cleanup re-ran the affected filters (a11y both backends, golden,
  debug/security, docs/API/lint/catalog/verify, bundles) and the **full LLVM
  `*` suite (PASS, rebuilt current tree)**. A clean full `*` TCC re-run was
  attempted three times but was externally `SIGKILL`ed at the GTK/menu section;
  individual TCC filters pass and the original full-suite TCC log remains green.
  This limitation is recorded, not hidden.
- The a11y failure is reported as shipped, with the exact one-line cause and a
  verified counter-run using the env opt-in; manual a11y is explicitly **not**
  claimed.
- The examples repo is explicitly recorded as stale at `54f38e6`; its successful
  builds are not presented as current reproduction. It was not updated or
  published by the cleanup.
- All size/budget/security numbers above are measured or quoted from a dated
  evidence report; no comparison numbers were invented. Cleanup binary growth
  (+10–25 KB on TCC) is recorded rather than rounded away.
