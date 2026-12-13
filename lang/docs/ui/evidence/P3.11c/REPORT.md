# P3.11c — Vulkan window surface, swapchain and present (Wayland/X11)

**State:** review · **Date:** 2026-12-13 · **Tree:** `main` · **Commit:** uncommitted
(branch tip at review time: `f07dc41a2`) · **Tag:** none.

## What is implemented

`lang/libs/ui_gpu/src/vulkan_window.c` + `.ch` add a real, header-free Vulkan
**windowed WSI** path, additively to P3.11b. The caller passes the native handles
of a live host window; nothing is fabricated:

| backend | instance extension | create info | handles |
|---|---|---|---|
| Wayland (preferred) | `VK_KHR_wayland_surface` | `VkWaylandSurfaceCreateInfoKHR`, sType `1000006000` | `wl_display*`, `wl_surface*` |
| X11 / XWayland | `VK_KHR_xlib_surface` | `VkXlibSurfaceCreateInfoKHR`, sType `1000004000` | `Display*`, XID (`unsigned long`) |

The Chemical side reads those handles from the real GTK/GDK toplevel through the
new additive helper in `lang/libs/ui_native/src/gtk_wsi.ch`:

- `gdk_wayland_display_get_wl_display()` / `gdk_wayland_window_get_wl_surface()`
- `gdk_x11_display_get_xdisplay()` / `gdk_x11_window_get_xid()`
- `gtk_widget_get_realized()` / `gtk_widget_get_mapped()` / `gdk_window_get_width/height()`
- `gtk_native_wait_mapped()` pumps GTK until the toplevel is realized/mapped.
- `gtk_native_make_translucent()` clears the GDK opaque region.

On a call the shim:

1. Validates the requested native backend/handles and enumerates instance
   extensions, requiring `VK_KHR_surface` plus the selected
   `VK_KHR_wayland_surface` or `VK_KHR_xlib_surface`.
2. Creates the real surface with the correct header-free create-info structure.
3. Enumerates physical devices with `VK_KHR_swapchain`, applies the typed
   hardware/software/index selection, and finds a **graphics + present** queue
   family with `vkGetPhysicalDeviceSurfaceSupportKHR` (combined family
   preferred; a separate present family is supported).
4. Queries `vkGetPhysicalDeviceSurfaceCapabilitiesKHR` / `SurfaceFormatsKHR` /
   `SurfacePresentModesKHR`; creates a logical device with `VK_KHR_swapchain`
   and a swapchain at the actual `currentExtent` (or the requested size when the
   surface reports `0xFFFFFFFF`).
5. For each requested frame: `vkAcquireNextImageKHR` (5 s timeout), image view,
   framebuffer, CLEAR-only render pass, command buffer; optional per-row
   image→host-visible-buffer readback (BGRA8 swapped to RGBA8); barrier to
   `PRESENT_SRC_KHR`; `vkQueueSubmit` with image-available / render-finished
   semaphores and a fence; `vkWaitForFences`; real
   **`vkQueuePresentKHR`** on the present queue; `vkQueueWaitIdle`.
6. Handles `VK_SUBOPTIMAL_KHR` by accepting/counting it and
   `VK_ERROR_OUT_OF_DATE_KHR` by **one** honest swapchain recreation (caps
   re-used) or a typed failure. A present error is never reported as success.
   Surface-lost and other results are typed `PresentFailed`.
7. Destroys per-frame objects, fence, semaphores, command pool, readback
   buffer/memory, render pass, swapchain, device, surface, instance and loader on
   **every** success/error path after `vkDeviceWaitIdle`.

### Fixed-extent windows (`BufferTooSmall` retry)

A window surface can fix `currentExtent` larger than the caller's logical size
(observed on X11: GDK logical 320×200 → XID 640×400 at scale 2). The C shim
reports `BufferTooSmall` with the actual extent before creating the device; the
Chemical wrapper grows the readback buffer to the actual extent and retries the
whole real present path once. The final result reports the actual extent.

### Chemical API (additive in `ui_gpu`)

```chemical
public enum GpuWindowSurfaceBackend { Auto, Wayland, X11 }
public func window_present(desc : &GpuWindowDesc) : GpuWindowFrame
```

`GpuWindowDesc` carries logical width/height, clear color, device selection,
format, present mode, `readback`, `frames`, backend, the four native handles,
extension-skip injections and an optional loader path. `GpuWindowFrame` reports
the actual backend, surface-extension availability, extent/format/color
space/present mode/composite alpha, image count, acquired/presented counts,
OUT_OF_DATE/SUBOPTIMAL/recreation counts, readback bytes/pixels, phase timings,
the raw last `vkQueuePresentKHR` result, and a typed message.
`GpuProbe.renderer_implemented` stays **false**.

## Exact environment and native data

Vulkan loader: `libvulkan.so.1` **1.4.341** (`libvulkan1 1.4.341.0-1`), Mesa
**26.0.8-1ubuntu0.3**. GTK **3.24.52**. Linux `7.0.0-48-generic`, GNOME Shell
50.1, Wayland session `wayland-0`, XWayland `DISPLAY=:0`.

| device | type | API | graphics/present family | role |
|---|---|---|---|---|
| `AMD Radeon Graphics (RADV RENOIR)` | integrated hardware | 1.4.335 | family 0, 1 of 5 queues | `Hardware` |
| `llvmpipe (LLVM 21.1.8, 256 bits)` | software | 1.4.335 | family 0, 1 of 1 queue | explicit `Software` |

Both instance extensions are present and were reported by every window run:
`VK_KHR_wayland_surface` = true, `VK_KHR_xlib_surface` = true.

Representative native handles (process-local, ASLR-random; these exact values
are from the TCC Wayland/X11 runs and are borrowed from the live GdkWindow, not
fabricated):

| run | backend | handles | GdkWindow size | scale | mapped/realized |
|---|---|---|---|---|---|
| Wayland | `Wayland` | `wl_display=0x2f6c5d50`, `wl_surface=0x2fd02760` | 320×200 | 2 | 1 / 1 |
| X11 | `X11` | `Display=0xfb75520`, `XID=0xc00003` | 320×200 | 2 | 1 / 1 |

## Surface / swapchain facts and present result

| fact | Wayland run | X11 run |
|---|---|---|
| device | RADV RENOIR | RADV RENOIR |
| requested logical window | 320×200 | 320×200 |
| swapchain extent | **320×200** (`currentExtent=0xFFFFFFFF`) | **640×400** (`currentExtent=640×400`, physical XID) |
| format | `VK_FORMAT_B8G8R8A8_UNORM` (44, `Bgra8Unorm`) | `VK_FORMAT_B8G8R8A8_UNORM` (44) |
| color space | `VK_COLOR_SPACE_SRGB_NONLINEAR_KHR` (0) | 0 |
| present mode | `VK_PRESENT_MODE_FIFO_KHR` (2, `Fifo`) | `Fifo` |
| composite alpha | `PRE_MULTIPLIED` (2) | `OPAQUE` (1) |
| swapchain images | 4 | 4 |
| acquired / presented | **3 / 3** (index 2 last) | **3 / 3** |
| OUT_OF_DATE / SUBOPTIMAL / recreate | 0 / 0 / 0 | 0 / 0 / 0 |
| last `vkQueuePresentKHR` result | `VK_SUCCESS` (0) | `VK_SUCCESS` (0) |
| graphics/present family | 0 / 0, queues 1 / 1 | 0 / 0, queues 1 / 1 |
| readback | 256,000 bytes, every pixel exact | 1,024,000 bytes, every pixel exact |

The tests assert the actual format, extent/current-extent relation, present
mode, composite alpha non-zero, image count, acquired/presented counts, queue
families, timings, and every readback pixel. They also assert typed failures for
missing Wayland/X11 handles, missing `VK_KHR_surface`, missing backend surface
extension, missing `VK_KHR_swapchain`, an unloadable loader path, and `frames=0`
(no Vulkan work is attempted for the argument/handle cases).

The default hidden test clears to a fully transparent pre-multiplied color
(`0,0,0,0`) so no desktop pixels change. Pre-present readback is still performed
on every frame and compared exactly; the separate offscreen/headless tests cover
non-zero RGBA/BGRA color parity.

## No-flash audit

The test creates a real zero-opacity, undecorated, taskbar-skipped GTK toplevel
(`CHEMICAL_UI_TEST_HIDDEN=1` from `ui-test.sh`, plus `set_opacity(0.0)` and
`set_decorated(false)` unconditionally). It was frozen mid-present (64 frames)
and the desktop was captured before/during with the host screenshot tool:

| run | clear color | desktop observation |
|---|---|---|
| Wayland, 64 frames (default) | transparent `(0,0,0,0)` | no visible window; the final 64-frame audit showed no 320×200 window region (full-desktop capture 761,958 B) |
| Wayland, 64 frames, `CHEMICAL_UI_GPU_WSI_OPAQUE=1` | opaque `(32,96,160,255)` | **a 320×200 blue box was visible** — GDK window opacity does not hide a Vulkan-presented buffer on this Wayland backend |
| X11, 64 frames, `CHEMICAL_UI_GPU_WSI_OPAQUE=1` | opaque `(32,96,160,255)` | no visible box — the X11 window-manager opacity hides the presented buffer |

Consequence: the default test must not rely on Wayland window opacity. The
implementation explicitly clears the GDK opaque region and presents transparent
pre-multiplied pixels, so the default 3-frame (and 64-frame audit) run does not
flash. The opaque audit is opt-in and is not part of the default suite; it is
recorded here as an honest limit, not a hidden success.

## Timings

From the final evidence logs (init = instance/surface/device/swapchain/semaphore/
buffer setup; total includes all frames and readback):

| backend | init | acquire | submit | present | readback | total |
|---|---|---|---|---|---|---|
| TCC Wayland | 23.63 ms | 19 µs | 1.72 ms | 0.52 ms | 101.48 ms | 128.45 ms |
| TCC X11 | 18.60 ms | 17 µs | 2.42 ms | 0.07 ms | 368.58 ms | 391.24 ms |
| LLVM Wayland | 27.83 ms | 29 µs | 1.49 ms | 0.50 ms | 104.37 ms | 135.44 ms |
| LLVM X11 | 19.34 ms | 23 µs | 1.80 ms | 0.07 ms | 367.72 ms | 390.70 ms |
| ASAN Wayland | 33.39 ms | 20 µs | 1.81 ms | 0.63 ms | 102.22 ms | 139.92 ms |
| ASAN X11 | 28.40 ms | 24 µs | 2.15 ms | 0.13 ms | 363.14 ms | 396.47 ms |

Readback dominates because the path is synchronous (one acquire → clear →
copy → submit → present per frame, no UI frame loop yet). X11 reads back
640×400 (4× the pixels of Wayland 320×200), hence the higher copy cost. These
are not UI frame rates or acceleration claims.

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --tcc --filter gpu` | **PASS**; real Wayland window surface/swapchain/present, 3/3 frames, 256,000 readback bytes exact |
| `GDK_BACKEND=x11 scripts/ui-test.sh --tcc --no-build --filter gpu` | **PASS**; real X11 surface, 640×400 extent, 3/3 frames, 1,024,000 bytes exact |
| `scripts/ui-test.sh --llvm --filter gpu` | **PASS** |
| `GDK_BACKEND=x11 scripts/ui-test.sh --llvm --no-build --filter gpu` | **PASS** |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter gpu --sanitize=address,undefined` | **PASS**; no ASAN/UBSAN report |
| `ASAN_OPTIONS=detect_leaks=0 GDK_BACKEND=x11 scripts/ui-test.sh --llvm --no-build --filter gpu` | **PASS** |
| `scripts/ui-test.sh --tcc --no-build --filter gtk` / `--filter multiwindow` | **PASS** (regressions) |
| `scripts/ui-test.sh --llvm --filter gtk` / `--no-build --filter multiwindow` | **PASS** (regressions) |
| `scripts/ui-lint.sh` | **PASS** (0 findings) |
| `scripts/ui-api-index.sh --check` | **PASS** (562 declarations) |
| `scripts/ui-catalog.sh --check` | **PASS** (73 components) |
| `scripts/ui-docs-check.sh` | **PASS** (330 links) |
| `scripts/ui-verify.sh --packet P3.11c` | **PASS** |

Both compiler binaries used were pre-built (`TCCCompiler` 100,878,608 B,
`Compiler` 355,751,224 B); no compiler C++ source was changed in this packet, so
no compiler rebuild was required. The `--no-build` X11 commands reuse the
binary built by the immediately preceding Wayland command for the same backend
(TCC, LLVM, or LLVM+ASAN).

## Cleanup

Every run destroys its fence, semaphores, command pool/buffers, readback
buffer/memory, framebuffer/image view, render pass, swapchain, logical device,
surface, instance and `dlclose`s the loader. The window handle is borrowed from
GDK and is never destroyed by `ui_gpu`. ASAN with `detect_leaks=0` completed
without a report. Leak detection is disabled because the GTK/Vulkan loader
allocations are the known GTK leak blocker documented for earlier UI packets; no
packet-specific leak was observed.

## Limits / remaining work (P3.11 stays review)

- No SPIR-V shaders, graphics pipelines, UI display-list frame, or CPU/GPU
  golden parity. `renderer_implemented` stays `false`.
- Device-loss recovery and resize supervision beyond one OUT_OF_DATE recreate at
  the existing caps are not implemented (P3.14).
- Wayland GDK window opacity does not hide a Vulkan-presented buffer on this
  host; the default transparent clear is the no-flash mechanism. Opaque content
  would be visible on Wayland (audited above) and is not used by the test.
- `gtk_native_*` is GTK3/Linux only. Windows Win32 WSI and macOS Metal/CAMetal
  are not implemented.
- Synchronous one-frame-in-flight present/readback; no frame pacing, mailbox
  policy tuning, or GPU benchmarks (P3.15).
- The X11 path was exercised under XWayland with `GDK_BACKEND=x11`; it was not
  exercised on a bare Xorg server.
