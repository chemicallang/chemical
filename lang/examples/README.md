# Chemical UI Examples

Four self-contained example applications built with the public Chemical UI
stack (`ui`, `ui_kit`, `ui_host`, `ui_fonts`, `ui_images`, and app-local
libraries). Each app has its own library, runnable `app/` module, optional
`bench/` runner, README, benchmark JSON and deterministic screenshots.

These are real applications, not component galleries. All data is local and
deterministic. No app makes a network request; the Media Library transport and
the Chat composer are simulated UI behavior. The Media Library does not play
audio. The examples contain no code editor and no color emoji.

## Apps

| app | what it demonstrates | evidence |
|---|---|---|
| [Settings](ui_settings/README.md) | Forms, validation, appearance controls, notification switches, sessions, 2FA, confirmation dialog, search, command palette, responsive themes | `ui_settings/screenshots/` |
| [Analytics Dashboard](ui_dashboard/README.md) | KPI cards, P4.12 line/area/bar charts, 100k virtualized release table, sort/filter/search, pinned/selected rows, range filters | `ui_dashboard/screenshots/` |
| [Chat](ui_chat/README.md) | Workspace/channel/DM sidebar, 10k message timeline, composer/IME text path, threads split pane, reactions/context menu, palette, toasts | `ui_chat/screenshots/` |
| [Media Library](ui_media/README.md) | Album grid with committed PNG covers, 10k virtualized playlist, simulated transport, seek/volume, context/reorder, CPU Canvas visualizer | `ui_media/screenshots/` |

## Build and run

From the repository root, build the TCC/native path:

```bash
cmake-build-debug/TCCCompiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_tcc --mode release_fast --no-cache
/tmp/ui_settings_tcc

cmake-build-debug/TCCCompiler lang/examples/ui_dashboard/app/chemical.mod \
    -o /tmp/ui_dashboard_tcc --mode release_fast --no-cache
/tmp/ui_dashboard_tcc

cmake-build-debug/TCCCompiler lang/examples/ui_chat/app/chemical.mod \
    -o /tmp/ui_chat_tcc --mode release_fast --no-cache
/tmp/ui_chat_tcc

cmake-build-debug/TCCCompiler lang/examples/ui_media/app/chemical.mod \
    -o /tmp/ui_media_tcc --mode release_fast --no-cache
CHEMICAL_UI_ASSETS_DEV=1 /tmp/ui_media_tcc
```

The Media example resolves its covers through `ui_assets`; set
`CHEMICAL_UI_ASSETS_DEV=1` when running a development binary from the repository
root, or `CHEMICAL_UI_ASSETS=<path>/lang/examples/ui_media/assets` from anywhere.
Packaged launchers set the asset root automatically.

LLVM path:

```bash
cmake-build-debug/Compiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_llvm --mode release_fast --no-cache
/tmp/ui_settings_llvm

cmake-build-debug/Compiler lang/examples/ui_dashboard/app/chemical.mod \
    -o /tmp/ui_dashboard_llvm --mode release_fast --no-cache
/tmp/ui_dashboard_llvm

cmake-build-debug/Compiler lang/examples/ui_chat/app/chemical.mod \
    -o /tmp/ui_chat_llvm --mode release_fast --no-cache
/tmp/ui_chat_llvm

cmake-build-debug/Compiler lang/examples/ui_media/app/chemical.mod \
    -o /tmp/ui_media_llvm --mode release_fast --no-cache
CHEMICAL_UI_ASSETS_DEV=1 /tmp/ui_media_llvm
```

Headless smoke run:

```bash
/tmp/ui_settings_llvm --ui-headless
/tmp/ui_dashboard_llvm --ui-headless
/tmp/ui_chat_llvm --ui-headless
CHEMICAL_UI_ASSETS=/path/to/chemical/lang/examples/ui_media/assets /tmp/ui_media_llvm --ui-headless
```

Run the optional benchmark app for an example, for example:

```bash
cmake-build-debug/Compiler lang/examples/ui_media/bench/chemical.mod \
    -o /tmp/ui_media_bench --mode release_fast --no-cache
/tmp/ui_media_bench
```

The benchmark runners use the sibling `app` library via `import "../"`; they do
not need the old `lang/compiled/ui_*` trees.

## Benchmark summary

LLVM `release_fast`, Linux x86-64 machine in the per-app `bench.json` files:

| app | binary | startup | RSS | frame / key perf |
|---|---:|---:|---:|---|
| Settings | 2,927,248 B | 70 ms | 40,048 KB | full headless frame p50 48,895 µs / p99 63,790 µs |
| Dashboard | 2,989,064 B | 80 ms | 41,004 KB | 100k table p99 56,402 µs; scroll update p99 5 µs; chart 10k p99 520 µs |
| Chat | 2,936,064 B | 60 ms | 40,464 KB | full frame p99 60,370 µs; scroll/keystroke update p99 <1 µs |
| Media Library | 2,933,744 B | 70 ms | 40,672 KB | full frame p99 76,166 µs; scroll update <1 µs; visualizer p99 10 µs |

Full-frame numbers are full headless rebuilds, not damage-only scroll claims.
See each app's `README.md` and benchmark notes for methodology and gaps.

## Requirements

- Linux with GTK3 for the native GTK smoke run; headless apps need no display.
- `cmake-build-debug/TCCCompiler` and/or `cmake-build-debug/Compiler` built from
  this repository.
- The test font fixture for headless screenshots/tests.
- No network access, audio device, or external media service is required.

## Screenshots

Every app's screenshots are committed in its `screenshots/` directory. They are
deterministic headless renders, not mock images.

| Settings | Dashboard |
|---|---|
| [![Settings](ui_settings/screenshots/profile_light.png)](ui_settings/screenshots/profile_light.png) | [![Dashboard](ui_dashboard/screenshots/overview_light.png)](ui_dashboard/screenshots/overview_light.png) |
| **Chat** | **Media Library** |
| [![Chat](ui_chat/screenshots/conversation_light.png)](ui_chat/screenshots/conversation_light.png) | [![Media Library](ui_media/screenshots/library_light.png)](ui_media/screenshots/library_light.png) |

The Compact/200 captures use a 2× raster where runtime text-scale reflow is not
available in the headless host. Hash and dimension evidence for all 44 PNGs is
in `lang/docs/ui/evidence/P7.8b/screenshot-hashes.txt`.

## Packaging (Linux)

Build relocatable bundles and run the acceptance test:

```bash
scripts/ui-bundle-linux.sh --all
scripts/ui-bundle-test.sh --all
```

Per app this produces `out/ui-bundles/chemical-ui-<app>_<version>_<arch>.deb`
and `chemical-ui-<app>-<version>-linux-<arch>.tar.gz`. The launcher sets
`CHEMICAL_UI_ASSETS`, the assets live under `usr/share/chemical-ui/<module>/assets`
with a hashed `manifest.json`, and the app can be launched from any CWD. No
AppImage is produced or claimed. See
[`lang/docs/ui/BUNDLES.md`](../docs/ui/BUNDLES.md).

## Licenses and attribution

The examples source and screenshots are MIT, with the exceptions listed in
[`THIRD_PARTY.md`](THIRD_PARTY.md): original CC0-1.0 Media cover art and UI icon
geometry, and OFL-1.1 for the pinned test font (which lives in the main test
tree). Media cover provenance and per-file hashes are in
[`ui_media/assets/covers/README.md`](ui_media/assets/covers/README.md).

## Publishing

Prepared for P7.9. Repo creation/push is intentionally not done in P7.8b.
