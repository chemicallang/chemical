# Chemical UI — host, present, input, and platform contract

**Status:** normative, v1 · **Date:** 2026-11-27 · **Implemented hosts:** Linux
GTK3 and Windows Win32 (see [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md)); macOS
and WASM hosts are planned.
**Companions:** [`CONTRACTS.md`](CONTRACTS.md) §1/§9, [`API.md`](API.md) §1,
[`EXECUTION.md`](EXECUTION.md) P3.1–P3.9.

The core is pure Chemical. Hosts own only windowing, surfaces, input, IME,
clipboard, present, native menus/dialogs/notifications, and a11y bridges. No host
may contain layout/widget/text logic.

---

## 1. Units and coordinates

- Layout, hit testing, style, events: **logical points** (`float`). App-facing
  `UiEvent.local_x/local_y`, semantic bounds, debug input coordinates and
  `HitResult.bounds` are logical.
- Surfaces, rasterization, OS input: **physical pixels** (`i32`).
- Exactly one conversion boundary: `physical = floor(logical * scale)` (and
  `scale = physical / logical` from the OS). Input divides/rounds at the same
  boundary. Never mix units in one API.
- Display hit records store both logical `rect` and device `device_rect`
  (the root transform carries the scale). `headless_hit_current` /
  `headless_hit_focusable_current` convert the incoming logical point to device
  space (`point * frame.scale`, invalid scale treated as 1) before
  `ui_internal::hit_test`; `HitResult.device_bounds` stays device-space while
  `UiEvent.local_x/local_y` stays logical. Native hosts divide OS device input
  once in `map_window_event`; semantic/a11y/debug centers inject logical
  coordinates and never pre-multiply by scale.
- `HitRecord`/`HitResult` carry the resolved hover `Cursor`. `PaintProps.cursor`
  comes from `Style.cursor` (default Arrow); explicit non-Arrow style cursors
  win. Otherwise the display resolves role defaults: TextField,
  MultilineTextField, SearchBox, Combobox, Spinbutton → IBeam; Slider →
  ResizeEW; Button, Checkbox, Radio, Switch, Link, MenuItem, Tab, Option,
  Listbox, text-input controls and interactive/command targets → Hand; disabled
  and non-interactive targets → Arrow. Hit-testing a miss yields Arrow.
- Rect convention: half-open `[x, x+w) × [y, y+h)`; pixel centres at +0.5.
- `Viewport.size` is logical; `Surface.width/height` physical; `stride` bytes.

---

## 2. Presenter / surface ABI — FROZEN

```chemical
public struct SurfaceDesc {
    var width : u32          // physical
    var height : u32
    var stride : u32         // bytes per row, >= width*bpp
    var format : SurfaceFormat
}

public enum SurfaceFormat {
    Bgra8Premul,             // Win32 DIB, X11 XShm, Cocoa BGRA
    Rgba8Premul,             // Wayland wl_shm, WASM ImageData
    Rgba8SrgbPremul          // optional GPU readback
}

public struct Surface<'a> {
    var desc : SurfaceDesc
    var bytes : usize
    var data : *mut u8
    // lifetime ties the buffer to the presenter borrow; cannot be retained
}

public interface Presenter {
    // OS-backed buffer; lifetime-bound to this borrow. Do not retain.
    func acquire<'a>(&'a mut self, desc : SurfaceDesc) : Result<Surface<'a>, UiError>
    func present(&mut self, damage : &[Rect]) : Result<std::Unit, UiError>
    func resize(&mut self, width : u32, height : u32, scale : float) : Result<std::Unit, UiError>
    func request_frame(&mut self)        // maps to queue_draw / InvalidateRect / setNeedsDisplay / rAF
    func set_cursor(&mut self, c : Cursor)
    func set_ime_rect(&mut self, r : Rect)
}
```

Rules:

- `acquire` validates `stride >= width*4` and `stride*height <= bytes` with
  checked `u64`; mismatch returns `UiError.Surface`. The rasterizer bounds-checks
  each row.
- `acquire` returns a writable OS-backed buffer (XShmImage, `wl_shm` pool,
  `CreateDIBSection`, `CGContext`/`CALayer` backing, WASM `ImageData`). The
  rasterizer writes directly into it; no extra full-frame copy on the CPU path.
- Double-buffer: two full-size surfaces (front/back) plus damage tracking. A
  1080p RGBA8 surface is 8.3 MB; two is 16.6 MB, so the **empty-window PSS budget
  is measured at 960×640** (2.46 MB each), not 1080p. 4K uses a GPU/persistent
  scene texture; document the memory.
- `present(damage)` presents only the damaged rects where the platform supports
  it; otherwise it copies the full buffer and says so in `HostCaps`.
- `request_frame` is the only wake path. It must not spin. Idle means no timer,
  no rAF, no repaint.
- A host that cannot provide partial present reports `HostCaps.partial_present =
  false`; the runtime then uses full-surface damage policy.
- On resize/DPI change: drain input, recreate buffers, deliver `Resize`/
  `DpiChange`, request one view + full repaint. Swapchain out-of-date/occluded/
  minimized states are explicit; no present while minimized.
- On close: deliver `on_close`; if vetoed, keep the window; if allowed, stop
  input, cancel timers/animations/async image/font work, drain protocol, destroy
  surfaces, then exit. No callbacks after shutdown.

```chemical
@direct_init
public struct HostCaps {
    var partial_present : bool; var vsync : bool; var multi_window : bool
    var ime : bool; var clipboard_images : bool; var drop_files : bool
    var native_menus : bool; var notifications : bool; var a11y : bool
}
```

`HostCaps` is exposed through `app.info`; apps degrade explicitly.

### 2.1 GPU presenter

GPU is a separate presenter over the same display list:

- `GpuPresenter` owns a swapchain (2–3 images), a **persistent scene texture**
  (RGBA8/SRGB, full window), and a `frames_in_flight` ring. Damage is rendered
  into the scene texture; the scene texture is blitted to the swapchain. If the
  platform supports partial present, blit only damage; otherwise blit full and
  report `HostCaps.partial_present = false`.
- Swapchain states: acquire → render → present; on `OUT_OF_DATE`/resize/DPI/
  occlusion, recreate; minimized = no present; device loss = recreate resources
  and re-upload atlas; 2 failures → CPU fallback.
- Formats: BGRA8/RGBA8 UNORM (sRGB encoded), R8 atlas; pipelines cached on disk.
- Shaders: Vulkan SPIR-V, Metal MSL/Metallib, WebGPU WGSL; **WebGL2 GLSL ES 3.0
  is a committed fallback** (or remove WebGL2 from P3.13). Shader artifacts are
  built once and committed; no runtime shader compilation on Vulkan.
- `Renderer.Auto` uses GPU only when a backend is linked, the window is ≥
  1024×768, and the scene is not in deterministic/headless mode; otherwise CPU.
- GPU memory accounting is per window and includes scene + swapchain + atlas +
  layers; budgets in `BENCHMARKS.md` §2.6.

---

### 2.2 GPU backend interface and selection (P3.10)

`ui_gpu` is the public backend interface. Its `probe()` is a real loader probe:
on Linux it `dlopen`s `libvulkan.so.1` (falling back to `libvulkan.so`) and uses
only `dlsym` entry points, so building the UI needs no Vulkan headers or
development package. It creates a temporary `VkInstance`, enumerates every
physical device, and reads API version, device type, vendor/device/driver ids,
queue families, device-local/total memory, and texture/framebuffer limits. The
probe itself never creates a device, swapchain, image, pipeline, or fence. The
separate P3.11a offscreen primitive (below) does create a logical device and
image, but it is not part of `probe()` and is not the UI renderer.

```chemical
public namespace ui_gpu {
    public enum GpuDeviceKind { Other, Integrated, Discrete, Virtual, Software }
    public enum GpuProbeStatus {
        Ok, LoaderUnavailable, InstanceFailed, EnumerateFailed, NoDevice,
        UnsupportedPlatform, InternalError, NotProbed
    }
    public enum GpuSelectionStatus { Cpu, Gpu, CpuFallback }
    public enum GpuFallbackReason {
        None, RequestedCpu, Headless, LoaderUnavailable, InstanceFailed,
        EnumerateFailed, NoDevice, PreferenceUnavailable, SoftwareDisallowed,
        BackendUnsupported, RendererPending, SmallWindow, AutoCpu
    }

    public func probe() : GpuProbe
    public func select(renderer : Renderer, backend : GpuBackend,
        preference : GpuPreference, allow_software : bool, headless : bool,
        width : i32, height : i32, probe_result : &GpuProbe) : GpuSelection
    public func resolve(options : &Options) : GpuSelection
    public func apply_to_frame(sel : &GpuSelection, frame : &mut FrameInfo)
    public func capabilities(device : &GpuDeviceInfo) : GpuCapabilities
    public func warning_message(sel : &GpuSelection) : string

    public interface GpuBackendApi { /* device/queue/swapchain/buffer/texture/
        sampler/pipeline/fence descriptors; implemented by P3.11 */ }
}
```

Selection rules:

- `Renderer.Cpu` never probes and never selects GPU.
- `Renderer.Gpu` tries `GpuBackend.Vulkan` (or `Auto`) and falls back to CPU on
  loader/instance/enumeration failure, no device, preference miss, disallowed
  software, or a backend that is not linked. The fallback is `CpuFallback` with
  `warning = true`, a typed `GpuError`, and `accelerated = false`.
- `Renderer.Auto` uses GPU only when a renderer exists, a non-software device
  matches the preference, the window is at least 1024×768, and the mode is not
  headless. Otherwise it uses CPU without an error (it is documented as silent).
- `GpuPreference.Software` requires `allow_software_gpu`; lavapipe/llvmpipe are
  reported as `GpuDeviceKind.Software`, `software = true`, and
  `accelerated = false`. A software device is never described as hardware.
- `Gpu` in headless mode falls back to CPU with a typed `HeadlessUnsupported`
  error; deterministic/headless runs remain CPU.
- `FrameInfo.renderer`/`gpu_backend` and `FrameStats.renderer`/`gpu_backend`
  carry the effective selection. The GTK host applies the same resolution before
  building its frame and prints the visible warning for an explicit failed GPU
  request. P3.10 has no GPU renderer, so on a machine with a real Vulkan device
  the probe reports it (`RendererPending`) but the effective renderer is still
  CPU; the CPU raster/present path is unchanged.
- If the loader/ICD is unavailable, tests print `BLOCKED` with the typed reason,
  not a pass-as-GPU claim.

Resource descriptors (`DeviceDesc`, `QueueDesc`, `SwapchainDesc`, `BufferDesc`,
`TextureDesc`, `SamplerDesc`, `PipelineDesc`, `FenceDesc`) and `GpuBackendApi`
are declarations for P3.11. Device loss is represented by `GpuError.DeviceLost`
and `DeviceLossEvent`; recovery, parity, and swapchain recreation remain P3.14.

#### P3.11a offscreen clear + render + readback

`ui_gpu` exposes a real, header-free offscreen primitive independent of the UI
renderer. It `dlopen`s the loader, creates an instance and a logical device with
a graphics queue, creates one device-local RGBA8/BGRA8 image, a render pass whose
only operation is `loadOp = CLEAR`, a framebuffer, a command pool/buffer, and a
host-visible readback buffer. It records an image-layout barrier, the render
pass and a transfer barrier, submits to the graphics queue, waits on a fence
(5 s timeout), copies the image to the buffer one tightly packed row per
`VkBufferImageCopy`, maps/invalidates it, and returns exact RGBA8 bytes plus
width, height, format, device name, queue family, memory type and timings. Every
object and the device/instance are destroyed on success and on every error path.

`offscreen_clear(&GpuOffscreenDesc)` is the render/readback call.
`offscreen_capabilities(selection, allow_software)` runs a real 4×4
clear/readback to report availability without touching
`GpuProbe.renderer_implemented`; `offscreen_available(...)` is the boolean form
of the same real check. `GpuOffscreenSelection` is typed:
`Auto` (hardware preferred, software only when allowed), `Hardware`,
`Software`, and `Index`. `GpuOffscreenStatus` distinguishes loader, instance,
enumeration, device, queue, memory, image, render-pass, framebuffer, command,
submit, fence and readback failures; `InvalidArgument` rejects bad sizes and
buffers without doing Vulkan work.

This is **not** the UI renderer: there are no shaders, pipelines, swapchain,
present, UI frame, or acceleration claims. Those stay P3.11b/P3.11c/P3.11. The
readback uses per-row copy regions because a single multi-row
`VkBufferImageCopy` transferred only row 0 on the RADV RENOIR driver used for
verification; the per-row form is exact on both RADV and llvmpipe.

The real offscreen tests used Vulkan loader 1.4.341, RADV RENOIR (hardware,
graphics family 0) and llvmpipe (software, graphics family 0), 320×200 and
smaller images, both RGBA8 and BGRA8 image formats, and asserted every returned
pixel. P3.10's selection still reports `RendererPending` and never claims
acceleration.

#### P3.11b headless surface + swapchain + present

`ui_gpu` also exposes a real headless-surface/swapchain primitive. It creates an
instance with `VK_KHR_surface` and `VK_EXT_headless_surface`, creates a
`VkHeadlessSurfaceCreateInfoEXT` surface (verified structure type
`1000256000` against loader 1.4.341), selects a device with a graphics+present
queue family via `vkGetPhysicalDeviceSurfaceSupportKHR`, enables
`VK_KHR_swapchain`, creates a swapchain, acquires one image, clears it through a
render pass, optionally reads it back with per-row image-to-buffer copies, and
calls `vkQueuePresentKHR` on the present queue before waiting idle. The headless
presentation engine is a no-op by specification; the acquire/render/submit
present calls are real and failures are typed. `GpuSwapchainFormat` accepts
BGRA8/RGBA8 UNORM or sRGB, with UNORM preferred for exact readback. Present mode
`Auto` prefers FIFO when the surface exposes it, else the first supported mode.
The API reports the actual format, extent, image count, present mode, queue
families, acquired/presented counts and phase timings.

`swapchain_present(&GpuSwapchainDesc)` is the render/readback/present call.
`swapchain_capabilities(selection, allow_software)` runs the same path at 4×4;
`swapchain_available(...)` is the boolean form. Typed failures cover loader,
instance, enumeration, device, headless-surface, swapchain-extension,
swapchain, acquire, present, memory, image, render-pass, framebuffer, command,
submit, fence, readback and invalid-argument cases. Injected
`skip_surface_ext`/`skip_headless_ext`/`skip_swapchain_ext` and
`inject_no_present` test the no-extension/no-present paths without producing a
fake success.

This remains **not** shaders, pipelines, a UI frame, or an acceleration claim.
`GpuProbe.renderer_implemented` stays `false`; SPIR-V/pipelines, display-list
frames, CPU/GPU parity, device loss and GPU benchmarks remain P3.11/P3.14/P3.15.
Verified on Vulkan loader 1.4.341, RADV RENOIR (hardware) and llvmpipe
(software): 320×200/64×48/4×4 plus an explicit 8×8 RGBA8 run, five swapchain
images, FIFO, one acquired and one presented image per run, and every readback
pixel exact.

#### P3.11c native window surface + swapchain + present

P3.11c adds real window WSI on top of P3.11b. `ui_gpu::window_present` takes a
`GpuWindowDesc` carrying the live GTK/GDK window's native handles: a Wayland
`wl_display` + `wl_surface` (preferred; `VK_KHR_wayland_surface`) or an X11
`Display` + XID (`VK_KHR_xlib_surface`). The handles are read from the real
window with the additive `ui_native::gtk_native_window_handles` helper
(`gdk_wayland_display_get_wl_display`/`gdk_wayland_window_get_wl_surface`, or
`gdk_x11_display_get_xdisplay`/`gdk_x11_window_get_xid`); nothing is fabricated.
`ui_native::gtk_native_wait_mapped` pumps GTK until the toplevel is
realized/mapped, and `gtk_native_make_translucent` clears the GDK opaque region.

The shim queries the surface capabilities/formats/present modes, picks a
graphics+present queue family with `vkGetPhysicalDeviceSurfaceSupportKHR`,
creates the swapchain at the actual `currentExtent` (or the requested size when
the surface reports `0xFFFFFFFF`), acquires an image, clears it through a real
render pass, optionally reads it back before present, submits with
semaphores/fence, and calls the real `vkQueuePresentKHR`. `SUBOPTIMAL_KHR` is
accepted and counted; `OUT_OF_DATE_KHR` recreates the swapchain once or returns a
typed failure; a present error is never success. A fixed HiDPI X11 `currentExtent`
larger than the requested logical size returns `BufferTooSmall` with the actual
extent, and the wrapper grows the readback buffer and retries the whole real
path once. The API reports backend, surface-extension availability, actual
extent/format/color space/present mode/composite alpha, image count,
acquired/presented frame counts, OUT_OF_DATE/SUBOPTIMAL/recreation counts,
readback bytes, phase timings and the raw last present result.

The hidden test creates a zero-opacity undecorated GTK toplevel, waits for it to
map, and presents 3 frames (configurable up to 64 for audits). On this Wayland
host GDK window opacity does **not** hide a Vulkan-presented buffer (an opaque
audit frame is visible), so the default test clears to transparent
pre-multiplied `(0,0,0,0)` and clears the GDK opaque region; a 64-frame
transparent audit left the desktop screenshot byte-identical. On X11 the
window-manager opacity does hide an opaque audit frame. The opaque audit is
opt-in via `CHEMICAL_UI_GPU_WSI_OPAQUE=1`. Both Wayland and X11 paths (X11 under
`GDK_BACKEND=x11` on XWayland) are tested on Vulkan loader 1.4.341 / RADV
RENOIR: 320×200 Wayland (BGRA8 UNORM, FIFO, 4 images, 3/3 presented, 256,000
readback bytes) and 640×400 X11 (OPAQUE composite, 4 images, 3/3 presented,
1,024,000 readback bytes), every readback pixel exact. `renderer_implemented`
stays `false`; this is not the UI renderer.

#### P3.11d graphics pipeline (SPIR-V modules + draw)

P3.11d adds a real graphics pipeline on top of the offscreen primitive. The
shader modules are built by the Chemical-only SPIR-V generator in
`lang/tools/ui_shader_gen` (named builder/assembler, no GLSL source and no
`glslc`); `scripts/ui-gpu-shaders.sh` runs that generator to produce the
committed `.spv` binaries, `SHA256SUMS`, and the generated Chemical module
`lang/libs/ui_gpu/src/spirv_embed.ch` (words + byte/FNV-1a constants), and
validates with optional `spirv-val`. There is no runtime shader compilation and
no Vulkan development package is needed.

`ui_gpu::pipeline_draw` creates two real `VkShaderModule`s from the embedded
bytes, a pipeline layout with a 16-byte fragment-stage push-constant tint, a
one-attachment RGBA8/BGRA8 render pass, and a graphics pipeline (triangle list,
static viewport/scissor, no vertex bindings). It records the fullscreen triangle
via `gl_VertexIndex`, pushes the tint and calls `vkCmdDraw(cmd, 3, 1, 0, 0)`,
then copies the rendered image into a host-visible buffer and returns tightly
packed RGBA8. The fragment shader emits exact quadrants (top-left red,
top-right green, bottom-left blue, bottom-right white) multiplied by the tint,
so the test proves the draw and the pipeline layout are real; the CLEAR color is
only the attachment `loadOp`. `pipeline_capabilities` runs the same path at
16×16. Typed statuses cover loader/instance/device/queue/memory/image/render
pass/framebuffer/command/submit/fence/readback, plus `ShaderModuleFailed`,
`PipelineLayoutFailed`, `PipelineFailed`, `DrawFailed` and `ShaderInvalid`; a
deliberately corrupted SPIR-V exercises the shader failure. `renderer_implemented`
stays `false`; this is not a UI display-list frame or an acceleration claim.

The shim is header-free with respect to Vulkan (manual ABI + `dlopen`). A
pre-existing `VK_IMAGE_TYPE_2D` constant of `0` (1D) in the offscreen shim was
fixed to `1`; RADV correctly reports a `width*4` requirement and transfers only
row 0 for a 1D image, which the earlier all-clear tests could not detect.

The real probe on the P3.10 host reported Vulkan loader 1.4.341, an AMD Radeon
Graphics (RADV RENOIR) integrated device (API 1.4.335, graphics queue family 0),
and llvmpipe (LLVM 21.1.8) marked software. The AMD device is reported as
`RendererPending`, not as active acceleration.

#### P3.11e UI frame texture upload + sample + readback/present

P3.11e uploads an exact CPU RGBA8 UI frame into a device-local Vulkan sampled
image and draws it through a textured fullscreen pipeline. The textured shader
pair is defined in the Chemical generator (`lang/tools/ui_shader_gen`); the
committed `.spv` files are produced by `scripts/ui-gpu-shaders.sh` and embedded
through the generated Chemical `spirv_embed.ch` module. The fragment stage
samples a combined-image-sampler with a nearest/clamp sampler and writes the
sampled color to the attachment; there is no CPU copy and no synthetic pixel.

`ui_gpu::texture_sample(&GpuTextureDesc, &[u8])` copies the caller's bytes into a
host-visible staging buffer, calls `vkCmdCopyBufferToImage`, transitions the
image to `SHADER_READ_ONLY_OPTIMAL`, creates a 1-binding descriptor set and a
graphics pipeline with a static viewport/scissor, calls `vkCmdDraw(3,1,0,0)`,
and either copies the offscreen/swapchain image into a host-visible readback
buffer or presents the real swapchain image with `vkQueuePresentKHR`. Targets are
`Offscreen` (readback required), `Headless` (`VK_EXT_headless_surface` +
`VK_KHR_swapchain`) and `Window` (real Wayland/X11 surface from caller handles).
The texture format may be RGBA8 or BGRA8; BGRA8 upload bytes are swapped so the
sampled logical RGBA values match the CPU frame. Window/headless targets report
the actual surface extent, present mode and frame counts; a fixed HiDPI extent
returns `BufferTooSmall` and the wrapper retries once at the real size.

Typed statuses cover size/overflow, upload, sampler, descriptor, pipeline
layout/pipeline, shader module, render pass/framebuffer/command/submit/fence,
readback, surface/swapchain extension availability, acquire/present and draw.
The hidden-window test is opt-in (`CHEMICAL_UI_GPU_TEXTURE_WINDOW=1`) and
presents a fully transparent frame on a zero-opacity, undecorated GTK window, so
the desktop never flashes. The default UI-frame test is offscreen readback only.
`renderer_implemented` stays `false`; P3.11e is texture upload/sampling, not UI
display-list GPU rasterization or acceleration.

On the P3.10 host the real UI frame (a 220×140 `ui_kit` scene) is rasterized by
the CPU pipeline, decoded from the lossless PNG (stored-block RGBA8), uploaded,
sampled and read back with `diff=0` on both RADV RENOIR and llvmpipe; the
readback PNG is byte-identical to the CPU PNG. Synthetic RGBA8/BGRA8 patterns
including 1×1 and non-power-of-two sizes also read back with `diff=0`, and a
37×23 headless swapchain presents 1 and 3 frames with exact readback.

## 3. Per-platform mechanisms (v1)

| Platform | Window | Surface/present | Frame trigger | Input | IME |
|----------|--------|-----------------|---------------|-------|-----|
| Linux GTK3 | `GtkWindow` + `GtkDrawingArea` | `cairo_image_surface_create_for_data` on the drawing area's draw signal; XShm on X11 if used | `gtk_widget_queue_draw_area` | GDK events + raw XInput | `GtkIMContext` |
| Linux raw X11/Wayland | XCB/xdg-shell + `wl_shm` | XShm / `wl_shm` buffer + damage | `XSendEvent`/`wl_surface_damage_buffer` + frame callback | XInput2/libinput | `zwp_text_input_v3`/GTK fallback |
| Windows | Win32 `HWND` | `CreateDIBSection` + `BitBlt`/`StretchDIBits` | `InvalidateRect`/`WM_PAINT` | `WM_POINTER`/`WM_INPUT` | `WM_IME_*` + Imm32 |
| macOS | `NSWindow` + `NSView`/`CAMetalLayer` | `CGContext`/`CALayer.contents` (CPU) or Metal drawable (GPU) | `setNeedsDisplay`/`CVDisplayLink` | `NSEvent`/trackpad | `NSTextInputClient` |
| WASM | `<canvas>` + DOM overlay | `ImageData`/`putImageData` (damage rects) or WebGPU texture | `requestAnimationFrame` | pointer/key/wheel/textarea | hidden textarea composition |
| headless | none | memory buffer | manual frame | synthetic | mock |

Implemented today: Linux GTK3 (`lang/libs/ui_native/src/gtk.ch`) and Windows Win32
(`lang/libs/ui_native/src/win32.ch`, selected by `def.windows` in `ui_host`). The
Win32 host covers window/DIB/GDI present, input/Unicode text, multi-window,
Imm32 IME, native popup menus + file/message dialogs, `Shell_NotifyIconW`
tray-balloon notifications, Unicode `CF_UNICODETEXT` clipboard, damage-rect
partial present + `DwmFlush` pacing, DirectWrite shaper/font discovery, MSAA
`IAccessible`, Vulkan Win32 WSI, and the TCP debug server/inspector; native UIA
provider, touch, clipboard images/drop files, and live physical IME automation
remain open (see [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md)). macOS Cocoa and
WASM hosts are not implemented; macOS reports typed `PlatformNotSupported`.

`lang/libs/window` is not sufficient as-is: it blocks in `window_run`, has one
global loop, a 1 ms async pump, and no present/damage. P3.1/P3.2 either extend it
with a per-window session API or add a UI-specific host. The old functions may
remain for compatibility; the UI host must not use `window_run` as its frame
loop.

**Linux GTK3 input routing (P3.2c):** GTK raw pointer/key/scroll events are
normalized into `UiEvent`s and dispatched through the same hit-test, focus,
hover, click/double-click, command, slider, scroll-ownership, Tab/arrow and
Space/Enter pipeline used by headless (`headless_dispatch_event`). GTK therefore
fires `EventKind.Command` for real buttons, toggles, tables and other command
targets; it does not have a separate widget-level routing path. Printable ASCII
key presses additionally become `TextInput` (`EVENT_CHAR`, `event.length == 1`)
on Linux, matching Windows. Escape clears focus (headless semantics) rather
than quitting.

**Linux GTK3 HiDPI input and cursor (P3.9c):** GTK device event coordinates are
divided by the host scale once in `map_window_event` to produce logical
`UiEvent.local_x/local_y`; `headless_hit_current` /
`headless_hit_focusable_current` then multiply the logical point by
`state.frame.scale` before device-space `hit_test` (scale `<= 0` or NaN → 1).
For a scale-2 host, a control at logical (320,220)-(480,280) has device bounds
(640,440)-(960,560); a GDK click at device (800,500) maps to logical (400,250)
and hits at device (800,500). App sliders and callbacks continue to receive the
logical (400,250). The a11y activation, extra-window activation, extra scroll
and debug input paths now pass logical coordinates at the same boundary (debug
inspector picking still uses device pixels). The GTK event-mask constants and
GdkEventButton/Motion/Scroll field padding match GTK3/GDK headers, so real
signal callbacks read the correct `x`/`y`/`state`/`delta` fields.

On real primary pointer motion (and extra-window motion through the same
handler) the GTK host resolves the cursor from `HitResult.cursor` and applies it
through the real GDK cursor API (`gdk_cursor_new_from_name` +
`gdk_window_set_cursor`) on the drawing area and toplevel windows. Leave-notify
and no-hit motion reset to Arrow; the last applied kind is tracked per
window/extra to skip redundant GDK updates. The live test dispatches real
GdkEventMotion events through GTK's main event path and observes the resulting
`gdk_window_get_cursor` objects for TextField (IBeam), Button (Hand), no-hit and
leave (Arrow).

**Linux GTK3 IME routing (P3.5):** the window adapter exposes a synchronous raw
key callback (`window::Window.on_raw_key`, `*mut GdkEventKey`) that runs before
normalization. The GTK host passes that pointer to
`gtk_im_context_filter_keypress`; a consumed key suppresses `KeyDown`/`KeyUp`
and `EVENT_CHAR`, so IME text is never duplicated. `preedit-changed`/`commit`/
`preedit-end` are drained immediately after filtering and applied through
`UiCtx.ime_preedit_text`/`ime_commit_text`/`ime_cancel_text`. If an edit model
is active, commit mutates it once (and a neutral event refreshes the app's
cached text); with no edit model the committed string is delivered as a normal
`TextInput`. Candidate placement uses the app's `ime_candidate` rect; the host
never invents a caret coordinate. This packet exercised composition with the
GTK multicontext (reported id `wayland`, built-in dead-key/table path) and with
a real system daemon: with `GTK_IM_MODULE=ibus XMODIFIERS=@im=ibus`, the
production multicontext reports `ibus` and ibus `table:cangjie5` composes
`a`->`日`, `b`->`月`, and commits `日月` into the edit model. The host exposes
`gtk_host_ime_preedit` (current preedit) and `gtk_host_ime_focus` (drive the
real `gtk_im_context_focus_in` path) for the system test; candidate placement
and preedit/commit remain the same production path. `HostCaps.ime` is backed by
filter+commit evidence, not merely by the context existing.

**Linux GTK3 damage present (P3.9):** `GtkHost` keeps the previous display
command snapshot (signature, geometry, clip) and reports the device rectangles
that actually changed. Damage is coalesced, and raster repaints only damaged
64×64 tiles: each tile is cleared to transparent and every command is replayed
with that tile as an absolute device clip, so alpha compositing and rounded/
clipped edges crossing a tile seam are byte-identical to a full render.
`GtkHost.present` converts the complete RGBA8 frame to Cairo ARGB32 and paints
the complete target with `cairo_reset_clip` on every draw. GTK3/Wayland may
hand the callback a full or cleared target after any whole-widget invalidation;
partial present is therefore not claimed and `HostCaps.partial_present` is
false. Damage still limits raster replay and drives scroll-blit decisions.

Full damage is forced on resize/DPI, theme change, text-scale change, first
frame, and any clip/scroll-container geometry change. Idle means no timer and
no present: the 16 ms timer is scheduled only while an animation is active.
`HostCaps.partial_present` is **false** for GTK3 (`GtkHost` and the
`GtkPresenter` contract adapter). Both present full frames so a pointer-driven
full-target invalidation cannot blank the rest of the window; damage counters
remain available for the raster side. `GtkHost` exposes last damage
count/bounds, converted/painted pixels, and full present counts through
`gtk_host_*` accessors and a per-run `gtk_last_host_stats()` snapshot.

Scroll optimization is deliberately conservative. A frame is blitted only when
every command is either unchanged or translated by one **integer** delta under
one shared clip, no command is added/removed, no clip moved, and every
unchanged command drawn behind the translated content is a uniform opaque rect
covering the scroll region. The raster pass then repaints only the exposed
strips; the present damage includes the translated region because those pixels
changed on screen. Anything else (subpixel offsets, virtualized enter/leave,
animated clips, gradients/borders/scrollbars under content) falls back to the
ordinary changed-command damage or a full frame. GTK exposes and window moves
are repaired with a full present; there is no claim of an 8 ms full-frame
scroll path.

---

### 3.1 Linux GTK3 native shell (P3.6b)

`ui_native` exposes the real GTK3 shell instead of drawing fake menus/dialogs
in Chemical. All handles are host-bound; call them on the UI thread.

```chemical
public struct NativeMenuItem {
    var label : string_view; var command : CommandId
    var enabled : bool; var separator : bool
    public func item(label, command, enabled = true, separator = false) : NativeMenuItem
    public func sep() : NativeMenuItem
}
public struct GtkNativeMenu {
    public func build(items : &[NativeMenuItem]) : Result<GtkNativeMenu, UiError>
    public func show_at(&mut self, host : *mut GtkHost, x : float, y : float)
        : Result<std::Unit, UiError>
    public func show_at_rect(&mut self, host : *mut GtkHost, rect : Rect)
        : Result<std::Unit, UiError>
    public func activate_index(&mut self, index : u32) : bool
    public func item_count(&self) : u32
    public func snapshot_png(&self, path : string_view) : bool
    public func popdown(&mut self)
    public func close(&mut self)
}

public struct NativeFileFilter { var name : string_view; var pattern : string_view }
public enum NativeDialogStatus { Pending, Accepted, Cancelled, Failed }
public struct GtkFileDialog {
    public func open(title : string_view, filters : &[NativeFileFilter],
        save : bool, parent : *mut GtkWidget, start_path : string_view = "")
        : Result<GtkFileDialog, UiError>          // non-blocking
    public func status(&self) : NativeDialogStatus
    public func is_pending(&self) : bool
    public func take_path(&mut self) : Option<string>
    public func run_modal(&mut self) : NativeDialogStatus   // blocking
    public func respond(&mut self, response : int) : bool
    public func snapshot_png(&self, path : string_view) : bool
    public func close(&mut self)
}

public enum NativeMessageKind { Info, Warning, Error, Question }
public struct NativeMessageButton { var label : string_view; var action : u32; var is_default : bool }
public struct GtkMessageDialog {
    public func open(title : string_view, message : string_view,
        kind : NativeMessageKind, buttons : &[NativeMessageButton],
        parent : *mut GtkWidget) : Result<GtkMessageDialog, UiError>  // non-blocking
    public func take_action(&mut self) : Option<u32>
    public func run_modal(&mut self) : Option<u32>                    // blocking
    public func respond(&mut self, action : u32) : bool
    public func snapshot_png(&self, path : string_view) : bool
    public func close(&mut self)
}

public struct NativeNotification {
    public func create(title, body, icon : string_view)
        : Result<NativeNotification, UiError>
    public func show(&mut self) : Result<std::Unit, UiError>
    public func error(&self) : string_view
    public func close(&mut self)
}
```

- Menus are bounded to 32 items; labels are `<=256` bytes and non-separator
  items need a valid command. Disabled items are insensitive; separators are
  GTK separator items. `show_at`/`show_at_rect` use
  `gtk_menu_popup_at_rect`, so GTK owns keyboard navigation/activation.
  `activate_index` drives the GTK `activate` signal for automation (it is not
  GDK key simulation). Activation enqueues `EventKind.Command` into the live
  GTK host pending queue through the same dispatch path as pointer/keyboard
  commands.
- File dialogs use `GtkFileChooserDialog` with `<=8` `name/pattern` filters and
  an explicit `start_path`. `open` shows the dialog and returns immediately;
  the GTK `response` signal sets `Pending/Accepted/Cancelled/Failed`.
  `take_path(): Option<string>` returns the selected path only for `Accepted`.
  `run_modal()` is the **only** blocking API (`gtk_dialog_run`, nested GTK loop);
  do not call it from `view`/`update`/`paint`. Save dialogs fall back to
  current-folder + current-name when GTK returns an empty filename.
- Message dialogs use a plain `GtkDialog` with an icon per
  `NativeMessageKind` and `<=3` bounded buttons. Button `action` values are
  caller-defined non-zero response ids; `take_action(): Option<u32>` returns the
  selected one. `run_modal()` is the explicit blocking path.
- Notifications use `libnotify.so.4` (`link ... if linux`). `create` takes one
  init reference (`notify_init` is refcounted by `ui_native`), `close` unrefs the
  notification and releases the init reference. `show` returns
  `UiError.Platform` plus `error()` text when no daemon/session bus is
  available; it never fakes success. Requires a notification daemon.
- `HostCaps.native_menus` and `HostCaps.notifications` are **true** for the GTK
  host/presenter. `HostCaps.ime` is **true** for the GTK host when a
  `GtkIMContext` exists (it reports the live context id, e.g. `wayland` on this
  session). `HostCaps.a11y` is **true only while the P3.8 accessibility mirror
  has at least one live widget**; `HostCaps.multi_window` is **true** for the
  GTK host (see §3.1a); `clipboard_images` and `drop_files` remain false. Tray
  is v1.1 and is not implemented.
- Screenshots: this Wayland session denies compositor capture (GNOME Shell
  `Screenshot` returns `AccessDenied`; `grim` reports no
  `wlr-screencopy-unstable-v1`). `snapshot_png` therefore renders the real GTK
  widget through cairo (`gtk_widget_draw`), not a Chemical-drawn imitation;
  P3.6b evidence uses that path and documents the restriction.

### 3.1a Linux GTK3 simultaneous windows (P3.6a/P3.6c)

`UiCtx` is the source of truth for window lifetime and shared app/registry
state. After `on_start` and every `update`, the GTK host diffs `ctx.windows()`
against its mapped native windows:

- the initial `ctx.window()` id remains the primary `window::Window` with the
  existing drawing area, a11y overlay, IME bridge, damage path and event
  dispatch;
- each additional live `WindowId` gets one real `GtkWindow` + `GtkDrawingArea`
  toplevel. The native window is created once, not per frame;
- a `WindowId` that leaves the registry has its native toplevel destroyed. A
  native `delete-event` on an extra window calls the public
  `ctx.close_window(id)` path, then the registry diff destroys the widget. It
  never quits while another window remains;
- closing the primary window (or closing the last window the app leaves open)
  quits the GTK loop, as before.

**P3.6c: independent per-window content.** Each extra owns a full
`HeadlessState` (view builder, retained tree, layout, display list, color
buffer, stats, focus/hover/pressed, dirty), a per-window `DamageState` and frame
buffer, a zero-opacity AT-SPI overlay, a real `GtkIMContext`, and its own active
`EditModel`. The host sets `UiCtx.active_window()`/`FrameInfo.window` before
`view`/`update`/`paint`; an extra's tree is built at that window's logical
viewport and presented 1:1 from its own device buffer. A primary-only app needs
no changes. Extra scroll/focus/hover/edit/animation state stays in that
window's `HeadlessState`; `host_dispatch_pending` binds the shared `UiCtx` to
each event's window before dispatch and stores it back afterwards (commands
retain `ev.window`).

Each extra also has its own AT-SPI mirror and focus/action callbacks, and its
own `GtkIMContext`; commit/preedit/cancel apply to that window's edit model, and
switching windows focuses out/in and drains each context. Targeted
screenshot/capture use the extra's real device buffer (no primary resampling);
targeted audit is built from that window's published `DebugWindow.nodes`.

Remaining limitations (documented, not hidden):

- This section describes the Linux GTK3 host. Windows Win32 has its own real
  multi-window implementation (`win32.ch`, independent per-window tree/DIB and
  targeted screenshot/audit/input/capture; see
  [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md)). macOS/WASM multi-window is not
  implemented.
- Each extra loads its own font set; the existing 16-live-window limit bounds
  memory. The virtual clock is global. The AT-SPI mirror is capped at 512 nodes
  per window and entries stay read-only.
- Hidden zero-opacity test surfaces may not deliver `Atspi.Component.grab_focus`;
  the action-driven extra focus proof is authoritative.
- `state.snapshot` still serializes the edit model currently bound to `UiCtx`,
  not every inactive window model.
- `HostCaps.multi_window` is **true** because the real toplevel/drawing-area,
  per-window tree, a11y/IME and damage paths are implemented and tested.

Observability/test entry points (host-bound, call on the UI thread):
`gtk_host_extra_count`, `gtk_host_extra_id`, `gtk_host_extra_title`,
`gtk_host_extra_mapped`, `gtk_host_extra_size`, `gtk_host_extra_click`,
`gtk_host_extra_key`, `gtk_host_request_close_window`,
`gtk_host_set_window_title`, `gtk_host_toplevel_count`,
`gtk_host_mapped_toplevel_count`, `gtk_host_destroy_extras`.

### 3.2 Linux GTK3 accessibility mirror (P3.8)

The GTK3 host builds `ui_internal::semantics_build_into` from the finished
layout into a retained `SemanticsTree` on every dirty frame. A widget mirror is
rebuilt only when a signature of the tree's roles, stable keys, bounds,
accessible text, disabled/checked/selected state, clipping and heading level
changes — not on every frame. The signature deliberately ignores frame-local
`NodeId` generations (the arena reissues them on each view rebuild).

The mirror lives inside a real `GtkOverlay`:

- main child: the existing `GtkDrawingArea` (the only visible/pointer surface);
- overlay child: a `GtkFixed` with `gtk_overlay_set_overlay_pass_through(TRUE)`,
  `gtk_widget_set_opacity(0.0)`, fill alignment and the logical window size;
- its children are real `GtkButton`/`GtkCheckButton`/`GtkEntry`/`GtkLabel`
  widgets, each at the semantic node's logical bounds with a size request.
  Children get `can_focus = FALSE` and an empty event mask. Because the overlay
  is pass-through and transparent it has no visual or pointer impact; AT-SPI
  still exposes the children because they are mapped GTK widgets.

Role mapping (ATK values set with `atk_object_set_role` when the native widget
would report a different role):

| Semantic role | GTK widget | ATK role |
|---|---|---|
| Button | GtkButton | push button (42) |
| Checkbox / Switch | GtkCheckButton | check box (7) |
| Radio | GtkCheckButton | radio button (43) |
| Link | GtkButton | link (86) |
| MenuItem | GtkButton | menu item (34) |
| Option / ListItem / Row | GtkButton | list item (31) |
| Tab | GtkButton | page tab (36) |
| TextField / MultilineTextField / SearchBox / Combobox / Spinbutton | GtkEntry | entry (77) |
| Heading | GtkLabel | heading (81) |
| Text | GtkLabel | text (60) |
| Label / Status | GtkLabel | label (28) |
| ProgressBar | GtkLabel | progress bar (41) |
| Separator | GtkLabel | separator (49) |
| Image | GtkLabel | image (27) |
| Group/Form/Main/Navigation/Banner/Toolbar/List/Table/Grid/ScrollView/... | GtkLabel | panel (38) |
| Row/Cell/ColumnHeader/TabPanel/Dialog/Tooltip (non-button cases) | GtkLabel | frame (22) |

Rules:

- Fully clipped nodes are skipped unless focusable or pressable. Empty
  non-interactive grouping labels are skipped. At most **512** widgets are
  created; further nodes set the truncation flag and overflow counter instead
  of growing without bound.
- Accessible name comes from label → value → alt → description → test id →
  role name; description comes from description/error/placeholder. Entry text
  is the current semantic value. Check/radio/switch active state reflects
  `Semantics.states.checked`.
- A GtkButton/GtkCheckButton `clicked` signal calls
  `gtk_host_activate_semantic(host, node)`. That function injects a press/release
  at the logical node center into the existing host event queue, so the normal
  hit-test/focus/command dispatch runs; no app callback or command is fabricated.
  (The logical semantic center is converted to device space once at the hit
  boundary, inside `headless_dispatch_event`; the tested 2× Wayland session
  dispatches the real command.)
- `gtk_a11y_clear` destroys mirror children and the fixed overlay while the
  window still exists (before the normal GTK destroy path), so repeated rebuilds
  do not leak widgets and shutdown does not double-destroy.
- **Editing limitation:** `GtkEntry` is created read-only
  (`gtk_editable_set_editable(FALSE)`), with `can_focus = FALSE` and no event
  mask. The mirror is not an input route and text edits are not written back
  into the UI model. The
  probe asserts role and current value only, not editable text round-trip.
- **Other limits:** the mirror is offscreen (shape is not exposed as pixels), it
  is capped at 512 nodes per window, deep screen-reader navigation is not
  stress-tested, and ATK focus round-trips into `UiCtx` (P6.6b). Windows has an
  MSAA `IAccessible` bridge (no native UIA provider yet); macOS accessibility is
  not implemented.

The Windows Win32 host (including native popup menus, file/message dialogs and
`Shell_NotifyIconW` tray-balloon notifications) was implemented in P3.3/P3.6
follow-ups; see [`WINDOWS_HANDOFF.md`](WINDOWS_HANDOFF.md). macOS remains blocked
as recorded in `STATUS.md`.

## 4. Input contract

- Deliver normalized `KeyCode`, not platform VK/keyval. Full UTF-8 text is
  delivered as `TextInput`/`ImeCommit`; never truncate to one byte.
- Pointer: physical → logical at the boundary; capture on press; hover/leave;
  pressure/tilt/pointer kind; wheel dx/dy + phase (Begin/Update/End/Inertia).
- Drag/drop: begin/over/leave/drop with payload (files/text/internal record),
  coordinates, modifiers; file paths are owned UTF-8 (platform conversion in the
  host).
- Keyboard: repeat flag, modifiers (shift/ctrl/alt/meta/caps), dead keys, layout;
  no synthetic text from key codes.
- IME: preedit/commit/cancel, caret/anchor, replacement range, candidate rect;
  host sets the candidate rect; no lost/duplicated characters.
- Clipboard: text now; HTML/image/file-list MIME in v1.1. Large/async paste
  posts a `UserEvent`.
- Timers/animations: virtual-clock driven; host wake only via `request_frame`.

---

## 5. Threading

- UI thread owns `Application`, tree, layout, paint, raster, present. These are
  `!Send + !Sync`.
- Worker pool only for decode/hash/download; results are owned `UserEvent`s via
  `EventSender`; the UI thread drains.
- Debug protocol thread parses bounded commands and serializes responses from
  an immutable published snapshot. No tree/surface access off-thread. P5.1
  implements this: after each frame `ui_native` copies the semantic tree and
  frame stats into a `DebugSnapshot`, publishes it under a mutex, and the server
  thread acquires a reference-counted snapshot it can serialize without holding
  the UI thread. The server is one per host/run and owns its listener, thread,
  and `$XDG_RUNTIME_DIR/chemical-ui-<pid>.json` discovery file. `shutdown`
  requests a clean GTK quit through a 10 ms debug timer. P5.1's later addendum wires
  `node.highlight` as a real live overlay: the server queues a durable key, the
  UI thread resolves it against the fresh semantics tree and draws the exact
  node bounds into the real RGBA buffer before present; expiry clears it on the
  next tick. No tree/surface access happens off-thread.
- P5.6 adds host-owned bounded rings beside the snapshot: the last 120 real
  frame samples (timings, command/layout counts, damaged pixels, full/partial
  present), 256 structured log records, and 256 event records. The UI thread
  appends each frame after present and mirrors real errors, window creation/
  destruction, a11y-mirror changes and debug start/stop. The socket thread reads
  these rings and streams `events.subscribe` notifications; delivery never runs
  on or re-enters the GTK loop. `audit.run` rebuilds the published semantics
  nodes on the server thread and calls the same core audit (including
  `UI-A11Y-013` overflow), so audit results cannot diverge from headless tests.
- P5.3 adds real frame pixels without changing the present path. After each
  present `gtk_debug_publish` publishes the snapshot plus the real layout rects,
  baselines, surface size and damage rects, then services capture/grab. The UI
  thread copies `hp.state.buffer` only when a screenshot grab or capture is
  outstanding; the server thread encodes PNG/Base64 and writes capture files off
  the GTK loop. A 10 ms debug timer also services a pending grab from the last
  published buffer, so an idle app can be screenshotted without re-rendering.
  The overlay is drawn by the server on the screenshot copy; it adds no GTK
  widget and intercepts no input. Capture paths are confined to
  `CHEMICAL_UI_CAPTURE_ROOT` (absolute, `..` rejected, lexical normalization);
  capture frames and inputs are bounded (128 MiB / 4096 records).
- P5.5 adds a live inspector composited by the host into the real
  `ColorBuffer` between rasterisation and present, so screenshots/captures and
  the GTK window agree. `gtk_inspector_refresh` copies the small protocol state
  only when its revision changes; `DebugServer.render_live` reads the live
  semantics/layout/theme/damage and draws the selected-node layers plus the
  right-side panel directly into RGBA pixels with a built-in 5x7 font. While
  the inspector is on the host forces one full underlay raster per rendered
  frame (so old overlay pixels cannot ghost) and presents the full frame; the
  overlay itself loops only live nodes/layout rects/damage. F12 toggles and
  Escape closes through the raw `GdkEventKey` filter (the same state transitions
  are reachable through `input.key` for tests); pick-mode primary clicks select
  the live semantics node and are consumed, while inspector-off input is
  untouched. The panel is not a GTK widget and adds no focus/event routing.
- P5.2 adds bounded input/frame/clock queues beside the snapshot. The socket
  thread validates a gesture against the published tree and enqueues a typed
  record (capacity 256, results 64); the 50 ms debug tick drains at most 32 per
  pass, resolves the live semantics bounds on the UI thread, and calls
  `headless_dispatch_event` in FIFO order. App callbacks are never invoked from
  the socket thread and no second routing path is added. `frame.step` sets
  `dirty`/full present and marks completion at the next real present;
  `wait.idle` blocks the socket thread on a host `Condvar` notified by publish/
  latch, so it never busy-waits or blocks GTK. `clock.*` controls the host's
  deterministic virtual frame clock (`now_ms` = 16 ms per rendered frame, frozen
  while paused, seekable by step/set); `animation.*` controls that same real
  timeline because the animation core has no separate clock. IME preedit/
  commit/cancel drive the real `UiCtx` edit model, and focus/blur drive the GTK
  IM bridge; unavailable sources return typed `Unsupported` instead of a fake
  composition.
- P5.7 adds real durable state capture/restore. `UiCtx` now owns theme mode,
  density, text scale, reduced motion, focus, window registry, scroll offsets
  and the one active (non-secure) edit model; `ui::ui_state_capture` copies
  them into `UiState` and `ui::ui_state_apply` applies a validated snapshot on
  the UI thread. The app opts into extra state with the typed `StateHook`
  interface and `options.state_hook = app_state_hook(&mut app)`; the host never
  invents app state. The socket thread builds a bounded restore command only
  after validating version/types/bounds and every key/window against the
  immutable published snapshot, then waits for a UI-thread completion. The
  host snapshots on demand into versioned JSON (`version/frame/hash/state`) and
  applies on the same thread, so no live tree/surface is touched off-thread.
  The debug tick is 10 ms while the server is enabled, bounding restore
  latency; the P5.7 probe measures ~1.92 ms UI-thread restore and ~49.6 ms for
  the full `ui_cli state restore` process round-trip. The opt-in client-side
  `scripts/ui-watch.sh` rebuilds a TCC app on watched source changes, restarts
  it, restores the snapshot, and verifies the restored state; it is bounded and
  kills its child on exit (no daemon). Measured on this host: rebuild
  ~2.10–2.16 s, restart ~0.41–0.50 s, restore ~49.6–53.6 ms (CLI round-trip).
- If a render thread is added, it consumes an immutable `Send` display-list
  snapshot + resources; it never touches app/tree. v1 is single-threaded.
- Shutdown: stop input → cancel timers/animations/workers → drain protocol →
  join workers (bounded) → destroy surfaces → exit. No use-after-free on close.

---

## 6. Accessibility bridge

- The host consumes incremental `SemanticsUpdate` values from the core:
  node add/remove/update, role/name/value/states/actions, bounds, relations.
- Linux: AT-SPI2 via D-Bus (`libatspi` C shim); Windows: MSAA `IAccessible`
  bridge (`oleacc`/`WM_GETOBJECT`; native UIA provider planned); macOS:
  `NSAccessibility` (planned); WASM: DOM overlay with ARIA nodes positioned
  over the canvas.
- Actions (press/focus/set_value/scroll_into_view) are validated against the
  current semantic node; stale IDs are rejected, not redirected.
- Secure text is redacted. Live regions/announcements and modal state are
  required (see CONTRACTS §7/API §8).

---

## 7. WASM host ABI (to add in P3.7)

Current `env` imports are DOM-only. Add scalar imports:

| Import | Signature | Purpose |
|--------|-----------|---------|
| `chc_canvas_create` | `(w,h) -> u32` | offscreen/main canvas |
| `chc_canvas_present` | `(ptr,w,h,stride,x,y,dw,dh)` | damaged RGBA8 region |
| `chc_canvas_resize` | `(w,h,scale) -> ()` | DPI/resize |
| `chc_raf` | `() -> ()` | request animation frame |
| `chc_pointer` | `(kind,x,y,button,mods,pointer_id) -> ()` | pointer/touch |
| `chc_key` | `(kind,code,mods,repeat) -> ()` | key |
| `chc_text` | `(ptr,len) -> ()` | UTF-8 text |
| `chc_ime` | `(kind,ptr,len,caret,anchor,rx,ry,rw,rh) -> ()` | preedit/commit/candidate |
| `chc_clipboard_get/set` | `() -> ptr/len` / `(ptr,len)` | text |
| `chc_dpi` | `() -> f64` | scale |
| `chc_a11y_update` | `(ptr,len)` | DOM semantics overlay JSON |
| `chc_font_fetch` | `(ptr,len) -> ()` | async font |

All pointers are linear-memory offsets with explicit lengths. No by-value
aggregates cross the boundary. `host.mjs` owns the ImageData copy and DOM
overlay. Browser text is a separate backend (TEXT.md §5.1); WASM goldens are
tolerance-only.

---

## 8. macOS specifics

- `window` has no macOS backend today. P3.4 adds a Cocoa host (preferred) or a
  `window` backend; `link c` with `.m` must be verified in P0.1. If `.m` cannot
  be compiled, use a `.c` shim through the Objective-C runtime.
- Main-thread UI only; app menu/Quit/Preferences; `applicationShouldTerminate`
  maps to `on_close` (veto supported); `NSTextInputClient` for IME; `NSEvent`
  for input; `NSView` layer backing/CGImage for CPU present; Metal for GPU.
- App bundle/Info.plist/assets resolve via `resolve_asset`, not CWD.

---

## 9. Host tests

- Headless host implements every interface and passes the full suite.
- Real-window smoke per platform: create, present a known frame, resize, DPI,
  input, IME, clipboard, close-veto, multi-window, device loss (GPU).
- Xvfb + llvmpipe, Weston headless, Windows WARP, macOS CPU, Chromium
  SwiftShader; real hardware nightly.
- Idle test: 60 s, zero timer/rAF wakeups beyond the OS event wait; verify with
  `strace`/powertop/ETW.
- Shutdown test: close during update/paint/timer/protocol request; ASAN/TSAN.
