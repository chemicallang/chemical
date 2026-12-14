# P9.4 — Chemical-only native window Vulkan WSI

**State:** done · **Date:** 2026-12-14 ·
**Base:** `87851bb12` · **Commit:** `46fb7a4e8` · **Tag:** `ui-P9.4`.

## What changed

`lang/libs/ui_gpu/src/vulkan_window.c` (**2,399 lines**) is deleted and its one
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
real native-window WSI path is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_window.ch` | 1,786 | Wayland/X11 surface, actual-extent swapchain, acquire, CLEAR, optional readback, submit/fence, real present, OUT_OF_DATE recreate-once, cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 1,563 | shared loader + Vulkan ABI subset + instance/device helpers, extended by this packet |
| `lang/libs/ui_gpu/src/vulkan_swapchain.ch` | 1,622 | earlier headless primitive; unchanged, shares the same core |

The public surface is unchanged: `GpuWindowDesc`, `GpuWindowFrame`,
`GpuWindowSurfaceBackend`, `window_present`, `Color`, the
`GpuSwapchain*` selection/format/present-mode/status types, and the
`ui_native::gtk_native_*` handle helpers. `GpuProbe.renderer_implemented`
remains `false`; no UI frame, shaders, pipelines, or acceleration is claimed.

No C/C++/Rust/JS/TS shim was added and no compiler feature was needed. Five GPU
C shims (pipeline, texture, rect, glyph, image) and three UI CPU C shims remain
tracked migration debt.

## Chemical-only mechanism

- Reuses the P9.1 loader (`@extern @no_mangle dlopen/dlsym/dlclose`,
  `unsafe (...) => ...` Vulkan function pointers) and the P9.2/P9.3 shared
  instance/device helpers and `@repr("C")` records.
- P9.4 additions to `vulkan_dyn.ch`:
  - `VkWaylandSurfaceCreateInfoKHR` / `VkXlibSurfaceCreateInfoKHR`
    (`@repr("C")`, 40 bytes each on LP64),
  - `VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR` = **1000006000** and
    `VK_STRUCTURE_TYPE_XLIB_SURFACE_CREATE_INFO_KHR` = **1000004000**,
  - `PFN_vkCreateWaylandSurfaceKHR` / `PFN_vkCreateXlibSurfaceKHR`,
  - `vulkan_window_layout_ok()` checking exact `sizeof`/`offsetof`,
  - `vkResetFences` added to the shared `VkDeviceFunctions` table (needed by
    the multi-frame window loop; the one-shot headless path did not use it).
- `VkWindowContext` owns the surface, swapchain, per-frame view/framebuffer,
  command pool, readback buffer/memory, fence, semaphores and the resolved
  entry points. Its `@delete` destructor is the single cleanup path: unmap,
  idle, fence, semaphores, command pool, readback buffer/memory, framebuffer,
  image view, render pass, swapchain, device, surface. `VkInstanceGuard`
  destroys the instance and `VkLoader` closes the loader in reverse declaration
  order, so every early return releases exactly what was created.
- The frame loop is acquire → image view/framebuffer → CLEAR render pass →
  optional per-row image-to-buffer copy + barrier → reset fence → submit with
  `image_available`/`render_finished` → wait fence → optional map/invalidate/
  BGRA→RGBA copy/unmap → real `vkQueuePresentKHR` → `vkQueueWaitIdle` →
  destroy the frame view/framebuffer.

### ABI decisions

- Both create-info structs are 40 bytes: `u32 sType`, pad, pointer `pNext`,
  `u32 flags`, pad, then two pointer-sized handle fields. The layout guard
  checks `p_display` 24 / `p_surface` 32 and `dpy` 24 / `window` 32.
- `VkXlibSurfaceCreateInfoKHR.window` is modeled as `u64`, matching LP64
  `unsigned long`. Handles are passed from the test's `u64` fields by pointer
  cast; every handle is a real value read from the live GTK/GDK window.
- The Wayland/Xlib surface creators are instance-level entry points, resolved
  with `vkGetInstanceProcAddr`; extension presence is checked from
  `vkEnumerateInstanceExtensionProperties` for `VK_KHR_surface` plus the active
  backend extension and reported as `wayland_surface_extension` /
  `xlib_surface_extension` in the frame.
- Actual extent is `caps.currentExtent` when fixed, otherwise the requested
  size, clamped to `minImageExtent..maxImageExtent`. The direct Chemical path
  allocates the exact actual readback size before mapping, so the former C
  `BufferTooSmall` retry is gone; the legacy status remains in the enum.
- Composite alpha prefers `PRE_MULTIPLIED`, then `OPAQUE`, then
  `POST_MULTIPLIED`, then `INHERIT` from `supportedCompositeAlpha`.
- `VK_PRESENT_MODE_FIFO` is preferred; a missing requested mode falls back to
  FIFO or the first supported mode and is recorded in the message.
- `OUT_OF_DATE` recreates the render pass/swapchain once and recreates the
  semaphores after `vkDeviceWaitIdle`; a second OUT_OF_DATE is a typed
  `AcquireFailed`/`PresentFailed`, never success. `SUBOPTIMAL` succeeds and is
  counted. `SURFACE_LOST` is a typed present failure.

## Real device results

Vulkan loader **1.4.341**, Mesa **26.0.8**, AMD Radeon Graphics (RADV RENOIR).
The tested window is a real hidden GTK toplevel: `set_opacity(0.0)`,
`set_decorated(false)`, `gtk_native_wait_mapped`; handles are read from the live
GdkWindow.

| run | backend | surface ext | actual extent | format | present mode | composite | images | acquired/presented | readback |
|---|---|---|---|---:|---|---|---:|---:|---:|
| Wayland TCC | `VK_KHR_wayland_surface` | 1 | 320×200 (currentExtent 0xFFFFFFFF) | BGRA8 UNORM (44 / enum 1) | FIFO (2 / enum 1) | PRE_MULTIPLIED (2) | 4 | 3 / 3 | 256,000 B |
| Wayland LLVM | `VK_KHR_wayland_surface` | 1 | 320×200 | BGRA8 UNORM (44 / enum 1) | FIFO (2 / enum 1) | PRE_MULTIPLIED (2) | 4 | 3 / 3 | 256,000 B |
| Wayland ASAN | `VK_KHR_wayland_surface` | 1 | 320×200 | BGRA8 UNORM (44 / enum 1) | FIFO (2 / enum 1) | PRE_MULTIPLIED (2) | 4 | 3 / 3 | 256,000 B |
| X11 TCC | `VK_KHR_xlib_surface` | 2 | 640×400 (currentExtent 640×400; 2× HiDPI XID) | BGRA8 UNORM (44 / enum 1) | FIFO (2 / enum 1) | OPAQUE (1) | 4 | 3 / 3 | 1,024,000 B |
| X11 LLVM | `VK_KHR_xlib_surface` | 2 | 640×400 | BGRA8 UNORM (44 / enum 1) | FIFO (2 / enum 1) | OPAQUE (1) | 4 | 3 / 3 | 1,024,000 B |
| X11 ASAN | `VK_KHR_xlib_surface` | 2 | 640×400 | BGRA8 UNORM (44 / enum 1) | FIFO (2 / enum 1) | OPAQUE (1) | 4 | 3 / 3 | 1,024,000 B |

The swapchain exposes 4 images (surface `minImageCount + 1` on this driver).
`last_present_result` is 0 in every successful run. Graphics and present queue
families are checked against `queue_family_count`; the test requires non-zero
graphics/present queue counts.

### Exact readback and no-flash

Readback happens after the submission fence is waited and before
`vkQueuePresentKHR` (pre-present). Every successful run asserts
`all_pixels_equal(clear)`; the log prints:

```
gpu window native-window readback-exact=1 first=0,0,0,0 center=0,0,0,0
```

The clear is the fully transparent pre-multiplied `0,0,0,0`. The test also
prints the no-flash intent:

```
gpu window-wsi no-flash opacity=0 decorated=0 opaque_audit=0 clear=0,0,0,0
```

`CHEMICAL_UI_GPU_WSI_OPAQUE` is the opt-in opaque flash audit and was **not**
run here, so the desktop was never flashed. The default hidden/transparent path
is the shipped test path.

### Timings (microseconds; TCC / LLVM / ASAN)

| run | init | acquire | submit | present | readback | total |
|---|---:|---:|---:|---:|---:|---:|
| Wayland 320×200 | 36,231 / 39,359 / 50,867 | 17 / 16 / 21 | 1,719 / 1,682 / 1,815 | 458 / 537 / 584 | 103,464 / 97,787 / 92,203 | 142,903 / 140,457 / 147,353 |
| X11 640×400 | 38,962 / 42,058 / 50,633 | 25 / 18 / 20 | 2,491 / 2,733 / 3,502 | 78 / 96 / 93 | 400,546 / 367,948 / 347,703 | 443,716 / 414,554 / 404,535 |

`total_micros >= init_micros` holds in every run. Readback dominates the X11
2× actual extent (1,024,000 bytes). Timings exclude teardown.

### Typed failures (TCC values; LLVM/ASAN identical statuses)

| case | status | message |
|---|---|---|
| `frames=0` | `InvalidArgument` (22) | `frames must be between 1 and 64` |
| Wayland selected, null handles | `SurfaceFailed` (8) | `Wayland backend selected but wl_display/wl_surface is null` |
| X11 selected, null handles | `SurfaceFailed` (8) | `X11 backend selected but Display/XID is null` |
| no handles | `SurfaceFailed` (8) | `no native display/window handles (Wayland wl_display/wl_surface or X11 Display/XID)` |
| injected missing `VK_KHR_surface` | `ExtensionUnavailable` (10) | `VK_KHR_surface is unavailable` |
| injected missing backend extension (Wayland) | `ExtensionUnavailable` (10) | `VK_KHR_wayland_surface is unavailable` |
| injected missing backend extension (X11) | `ExtensionUnavailable` (10) | `VK_KHR_xlib_surface is unavailable` |
| injected missing `VK_KHR_swapchain` | `ExtensionUnavailable` (10) | `VK_KHR_swapchain is unavailable (injected skip)` |
| bad loader path | `LoaderUnavailable` (1) | `requested Vulkan loader path could not be loaded` |

Missing extension/handle/loader paths never acquire or present. The test also
asserts `window-abi-layout` via `vulkan_window_layout_ok()` and
`vulkan_swapchain_layout_ok()`.

## Tests and commands

Every command below was run on this host from the repository root; exit codes
were 0 and the logs are committed under `logs/`.

| id | command |
|---|---|
| window-tcc | `scripts/ui-test.sh --tcc --filter window` |
| window-x11-tcc | `GDK_BACKEND=x11 scripts/ui-test.sh --tcc --no-build --filter window` |
| window-llvm | `scripts/ui-test.sh --llvm --filter window` |
| window-x11-llvm | `GDK_BACKEND=x11 scripts/ui-test.sh --llvm --no-build --filter window` |
| window-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter window` |
| window-x11-asan | `GDK_BACKEND=x11 ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter window` |
| gpu/gtk/multiwindow | `scripts/ui-test.sh --{tcc,llvm} [--no-build] --filter {gpu,gtk,multiwindow}` and the ASAN/UBSAN forms |
| regressions | `offscreen`, `swapchain`, `quad`, `gpu_glyph`, `gpu_image`, `pipeline`, `texture` on TCC, LLVM and ASAN/UBSAN |
| lint/api/catalog/docs/verify | `scripts/ui-lint.sh`, `scripts/ui-api-index.sh --check`, `scripts/ui-catalog.sh --check`, `scripts/ui-docs-check.sh --full`, `scripts/ui-verify.sh --packet P9.4` |

Observed summary lines: `ui window PASS`, `ui gpu PASS`, `ui gtk PASS`,
`ui multiwindow PASS`, `ui offscreen PASS`, `ui swapchain PASS`, `ui quad PASS`,
`ui glyph_batch PASS`, `ui image_batch PASS`, `ui pipeline PASS`,
`ui texture PASS`. ASAN/UBSAN runs use `detect_leaks=0` because GTK leaks are a
known blocker; no ASAN/UBSAN report was produced.

## Verification of the C removal

```
$ test ! -e lang/libs/ui_gpu/src/vulkan_window.c && echo removed   # removed
$ grep -c 'vulkan_window.c' lang/libs/ui_gpu/chemical.mod          # 0
```

`git show HEAD:lang/libs/ui_gpu/src/vulkan_window.c | wc -l` = **2,399**.
`chemical.mod` lost exactly the one `link c "src/vulkan_window.c"` line.
`ui_gpu` now links only `vulkan_pipeline.c`, `vulkan_texture.c`,
`vulkan_rect.c`, `vulkan_glyph.c`, `vulkan_image.c`.

## Limits / remaining risks

- Linux Wayland + XWayland only; native Xorg, Windows Win32, macOS and WASM
  WSI are untested/out of scope.
- OUT_OF_DATE recreate-once is implemented but not forced by the hidden tests;
  device loss and continuous resize supervision remain P3.14.
- The test verifies real present calls/results and exact pre-present pixels; it
  does not visually audit compositor output (the window is hidden).
- One ASAN `gtk` run flaked on the existing native-text-edit check and passed on
  an immediate rerun; the committed `gtk-asan.log` is the passing rerun. No
  ASAN/UBSAN report was produced in any run.
- On X11 the caps expose `OPAQUE` composite only, so the transparent clear
  relies on the hidden zero-opacity/undecorated GTK window; on Wayland the
  selected `PRE_MULTIPLIED` path is alpha-honouring.
- No UI frame is rendered and `renderer_implemented` stays false. Five GPU C
  shims and three UI CPU C shims remain for P9.5–P9.7.
