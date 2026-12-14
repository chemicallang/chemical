# P3.11b — Vulkan headless surface, swapchain and present

**State:** review · **Date:** 2026-12-13 · **Tree:** `main` · **Commit:** `98980dce6` · **Tag:** `ui-P3.11b`.

## What is implemented

`lang/libs/ui_gpu/src/vulkan_swapchain.c` + `.ch` add a real, header-free
Vulkan **headless surface + swapchain + acquire + present** primitive on top of
P3.11a. No Vulkan development package is required: the shim declares its ABI
subset and `dlopen`s `libvulkan.so.1` (with an injectable loader path for typed
failure tests).

On a call it:

1. Enumerates instance extensions and requires `VK_KHR_surface` and
   `VK_EXT_headless_surface`; creates the instance with both enabled.
2. Creates a real `VkHeadlessSurfaceCreateInfoEXT` surface. The running loader
   accepted `VK_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT =
   **1000256000**`; the draft packet value `1000258000` was rejected with
   `VK_ERROR_EXTENSION_NOT_PRESENT`/loader error and is **not** used.
3. Enumerates physical devices with `VK_KHR_swapchain`, picks hardware/software
   by typed selection, and finds a **graphics + present** queue family with
   `vkGetPhysicalDeviceSurfaceSupportKHR` (combined family preferred; a separate
   present family is supported if needed).
4. Queries `vkGetPhysicalDeviceSurfaceCapabilitiesKHR` /
   `vkGetPhysicalDeviceSurfaceFormatsKHR` /
   `vkGetPhysicalDeviceSurfacePresentModesKHR`, then creates a logical device
   with `VK_KHR_swapchain` and a swapchain.
5. Acquires one image with `vkAcquireNextImageKHR` (5 s timeout), creates an
   image view, a render pass whose only operation is `loadOp = CLEAR`, and a
   framebuffer for that acquired image.
6. Optionally copies the acquired image to a host-visible buffer with one
   tightly packed row per `VkBufferImageCopy` (BGRA8 is byte-swapped to RGBA8 on
   readback), then transitions the image to `PRESENT_SRC_KHR`.
7. Submits with an image-available semaphore, a render-finished semaphore and a
   fence, waits on the fence (5 s timeout), and then calls
   **`vkQueuePresentKHR`** on the present queue. The present result and the
   per-swapchain result are both checked; success is reported only when both are
   `VK_SUCCESS`/`VK_SUBOPTIMAL_KHR`. `vkQueueWaitIdle` drains the present queue.
8. Reports actual format, color space, extent, image count, present mode, queue
   families, acquired/presented counts, readback bytes and phase timings.
9. Destroys the fence, semaphores, command pool, buffer/memory, framebuffer,
   image view, render pass, swapchain, device, surface, instance and loader on
   **every** success/error path, after `vkDeviceWaitIdle`.

The headless presentation engine is a **no-op by Vulkan specification**, but the
acquire/render/submit/present calls and their results are real. This is not
window/WSI integration and does not claim acceleration.

The Chemical API (additive in `ui_gpu`) is:

```chemical
public enum GpuSwapchainStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, SurfaceFailed,
    SwapchainFailed, ExtensionUnavailable, PresentUnsupported, AcquireFailed,
    PresentFailed, MemoryFailed, ImageFailed, RenderPassFailed,
    FramebufferFailed, CommandFailed, SubmitFailed, FenceFailed,
    ReadbackFailed, InvalidArgument
}
public enum GpuSwapchainSelection { Auto, Hardware, Software, Index }
public enum GpuSwapchainFormat { Auto, Bgra8Unorm, Rgba8Unorm, Bgra8Srgb, Rgba8Srgb }
public enum GpuSwapchainPresentMode { Auto, Fifo, Mailbox, Immediate, FifoRelaxed }

public func swapchain_present(desc : &GpuSwapchainDesc) : GpuSwapchainFrame
public func swapchain_capabilities(selection : GpuSwapchainSelection,
                                   allow_software : bool) : GpuSwapchainFrame
public func swapchain_available(selection : GpuSwapchainSelection,
                                allow_software : bool) : bool
```

`GpuSwapchainDesc` selects `Auto`/`Hardware`/`Software`/`Index`, format,
present mode, readback, and injected failure flags. `GpuSwapchainFrame` reports
the actual surface/swapchain facts, timings, the optional tightly packed RGBA8
pixels, and a typed message. `GpuProbe.renderer_implemented` stays `false`.

## Exact environment and device data

Vulkan loader: `libvulkan.so.1` **1.4.341** (Mesa **26.0.8-1ubuntu0.3**),
`libvulkan.so.1.4.341` on Linux 7.0.0-48-generic.

| device | type | API | graphics/present family | role |
|---|---|---|---|---|
| `AMD Radeon Graphics (RADV RENOIR)` | integrated hardware | 1.4.335 | family 0, 1 of 5 queues | `Hardware` |
| `llvmpipe (LLVM 21.1.8, 256 bits)` | software | 1.4.335 | family 0, 1 of 1 queue | explicit `Software` |

Instance extensions available and enabled: `VK_KHR_surface`,
`VK_EXT_headless_surface`. Device extension enabled: `VK_KHR_swapchain`.

Headless surface capabilities and choices (both devices):

| fact | value |
|---|---|
| `minImageCount` / `maxImageCount` | `4` / `0` (unlimited) |
| `currentExtent` | `0xFFFFFFFF × 0xFFFFFFFF` (app chooses) |
| `minImageExtent` / `maxImageExtent` | `1×1` / `16384×16384` |
| supported usage | `0x8009f` (includes `COLOR_ATTACHMENT` and `TRANSFER_SRC`) |
| exposed formats | `VK_FORMAT_R8G8B8A8_UNORM` (37), `VK_FORMAT_B8G8R8A8_UNORM` (44) |
| exposed present modes | `MAILBOX` (1), `FIFO` (2) |
| chosen format | `VK_FORMAT_B8G8R8A8_UNORM` (44, reported as `Bgra8Unorm`) |
| chosen color space | `VK_COLOR_SPACE_SRGB_NONLINEAR_KHR` (0) |
| chosen present mode | `VK_PRESENT_MODE_FIFO_KHR` (2, reported as `Fifo`) |
| swapchain images | **5** |
| acquired / presented | **1 / 1** (index 0) per run |
| graphics/present family | **0 / 0**, queues **1 / 1** |

The format selection prefers 8-bit BGRA8/RGBA8 **UNORM** for exact
clear-color readback, then sRGB if only that is exposed; `Auto` present mode
chooses FIFO when available, else the first supported mode. Every readback pixel
was asserted equal to the requested clear color (RGBA8 after BGRA swap); the
explicit RGBA8 8×8 run exercises the non-swapped path, so the claim is not a
header/status-only claim.

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --tcc --filter gpu` | **PASS**; probe + offscreen + real headless swapchain/present on RADV and llvmpipe |
| `scripts/ui-test.sh --llvm --filter gpu` | **PASS**; same real device path |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter gpu --sanitize=address,undefined` | **PASS**; no ASAN/UBSAN report |
| `scripts/ui-api-index.sh --check` | **PASS** (556 declarations) |
| `scripts/ui-lint.sh` | **PASS** (0 findings) |
| `scripts/ui-catalog.sh --check` | **PASS** (73 components) |
| `scripts/ui-docs-check.sh` | **PASS** |
| `scripts/ui-verify.sh --self-test` | **PASS** |
| `scripts/ui-verify.sh --packet P3.11b` | **PASS** |

Evidence files: `gpu-tcc.log`, `gpu-llvm.log`, `gpu-asan.log`,
`gpu-asan-leak.log`, `environment.txt`, `verification.log`.

With LeakSanitizer enabled (`detect_leaks=1`) the same ASAN binary reports
**2,884 bytes in 25 allocations**: 2,688 bytes are Vulkan loader/driver
`pthread_once` initialization (RADV/llvmpipe threads, `<unknown module>`), and
196 bytes are process-global test-harness `std::vector`/`std::string` startup
storage. No swapchain pixel vector, readback buffer or GpuSwapchainFrame-sized
allocation appears in the report. The accepted ASAN run uses
`ASAN_OPTIONS=detect_leaks=0` and is documented here rather than hiding the
loader residual; see `gpu-asan-leak.log`.

### Timing table (one TCC run; exact numbers in `gpu-tcc.log`)

| run | extent | format | images | present | init | acquire | submit+fence | present+idle | readback | total |
|---|---|---|---|---|---|---|---|---|---|---|
| RADV hardware (Auto) | 320×200 | BGRA8 UNORM | 5 | FIFO | 16.781 ms | 0.012 ms | 0.273 ms | 0.034 ms | 30.283 ms | 48.351 ms |
| RADV hardware (explicit RGBA8) | 8×8 | RGBA8 UNORM | 5 | FIFO | 16.145 ms | 0.010 ms | 0.276 ms | 0.030 ms | 0.013 ms | 17.225 ms |
| llvmpipe software | 64×48 | BGRA8 UNORM | 5 | FIFO | 25.291 ms | 0.001 ms | 0.173 ms | 0.038 ms | 0.016 ms | 25.534 ms |
| RADV capability | 4×4 | BGRA8 UNORM | 5 | FIFO | 16.386 ms | 0.010 ms | 0.517 ms | 0.034 ms | 0.020 ms | 17.719 ms |

LLVM is similar (latest run: RADV auto 320×200 total ~47.576 ms, explicit RGBA8
8×8 ~16.940 ms, llvmpipe 64×48 ~25.398 ms; exact numbers in `gpu-llvm.log`);
ASAN inflates instance/device setup (~1.5–2×) but is clean. Acquire is ~1–28 µs
and present+idle is ~30–95 µs; the large RADV readback is the mapped
transfer/invalidate path on this driver, not a UI frame cost. Across repeated
runs swapchain init is ~15–50 ms (RADV/llvmpipe), acquire ~0–30 µs, submit+fence
~0.2–1.2 ms, present+idle ~30–95 µs, readback 0.01–40 ms depending on device and
image size.

### Typed failures covered

- missing loader path → `LoaderUnavailable`;
- injected `skip_surface_ext` / `skip_headless_ext` / `skip_swapchain_ext` →
  `ExtensionUnavailable` (no device or present attempted);
- injected `inject_no_present` → `PresentUnsupported`, with
  `acquired_count == 0` and `presented_count == 0` (no `vkQueuePresentKHR`
  claim);
- out-of-range `Index` selection → `NoDevice`;
- zero width/height → `InvalidArgument` before Vulkan work;
- every failure path reports zero pixels and zero presented images.

## Limits (not claimed)

- **No window/WSI**: no X11, Wayland, Win32 or macOS surface, no real display,
  no vsync/window present. `VK_EXT_headless_surface` is explicitly a headless
  presentation engine (a no-op by specification). Window integration remains a
  later packet.
- **No shaders or pipelines**: the render pass only clears; there is no
  SPIR-V/shader module, graphics pipeline, descriptor or draw path.
- **No UI display-list frame or CPU/GPU parity**: this is a surface/swapchain
  primitive, not the UI renderer. `GpuProbe.renderer_implemented` stays `false`;
  `Renderer.Gpu`/`Auto` still resolve to CPU with `RendererPending`.
- **No device-loss recovery or swapchain recreation** (P3.14), and **no GPU
  benchmarks/CI performance claims** (P3.15).
- The readback path is optional and enabled only when the surface usage includes
  `TRANSFER_SRC`; if a future surface does not expose it, present still works and
  `readback_available` is `false`. On this machine both RADV and llvmpipe expose
  it and every pixel was asserted.
- Linux is the only real Vulkan path exercised; no Windows/macOS/WASM GPU path.

## P9.3 update (2026-12-14)

The headless primitive described here is no longer a C shim. P9.3 deletes
`lang/libs/ui_gpu/src/vulkan_swapchain.c` (2,154 lines) and replaces it with
Chemical-only `lang/libs/ui_gpu/src/vulkan_swapchain.ch` on the shared
`vulkan_dyn.ch` core, keeping this packet's API, typed statuses and
acquire/clear/readback/present behavior. The P9.3 evidence
(`../P9.3/REPORT.md`) re-runs this path on RADV RENOIR and llvmpipe under TCC,
LLVM and ASAN. This packet remains `review`; P3.11 is still open.
