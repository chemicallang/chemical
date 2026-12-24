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
- The base tree has partial Linux Vulkan primitives and a scene compositor in
  `ui_gpu`, but no full GPU display-list UI renderer; functional GPU *UI render*
  CI remains `not-applicable` until a real renderer/runner exists. Do not claim
  GPU parity.
- Windows packets (Win32 host/window/input/DPI/IME, Windows text/fonts, Windows
  Vulkan) are being completed in parallel workstreams in this session. Treat
  them as **in progress** until their worktrees are merged and tested; this file
  does not claim they are landed in the base tree.
- Windows build tooling and a `windows-native` CI job are implemented by
  `scripts/setup.ps1`, `scripts/build.ps1`, `scripts/ui-test.ps1`,
  `scripts/ui-ci-windows.ps1`, `scripts/windows-env.ps1` and
  `.github/workflows/ui.yml`. See `CI.md` for exactly what the job gates.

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
./scripts/ui-test.ps1 -Compiler llvm -BuildOnly      # build the test exe only
./scripts/ui-test.ps1 -Compiler llvm -NoBuild -Filter headless
./scripts/ui-test.ps1 -Compiler llvm -Smoke -Example ui_settings   # compile + --ui-headless run
./scripts/ui-ci-windows.ps1 -Compiler llvm           # full Windows CI gate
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
  step exit codes are the gate.

## Windows platform status / known limitations

- The rebuilt LLVM `Compiler.exe --version` reports `Chemical v0.6.10` and
  compiles simple programs on Windows. `scripts/ui-test.ps1 -Filter contract`
  (LLVM contract module) passes locally. The cross-platform static gates also
  pass locally: `python scripts/ui_lint.py` (`pass`, 0 findings, 30/30
  whitelisted), `python scripts/ui_lint.py --fixtures`, `python
  scripts/ui_api_index.py --check`, `python scripts/ui_chemical_only.py` (18 UI
  trees) and `--self-test`.
- `TCCCompiler.exe` builds and reports its version, but direct TCC app/hello
  linking on Windows currently reports `unresolved reference to main` in the
  base compiler. Do not rely on TCC-native apps on Windows until that is fixed;
  the Windows CI job builds/validates `TCCCompiler.exe` but uses the LLVM
  `Compiler.exe` for UI test binaries.
- The base tree's full `lang/tests/ui` build on Windows stops in `ui_debug`
  (`pthread_*` unresolved and missing default switch diagnostics). The parallel
  Windows host/text workstreams are fixing this; the headless suite and
  standalone Windows modules become runnable once those land.
- The Win32 host (`window/win/win.ch` + `ui_native` Win32), Windows fonts/text
  (DirectWrite/system fonts where applicable) and Windows Vulkan WSI/backend are
  **in progress in this session**. No fake stubs are accepted; report typed
  `PlatformNotSupported`/`BLOCKED` until a real implementation lands.
- `P3.3` Win32 host still has to prove: window creation, DIB present,
  `WM_INPUT`/pointer/wheel, DPI, clipboard, timers, focus, IME, menus/dialogs/
  notifications, and multi-window registry on real Windows.
- `lang/libs/ui_assets` executable-relative asset resolution (`exe_dir` /
  `parent_dir`) currently assumes POSIX `/` paths and leading `/`; packaged
  Windows app asset lookup needs follow-up (not changed by this tooling packet).
- macOS remains **blocked** (no Cocoa host/SDK/runner; do not fake Darling).
- Remaining cross-platform gaps tracked in `STATUS.md`: native Wayland
  (blocked by missing headers), full GPU UI renderer/parity/device-loss and GPU
  benchmarks/CI, Windows/macOS accessibility, P8.1 release audit (blocked by
  TCC size), and making `ui-examples` public only after P8.1.

## Remaining Windows work (in suggested order)

1. Merge and validate the parallel Windows packets: Win32 `ui_native` host,
   Windows text/fonts, Windows Vulkan. Run `ui-ci-windows.ps1` and the
   standalone `lang/tests/ui_win32`, `ui_windows_text`, `ui_windows_gpu` modules
   on a real Windows host.
2. Fix TCCCompiler Windows app linking (`unresolved reference to main`) so
   TCC-native UI binaries and TCC contract/app gates can be claimed.
3. Wire/verify live Windows IME, multi-window host manager, damage-only present
   and per-window content equivalent to Linux `P3.6c`.
4. Add Windows golden/headless parity evidence and update `STATUS.md`/`CI.md`
   only with real runner results; keep GPU functional WARP/CI not-applicable
   until a real renderer exists.

## Safety / claims rules

- Do not claim Windows/macOS/GPU parity until the corresponding host runs and
  the gate is actually executed.
- Keep the no-panic whitelist and run ASAN/UBSAN on Linux-equivalent paths.
- Do not lower the 100k scroll or memory gates; report full-frame vs event path
  separately.
- Do not make the examples repo public before P8.1.
- Prefer `python` (not `python3`) for Windows Python helper invocations.
