# Chemical UI — Windows build and handoff

**Snapshot:** `feature/ui-v1` workstream, updated **2026-12-24**.
**Authoritative status:** [`STATUS.md`](STATUS.md) (updated by the coordinator
after each packet). This file is the Windows build-path and platform-gap guide,
not a status ledger.

## Current state

- Linux implementation and gates remain the reference: Stages 0–2, Stage 4
  components, Stage 5/6 debug/a11y/golden/bench tooling and the four example apps
  are tracked in `STATUS.md`; Linux CI jobs in `.github/workflows/ui.yml` are
  hard gates (see [`CI.md`](CI.md)).
- The Windows slice is **merged to `main`** and verified on a real Windows 11
  x64 host (MSVC 14.44, rebuilt LLVM `Compiler.exe`, Python 3.12, NVIDIA RTX
  A2000 + Intel UHD, Vulkan loader 1.4.341):
  - Win32 native UI host (`d7209fc9b`): real Win32 window/DIB/GDI present on
    the shared UI pipeline, pointer/key/Unicode text input, close/DPI/timers.
  - P3.3 follow-up (`9211f2a32`): real multi-window host, Imm32 IME bridge
    (composition/commit/cancel + candidate positioning), native popup menus,
    file dialogs and modal message dialogs.
  - Windows text/fonts (`cb229aa0c`, `6cac64afb`): pure-Chemical DirectWrite
    shaper/COM, Windows font registry/directory discovery, ABI layout guard,
    AnalyzeBidi + UAX #9 L2 maps, script/fallback hardening. Windows DirectWrite
    is done; macOS CoreText remains blocked.
  - Windows Vulkan (`7fd5baaff`, `9d9a463bc`): `vulkan-1.dll` `LoadLibrary`
    loader, `VK_KHR_win32_surface` real Win32 window present/readback/resize,
    hidden Win32 surface fallback (no `VK_EXT_headless_surface` on this host),
    resize/device-loss supervision, multi-page/multi-source batches and
    nine-slice decomposition.
  - Release/platform slice (`066a82d2e`): pure-Chemical RFC 8032 Ed25519
    verifier, Windows pid/exe + crash handler with minidump fallback, Windows
    `ui_assets` paths, relocatable `.cmd`/ZIP bundle packager.
  - Shared UI test suite compatibility (`552f6fbd2`) and dlopen stub cleanup /
    panic whitelist refresh (`8e3fd30c6`).
  - Tooling/CI (`ff6af6506`, `0049d270a`): cross-platform Python
    `ui_lint.py`/`ui_api_index.py`/`ui_chemical_only.py` ports, and
    `scripts/windows-env.ps1`, `setup.ps1`, `build.ps1`, `ui-test.ps1`,
    `ui-ci-windows.ps1` plus the `.github/workflows/ui.yml` `windows-native`
    job.
  - Windows runtime debug server/inspector (`c9b546ad4`): `ui_debug::start()`
    runs the real TCP JSON-RPC server on Win32 (`%LOCALAPPDATA%`
    `chemical-ui-<pid>.json` discovery with `%TEMP%` fallback, exclusive
    `CREATE_NEW` + reparse safety, `SO_EXCLUSIVEADDRUSE` bind, capture
    confinement with real-path checks), full `win32_debug.ch` host bridge, and
    live inspector F12/Escape/pick wiring. Real Win32 probe PASS 218 checks +
    fallback (`evidence/P5-win32/`).
- There is still **no full GPU display-list UI renderer**: `ui_gpu` has partial
  Vulkan primitives and the single-pass scene compositor,
  `renderer_implemented=false`, and functional GPU UI render CI remains
  `not-applicable`. Do not claim GPU parity or acceleration.
- The base tree's `TCCCompiler.exe` builds, but TCC-native example apps on
  Windows still fail at startup in `ui_gpu::resolve`/`vkCreateInstance`
  (`RUNTIME ERROR: caught exception e06d7363`, reproduced in reduced C under
  TCC), and direct TCC app/hello linking still reports `unresolved reference to
  main`. Use the LLVM `Compiler.exe` for Windows UI binaries until those are
  fixed.
- `windows-native` is structured and validated locally/structurally, but the
  GitHub Actions job **has not been run on GitHub yet**. At the time of this
  update the aggregate local `scripts/ui-ci-windows.ps1 -Compiler llvm` gate was
  still running; component checks and modules listed below passed individually.

## Windows prerequisites

- Windows 10/11 x64.
- Visual Studio 2022 (or Build Tools) with **Desktop development with C++**
  (MSVC x64, Windows SDK). `scripts/build.ps1` finds it through `vswhere`, known
  2022 install roots, or `CHEMICAL_VS_PATH=<VS install root>` and loads
  `VC\Auxiliary\Build\vcvars64.bat` into the process.
- CMake and Ninja on `PATH`, Git for Windows (Git Bash is used for the existing
  `scripts/libtcc.sh` / `scripts/llvm.sh` download helpers), and Python 3 for the
  static UI checks. Use `python` (`python3` may be the broken Windows Store
  alias).
- Network access to `github.com/chemicallang` for the first bootstrap
  (`lib/tcc` and `out/host`).

## Windows build (from any working directory)

```powershell
# From the repository root (or pass the full script path from elsewhere):
./scripts/setup.ps1 -WithLlvm   # submodules + lib/tcc + prebuilt LLVM in out/host
./scripts/build.ps1             # locate VS, configure if needed, build + validate both compilers
```

`setup.ps1` options: `-WithLlvm` (also download prebuilt LLVM/Clang/LLD into
`out/host`), `-Force` (re-download even when present), `-SkipSubmodules`.
It is idempotent: existing `lib/tcc/libtcc.lib`+`libtcc.dll` and
`out/host/bin/llvm-config.exe` are skipped unless `-Force` is passed.

`build.ps1` options: `-Target Both|Compiler|TCCCompiler` (default `Both`),
`-BuildDir cmake-build-debug` (relative to repo root or absolute),
`-Configuration Debug|Release|RelWithDebInfo`, `-Generator Ninja`,
`-Jobs N` (default `0` = `cmake --parallel` default), `-Configure` (force CMake
configure even if `CMakeCache.txt` exists), `-NoLlvm` (TCCCompiler only,
`BUILD_COMPILER=OFF`), `-SkipBuild` (locate VS/CMake, print plan and prerequisite
status without compiling). A fresh configure runs automatically when
`CMakeCache.txt` is absent; an existing cache keeps its generator. Both
`Compiler.exe` and `TCCCompiler.exe` are checked for existence and
`--version` is executed.

The equivalent manual commands are:

```bat
call "<VS>\VC\Auxiliary\Build\vcvars64.bat"
cmake -S . -B cmake-build-debug -G Ninja -DCMAKE_BUILD_TYPE=Debug ^
      -DBUILD_COMPILER=ON -DCMAKE_PREFIX_PATH=<repo>\out\host
cmake --build cmake-build-debug --target Compiler --parallel 4
cmake --build cmake-build-debug --target TCCCompiler --parallel 4
```

`out\host\bin` must be on `PATH` during configure so `find_program` locates
`llvm-config.exe`; `build.ps1` prepends it automatically.

## Windows UI test commands

All UI test scripts write executables, scratch builds and logs under the ignored
`lang/tests/ui/build/windows/` directory.

```powershell
./scripts/ui-test.ps1 -ListFilters
./scripts/ui-test.ps1 -Compiler llvm -Filter contract
./scripts/ui-test.ps1 -Filter lint                  # cross-platform Python lint + fixtures + JSON
./scripts/ui-test.ps1 -Compiler llvm                 # default suite: scaffold headless uitest semantics audit windows
./scripts/ui-test.ps1 -Compiler llvm -Filter host
./scripts/ui-test.ps1 -Compiler llvm -Filter shaper
./scripts/ui-test.ps1 -Compiler llvm -Filter gpu
./scripts/ui-test.ps1 -Compiler llvm -BuildOnly      # build the test exe only
./scripts/ui-test.ps1 -Compiler llvm -NoBuild -Filter headless
./scripts/ui-test.ps1 -Compiler llvm -Smoke -Example ui_settings   # compile + --ui-headless run
./scripts/ui-ci-windows.ps1 -Compiler llvm           # full Windows CI gate
./scripts/ui-p82b-windows.ps1 -Compiler cmake-build-debug\Compiler.exe   # 67-check release harness
./scripts/ui-bundle-windows.ps1 -App settings -Version 0.6.0 -Binary <ui_settings.exe> -NoBuild
# Windows debug probe (real TCP; not in the default ui-ci-windows module list):
cmake-build-debug\Compiler.exe lang\tests\ui_windows_debug\chemical.mod -o <app.exe> --mode debug_quick --no-cache
python lang\tests\ui_windows_debug\probe.py --exe <app.exe> --artifact-dir <artifacts-dir>
```

- `ui-test.ps1` supports `-Compiler llvm|tcc` (using
  `cmake-build-debug/Compiler.exe` or `TCCCompiler.exe`, or `-CompilerPath`),
  `-Filter`, `-BuildOnly`, `-NoBuild`, `-Output`, `-BuildDir`, `-Mode`,
  `-TimeoutSeconds`, `-Smoke`/`-Example`. It mirrors `scripts/ui-test.sh` for the
  main test suite: `--filter <tag>`, `--no-cache`, expected
  `ui <filter> PASS` markers, and bounded runs. `-Filter lint` runs
  `python scripts/ui_lint.py`, `--fixtures` and `--json` without needing a
  compiler build. `-Smoke` cannot be combined with `-Filter` (usage error,
  exit `2`).
- GTK/Linux-only filters (`gtk`, `a11y`, `a11y_text`, `system_ime`, `native`,
  `multiwindow`, `chat_native`, `media_native`, `*`) are reported as `BLOCKED`
  and exit `3` on Windows. Bash-runner probe modes (`cli`, `mcp`, `debug`,
  `watch`, `p82b`, `update`, `diagnostics`) are not ported and also report
  `BLOCKED` (exit `3`). Required default filters reject `BLOCKED`/`SKIPPED`
  output.
- Cross-platform Python ports used by Windows CI and the bash wrappers:
  `scripts/ui_lint.py` (same 15 rules, fixtures, `--json`, markers as
  `ui-lint.sh`), `scripts/ui_api_index.py` (`--check` byte-compares the
  committed API index baseline), `scripts/ui_chemical_only.py` (forbidden
  source extensions + `link c` scan across the 18 UI trees, `--self-test`).
  `scripts/ui-lint.sh`, `scripts/ui-api-index.sh` and
  `scripts/ui-chemical-only.sh` forward to these scripts with `python3`/`python`
  fallback. Use `python` on Windows (not the Store `python3` alias).
- `ui-ci-windows.ps1` runs the read-only Python static checks (`python`:
  catalog/theme/goldens/bench, lint + fixtures, API index, chemical-only +
  self-test), the LLVM contract check, the default headless/device-independent
  suite, and any present standalone Windows test modules:
  `lang/tests/ui_win32`, `lang/tests/ui_windows_text`,
  `lang/tests/ui_windows_gpu`. A missing module is printed explicitly as
  `NOT PRESENT` and never counted as a pass; a present module must compile, exit
  `0`, and not print `FAIL`/`BLOCKED`/`SKIPPED`. Logs under
  `lang/tests/ui/build/windows/logs/` are uploaded as a diagnostic artifact with
  `if-no-files-found: warn` (early setup/build failures may precede logs); the
  step exit codes are the gate. The standalone release module
  `lang/tests/ui_windows_release` is validated by `scripts/ui-p82b-windows.ps1`
  (harness 67/67 PASS) rather than the default module list. The Win32 debug
  probe `lang/tests/ui_windows_debug` is driven by `probe.py` against a built
  app and is likewise not in the default `ui-ci-windows.ps1` module list (it is
  validated manually, not gated by `windows-native`).

## Verified on this Windows host

Host: Windows 11 x64, MSVC 14.44, rebuilt LLVM `Compiler.exe`, Python 3.12,
NVIDIA RTX A2000 + Intel UHD, Vulkan loader 1.4.341 (`vulkan-1.dll`).

- Static gates: `python scripts/ui_lint.py` 0 findings (30 hits, 30
  whitelisted); `python scripts/ui_api_index.py --check` OK; `python
  scripts/ui_chemical_only.py` PASS and `--self-test` PASS; `bash
  scripts/ui-ci-check.sh --check`, `--self-test`, `--matrix`, `--json` PASS.
- `scripts/ui-test.ps1 -Compiler llvm` default suite (`scaffold`, `headless`,
  `uitest`, `semantics`, `audit`, `windows`) PASS; additional `-Filter host`,
  `-Filter shaper` and `-Filter gpu` PASS (real DirectWrite + real Win32 Vulkan
  WSI). `-Filter contract` passes on LLVM.
- Standalone modules (LLVM `Compiler.exe`, also exercised in worktrees and on
  main integration):
  - `lang/tests/ui_win32`: `headless`, `smoke-click`, `smoke-close`,
    `multiwindow`, `ime`, `shell` ALL PASS.
  - `lang/tests/ui_windows_text`: `UI WINDOWS TEXT PASS` (DirectWrite
    `layout_ok=1 bidi=1`; Latin/kerning/Arabic/Hebrew/Devanagari/CJK/tnum/wrap/
    fallback; font discovery registry/dirs with English names).
  - `lang/tests/ui_windows_gpu`: `win_gpu PASS` (real Win32 window
    present/readback/resize, multi-page/multi-source, nine-slice, injected
    device-loss/OOD mapping; NVIDIA RTX A2000 hardware path).
  - `lang/tests/ui_windows_release` via `scripts/ui-p82b-windows.ps1`: harness
    PASS 67/67 (pure-Chemical Ed25519 verify, update download/atomic rename,
    crash handler + minidump fallback, `ui_assets` Windows paths, relocatable
    bundle launcher).
  - `lang/tests/ui_windows_debug` via `probe.py`: `WINDOWS DEBUG PROBE PASS
    (218 checks)` and `WINDOWS DEBUG FALLBACK PASS` over real localhost TCP
    (discovery/auth, tree/find/inspect, audit primary+extra, screenshots/
    overlay/highlight, all input gestures + edit-model IME verbs,
    action.invoke, clock/animation/frame.step/wait.idle, theme/density/scale/
    state roundtrip, capture confinement + frames/manifest/inputs + extra
    capture, logs/events/error, window list/focus/close, live inspector
    F12/pick/Escape, clean shutdown + discovery removal). Existing
    `lang/tests/ui_win32` ALL PASS regression and static gates pass.
- Real apps: `ui_settings` compiles with LLVM `Compiler.exe`, launches a real
  Win32 window with timed exit `0` (`CHEMICAL_UI_QUIT_AFTER_MS`), and
  `--ui-headless` exits `0`; `ui_chat` launches and exits cleanly. The Windows
  bundler (`scripts/ui-bundle-windows.ps1`) produced a relocatable ZIP + `.cmd`
  launcher for the real `ui_settings` binary.

## Windows platform status / known limitations

- **Win32 host (P3.3, `d7209fc9b`, `9211f2a32`)**: real Win32 window, DIB/GDI
  full-frame present, shared UI pipeline, pointer/wheel/key/Unicode input,
  close/DPI/timers, multi-window registry with real extra top-level windows,
  Imm32 IME bridge, native popup menus, modal file/message dialogs.
  Honest gaps:
  - notifications are typed `Unsupported` (no Shell_NotifyIcon/toast);
  - accessibility (`a11y`/UIA/MSAA) is `false`;
  - `vsync` and `partial_present` are `false` (GDI full-frame BitBlt only);
  - clipboard uses the existing CF_TEXT API (ASCII/ANSI text; Unicode
    clipboard not verified); `clipboard_images`/`drop_files` are `false`;
  - IME tests inject composition/commit/cancel through the public bridge and
    exercise real `WM_IME_*` routing; live third-party IME candidate UI is not
    automated, and the multi-window IME test covers the primary window;
  - file-dialog validation/state and modal message-dialog actions are automated;
    live OS file-dialog interaction is manual;
  - `on_close` veto is ignored as on GTK.
- **Windows text/fonts (P2.5b Win32, `cb229aa0c`, `6cac64afb`)**: DirectWrite
  shaper, ABI layout guard, font discovery/registry and deterministic ordering
  verified; `caps.bidi` is true only when the DirectWrite probe and layout guard
  pass; POSIX/Linux shaping paths are unchanged. macOS CoreText remains blocked
  by the missing macOS SDK/runner.
- **Windows Vulkan (`7fd5baaff`, `9d9a463bc`)**: loader/Win32 surface/WSI and
  primitives work on hardware, but there is no full renderer or parity claim:
  GPU primitives for rounded rect/border/line/path/gradient/shadow are still
  missing, full CPU-GPU corpus parity and GPU benchmarks/CI are open, real
  hardware device loss is not simulated (injected OOD/device-lost mappings
  only), `renderer_implemented=false`, no software ICD was installed on this
  host, `VK_EXT_headless_surface` is absent (hidden Win32 surface fallback is
  used), and TCC-built binaries crash in `vkCreateInstance` (`e06d7363`).
- **Windows debug/inspector (P5 Win32, `c9b546ad4`, `evidence/P5-win32/`)**:
  real TCP JSON-RPC debug server, Win32 host debug bridge, capture/screenshot
  from DIB, input/IME edit-model dispatch, state snapshot/restore, window
  targeting and live inspector F12/Escape/pick are implemented and verified on
  real localhost TCP (`WINDOWS DEBUG PROBE PASS (218 checks)` + `WINDOWS DEBUG
  FALLBACK PASS`). Security notes: discovery uses `%LOCALAPPDATA%` with
  `%TEMP%`/`GetTempPathW` fallback, exclusive `CREATE_NEW`/reparse rejection,
  inherits per-user directory ACL (no POSIX `0600` mode bits); Windows bind uses
  `SO_EXCLUSIVEADDRUSE`; capture confinement rejects `..`/outside/directory
  junctions/regular-file destinations via real-path checks. Remaining gaps:
  - UIA accessibility remains `false`;
  - live physical Imm32 composition is not automated (edit-model IME verbs and
    bridge focus/blur are exercised);
  - MCP adapter and `ui_cli` Windows probes are not ported/tested (raw TCP +
    Python probe driven); `ui-test.ps1 -Filter debug` remains an unported bash
    probe mode (`BLOCKED`);
  - `capture.replay` was not exercised on Win32 (capture start/stop/manifest/
    frame hashes/inputs were verified; replay server logic is shared with GTK);
  - OS physical input injection recording is wired in host paths, but probe
    capture input records came from the real debug input dispatch path;
  - `events.event` window subscription path was not explicitly probed;
  - WebSocket/WASM relay, macOS and GPU debug parity are out of scope.
- **Windows release slice (`066a82d2e`)**: pure-Chemical Ed25519 verifier,
  Windows crash handling and `ui_assets` paths work; minidump exception stream
  is absent on this host due to a `dbghelp` failure and falls back to a real
  process/thread/module snapshot (documented); backtrace frames are raw, not
  symbolized; Linux OpenSSL verifier/Linux crash paths are unchanged. Bundling
  is a relocatable folder/ZIP + `.cmd`, not MSI/MSIX.
- **Shared tests/CI**: the shared `lang/tests/ui` suite compiles and runs on
  Windows for the default/headless/device-independent filters and real Win32
  Vulkan WSI paths; GTK-only tests and unported bash probe filters report
  `BLOCKED` honestly (exit `3`). GitHub Actions `windows-native` has not run
  yet; macOS/WASM jobs are not present.
- **TCC on Windows**: `TCCCompiler.exe` builds and version-checks, but direct
  TCC app/hello linking fails with `unresolved reference to main`, and
  TCC-built example apps/lib tests that enter `ui_gpu::resolve` crash with
  `e06d7363` (reproduced in reduced C under TCC). The standalone `ui_win32`
  suite also passes under TCC using `Renderer.Cpu`; use LLVM `Compiler.exe` for
  UI binaries and GPU execution.
- **macOS**: remains **blocked** (no Cocoa host/SDK/runner, no CoreText
  shaper; do not fake Darling). **WASM**: host/GPU/backend todo.
- Remaining cross-platform gaps tracked in `STATUS.md`: native Wayland (blocked
  by missing headers), full GPU UI renderer/parity/real device loss and GPU
  benchmarks/CI, Windows/macOS accessibility, P8.1 release audit (blocked by
  TCC size, LLVM stripped ceiling, GTK PSS, static-1k/components-1k full-frame
  and TCC startup), and making `ui-examples` public only after P8.1.

## Remaining Windows work (in suggested order)

1. Run the full local `scripts/ui-ci-windows.ps1 -Compiler llvm` gate to
   completion and let GitHub Actions run the `windows-native` job; publish only
   real runner results in `STATUS.md`/`CI.md` (the job has not run on GitHub
   yet). Consider wiring `ui_windows_release`/`ui-p82b-windows.ps1` and the
   `ui_windows_debug`/`probe.py` flow into CI as explicit module gates.
2. Fix TCC Windows app linking (`unresolved reference to main`) and the
   TCC-built `ui_gpu::resolve`/`vkCreateInstance` `e06d7363` crash so TCC-native
   UI binaries and TCC GPU/contract/app gates can be claimed.
3. Close Windows host/feature gaps: UIA/MSAA accessibility, notifications
   (Shell_NotifyIcon/toast), vsync/partial present, Unicode clipboard/drop
   files, live third-party IME and OS file-dialog automation, multi-window IME
   coverage; port/test `ui_cli`/MCP probes on Windows and add Windows
   `capture.replay`/`events.event` window-subscription coverage.
4. Continue GPU work toward a full renderer: rounded rect/border/line/path/
   gradient/shadow primitives, full CPU-GPU corpus parity, real hardware
   device-loss validation, GPU benchmarks/CI; then macOS/WASM hosts.
5. Add Windows golden/headless parity evidence and update `STATUS.md`/`CI.md`
   only with real runner results; keep GPU functional/WARP CI not-applicable
   until a real renderer exists.

## Safety / claims rules

- Do not claim Windows/macOS/GPU parity until the corresponding host runs and
  the gate is actually executed on the claimed platform. The Windows host
  implementation (including the P5 debug server/inspector probe) is verified
  locally; GitHub Actions `windows-native` has not been run yet.
- Do not claim Windows MCP/`ui_cli` probes, Win32 `capture.replay`, Windows UIA
  accessibility, or physical IME composition: they remain unported or
  unexercised as listed above.
- Keep the no-panic whitelist and run ASAN/UBSAN on Linux-equivalent paths.
- Do not lower the 100k scroll or memory gates; report full-frame vs event path
  separately.
- Do not make the examples repo public before P8.1.
- Prefer `python` (not `python3`) for Windows Python helper invocations.
