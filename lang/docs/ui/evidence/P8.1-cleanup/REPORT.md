# P8.1-cleanup — machine-actionable blocker fixes

**State:** `review` (fixes applied; P8.1 remains `blocked` on budgets /
comparison / examples-repo refresh)
**Date:** 2026-12-09
**Branch / HEAD:** `main` · **Commit:** `5db9f5e80` · tag `ui-P8.1b`
**Host:** AMD Ryzen 5 7430U, 12 threads, 14 GB RAM, Linux x86_64,
`DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0`, AT-SPI available.
**Scope:** fix B1, B5, B6, B7; investigate B2/B3 cheap wins without lowering
budgets; do not touch/publish `chemicallang/ui-examples`.
**Manifest:** `lang/docs/ui/packets/P8.1-cleanup.json` (packet id `P8.1b`;
the schema packet-id regex does not allow hyphens, so verify with
`ui-verify.sh --self-test`).

No commit, tag, merge, or push was made. The parent reviews this tree.

---

## 0. Verdict

| Blocker | Result |
|---|---|
| B1 Media a11y env | **FIXED** — `ui-a11y.sh --tcc` and `--llvm` PASS all four apps |
| B5 license/attribution | **FIXED** — root + examples `THIRD_PARTY.md`, cover provenance, icon MIT/CC0 |
| B6 debug confinement | **FIXED** — real `lstat`+`realpath` confinement, `O_NOFOLLOW`/0600 files, `O_EXCL|O_NOFOLLOW` `/tmp` discovery; docs corrected |
| B7 checkout portability | **FIXED** — `CHEMICAL_UI_REPO_ROOT`/cwd resolution; copied-checkout + different-cwd verified |
| B2 TCC binary budgets | **STILL BLOCKED** — hello 4,660,028 B; apps 4,958,588–5,063,468 B; no cheap win (no gate change) |
| B3 PSS / full-frame | **STILL BLOCKED** — unchanged; requires P7.5 or a parent amendment |
| B4 stale `ui-examples` | **STILL BLOCKED** — parent must refresh/publish; not done here |
| B8 comparison / P8.2b | **STILL BLOCKED / DEFERRED** |

---

## 1. B1 — Media a11y asset env

**Before:** as-shipped `scripts/ui-a11y.sh --tcc` failed Media with 14 nodes and
no entry/now-playing/Play/track.

**Change:** `scripts/ui-a11y.sh` now exports `CHEMICAL_UI_ASSETS_DEV=1` for the
repository-built examples (same opt-in `scripts/ui-test.sh` already used).
Packaged apps still resolve `CHEMICAL_UI_ASSETS` via the launcher.

**After (real AT-SPI, both backends):**

```text
a11y-examples PASS app=settings nodes=51 buttons=7 entries=5 action=Appearance
a11y-examples PASS app=dashboard nodes=58 buttons=10 entries=1 action=Refresh
a11y-examples PASS app=chat nodes=62 buttons=7 entries=2 action=Channel
a11y-examples PASS app=media nodes=52 buttons=19 entries=1 action=Play
a11y PASS ... A11Y_MIRROR mirrored=7 total=7 active=1
ui semantics PASS
ui-a11y: PASS (automated portions)
```

Manual Orca/keyboard-only/runtime-200 % remain **not performed** and are not
claimed. Logs: `logs/a11y-tcc.log`, `logs/a11y-llvm.log`.

---

## 2. B5 — License / attribution

Inspected actual material:

- Root source: MIT (`LICENSE`).
- Pinned test font `LiberationSans-Regular.ttf`: OFL-1.1 with
  `LiberationSans-OFL.txt`, version/SHA-256/source in `fonts.json`.
- UI icons: original 24×24 path data, CC0-1.0, surrounding source MIT.
- Media covers: six 128×128 RGB PNGs with only `IHDR/IDAT/IEND`, a vertical
  gradient + radial orb, no text/EXIF/third-party imagery.

Changes:

- Added root `THIRD_PARTY.md` (font, icons, covers, generated screenshots,
  non-redistributed toolkits).
- Added `lang/examples/THIRD_PARTY.md`.
- Added `lang/examples/ui_media/assets/covers/README.md` with per-file SHA-256
  and CC0 provenance.
- Corrected `lang/libs/ui_icons/LICENSES.md`: surrounding source is **MIT**
  (was ISC), paths remain CC0-1.0.

Evidence: `logs/license-audit.log` (includes `sha256sum` of all six covers and
PNG chunk inspection). No asset bytes or manifest hashes changed.

---

## 3. B6 — Debug capture/discovery confinement

**Before:** capture-root confinement was lexical (a symlink inside the root
escaped); `PROTOCOL.md` claimed O_NOFOLLOW/0700/atomic create, 4 MiB requests,
100 req/s, 64 concurrent; `/tmp` discovery chmod-0600 after create.

**Implementation (`lang/libs/ui_debug/src/debug.ch`):**

- Capture root must be absolute; the requested subdirectory is lexically
  contained (no `..`).
- Every existing component between root and candidate is checked with `lstat`;
  a symlink or non-directory intermediate is rejected (`PermissionDenied`).
- After `mkdir`, the directory is re-resolved with `realpath()` and must stay
  under the `realpath()` root. The `frames` subdirectory gets the same check.
- Capture files (`manifest.json`, `inputs.jsonl`, `frames/*.png`) are created
  with `open(O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW, 0600)` on Linux, and an
  existing symlink/non-regular destination is refused before open.
- Discovery is created atomically with 0600 (`open(O_CREAT,0600)` + `fchmod`,
  no chmod-after window). `/tmp` fallback uses `O_EXCL|O_NOFOLLOW`; a stale
  regular file is removed and retried once, a symlink/non-regular path is never
  followed or replaced.

**Real socket probe (passes TCC, LLVM, and `XDG_RUNTIME_DIR=` `/tmp`):**

```text
symlink_dir_start       -> PermissionDenied, no outside write
absolute_outside_start  -> PermissionDenied
normal capture          -> manifest written under the root
manifest symlink        -> manifest:false, outside file absent
frames symlink          -> PermissionDenied, outside absent
discovery               -> mode 0600, token 32 hex chars, removed on shutdown
```

Logs: `logs/debug-security-probe-tcc.log`,
`logs/debug-security-probe-llvm.log`,
`logs/debug-security-probe-tmp-fallback.log`.

`lang/docs/ui/PROTOCOL.md` now states the implemented limits (1 MiB line, one
client, no rate limit/concurrency, no 4 MiB truncation/cursor) and the real
confinement (lstat components + realpath re-check + O_NOFOLLOW + 0600).

**Debug suite note:** the standard `ui-test.sh --filter debug` probe is
**host-flaky on both backends** here (capture/replay frame timing, overlay hash,
and event delivery). The unmodified `HEAD` baseline also flakes: baseline TCC
passed 1/3 and baseline LLVM 1/3 in sequential runs, so this is pre-existing
host/frame-publication flakiness, not the confinement change. Baseline logs are
included (`logs/debug-baseline-head-{tcc,llvm}-run*.log`). The real-socket
security probe passes consistently on TCC, LLVM and the `/tmp` fallback because
it exercises the capture path directly.

---

## 4. B7 — Checkout portability

**Before:** five absolute `/home/wakaztahir/work/Chemical/chemical/...` paths in
`lang/tests/ui/src/main.ch`; the suite could not run from another checkout.

**Change:** added `repo_root()`/`repo_path()` in `main.ch` resolving
`CHEMICAL_UI_REPO_ROOT`, then cwd; `scripts/ui-test.sh` exports the resolved
`$ROOT`. Golden fixture/update/fail/diff paths use these helpers.

**After:**

```text
scripts/ui-test.sh --tcc --filter golden
  -> ui golden PASS (original checkout)

(cd /tmp && CHEMICAL_UI_REPO_ROOT=<repo> ui_tests_tcc.exe --filter golden)
  -> ui golden PASS

/tmp/p81-cleanup-checkout (git ls-files copy of the working tree)
  scripts/ui-test.sh --tcc --filter golden
  -> ui golden PASS
```

A run from `/tmp` without `CHEMICAL_UI_REPO_ROOT` fails `fixture_load` as
expected (cwd fallback points at the wrong root); the script always exports the
resolved root. Logs: `logs/golden-*.log`.

---

## 5. B2/B3 — Budget investigation (no gate lowered)

Exact measurements and reasoning: `logs/budget-investigation.txt`.

- **B2 still fails.** Hello TCC is 4,660,028 B (before 4,650,012; +10 KB is the
  new security code linked through `ui_native`). Current example TCC binaries:
  settings 4,958,588; dashboard 5,063,468; chat 4,976,188; media 4,979,116
  (all over the 4.0 MB gate). `TCCCompiler` is unchanged at 4,001,592 B
  (passes the 5 MB hard ceiling).
- **No cheap TCC win:** stripping is *larger*; TinyCC has no section GC and
  `TCCCompiler` does not embed Clang. A diagnostic system-cc build of the
  generated C is 2,142,184 B (`-O2`) and 753,432 B with
  `-ffunction-sections -fdata-sections -Wl,--gc-sections`, proving dead code is
  the bulk — but that is not the shipped TCC path.
- **B3 unchanged:** no host/damage/font-cache change. PSS ~75 MB vs 12/24 MB and
  LLVM full-frame misses still stand; requires P7.5 or a parent amendment.
- **No budget or gate was edited.**

---

## 6. Verification run

| Check | Result | Log |
|---|---|---|
| `ui-a11y.sh --tcc` (four apps + fixture + semantics) | PASS | `logs/a11y-tcc.log` |
| `ui-a11y.sh --llvm` (four apps + fixture + semantics) | PASS | `logs/a11y-llvm.log` |
| `ui-test.sh --tcc --filter debug` | host-flaky (baseline also flaky; one clean pass recorded) | `logs/debug-tcc.log`, `logs/debug-tcc-flake.log`, `logs/debug-baseline-head-tcc-run*.log` |
| Security probe TCC / LLVM / `/tmp` fallback | PASS | `logs/debug-security-probe-*.log` |
| `ui-test.sh --llvm --filter debug` | host-flaky (baseline also flaky) | `logs/debug-llvm.log`, `logs/debug-baseline-head-llvm-*` |
| `ui-test.sh --tcc --filter golden` | PASS | `logs/golden-tcc.log` |
| golden from copied checkout | PASS | `logs/golden-copied-checkout.log` |
| golden from `/tmp` + env | PASS | `logs/golden-from-different-cwd-env.log` |
| `ui-docs-check.sh --full` (docs/catalog/API/lint/verify) | PASS | `logs/docs-check.log` |
| `ui-bundle-test.sh --all` (4 apps) | PASS | `logs/bundle-test.log` |
| `ui-test.sh --tcc --filter '*'` re-run | **not completed**: recurrent external SIGKILL at the GTK/menu section (~1m); individual filters pass and P8.1's full-suite TCC log remains green | `logs/full-tcc-sigkill*.log` |
| `ui-test.sh --llvm --filter '*'` re-run | **PASS** (rebuilt current tree, 8m24s) | `logs/full-llvm.log` |

The full-suite SIGKILL is external to the test (RSS peaked ~274 MB; no cgroup
`oom_kill` event), and the same binary passes the individual component filters.
It is recorded rather than hidden; P8.1 remains `blocked`.

---

## 7. Remaining blockers (not fixed here)

- **B2 TCC binary budgets** — hello/examples over 4.0 MB; needs a TCC linker
  with section GC or a parent-approved gate amendment.
- **B3 PSS/full-frame** — ~75 MB PSS and LLVM full-frame misses; needs P7.5 or
  an approved amendment.
- **B4 stale `ui-examples`** — not updated/published; parent must carry the new
  `THIRD_PARTY.md`/cover provenance and refresh the repo.
- **B8 comparison (P6.7) / P8.2b updates-crash** — still blocked/deferred.
- Manual a11y (Orca, keyboard-only, runtime 200 %) still not performed.
- LLVM debug-probe host flakiness (pre-existing; baseline reproduced).
