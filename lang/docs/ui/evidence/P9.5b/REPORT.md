# P9.5b — Chemical-only Vulkan texture upload / sampling / descriptor sets

**State:** done · **Date:** 2026-12-14 ·
**Base:** `f846055a8` · **Commit:** none (parent reviews; not committed) · **Tag:** none.

## What changed

`lang/libs/ui_gpu/src/vulkan_texture.c` (**3,492 lines**) is deleted and its one
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
P3.11e UI-frame texture path is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_texture.ch` | 2,558 | exact RGBA8/BGRA8 staging upload, device-local sampled image, nearest/clamp sampler, combined-image-sampler descriptor set, textured pipeline, draw, offscreen readback, headless/window present, timings, cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 2,171 | shared loader/ABI/instance+device helpers, extended with the sampler/descriptor records, entry points, constants and device-function table entries |
| `lang/libs/ui_gpu/src/spirv_embed.ch` | 469 | **generated** committed SPIR-V words + byte/FNV-1a constants (textured pair used here) |
| `lang/libs/ui_gpu/chemical.mod` | — | `vulkan_texture.c` link removed; three C shims remain (rect/glyph/image) |

The public surface is unchanged: `GpuTextureDesc`, `GpuTextureImage`,
`GpuTextureStatus`, `GpuTextureFormat`, `GpuTextureTarget`, `texture_sample`,
`texture_capabilities`, `texture_available`, and every `GpuTextureImage`
accessor. `GpuProbe.renderer_implemented` remains `false`; no UI frame,
display list, acceleration, device-loss, benchmark or Windows/macOS claim is
made.

No C/C++/Rust/JS/TS shim and no compiler feature were added. Three GPU C shims
remain migration debt: `vulkan_rect.c`, `vulkan_glyph.c`, `vulkan_image.c`
(plus the three UI CPU C shims tracked separately).
`lang/libs/ui_gpu/shaders/fullscreen_spv.h` stays only for those three batch
shims and is no longer used by the texture path; P9.6 owns its deletion.

## Chemical-only mechanism

- Reuses the P9.1–P9.5a loader (`@extern @no_mangle` `dlopen`/`dlsym`/`dlclose`,
  `unsafe (...) => ...` Vulkan pointers), `@repr("C")` records, the shared
  instance/device helpers, `VkInstanceGuard`, `VkLoader`, the shared
  `VkDeviceFunctions` table and the generated textured shader words.
- `vulkan_dyn.ch` additions:
  - `VkStructureType` values 31–35 (sampler, descriptor layout, descriptor
    pool, descriptor set allocate, write descriptor set),
  - `VkSamplerCreateInfo`, `VkDescriptorSetLayoutBinding`,
    `VkDescriptorSetLayoutCreateInfo`, `VkDescriptorPoolSize`,
    `VkDescriptorPoolCreateInfo`, `VkDescriptorSetAllocateInfo`,
    `VkDescriptorImageInfo`, `VkWriteDescriptorSet`,
  - `PFN_vkCreate/DestroySampler`,
    `PFN_vkCreate/DestroyDescriptorSetLayout`,
    `PFN_vkCreate/DestroyDescriptorPool`, `PFN_vkAllocateDescriptorSets`,
    `PFN_vkUpdateDescriptorSets`, `PFN_vkCmdBindDescriptorSets`,
    `PFN_vkCmdCopyBufferToImage` and their entries in `VkDeviceFunctions`,
  - texture/sampler/descriptor format, usage, layout, stage, access and sampler
    constants.
- `VkTextureContext` owns every device handle plus the resolved entry-point
  table. Its `@delete` destructor is the single cleanup path: unmap → device
  idle → pipeline → pipeline layout → fragment/vertex shader module →
  descriptor pool → descriptor set layout → sampler → texture view/image/memory
  → staging buffer/memory → readback buffer/memory → target
  framebuffer/view/image/memory → swapchain framebuffers/views → render pass →
  semaphores → fence → command pool → swapchain → device → surface.
  `VkInstanceGuard` destroys the instance and `VkLoader` closes the loader in
  reverse declaration order.
- Offscreen target selection reuses the shared
  `vulkan_select_physical_device` policy. Surface targets additionally require
  `VK_KHR_swapchain` and a graphics family that can present to the target
  surface (same auto/hardware/software/index policy).
- `texture_sample` is a real GPU path: exact staging bytes (BGRA-swapped when
  the sampled image is BGRA8), `vkCmdCopyBufferToImage` to a device-local image,
  `TRANSFER_DST → SHADER_READ_ONLY` barrier, nearest/clamp sampler,
  combined-image-sampler descriptor write, two `vkCreateShaderModule` calls
  from the committed words, a one-set pipeline layout, a one-attachment
  render pass, the textured graphics pipeline, `vkCmdBeginRenderPass` →
  `vkCmdBindPipeline` → `vkCmdBindDescriptorSets` → `vkCmdDraw(3,1,0,0)` →
  `vkCmdEndRenderPass`, transfer-src copy to a host-visible buffer, fence
  submit/wait, map/invalidate/readback (BGRA→RGBA swap), or a real
  `vkQueuePresentKHR` for headless/window targets. Nothing is fabricated: every
  returned pixel comes from the draw after the fence.

### ABI decisions / guards

`vulkan_texture_layout_ok()` checks the 64-bit System V / LP64 layout used by
Linux/BSD and fails closed (`InternalError: Vulkan ABI layout mismatch`) instead
of handing a guessed record to the loader. It is checked together with the
probe/offscreen/swapchain/window/pipeline guards; the texture test asserts it
directly (`texture-abi-layout`).

| Record | `sizeof` | checked offsets |
|---|---:|---|
| `VkSamplerCreateInfo` | 80 | p_next 8, mag_filter 20, address_mode_w 40, max_lod 68, border_color 72, unnormalized_coordinates 76 |
| `VkDescriptorSetLayoutBinding` | 24 | descriptor_type 4, descriptor_count 8, stage_flags 12, p_immutable_samplers 16 |
| `VkDescriptorSetLayoutCreateInfo` | 32 | binding_count 20, p_bindings 24 |
| `VkDescriptorPoolSize` | 8 | — |
| `VkDescriptorPoolCreateInfo` | 40 | max_sets 20, pool_size_count 24, p_pool_sizes 32 |
| `VkDescriptorSetAllocateInfo` | 40 | descriptor_pool 16, descriptor_set_count 24, p_set_layouts 32 |
| `VkDescriptorImageInfo` | 24 | image_view 8, image_layout 16 |
| `VkWriteDescriptorSet` | 64 | dst_set 16, dst_binding 24, dst_array_element 28, descriptor_count 32, descriptor_type 36, p_image_info 40, p_buffer_info 48, p_texel_buffer_view 56 |

Handles are modeled as `*mut void` / `u64`, `VkDeviceSize` as `u64`, matching
LP64 Vulkan. The descriptor binding is a combined-image-sampler at binding 0,
one descriptor, `VK_SHADER_STAGE_FRAGMENT_BIT`; the sampler is nearest/clamp
with mipmap nearest, LOD 0, anisotropy off, opaque-black border.

### Behavior preserved from the C path

- Texture format: explicit RGBA8 (37) / BGRA8 (44); `Auto` prefers RGBA8 and
  falls back to BGRA8 when RGBA8 lacks sampled+transfer-dst support.
- Target format: explicit RGBA8/BGRA8; surface `Auto` prefers
  BGRA8, RGBA8, BGRA8-sRGB, RGBA8-sRGB, then the first exposed format. Offscreen
  `Auto` prefers RGBA8 then BGRA8 with color-attachment+transfer-src support.
- Surface extent: `currentExtent` when defined, clamped to min/max; the actual
  extent is allocated before mapping, so the former `BufferTooSmall`
  grow-and-retry wrapper is no longer needed.
- Present mode: requested mode → FIFO → first supported. Composite alpha:
  premultiplied → opaque → post-multiplied → inherit (P3.11e's no-flash order).
- BGRA8 texture upload bytes are swapped so sampling returns the caller's
  logical RGBA; BGRA8/sRGB target readback is swapped back to tightly packed
  RGBA8.
- Transparent target clear (all-zero `VkClearValue`) is retained, and the
  window test remains opt-in (`CHEMICAL_UI_GPU_TEXTURE_WINDOW=1`) on a
  zero-opacity, undecorated window with a fully transparent frame.
- Timings keep the same buckets: upload (map/copy), init (before first frame),
  draw (whole frame loop), readback (last frame), present (last frame), total.

## Real device results

Vulkan loader 1.4.341 / Mesa 26.0.8; **AMD Radeon Graphics (RADV RENOIR)** as
hardware and **llvmpipe (LLVM 21.1.8, 256 bits)** as software. Every successful
run asserts one draw / three vertices, one descriptor binding, nearest sampler,
shader bytes/hashes **916 / 0x931e1ed5** and **476 / 0xb5d9dcd9**, and
`diff=0` against the synthetic/CPU buffer (except the 16×16 capability call,
which has no CPU reference and asserts success/extent).

| run | target | device | extent | tex / target | init / upload / draw / readback / present / total (µs) |
|---|---|---|---:|---|---|
| TCC 1×1 RGBA | offscreen | RADV RENOIR | 1×1 | RGBA8 / RGBA8 | 34,240 / 16 / 1,324 / 14 / 0 / 35,565 |
| TCC 17×13 RGBA | offscreen | RADV RENOIR | 17×13 | RGBA8 / RGBA8 | 15,217 / 13 / 1,340 / 18 / 0 / 16,557 |
| TCC 33×7 BGRA tex | offscreen | RADV RENOIR | 33×7 | BGRA8 / RGBA8 | 15,748 / 16 / 1,311 / 20 / 0 / 17,060 |
| TCC 19×11 BGRA tgt | offscreen | RADV RENOIR | 19×11 | RGBA8 / BGRA8 | 15,576 / 13 / 1,402 / 121 / 0 / 16,979 |
| LLVM 1×1 RGBA | offscreen | RADV RENOIR | 1×1 | RGBA8 / RGBA8 | 33,692 / 11 / 1,275 / 12 / 0 / 34,968 |
| LLVM 33×7 BGRA tex | offscreen | RADV RENOIR | 33×7 | BGRA8 / RGBA8 | 15,293 / 14 / 1,335 / 17 / 0 / 16,629 |
| ASAN 1×1 RGBA | offscreen | RADV RENOIR | 1×1 | RGBA8 / RGBA8 | 45,400 / 12 / 1,990 / 13 / 0 / 47,391 |
| TCC UI frame | offscreen | RADV RENOIR | 220×140 | RGBA8 / RGBA8 | 19,238 / 44 / 1,383 / 497 / 0 / 20,622 |
| LLVM UI frame | offscreen | RADV RENOIR | 220×140 | RGBA8 / RGBA8 | 16,775 / 48 / 1,590 / 473 / 0 / 18,366 |
| ASAN UI frame | offscreen | RADV RENOIR | 220×140 | RGBA8 / RGBA8 | 24,329 / 52 / 1,969 / 502 / 0 / 26,299 |
| TCC UI frame | offscreen | llvmpipe | 220×140 | RGBA8 / RGBA8 | 26,135 / 109 / 5,511 / 11 / 0 / 31,647 |
| LLVM UI frame | offscreen | llvmpipe | 220×140 | RGBA8 / RGBA8 | 23,992 / 99 / 4,834 / 10 / 0 / 28,826 |
| ASAN UI frame | offscreen | llvmpipe | 220×140 | RGBA8 / RGBA8 | 39,902 / 105 / 7,647 / 13 / 0 / 47,549 |
| TCC headless 1 frame | headless | RADV RENOIR | 37×23 | RGBA8 / BGRA8 | 17,228 / 14 / 1,717 / 456 / 25 / 18,946 |
| TCC headless 3 frames | headless | RADV RENOIR | 37×23 | RGBA8 / BGRA8 | 18,054 / 14 / 3,056 / 460 / 21 / 21,110 |
| TCC headless 1 frame | headless | llvmpipe | 37×23 | RGBA8 / BGRA8 | 26,168 / 9 / 5,270 / 21 / 18 / 31,438 |
| TCC transparent window | window | RADV RENOIR | 320×200 | RGBA8 / BGRA8 | 21,850 / 82 / 74,543 / 38,657 / 83 / 96,394 |
| LLVM transparent window | window | RADV RENOIR | 320×200 | RGBA8 / BGRA8 | 22,035 / 86 / 68,064 / 33,604 / 56 / 90,099 |

The real 220×140 UI-frame test rasterizes the production `ui_kit` scene through
the CPU pipeline, decodes the lossless PNG to RGBA8, uploads/samples/readbacks
it, and asserts `diff=0` on both devices. The transparent window run asserted
`surface_created`, two acquired frames, two presented frames, `diff=0`, and no
desktop flash (zero opacity, undecorated, fully transparent frame).

### Typed failures

The test asserts, and the Chemical path returns, the exact typed statuses with
empty pixels:

| case | status |
|---|---|
| injected invalid sampler accepted by RADV | `SamplerFailed` (11) |
| injected invalid descriptor type accepted by RADV | `DescriptorFailed` (12) |
| injected invalid topology accepted by RADV | `PipelineFailed` (14) |
| injected bad draw (no vertices recorded) | `DrawFailed` (30) |
| injected invalid SPIR-V accepted by RADV | `ShaderInvalid` (31) |
| nonexistent loader path | `LoaderUnavailable` (1) |
| explicit `Index` device 99 | `NoDevice` (4) |
| missing window handles | `SurfaceFailed` (24) |
| injected missing `VK_KHR_surface` / headless / swapchain extension | `ExtensionUnavailable` (26) |
| injected no-present | `PresentUnsupported` (27) |
| `width == 0`, oversized frame, short source | `InvalidArgument` (22), `UploadFailed` (23) |

## Tests and commands

Every command was run from the repository root; exit code 0, logs committed
under `logs/`.

| id | command |
|---|---|
| shaders-check | `scripts/ui-gpu-shaders.sh --check` |
| texture-tcc/llvm/asan | `scripts/ui-test.sh --tcc|--llvm [--sanitize=address,undefined] --filter texture` |
| ui_frame-tcc/llvm/asan | `scripts/ui-test.sh --tcc|--llvm [--no-build] [--sanitize=address,undefined] --filter ui_frame` |
| gpu-tcc/llvm/asan | `scripts/ui-test.sh --tcc|--llvm [--no-build] [--sanitize=address,undefined] --filter gpu` |
| texture-window-tcc/llvm | `CHEMICAL_UI_GPU_TEXTURE_WINDOW=1 scripts/ui-test.sh --tcc|--llvm [--no-build] --filter texture` |
| lint | `scripts/ui-lint.sh` |
| api | `scripts/ui-api-index.sh --check` |
| catalog | `scripts/ui-catalog.sh --check` |
| docs | `scripts/ui-docs-check.sh --full` |
| verify | `scripts/ui-verify.sh --packet P9.5b` |

`--filter gpu` executes the policy/probe/offscreen/swapchain/window
WSI/pipeline/texture/quad/glyph/image suites in one process; every log ends
`ui gpu PASS`. Observed summary lines also include `ui texture PASS` for
`--filter texture` and `--filter ui_frame` on TCC, LLVM and ASAN/UBSAN. No
ASAN/UBSAN report was produced (`detect_leaks=0`; GTK leaks are the known
blocker).

## Verification of the C removal

```
$ test ! -e lang/libs/ui_gpu/src/vulkan_texture.c && echo removed   # removed
$ grep -c 'vulkan_texture.c' lang/libs/ui_gpu/chemical.mod          # 0
$ grep -c '^link c' lang/libs/ui_gpu/chemical.mod                   # 3
```

`git show HEAD:lang/libs/ui_gpu/src/vulkan_texture.c | wc -l` = **3,492**.
`chemical.mod` lost exactly the one `link c "src/vulkan_texture.c"` line.
`ui_gpu` now links only `vulkan_rect.c`, `vulkan_glyph.c`, `vulkan_image.c`.

## Limits / remaining risks

- Linux/BSD only (the ABI guard is 64-bit LP64; other targets fail closed).
- Still not the UI renderer: this is a texture/sampling primitive, not a
  display-list rasterizer; `renderer_implemented` stays false.
- Three GPU C shims (rect/glyph/image) and `fullscreen_spv.h` remain until
  P9.6; three UI CPU C shims remain until P9.7/P9.8.
- No device-loss recovery, swapchain resize supervision, GPU benchmarks/CI, or
  Windows/macOS/WASM backend is claimed. OUT_OF_DATE acquisition/present is a
  typed failure (the window *primitive* owns recreate-once; this texture path
  preserved the C behavior).
- The public `GpuTextureFormat` only distinguishes RGBA8/BGRA8; a surface that
  selects sRGB reports `Auto` exactly as the C path did.
- The opt-in window run observed a 320×200 X11 surface; Wayland window WSI is
  owned by the P9.4 native-window primitive, not re-proven here.
