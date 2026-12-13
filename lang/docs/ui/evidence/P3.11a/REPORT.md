# P3.11a — Vulkan offscreen clear + render + readback

**State:** review · **Date:** 2026-12-13 · **Tree:** `main` · **Commit:** `4591b9ca2` · **Tag:** `ui-P3.11a`.

## What is implemented

`lang/libs/ui_gpu/src/vulkan_offscreen.c` + `.ch` add a real, header-free Vulkan
offscreen primitive. No Vulkan development package is required: the shim
declares its ABI subset and `dlopen`s `libvulkan.so.1` (with
`/nonexistent/...` injection for typed failure tests).

On a call it:

1. Creates an instance and enumerates physical devices.
2. Selects a device with a graphics queue using a typed selector:
   `Auto` (hardware preferred; software only when `allow_software` is set),
   `Hardware`, `Software`, or `Index`.
3. Creates a logical device and graphics queue.
4. Creates a **320×200 (or caller size) RGBA8/BGRA8** device-local image, image
   view, render pass with `loadOp = CLEAR`, framebuffer, command pool/command
   buffer, host-visible readback buffer and fence.
5. Records an `UNDEFINED → COLOR_ATTACHMENT_OPTIMAL` barrier, the clear render
   pass, a `COLOR_ATTACHMENT_OPTIMAL → TRANSFER_SRC_OPTIMAL` barrier, then
   image-to-buffer copies.
6. Submits to the graphics queue, waits on the fence (5 s timeout), maps and
   invalidates the readback memory, converts BGRA8 images to tightly packed
   RGBA8, and copies into the caller buffer.
7. Destroys the fence, command pool, buffer/memory, framebuffer, image view,
   render pass, image/memory, device and instance (and closes the loader) on
   **every** success/error path.

The Chemical API (in `ui_gpu`) is:

```chemical
public enum GpuOffscreenStatus {
    Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
    UnsupportedPlatform, InternalError, DeviceFailed, QueueFailed,
    MemoryFailed, ImageFailed, RenderPassFailed, FramebufferFailed,
    CommandFailed, SubmitFailed, FenceFailed, ReadbackFailed, InvalidArgument
}
public enum GpuOffscreenSelection { Auto, Hardware, Software, Index }
public enum GpuOffscreenFormat { Auto, Rgba8Unorm, Bgra8Unorm }

public func offscreen_clear(desc : &GpuOffscreenDesc) : GpuOffscreenImage
public func offscreen_capabilities(selection : GpuOffscreenSelection,
                                   allow_software : bool) : GpuOffscreenImage
public func offscreen_available(selection : GpuOffscreenSelection,
                                allow_software : bool) : bool
```

`GpuOffscreenImage` reports status, width/height, actual image format, device
name/index, software flag, graphics queue family/count, memory type, byte count,
init/render/readback/total microseconds, the RGBA8 pixel vector, and a typed
message. The tests assert **every pixel** equals the requested clear color.

## Real devices and formats

Vulkan loader: `libvulkan.so.1` **1.4.341** (Mesa **26.0.8-1ubuntu0.3**).

| device | type | API | graphics queue | role in tests |
|---|---|---|---|---|
| `AMD Radeon Graphics (RADV RENOIR)` | integrated hardware | 1.4.335 | family 0, 5 queues | `Auto`/`Hardware` |
| `llvmpipe (LLVM 21.1.8, 256 bits)` | software | 1.4.335 | family 0, 1 queue | explicit `Software` |

Image formats: Vulkan `VK_FORMAT_R8G8B8A8_UNORM` (37) and
`VK_FORMAT_B8G8R8A8_UNORM` (44). Both read back as tightly packed RGBA8; the
BGRA8 image is byte-swapped during readback. Tests cover 320×200, 37×23, 31×17,
16×8 and 4×4.

## Verification

| command | result |
|---|---|
| `scripts/ui-test.sh --tcc --filter gpu` | **PASS**; real probe + offscreen clear/readback on RADV and llvmpipe |
| `scripts/ui-test.sh --llvm --filter gpu` | **PASS**; same real device path |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --filter gpu --sanitize=address,undefined` | **PASS**; no ASAN/UBSAN report |
| `clang -fsanitize=address,undefined` C-shim driver (`shim-asan.log`) | **PASS** with `detect_leaks=0`; RADV 320×200, llvmpipe 32×16, bad-select path |
| C-shim driver with LeakSanitizer (`shim-asan-leak.log`) | only 128 bytes in 1 allocation, from the Vulkan loader (`pthread_once`/`<unknown module>`); no shim allocation leaks |
| `scripts/ui-api-index.sh --check` | **PASS** (548 declarations) |
| `scripts/ui-lint.sh`, `scripts/ui-catalog.sh --check`, `scripts/ui-docs-check.sh`, `scripts/ui-verify.sh --self-test` | **PASS** (see final verification below) |

Logs in this directory: `gpu-tcc.log`, `gpu-llvm.log`, `gpu-asan.log`,
`gpu-asan-leak.log`, `shim-asan.log`, `shim-asan-leak.log`,
`environment.txt`, and `verification.log` (lint/API/catalog/docs/verify
commands and results).

### Exact observed timings (one run; varies by machine)

Representative TCC `--filter gpu` run (LLVM is within a few ms; exact numbers in
the logs):

| selection | image | init | render (submit+fence) | readback | total |
|---|---|---|---|---|---|
| RADV `Auto` | 320×200 RGBA8 | 15.295 ms | 1.032 ms | 1.574 ms | 17.902 ms |
| RADV `Hardware` | 37×23 RGBA8 | 15.247 ms | 0.782 ms | 0.036 ms | 16.065 ms |
| RADV `Hardware` | 31×17 BGRA8 | 14.416 ms | 0.779 ms | 0.272 ms | 15.467 ms |
| llvmpipe `Software` | 16×8 RGBA8 | 25.739 ms | 0.227 ms | ~0 ms | 25.967 ms |
| RADV capability | 4×4 RGBA8 | 15.596 ms | 0.739 ms | 0.012 ms | 16.347 ms |

Across repeated runs init is ~14–18 ms on RADV and ~25–30 ms on llvmpipe;
render (submit+fence) is ~0.2–1.0 ms; readback is 0.01–1.8 ms (larger images
dominate).

Pixel parity: 64,000/64,000 pixels exact at 320×200; 851/851 RGBA8, 527/527
BGRA8, 128/128 software, and 16/16 capability. The typed bad-loader request
returned `LoaderUnavailable`, an out-of-range device index returned `NoDevice`,
and the zero-size request returned `InvalidArgument`, all with no pixels and no
fake device.

## ASAN / leak note

The LLVM ASAN+UBSAN run is clean. With LeakSanitizer enabled, the process still
reports **1,634 bytes in 14 allocations**, all from the Vulkan loader/driver
loader initialization (`pthread_once`, `<unknown module>` in the loader), not
from this shim. `gpu-asan-leak.log` records that exact result; the accepted run
uses `ASAN_OPTIONS=detect_leaks=0` and is documented here rather than hiding a
driver leak. The standalone C-shim ASAN driver is likewise clean with
`detect_leaks=0`.

## Limits (not claimed)

- **No UI renderer**: no display-list frame, quads, glyphs, images, clips,
  layers, shadows, or CPU/GPU pixel parity.
- **No swapchain, surface, present, vsync, or window integration.**
- **No shaders or pipelines**: the render pass only clears; there is no
  SPIR-V/pipeline cache path.
- **No device-loss recovery**, adapter removal handling, or GPU benchmarks/CI
  claims (P3.14/P3.15).
- `GpuProbe.renderer_implemented` stays `false`; `Renderer.Gpu`/`Auto` still
  resolve to CPU with `RendererPending`. This packet does not claim
  acceleration.
- The readback splits the image-to-buffer copy into one row per
  `VkBufferImageCopy`. A single multi-row region transferred only row 0 on the
  RADV RENOIR driver used for verification; the per-row form is exact on both
  RADV and llvmpipe. This is still one image/buffer/barrier/submit.
- The LLVM backend sign-extended direct `u8 → float` casts when this packet was
  written (`Color.rgba(64,128,192,255)` reached Vulkan as negative channels).
  Fixed at the root in `compiler/CodegenMir.cpp`: integer→float now uses
  UIToFP for unsigned sources (and float→integer uses the destination
  signedness), with four compiler regressions in
  `lang/tests/src/basic/numeric_casts.ch`. The binding’s u32 conversion remains
  harmless/compatible.
- Linux is the only real Vulkan path exercised; no Windows/macOS/WASM GPU path.
