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
- First-wave state before the follow-up below: no UI display-list renderer (`renderer_implemented` stays false), no GPU nine-slice/multi-page atlas/gradient/shadow/line/path/rounded-rect primitives, and single-recreation OUT_OF_DATE handling in window WSI. The follow-up below closes resize/supervision, multi-page/multi-source batches, and nine-slice decomposition; gradient/shadow/line/path/rounded-rect GPU primitives remain open and `renderer_implemented` still stays false.

## Follow-up (P3.11/P3.14 gaps: supervision, multi-page/source, nine-slice)

Raw output: `logs/run-followup.log` (`win_gpu PASS`, exit 0). Build: LLVM `Compiler.exe` clean build rc=0; TCC compile/link rc=0.
The test-only `ui/shaping_ext.ch` dlopen stubs remain in `lang/tests/ui_windows_gpu/win/stubs.ch`.

### Device-loss / resize supervision

- `vulkan_dyn.ch`: added `VkResult.ErrorOutOfHostMemory = -1`, `ErrorOutOfDeviceMemory = -2`, `ErrorOutOfMemory = -2`,
  `ErrorInitializationFailed = -3`, `ErrorDeviceLost = -4`; pure helpers
  `vulkan_result_device_loss(result) : Option<DeviceLossReason>`,
  `vulkan_result_is_device_lost`, `vulkan_result_is_out_of_memory`.
- Added `DeviceLost` / `OutOfMemory` statuses to the primitive status enums and mapped driver
  `VK_ERROR_DEVICE_LOST` / OOM results in acquire, submit, fence-wait and present paths across
  swapchain, window WSI, texture, offscreen, pipeline, rect, glyph, image and scene.
- Window WSI (`vulkan_window.ch`): continuous (`WINDOW_MAX_RECREATIONS = 8`) OUT_OF_DATE recreation;
  recreation re-queries `vkGetPhysicalDeviceSurfaceCapabilitiesKHR`, updates extent, recreates
  swapchain/layouts/semaphores and grows/recreates the readback buffer. Existing multi-resize tests
  (`400x250` -> `550x350`, and a second resize) pass.
- Texture (`vulkan_texture.ch`): added dynamic viewport/scissor so resized swapchains reuse the pipeline;
  `texture_recreate_swapchain` re-queries caps, recreates swapchain/views/framebuffers and resizes the
  readback buffer on acquire/present OUT_OF_DATE (bounded to 8) instead of returning a typed failure.
  Pipeline `VK_DYNAMIC_STATE_VIEWPORT`/`SCISSOR` are set per frame.
- Honest device-loss test: injected driver-result hooks (`GpuWindowDesc`/`GpuTextureDesc`/`GpuSwapchainDesc`
  `inject_device_lost`; `inject_out_of_date_count`) verify typed `DeviceLost` and repeated OUT_OF_DATE
  handling. **Real hardware device loss cannot be induced on this host**; no hardware-removal path is
  claimed. Mapping helpers are also unit-tested with `ErrorDeviceLost`, `ErrorOutOfHostMemory`,
  `ErrorOutOfDeviceMemory`, `ErrorOutOfMemory`, `ErrorOutOfDate` and `Success`.

### Multi-page glyph atlas / multi-source image batches

- Additive records `GpuGlyphPage` (`page`, `width`, `height`, `pixels : &[u8]`) and
  `GpuImageSource` (`source`, `width`, `height`, `channels`, `pixels : &[u8]`); max 16 pages/sources.
- Additive entry points (existing single-page/single-source APIs remain unchanged and delegate to the
  same implementations):
  - `glyph_batch_draw_pages(desc, pages, glyphs)` — one descriptor set/image per used page, per-page
    staging slice in one buffer, draw calls emitted per contiguous page run in glyph order.
  - `image_batch_draw_sources(desc, sources, quads)` — one descriptor set/image per used source with the
    existing nearest + linear sampler bindings, per-source premultiplied RGBA8 upload, contiguous run draws.
  - `scene_draw_pages(desc, atlas_pages, image_sources, ops)` — one descriptor set per used page/source,
    op order preserved; rebinds descriptor sets when `op.page`/`op.source` changes.
- `GpuGlyphBatch.atlas_pages`, `GpuImageBatch.source_count`, `GpuSceneResult.atlas_pages/source_count`
  report the additive counts. Typed `PageMismatch` / `SourceMismatch` still fire for missing page/source ids;
  duplicate ids are `AtlasInvalid`/`SourceInvalid`.
- Verified on RTX A2000: glyph multi 2 pages / 3 interleaved glyphs -> 3 draws, exact colors; image multi
  3 sources (including R8 channel source) / 3 interleaved quads -> 3 draws, exact colors; scene multi
  2 atlas pages + 2 sources with 5 mixed ops -> 4 descriptor sets, 3 pipelines, 5 draws, exact pixels.

### Nine-slice image decomposition

- `GpuImageQuad.from_display_command_quads(c, info, source_id)` decomposes active `NineSlice` display
  commands into the same 3x3 source/destination grid as CPU `Rasterizer.draw_image`, including tiled
  centers (`tile_center`) and source/destination clamping; non-sliced commands delegate to
  `from_display_command` (one quad). `from_display_command` still returns `None` for active nine-slice
  (existing test expectation preserved).
- Verified: geometry (9 quad grid, 12 quads for tiled 12x12 center with 8x8 tiles), GPU exact nearest
  pixels for corners/edges/center, and a CPU bilinear reference over the same 9 quads across all 16x16
  pixels: `max_delta=1`, `over>2=0`.

### Remaining gaps

- Optional P3.14 rounded-rect/border/line/path/gradient SPIR-V primitive was not added; no new shader
  source/generator changes were made. Full UI display-list renderer / `renderer_implemented=true` remains
  unimplemented and is not claimed.
- Existing aggregate `lang/tests/ui` was not run here because the unrelated aggregate UI compile state
  (`ui_debug` etc.) is owned elsewhere; the standalone Windows GPU suite covers both preserved
  single-page/single-source calls and the new additive paths.
- Software Vulkan ICD and real hardware device-loss remain unavailable on this host.

## Follow-up (P3.14: GPU shape/effect primitives, display-list conversion, recovery/fallback)

Worktree `wt-windows-vulkan` was fast-forward synced to `main` (`764aaf6b7`) cleanly, and all edits
remain uncommitted. Build/runtime logs: `logs/run-p314.log` (`win_gpu PASS`, exit 0),
`logs/gates-p314.log` (static gates + shader hashes/rebuild check).

### New committed SPIR-V (Chemical generator only)

`lang/tools/ui_shader_gen` gained `fx.ch` (SSA helper/id allocator, shared 128-byte push-constant block
of 8 vec4 members, FragCoord input) and `effects.ch`; `spirv.ch` gained the missing legal opcodes/ext
constants (`FMax=40`, `FMin=37`, `Sqrt=31`, logical opcodes, etc.). Five new committed modules were
generated by the Chemical generator and added to `SHA256SUMS`, `src/spirv_embed.ch`, and
`scripts/ui-gpu-shaders.sh`:

- `effect.vert.spv` (vertex stride 8: position vec2; push[0..1] target extent)
- `shape.frag.spv` (analytic rounded-rect/border coverage matching CPU `ui_round_cov` formula; per-corner
  radii; border width subtraction; box-coverage path at radius 0)
- `line.frag.spv` (4x4-supersampled capsule segment coverage)
- `gradient.frag.spv` (linear/radial, rect or rounded with 4x4 `round_contains` coverage, up to 3
  premultiplied stops, CPU premultiplied stop interpolation)
- `shadow.frag.spv` (SDF + CPU A&S 7.1.27 erf coverage)

Hashes recorded in `logs/gates-p314.log`: `effect.vert.spv` `4779174b…`, `shape.frag.spv` `7730d3ec…`,
`line.frag.spv` `fb2651e8…`, `gradient.frag.spv` `aeeaae40…`, `shadow.frag.spv` `9a25ad26…`.
The ten pre-existing shaders are byte-identical after regeneration; a fresh TCC-built generator rebuild
produced 0 mismatches across all 15 `.spv` files, `SHA256SUMS`, and `spirv_embed.ch`.
Review fix applied before the final rebuild/run: `fx.ch` now emits the push-constant `Block`/`Offset`
decorations before type declarations (SPIR-V logical layout) and uses a bool-typed `OpSelect` helper
in `fx_round_contains` (the previous gradient module carried float-typed selects over boolean
operands; NVIDIA accepted it, but it was not valid SPIR-V). All five new `.spv`/embed words/hashes
and `REPORT`/gate logs were regenerated and the standalone suite rerun (`win_gpu PASS`, exit 0).

### Scene effect primitives (`vulkan_scene.ch`)

- Additive `GpuSceneOpKind` variants: `RoundedRect`, `Border`, `Line`, `LinearGradient`,
  `RadialGradient`, `Shadow`, with typed `GpuSceneOp` helpers (`rounded_rect`, `rounded_rect4`,
  `border`, `border4`, `line`, `linear_gradient`, `radial_gradient`, `shadow`) and additive result
  counters/hashes (`rounded_ops/submitted`, etc.).
- Effect ops are only accepted when drawable; they use their own pipelines created only when present,
  one 8-byte-stride shared effect vertex/index buffer, per-op 128-byte push constants (vertex+fragment
  stages), the same dynamic scissor clip, and full destruction in `VkSceneContext.delete`.
- CPU parity (`Rasterizer` over the same `DisplayCommand` parameters, tolerance documented):
  - rounded rect: max channel delta 1 (tolerance 1, 0 over)
  - border: max delta 1 (tolerance 1, 0 over)
  - line horizontal with caps off-frame: max delta 0; diagonal off-frame caps: max delta 2 (tolerance 2)
  - linear gradient 2 stops: max delta 1; 3-stop rounded radial gradient: max delta 1
  - outer shadow (erf): max delta 1
  - On-canvas `Line` round caps are a documented CPU winding artifact: CPU `raster_stroke_flat` emits a
    quad plus opposite-winding 12-sided cap dots whose nonzero-winding overlap cancels; the GPU capsule
    produces the intended rounded stroke instead. Tests therefore place line endpoints outside the
    compared frame; exact cap parity is not claimed.
  - Per-corner radii are implemented in the GPU shader/helpers; CPU `DisplayCommand` only exposes a
    single uniform radius, so no asymmetric-radius CPU parity claim is made.

### Display-list conversion + parity (`display_scene.ch`)

- New `ui_gpu::display_scene_convert(list, atlas, extra_scale)` and
  `scene_draw_display_list(desc, list, atlas, extra_scale)` convert a real `ui_internal::DisplayList`
  into scene ops/owned glyph pages/image sources and render via the Vulkan scene compositor.
- Supported commands: `Rect`, `RoundedRect`, `Border`, `Line`, `Gradient` (linear/radial, rect or
  rounded, up to 3 stops, non-path), `Shadow`, `Image` (fit/filter/nine-slice via
  `from_display_command_quads`), and `Text` glyph runs from real `GlyphQuad`/`GlyphAtlas` pages.
  Per-command clips are converted with `raster_clip_xf` linear-only scaling; translation/uniform scale
  transforms are supported; `LayerPush/Pop` fold opacity; `ClipPush/Pop`, `TransformPush/Pop`, `Canvas`
  are ignored like the CPU rasterizer. `Path`, `Icon`, path gradients, rotated/skewed transforms, and
  >3-stop gradients are counted `unsupported_*`/skipped.
- Verified parity vs CPU `Rasterizer` on real `DisplayList`s:
  - Painter-built scene (rounded, border, gradient, image, shadow, line): 6 converted ops,
    max delta 2 (tolerance 2, 0 over)
  - translated + clipped + layer-opacity + nine-slice image + radial gradient scene: 6 converted +
    2 ignored control commands, 14 GPU ops (9 image quads), max delta 2 (tolerance 2, 0 over)
  - real GlyphAtlas/GlyphQuad Text command + clipped background: glyph page copied/uploaded,
    2 ops, max delta 1 (tolerance 2, 0 over)
  - unsupported stats scene (path/icon/rotated): skipped=3, unsupported_path=1, icon=1, transform=1
- `renderer_implemented` remains `false`: the conversion/compositor is not wired through `select()` /
  the Windows presenter, and path/icon/rotated/arbitrary-stop gaps remain.

### Bounded device-loss/OOM recovery + CPU fallback

- Scene: added `GpuSceneDesc` injected count hooks at submit/fence
  (`inject_device_lost_submit_count`, `inject_out_of_memory_submit_count`,
  `inject_device_lost_fence_count`, `inject_out_of_memory_fence_count`), `GpuSceneResult` fields
  `cpu_fallback`, `gpu_attempts`, `gpu_last_status`, and
  `scene_draw_display_list_recovering(...)`: retries up to `GPU_FALLBACK_MAX_ATTEMPTS = 3`, each
  attempt rebuilding fresh device/swapchain/pipelines/atlas/source upload state; if failures persist it
  rasterizes the same `DisplayList` on the CPU Rasterizer (with GlyphAtlas when supplied) into exact
  pixels and returns `cpu_fallback=true`.
- Window/texture/swapchain: added injected acquire/present DeviceLost/OOM count hooks and recovering
  entry points `window_present_recovering`, `texture_sample_recovering`,
  `swapchain_present_recovering`; each retries bounded (3 attempts, fresh instance/device/swapchain/
  resources via the existing per-call resource ownership) then returns a CPU fallback buffer
  (`cpu_fallback=true`, no OS presentation claimed: window/swapchain clear buffer, texture RGBA8 copy).
  Existing `window_present`/`texture_sample`/`swapchain_present` behavior for the existing
  `inject_device_lost`/`inject_out_of_date_count` hooks is preserved.
- Verified via injected driver-result counts (not hardware loss):
  - scene submit DeviceLost -> attempts=2, Ok, parity; fence OOM -> attempts=2, Ok; mixed lost+OOM ->
    attempts=3; persistent lost -> attempts=3, `cpu_fallback=1`, `gpu_last_status=DeviceLost`, exact
    CPU bytes
  - texture acquire lost -> attempts=2, exact pattern; persistent present OOM -> attempts=3,
    `cpu_fallback=1`, `gpu_last_status=OutOfMemory`, exact pattern; normal texture call after fallback
    succeeds (cleanup)
  - swapchain present lost -> attempts=2, presented; persistent present OOM -> attempts=3, fallback
    clear pixels; normal call after fallback succeeds
  - Win32 window acquire lost -> attempts=2, presented; persistent present OOM -> attempts=3, fallback
    clear pixels; normal window present after fallback succeeds
- Real hardware device loss still cannot be induced on this host; the injected count hooks simulate
  driver results at submit/fence/acquire/present and are labeled as such. No hardware-removal path is
  claimed. CPU fallback frames are CPU buffers and do not present to an OS surface.

### Commands and results

- TCC compile/link: `TCCCompiler.exe lang/tests/ui_windows_gpu/chemical.mod -o win_gpu_test_tcc.exe --mode debug_quick` -> `tcc_rc=0`
- LLVM build: `Compiler.exe lang/tests/ui_windows_gpu/chemical.mod -o win_gpu_test_llvm.exe --mode debug_quick` -> `llvm_build_rc=0`
- Run: `.\win_gpu_test_llvm.exe` -> `run_rc=0`, `win_gpu PASS` (raw: `logs/run-p314.log`)
- Static gates (`logs/gates-p314.log`): `python scripts/ui_lint.py` -> pass (0 findings);
  `python scripts/ui_chemical_only.py` -> PASS (18 trees, 0 forbidden source files, 0 link c);
  `python scripts/ui_api_index.py --check` -> OK; `sha256sum -c SHA256SUMS` -> all 15 OK; generator
  rebuild/compare -> 0 mismatches.
- `git diff --check` -> clean.

### Remaining gaps after this follow-up

- `renderer_implemented` stays false; full UI renderer/presenter integration and golden screenshot
  comparison across `ui_kit` galleys are still open.
- Display-list conversion remains without Path/Icon, path gradients, rotated/skewed transforms, >3
  gradient stops, and per-side borders (CPU `DisplayCommand` itself only carries a uniform border
  width/color). Text-transformed (rotated) runs are counted unsupported.
- CPU/GPU line round-cap parity is intentionally not claimed because of the CPU cap winding artifact
  described above; clip conversion uses integer scissor semantics like the existing scene compositor.
- Effect parity claims cover the tested integer-aligned rect/gradient bounds. On fractional-coordinate
  shapes, CPU rounded/gradient raster bounds truncate `(x2 as u32)` while the GPU quad/shader covers
  pixel centers and analytic edge coverage, and non-rounded gradients have no fractional-edge
  coverage in the shader; fractional-edge parity is not claimed.
- Isolated `LayerPush/LayerPop` group buffers are folded into per-op opacity rather than uploading an
  offscreen layer target; overlapping semi-transparent content inside a layer can differ from CPU.
  `scene_draw_display_list*` also bakes `extra_scale` into GPU ops and ignores `desc.scale`, and the
  CPU fallback rasterizes the list unmodified, so a non-1 `extra_scale` is not mirrored by fallback.
- Window/swapchain CPU fallback frames are clear-color CPU buffers (no OS present); texture CPU
  fallback copies the RGBA8 source bytes and is exact only when the source matches the target extent
  (it is not a full CPU texture renderer for arbitrary scale/filter/clear settings).
- Real hardware device loss/removal and software Vulkan ICD remain unavailable on this host.
- P3.15 benchmark work was not in scope and was not added.
