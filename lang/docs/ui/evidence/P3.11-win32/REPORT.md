# P3.11 Windows Vulkan backend + Win32 WSI

**State:** Windows port implemented and tested on a real Windows host (not Linux-tested).
**Worktree/branch:** `C:\Users\ACER\AppData\Local\Temp\opencode\wt-windows-vulkan` / `ui/windows-vulkan`.
**Compiler used for execution:** LLVM `Compiler.exe` (TCC compile/link checked separately).

## Host / device evidence

- Loader: `C:\Windows\System32\vulkan-1.dll`, loader API `1.4.341`.
- Physical devices enumerated:
  - `Intel(R) UHD Graphics` — integrated, API 1.4.323, vendor `0x8086`, device `0x4626`, 16219 MB local.
  - `NVIDIA RTX A2000 8GB Laptop GPU` — discrete, API 1.4.341, vendor `0x10de`, device `0x25ba`, 8044 MB local.
- Auto selection chose **NVIDIA RTX A2000 8GB Laptop GPU** for all GPU primitives (hardware, `software=0`).
- `C:\Windows\System32\vulkan-1.dll` exposes `VK_KHR_surface`, `VK_KHR_win32_surface`, `VK_KHR_swapchain`; it does **not** expose `VK_EXT_headless_surface`. A prior direct run confirmed the typed `ExtensionUnavailable: VK_EXT_headless_surface is unavailable` result before the hidden-Win32 fallback was added.

Raw final test output: `logs/run.log` (`win_gpu PASS`, exit 0).

## What changed

- `lang/libs/ui_gpu/chemical.mod`: add `source "win" if windows`, `import cstd`, `import window if windows`, and `link "user32" if windows`; existing `link "dl" if linux or freebsd` stays.
- `lang/libs/ui_gpu/src/vulkan_dyn.ch`:
  - Windows loader path (`LoadLibraryA("vulkan-1.dll")`, `GetProcAddress`, `FreeLibrary`, `GetLastError`) guarded with `comptime if(def.windows)`; Linux/FreeBSD `dlopen`/`dlsym`/`dlclose` path preserved.
  - `vulkan_dyn_supported()` now true on Windows.
  - `VkStructureType.Win32SurfaceCreateInfoKhr = 1000009000`, exact 40-byte `VkWin32SurfaceCreateInfoKHR` record (`hinstance` at 24, `hwnd` at 32), `PFN_vkCreateWin32SurfaceKHR`, and layout-guard checks.
- `lang/libs/ui_gpu/win/win32.ch` (new, Windows-only, pure Chemical):
  - hidden `WS_POPUP` window helper for headless WSI using the existing public Win32 declarations from `lang/libs/window/win/win.ch` (no duplicate C symbols, no headers/C helpers).
- `lang/libs/ui_gpu/src/vulkan_window.ch`:
  - `GpuWindowSurfaceBackend.Win32`; `win32_hinstance` / `win32_hwnd` fields on `GpuWindowDesc`; `win32_surface_extension` on `GpuWindowFrame`.
  - Win32 backend resolution, `VK_KHR_win32_surface` extension requirement/skip handling, `vkCreateWin32SurfaceKHR` lookup and surface creation; shared acquire/clear/readback/submit/present and OUT_OF_DATE recreation path reused unchanged.
- `lang/libs/ui_gpu/src/vulkan_texture.ch`:
  - `win32_hinstance` / `win32_hwnd` on `GpuTextureDesc`; Win32 window target support.
  - Headless texture target falls back on Windows to a hidden Win32 popup + `VK_KHR_win32_surface` when `VK_EXT_headless_surface` is absent; injected `skip_*` failures still report `ExtensionUnavailable`.
  - Hidden window cleanup in both `VkTextureContext` destructor paths.
- `lang/libs/ui_gpu/src/vulkan_swapchain.ch`:
  - Headless swapchain primitive uses the same hidden Win32 popup + `VK_KHR_win32_surface` fallback on Windows when `VK_EXT_headless_surface` is absent, with cleanup in `VkSwapchainContext`. Injected `skip_headless_ext` / `skip_surface_ext` / `skip_swapchain_ext` still return `ExtensionUnavailable`.
- `lang/tests/ui_windows_gpu/` (new standalone suite):
  - `chemical.mod`, `src/main.ch`, `win/stubs.ch` (test-only Windows link stubs for the unrelated `ui/src/shaping_ext.ch` `dlopen` issue; see blockers).
  - Covers ABI layout guards, probe + typed missing loader/symbol failures, offscreen clear RGBA/BGRA, headless swapchain, fullscreen pipeline quadrants/tint/bad shader, texture offscreen/headless/window, rect/glyph/image batches, scene compositor, real live Win32 window surface + acquire/clear/present/readback (2 frames), auto backend, resize, and typed injected extension/loader failures.

## Exact commands and results

Compiler root caveat: the DEBUG `Compiler.exe` resolves `libs/<name>` relative to its own executable directory (`resolve_sibling`), then falls back to hard-coded `PROJECT_SOURCE_DIR` of the main tree. To test this worktree without editing the main tree, both binaries were copied to a temp dir with a junction `libs -> <worktree>\lang\libs`:

```powershell
# C:\Users\ACER\AppData\Local\Temp\opencode\wt-tools\
#   Compiler.exe, TCCCompiler.exe, libtcc.dll
#   libs  (junction to C:\Users\ACER\AppData\Local\Temp\opencode\wt-windows-vulkan\lang\libs)
cd C:\Users\ACER\AppData\Local\Temp\opencode\wt-windows-vulkan

# clean build (rc=0)
C:\Users\ACER\AppData\Local\Temp\opencode\wt-tools\Compiler.exe `
  lang/tests/ui_windows_gpu/chemical.mod -o win_gpu_test_llvm.exe --mode debug_quick

# run (rc=0)
.\win_gpu_test_llvm.exe
```

Summary of verified runtime results:

| Area | Result |
|---|---|
| ABI layout guards | all 10 layout guards pass; `VkWin32SurfaceCreateInfoKHR` size 40, offsets 0/8/16/24/32 |
| Probe | `status=0`, loader `vulkan-1.dll` 1.4.341, 2 hardware devices |
| Typed probe failures | missing loader path -> `LoaderUnavailable` with `Windows error 126`; bogus entry point -> `MissingSymbol` |
| Offscreen clear | RGBA exact `64,128,192,255` on RTX A2000; BGRA8 readback exact |
| Headless swapchain | Ok via hidden Win32 fallback, 64x48, 3 images, 1 presented, readback exact |
| Pipeline | committed fullscreen SPIR-V hashes `931e1ed5` / `d3f263bc`, 4 quadrant colors exact, tint push constant exact, corrupt shader rejected |
| Texture | offscreen exact 8x8; headless exact 37x23 with present; window exact 400x250 with present |
| Rect batch | 2 rects, exact red/green/clear pixels |
| Glyph batch | 1 glyph, exact color/clear pixels |
| Image batch | 1 quad, exact color/clear pixels |
| Scene | rect + glyph + image, 3 pipelines/draws, exact pixels |
| Win32 window | real `window::Window` HWND (`400x250` client at 250% DPI), `backend=Win32`, `ext_win32=1`, 3 swapchain images, 2 frames presented, exact transparent readback; auto backend picks Win32; resize to `550x350` recreates/presents/reads back |
| Typed WSI failures | missing Win32 handles -> `SurfaceFailed`; `skip_*_ext` -> `ExtensionUnavailable`; bad loader -> `LoaderUnavailable` |

TCC check: `TCCCompiler.exe ... --mode debug_quick` compiles and links the suite (`tcc_rc=0`), but **running** a TCC-compiled binary crashes inside `vkCreateInstance` on this host with `RUNTIME ERROR: caught exception e06d7363`. A reduced hand-written C program linked/called by `TCCCompiler.exe` reproduced the same crash while the same C compiled with MinGW GCC and `Compiler.exe` succeeded, so this is a pre-existing TCC backend/runtime issue rather than `ui_gpu` codegen. Use `Compiler.exe` for execution on Windows.

## Blockers / caveats

- **`ui/src/shaping_ext.ch` link blocker (outside GPU ownership):** it declares/calls POSIX `dlopen`/`dlsym`/`dlclose` unconditionally, so any Windows executable importing `ui` fails to link. `ui_gpu` imports `ui`; the standalone test supplies `lang/tests/ui_windows_gpu/win/stubs.ch` (Windows-only, fail-closed) so the test links. Remove those stubs once the text/shaper owner guards `shaping_ext.ch` for Windows. `ui_gpu` itself emits no unresolved `dl*` calls on Windows (verified from generated C / earlier link errors).
- No software Vulkan ICD (lavapipe/SwiftShader) is installed on this host; explicit `Software` selection paths were not runtime-exercised here. Hardware paths are real, not software acceleration.
- `VK_EXT_headless_surface` is absent on this Windows ICD; headless swapchain/texture work via the hidden Win32 surface fallback on Windows, not the extension.
- Linux/FreeBSD paths were not executed on this Windows host; all new code is under `comptime if(def.windows)` / `if windows` gates and the existing `dlopen` branches/records were preserved.
- Remaining P3.11 renderer gaps are unchanged: no UI display-list renderer (`renderer_implemented` stays false), no GPU nine-slice/multi-page atlas/gradient/shadow/line/path/rounded-rect primitives, no full device-loss recovery framework beyond existing typed statuses and one-recreation OUT_OF_DATE handling in window WSI.
