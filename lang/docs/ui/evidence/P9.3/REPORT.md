# P9.3 — Chemical-only Vulkan headless swapchain

**State:** done · **Date:** 2026-12-14 ·
**Base:** `c069fd7b7` · **Commit:** `4ec4c1104` · **Tag:** `ui-P9.3`.

## What changed

`lang/libs/ui_gpu/src/vulkan_swapchain.c` (2,154 lines) is deleted and its
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
headless swapchain primitive is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_swapchain.ch` | 1,622 | headless surface, swapchain, acquire, CLEAR, per-row readback, submit/fence, present, cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 1,507 | shared loader + Vulkan ABI subset + instance/device helpers (extended by this packet) |
| `lang/libs/ui_gpu/src/vulkan_offscreen.ch` | 1,046 | offscreen core, now resolving device entry points through the shared table |

The public surface is unchanged: `GpuSwapchainDesc`, `GpuSwapchainFrame`,
`GpuSwapchainStatus`, `GpuSwapchainSelection`, `GpuSwapchainFormat`,
`GpuSwapchainPresentMode`, `swapchain_present`, `swapchain_capabilities`,
`swapchain_available`, plus the `c_swapchain_*` mappings consumed by the other
GPU wrappers. `GpuProbe.renderer_implemented` remains `false`; no window/WSI or
acceleration is claimed.

No C/C++/Rust/JS/TS shim was added and no compiler feature was needed. The six
remaining GPU C shims (window, pipeline, texture, rect, glyph, image) are
untouched.

## Chemical-only mechanism

- The P9.1 loader is reused: `@extern @no_mangle dlopen/dlsym/dlclose` plus
  `unsafe (...) => ...` Vulkan function pointers.
- `vulkan_dyn.ch` now carries the P9.3 surface/swapchain Vulkan 1.0 records,
  entry-point types and constants. Every record is `@repr("C")`.
- Shared core additions used by both primitives:
  - `vk_create_instance` (loader API negotiation, extension list, instance
    creation and destroy resolution),
  - `VkDeviceFunctions` + `vk_load_device_functions` (one logical-device
    entry-point table, now also used by `vulkan_offscreen.ch`),
  - `vk_extension_present`, `vulkan_memory_type`, `vulkan_format_supported`,
    `copy_loader_path`, `resolve_*_proc`, `instance_proc_or_null`,
    `device_proc_or_null`, `loader_symbol_or_null`.
- `VkSwapchainContext` owns the surface, every device-level handle, the two
  semaphores, the fence and the resolved entry points. Its `@delete`
  destructor is the single cleanup path: unmap, idle, fence, semaphores,
  command pool, readback buffer/memory, framebuffer, image view, render pass,
  swapchain, device, then surface. `VkInstanceGuard` destroys the instance and
  `VkLoader` closes the loader in reverse declaration order.
- `vulkan_swapchain_layout_ok()` checks exact `sizeof`/`offsetof` for every
  record before any is handed to the loader; the swapchain test exercises it
  on every successful run.

### ABI decisions

- `VkHeadlessSurfaceCreateInfoEXT.sType` stays the runtime-verified
  **1000256000** (Vulkan loader 1.4.341 rejected the draft `1000258000`); the
  value is in `VkStructureType.HeadlessSurfaceCreateInfoExt` and in the layout
  guard path, never guessed.
- All surface/swapchain records keep their LP64 field order/width:
  `VkExtensionProperties` 260, `VkSurfaceCapabilitiesKHR` 52,
  `VkSurfaceFormatKHR` 8, `VkSwapchainCreateInfoKHR` 104,
  `VkPresentInfoKHR` 64, `VkHeadlessSurfaceCreateInfoEXT` 24,
  `VkSemaphoreCreateInfo` 24. Offset checks cover the pointer-bearing and
  extent fields (e.g. `surface` 24, `image_extent` 44,
  `p_queue_family_indices` 72, `old_swapchain` 96, `p_results` 56).
- Non-dispatchable handles are named `u64` aliases (`VkSurfaceKHR`,
  `VkSwapchainKHR`, `VkSemaphore`), which is the same LP64 representation as
  the Vulkan headers.
- The render pass uses `initialLayout = UNDEFINED`, `loadOp = CLEAR` and
  `finalLayout = TRANSFER_SRC_OPTIMAL` when readback is available (otherwise
  `PRESENT_SRC_KHR`), so the render pass performs the undefined-to-present
  transition exactly like the former C path. After the per-row copies, an
  explicit `TRANSFER_SRC_OPTIMAL -> PRESENT_SRC_KHR` barrier runs before
  `vkQueuePresentKHR`.
- Readback maps exactly `readback_bytes` (the actual extent byte count) rather
  than `VK_WHOLE_SIZE`, avoiding an unsuffixed 64-bit sentinel that TinyCC
  warns about. The mapped/invalidated region still covers the whole buffer.
- The Chemical API owns the pixel buffer, so the former caller-`capacity`
  check is gone; `readback_bytes` is still the actual extent byte count and is
  allocated before mapping.

## Real device results

`libvulkan.so.1.4.341`, Mesa 26.0.8. All successful runs assert
`all_pixels_equal(clear)`; BGRA8 image formats are swapped to RGBA bytes on
readback, RGBA8 is copied directly.

| run | device | software | image format | extent | images | acquire | present | readback |
|---|---|---|---:|---:|---:|---:|---:|---:|
| hardware | AMD Radeon Graphics (RADV RENOIR) | 0 | BGRA8 UNORM (44 / enum 1) | 320×200 | 5 | 1 (index 0) | 1 | 256,000 B |
| explicit RGBA8 | AMD Radeon Graphics (RADV RENOIR) | 0 | RGBA8 UNORM (37 / enum 2) | 8×8 | 5 | 1 (index 0) | 1 | 256 B |
| software | llvmpipe (LLVM 21.1.8, 256 bits) | 1 | BGRA8 UNORM (44 / enum 1) | 64×48 | 5 | 1 (index 0) | 1 | 12,288 B |
| capability | AMD Radeon Graphics (RADV RENOIR) | 0 | BGRA8 UNORM (44 / enum 1) | 4×4 | 5 | 1 (index 0) | 1 | 64 B |

Present mode is FIFO (raw 2 / enum 1) on both devices. Colour space is
`VK_COLOR_SPACE_SRGB_NONLINEAR_KHR` (0). The headless surface reports a
`0xFFFFFFFF` current extent, so the requested extent is used and clamped to the
surface min/max; the swapchain exposes 5 images on both drivers, agreeing with
`caps.minImageCount + 1`.

Timings (microseconds; TCC / LLVM / ASAN):

| run | init | acquire | submit (submit+wait) | present | readback | total |
|---|---:|---:|---:|---:|---:|---:|
| hardware 320×200 | 33,811 / 34,433 / 48,871 | 10 / 11 / 12 | 678 / 713 / 727 | 36 / 43 / 41 | 34,126 / 32,148 / 31,153 | 69,757 / 68,466 / 82,838 |
| explicit RGBA8 8×8 | 15,511 / 16,573 / 24,470 | 10 / 10 / 11 | 491 / 529 / 576 | 31 / 31 / 36 | 15 / 14 / 17 | 16,967 / 18,081 / 26,871 |
| software 64×48 | 28,910 / 30,341 / 59,869 | 2 / 2 / 3 | 208 / 237 / 292 | 34 / 30 / 51 | 66 / 33 / 56 | 29,244 / 30,666 / 60,339 |
| capability 4×4 | 17,154 / 17,810 / 26,081 | 11 / 11 / 11 | 508 / 770 / 571 | 33 / 33 / 38 | 22 / 22 / 28 | 18,510 / 19,495 / 28,581 |

`total_micros >= init_micros` holds in every run. Timings exclude resource
teardown (the destructor runs after the frame is assembled), as in P9.2.

Typed failure cases (TCC values; LLVM/ASAN identical statuses):

| case | status | acquired/presented | message |
|---|---|---|---|
| injected `skip_headless_ext` | `ExtensionUnavailable` (10) | 0 / 0 | `VK_EXT_headless_surface is unavailable` |
| injected `skip_surface_ext` | `ExtensionUnavailable` (10) | 0 / 0 | `VK_KHR_surface is unavailable` |
| injected `skip_swapchain_ext` | `ExtensionUnavailable` (10) | 0 / 0 | `VK_KHR_swapchain is unavailable (injected skip)` |
| injected `inject_no_present` | `PresentUnsupported` (11) | 0 / 0 | `no graphics queue family supports presentation to the headless surface` |
| missing loader path | `LoaderUnavailable` (1) | 0 / 0 | `requested Vulkan loader path could not be loaded` |
| device index 99 | `NoDevice` (4) | 0 / 0 | requested index not found |
| zero width | `InvalidArgument` (22) | 0 / 0 | `width and height must be non-zero` |

`no-headless-ext` and `no-swapchain-ext` also assert the pixels vector is empty;
`no-present` asserts no image was acquired and `vkQueuePresentKHR` was not
reached.

## Tests

`--filter swapchain` is new (dispatcher in `lang/tests/ui/src/main.ch`,
whitelist/PASS line in `scripts/ui-test.sh`) and runs the existing real
`gpu_tests::swapchain_real()` checks directly. `--filter gpu` still runs the
full GPU suite (probe, offscreen, swapchain, window, pipeline, texture, quad,
glyph, image).

| command | result | log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter swapchain` | PASS | `logs/swapchain-tcc.log` |
| `scripts/ui-test.sh --llvm --filter swapchain` | PASS | `logs/swapchain-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter swapchain` | PASS | `logs/swapchain-asan.log` |
| `scripts/ui-test.sh --tcc --no-build --filter gpu` | PASS | `logs/gpu-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter gpu` | PASS | `logs/gpu-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter gpu` | PASS | `logs/gpu-asan.log` |
| `scripts/ui-test.sh --tcc --no-build --filter offscreen` | PASS | `logs/offscreen-tcc.log` |
| `scripts/ui-test.sh --llvm --no-build --filter offscreen` | PASS | `logs/offscreen-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter offscreen` | PASS | `logs/offscreen-asan.log` |
| `quad`, `gpu_glyph`, `gpu_image`, `pipeline`, `texture` on TCC | PASS | `logs/*-tcc.log` |
| `quad`, `gpu_glyph`, `gpu_image`, `pipeline`, `texture` on LLVM | PASS | `logs/*-llvm.log` |
| `scripts/ui-lint.sh` | see `logs/verification.log` | `logs/verification.log` |
| `scripts/ui-api-index.sh --check` | see `logs/verification.log` | `logs/verification.log` |
| `scripts/ui-catalog.sh --check` | see `logs/verification.log` | `logs/verification.log` |
| `scripts/ui-docs-check.sh --full` | see `logs/verification.log` | `logs/verification.log` |
| `scripts/ui-verify.sh --packet P9.3` | see `logs/verification.log` | `logs/verification.log` |

No swapchain C file remains and `lang/libs/ui_gpu/chemical.mod` has no
`vulkan_swapchain.c` link entry:

```
$ git ls-files | grep -E 'vulkan_swapchain\.c$'   # no output
$ grep 'swapchain' lang/libs/ui_gpu/chemical.mod   # no output
```

## Documentation / manifests

- `lang/docs/ui/CHEMICAL_ONLY.md`: swapchain moved to the migrated list and out
  of the debt table; the remaining-shim count is six; P9.3 marked done in the
  packet plan.
- `lang/docs/ui/STATUS.md` (and regenerated `STATUS.json`): P3.10/P3.11 notes
  record the P9.3 Chemical port, a P9.3 row was added, and P3.11 stays
  `review`.
- `lang/docs/ui/packets/P3.11b.json` notes record the P9.3 port; historical
  manifests that listed the now-deleted `vulkan_swapchain.c` as an artifact
  (`P3.11`, `P3.11b`, `P3.11e`) were updated so `ui-verify --self-test` keeps
  validating every packet.
- `lang/docs/ui/packets/P9.3.json` records this packet and its evidence.

## Limits / remaining risks

- Headless only: `VK_EXT_headless_surface` + `VK_KHR_swapchain`; no window,
  Wayland/X11 WSI, resize recreation, or native presentation surface. The
  headless presentation engine is a no-op by Vulkan specification — the
  acquire/submit/present calls and their results are real, but nothing is
  displayed.
- Linux/BSD only (`dlopen`), matching P9.1/P9.2/P3.11b.
- The primitive acquires and presents exactly one image per call; it does not
  loop frames, recreate on `OUT_OF_DATE`, or supervise resize. `OUT_OF_DATE`
  is a typed `AcquireFailed`/`PresentFailed`; `SUBOPTIMAL` succeeds, matching
  the former C path.
- Readback is per-row into a tightly packed buffer; the row pitch is assumed
  equal to `extent_width * 4`, which the copy region's `bufferRowLength = 0`
  (tightly packed) guarantees.
- `total_micros` excludes teardown; the former C path included it. Every
  measured run still satisfies `total >= init`.
- Six GPU C shims remain migration debt (`window`, `pipeline`, `texture`,
  `rect`, `glyph`, `image`) plus three UI CPU shims (`raster_simd`,
  `image_simd`, `shaping_ext`). P9.4 is next.
- `renderer_implemented` remains `false`; this packet does not make the UI
  renderer or claim acceleration. P3.11 remains review.
