# Chemical UI — Windows / remaining-work handoff

**Snapshot:** branch `feature/ui-v1`, Linux implementation through the four
example apps. **Date:** 2026-12-03.

## What is done and verified on Linux

- Stage 0–2 complete: contracts, design tokens, core primitives, text/fonts,
  shaping/IME, images, icons, effects, animation, runtime themes.
- Stage 3 Linux: GTK3/Wayland host contract, headless presenter, 2× DPI,
  input/focus, mock IME + GTK IMContext bridge, headless multi-window registry.
- Stage 4: P4.1 framework, P4.2 primitives, P4.3 controls, P4.4 inputs, P4.5
  overlays, P4.6 dialogs, P4.7 navigation, P4.8 100k table/tree, P4.10 feedback,
  P4.12 charts. (P4.9/P4.11 remain.)
- Stage 7 apps: Settings, Analytics Dashboard, Chat, Media Library. All four
  build/run on TCC+LLVM, pass audit with 0 errors and deterministic screenshots.
- Private examples repo: https://github.com/chemicallang/ui-examples (main,
  private). Layout keeps apps at `lang/examples/ui_*` so asset paths are valid.

## Verified Linux gates

- Full TCC/LLVM UI aggregate and LLVM ASAN/UBSAN pass.
- 100k table build+layout p99 ~0.25 ms, RSS ~20 MB; scroll update p99 ~5 µs.
- 10k chart paint p99 ~0.52 ms; 1080p image blit ~0.57 ms; 10k icons cached
  ~1.3 ms; gradients/shadows meet their amended gates.
- Four apps: LLVM binary ~2.9 MB, startup 60–80 ms, RSS ~40 MB. Full headless
  frames remain 45–89 ms because the headless harness has no damage-only scroll;
  event/update fast paths meet their budgets.

## What is blocked on this Linux host

- **P3.2b native Wayland**: no `wayland-client.h` in the system; GTK3/Wayland is
  the fallback. A user-local sysroot with headers was built at
  `/tmp/opencode/ui-sysroot` but is not portable.
- **P3.3 Windows host**: no mingw/Windows SDK/Wine on the system Python path;
  a user-local MinGW 13 + Wine 10 sysroot was created at
  `/tmp/opencode/ui-sysroot` (source `env.sh`). It proves console cross-builds,
  not a Win32 UI host.
- **P3.4 macOS**: no Cocoa SDK/Objective-C/runner; Darling is root-only
  (setuid/namespaces/binfmt) and is **not** feasible user-local.
- **P3.6a GTK simultaneous windows**: `window` has a process-global
  `gtk_main`/`gtk_main_quit`, and `ui_native` has one host; a per-window host
  manager refactor is required.
- **P3.5 live GTK IME**: `window` exposes normalized key events, not
  `GdkEventKey`, so `gtk_im_context_filter_keypress` is not in the key path.
  Mock IME and the bridge compile; live composition is unverified.
- **P3.8 AT-SPI**, **P3.9 damage-only present**, **P3.10–P3.15 GPU** are not
  implemented. The GTK/Pango process-global leaks block GTK LeakSanitizer.

## Remaining work, in order

1. **P3.3 Win32 host** (highest priority on Windows)
   - Win32 window, DIB present, WM_INPUT/pointer/wheel, DPI, clipboard, timers,
     focus, IME, menus/dialogs/notifications, multi-window registry.
   - Reuse `lang/libs/window/win/win.ch` and the Host contract; no GTK.
2. **P3.6a per-window host manager** on Windows and GTK
   - heap host slots, per-window tree/presenter/damage/clock, shared font/atlas/
     image/icon caches; fix global `gtk_main_quit` for GTK.
3. **P3.5 live IME** on Win32/GTK/macOS: raw key event before normalized
   dispatch, composition/candidate rects, dead keys/layouts, no duplicate text.
4. **P3.9 damage-only present/frame pacing** and scroll blit; this closes the
   full-frame vs scroll gap in the three 10k/100k apps.
5. **P4.9 forms/validation**, **P4.11 page patterns/templates**; then Stage 4 gate.
6. **Stage 5** debug server/CLI/MCP/inspector/audit/snapshot.
7. **Stage 6** full golden/fuzz/a11y/CI matrix; **P7.4/P7.5/P7.6/P7.7**.
8. **P8.1 release audit**, then make `ui-examples` public; P8.2a/b packaging,
   updates/crash reporting.
9. macOS only if a real macOS runner appears; do not fake Darling.

## Windows build path

On a Windows machine with MSVC/Clang/LLVM and TinyCC:
```powershell
git clone https://github.com/chemicallang/chemical
git clone https://github.com/chemicallang/ui-examples chemical/lang/examples
cd chemical
.\scripts\setup.bat   # or the documented Windows setup
.\scripts\build.ps1   # build TCCCompiler/Compiler
# then
cmake-build-debug\Compiler.exe lang\examples\ui_settings\app\chemical.mod -o ui_settings.exe --mode release_fast --no-cache
```
The apps currently run on the GTK3 host; a Win32 host is the first Windows
deliverable, so expect a `PlatformNotSupported` until P3.3 lands. The examples
repo is private; authenticate `gh` before cloning.

## Safety / claims rules

- Do not claim Windows/macOS/gpu parity until the corresponding host runs.
- Keep the no-panic whitelist and run ASAN/UBSAN on Linux-equivalent paths.
- Do not lower the 100k scroll or memory gates; report full-frame vs event path
  separately.
- Do not make the examples repo public before P8.1.
