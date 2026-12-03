# P7.8b — Self-contained examples and packaging evidence

**Date:** 2026-12-03 · **Branch:** `feature/ui-v1` · **State:** done, uncommitted
**Parent action:** review and commit. No commit, tag, repo creation or push was
performed by the implementing agent. P7.9 was not started.

## Scope

P7.8b packages the four real applications as self-contained examples:

- `lang/examples/ui_settings`
- `lang/examples/ui_dashboard`
- `lang/examples/ui_chat`
- `lang/examples/ui_media`

Each directory now contains the app-local library, a runnable `app/` module, an
optional `bench/` runner, README, benchmark JSON, screenshots, and (for Media)
the committed cover assets. The duplicate `lang/compiled/ui_*` app and bench
trees were removed. Tests import the example libraries directly.

No audio, network, code editor, color emoji, raw chrome, panic, `unwrap` or
`unsafe` was added to app code.

## Final tree

```text
lang/examples/
  README.md
  ui_settings/
    chemical.mod                 # library package (name unchanged)
    src/settings.ch
    app/chemical.mod             # application; import "../"
    app/src/main.ch
    bench/chemical.mod           # benchmark application; import "../"
    bench/src/main.ch
    README.md  bench.json  screenshots/ (7 PNG)
  ui_dashboard/
    ... same layout ...
    screenshots/ (12 PNG)
  ui_chat/
    ... same layout ...
    screenshots/ (12 PNG)
  ui_media/
    ... same layout ...
    assets/covers/cover_0..5.png
    screenshots/ (13 PNG)
```

The complete file list is in `tree.txt`. Build directories are not tracked.

`app/chemical.mod` keeps the app library import relative:

```text
application ui_settings_app
source "src"
import std
import ui
import ui_kit
import ui_host
import ui_fonts
import "../"
```

`bench/chemical.mod` has the same `import "../"` shape. The trailing slash is
required by the module resolver; bare `".."` was treated as a remote import.

## Packaging changes

- Moved each `lang/compiled/ui_<app>/src/main.ch` to
  `lang/examples/ui_<app>/app/src/main.ch`.
- Created `app/chemical.mod` and `bench/chemical.mod` at the example roots.
- Moved README, `bench.json`, `screenshots/` and benchmark source into the
  corresponding example directory.
- Removed `lang/compiled/ui_{settings,dashboard,chat,media}` and their `_bench`
  trees.
- Updated test screenshot output paths from `lang/compiled/ui_*` to
  `lang/examples/ui_*`.
- Updated the Media test cover path to
  `lang/examples/ui_media/assets/covers/`.
- Updated `scripts/ui-lint.sh` to scan `lang/examples/ui_*` in addition to the
  existing UI library/test paths.
- Added `.gitignore` entries:
  - `lang/examples/*/build/`
  - `lang/examples/*/app/build/`
  - `lang/examples/*/bench/build/`
- Updated historical packet artifact paths from the old `lang/libs/ui_*` and
  `lang/compiled/ui_*` locations to the new `lang/examples/ui_*` locations.
- Added `lang/examples/README.md` with the four-app table, TCC/LLVM commands,
  headless smoke commands, benchmark summary, requirements and per-app links.

## Media progress-bar overflow fix

The now-playing progress line previously drew past the card edge. The public
`progress_bar` child used a fill relative to the outer content width. The app
now renders a local `seek_bar`:

- track width 292 px, matching the now-playing card content width;
- fill width is `292 * percent / 100` px, so the fill cannot exceed the track;
- background uses `ColorToken.SurfaceSunken`, fill uses `ColorToken.Primary`;
- semantics expose `Role.ProgressBar` and the current time string.

This is an app-level workaround, not a new public API. A general
percent-of-parent/overflow-clipping layout mechanism remains a P7.4 API gap.
All 13 Media screenshots were re-rendered. The cards at 1440, 640 and compact/200
now contain the full track and fill. Contact sheets of all 44 screenshots across
the four apps were reviewed; no other obvious overflow was found.

## Build and run results

Commands used (from the repository root):

```bash
cmake-build-debug/TCCCompiler lang/examples/ui_<app>/app/chemical.mod \
    -o /tmp/p78b_<app>_tcc_final --mode release_fast --no-cache
cmake-build-debug/Compiler lang/examples/ui_<app>/app/chemical.mod \
    -o /tmp/p78b_<app>_llvm_final --mode release_fast --no-cache
cmake-build-debug/Compiler lang/examples/ui_<app>/bench/chemical.mod \
    -o /tmp/p78b_<app>_bench_final --mode release_fast --no-cache
/tmp/p78b_<app>_tcc_final --ui-headless
/tmp/p78b_<app>_llvm_final --ui-headless
timeout 8s /tmp/p78b_<app>_llvm_final
```

| app | TCC build/run | LLVM build/run | headless TCC/LLVM | GTK | LLVM bytes | TCC bytes |
|---|---|---|---|---|---|---:|---:|
| Settings | 0 / 0 | 0 / 0 | 0 / 0 | timeout 124 | 2,927,248 | 3,784,060 |
| Dashboard | 0 / 0 | 0 / 0 | 0 / 0 | timeout 124 | 2,989,064 | 3,883,116 |
| Chat | 0 / 0 | 0 / 0 | 0 / 0 | timeout 124 | 2,936,064 | 3,805,404 |
| Media | 0 / 0 | 0 / 0 | 0 / 0 | timeout 124 | 2,933,744 | 3,793,004 |

`timeout 124` means GTK opened a window and was terminated by the 8-second test
timeout, which is the expected smoke result. Build logs are in
`<app>-tcc-build.log`, `<app>-llvm-build.log`, `<app>-bench-build.log`;
headless/GTK logs are alongside them.

## Benchmarks

Recorded in each app's `bench.json` (LLVM `release_fast`, Linux x86-64). The
numbers are full headless rebuild frames, not damage-only scroll frames.

| app | startup | RSS | full frame / key paths |
|---|---:|---:|---|
| Settings | 70 ms | 40,048 KB | frame p50 48,895 µs / p99 63,790 µs |
| Dashboard | 80 ms | 41,004 KB | overview p99 89,190 µs; table p99 56,402 µs; 100k scroll p99 5 µs; chart 10k p99 520 µs |
| Chat | 60 ms | 40,464 KB | frame p50 45,937 µs / p99 60,370 µs; 10k scroll/keystroke <1 µs |
| Media | 70 ms | 40,672 KB | frame p50 72,265 µs / p99 76,166 µs; 10k scroll <1 µs; visualizer p99 10 µs; image cache 6 entries / 294,912 B / 50 hits / 6 misses |

Method: five full frames per scene for frame percentiles; 31 iterations for
event/chart/visualizer paths. Full-frame numbers exceed 8 ms because there is no
damage-only full-frame path; the event paths are the claimed fast paths. No
budget was invented or changed. Final ad-hoc reruns on a loaded host varied
enough that the committed `bench.json` measurements, not those reruns, remain
the recorded benchmark source.

## Tests and checks

All commands were run from the repository root.

| check | result | log |
|---|---|---|
| Media TCC `scripts/ui-test.sh --tcc --filter media` | PASS | `media-tcc.log` |
| Media LLVM `--llvm --filter media` | PASS | `media-llvm.log` |
| Media LLVM ASAN/UBSAN `--llvm --filter media --sanitize=address,undefined` | PASS | `media-asan.log` |
| Settings tour | PASS | `settings-tour.log` |
| Dashboard tour | PASS | `dashboard-tour.log` |
| Chat tour | PASS | `chat-tour.log` |
| Media tour | PASS | `media-tour.log` |
| Full TCC `--tcc --filter '*'` | PASS | `full-tcc.log` |
| Full LLVM `--llvm --filter '*'` | PASS | `full-llvm.log` |
| Full LLVM ASAN/UBSAN | PASS | `full-asan.log` |
| Catalog check | PASS | `catalog-check.log` |
| UI lint / fixtures | PASS (0 findings) | `ui-lint.log`, `ui-lint-fixtures.log` |
| API index `--check` | PASS | `api-index.log` |
| Theme check | PASS | `theme-check.log` |
| Design check | PASS | `design-gen-check.log` |
| Packet verification | PASS (80 manifests) | `ui-verify.log` |

The full suites include the Settings, Dashboard, Chat and Media app tests.

Media audit: 0 errors across all scenes. Remaining findings are warning-only
`UI-A11Y-006` preferred-44px target warnings: 10/10/10/10/10 for library, dark,
high-contrast, 1024 and 640; 3 loading, 4 empty, 4 error. Dense controls/rows
still meet the enforced 24px minimum. Warnings are documented, not suppressed.

## Screenshots

44 deterministic headless screenshots:

| app | count | directory |
|---|---:|---|
| Settings | 7 | `lang/examples/ui_settings/screenshots/` |
| Dashboard | 12 | `lang/examples/ui_dashboard/screenshots/` |
| Chat | 12 | `lang/examples/ui_chat/screenshots/` |
| Media | 13 | `lang/examples/ui_media/screenshots/` |

`lang/examples/ui_media/screenshots/compact_200.png` is a 2× raster capture
(2048×1800); runtime 200% text reflow is still a P7.4 gap. Every file's FNV-1a,
SHA-256, dimensions and byte size are in `screenshot-hashes.txt`.

Representative Media hashes after the overflow fix:

| file | FNV-1a | SHA-256 (prefix) |
|---|---|---|
| `library_light.png` | `0x611191b8e657b8d9` | `2fe92344eee5747c` |
| `library_dark.png` | `0x190aa76d4ae36383` | `244eeb7117afd7b8` |
| `library_hc.png` | `0x6eee6e18b1460a99` | `5c6dbd7db759ea4e` |
| `compact_200.png` | `0x9a1e501575a6b827` | `62d1af22b92b542f` |

The Media image cache log reports 6 entries, 294,912 bytes, 50 hits, 6 misses and
50 dedup hits.

## Remaining for P7.9

P7.9 was explicitly not started. Remaining work:

1. Create `github.com/chemicallang/ui-examples` (private first; public at P8.1).
2. Publish the four apps in the target repo layout (`settings/`, `dashboard/`,
   `chat/`, `media/` or keep the `ui_*` library names with an app wrapper).
3. Add repo-level `LICENSE` (MIT), `BENCHMARKS.md`, machine specs and raw
   benchmark links.
4. Add per-app `bench.sh`/`bench/results.json` wrappers and the root quick-start
   for both TCC and LLVM.
5. Verify checkout-from-repo builds, then push. No push was performed here.

Known open gaps remain tracked for P7.4/P7.5: no damage-only full-frame scroll
path, runtime 200% text reflow, the general percent-of-parent layout workaround
used by the Media seek bar, 44px target warnings, and native GTK automation.
