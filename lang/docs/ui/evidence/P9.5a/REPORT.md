# P9.5a — Chemical-only Vulkan graphics pipeline (SPIR-V modules + draw)

**State:** done · **Date:** 2026-12-14 ·
**Base:** `7c6faf117` · **Commit:** — (uncommitted, parent reviews) · **Tag:** —.

## What changed

`lang/libs/ui_gpu/src/vulkan_pipeline.c` (**2,166 lines**) is deleted and its one
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
fullscreen SPIR-V graphics-pipeline path is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_pipeline.ch` | 1,187 | shader modules, pipeline layout/push constants, render pass/framebuffer, graphics pipeline, command buffer, `vkCmdDraw(3)`, submit/fence, readback, cleanup |
| `lang/libs/ui_gpu/src/spirv_embed.ch` | 469 | **generated** committed SPIR-V words + byte/FNV-1a constants (all 10 shaders) |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 2,007 | shared loader/ABI/instance+device helpers, extended with the pipeline records, entry points, selection helper and exact layout guard |
| `scripts/ui-gpu-shaders.sh` | 302 | now also generates `spirv_embed.ch`; still validates `.spv` with `spirv-val` and checks byte/FNV counts |

The public surface is unchanged: `GpuPipelineDesc`, `GpuPipelineImage`,
`GpuPipelineStatus`, `GpuPipelineSelection`, `GpuPipelineFormat`,
`pipeline_draw`, `pipeline_capabilities`, `pipeline_available`, and every
`GpuPipelineImage` accessor. `GpuProbe.renderer_implemented` remains `false`; no
UI frame, display list, acceleration, device-loss, benchmark or Windows/macOS
claim is made.

No C/C++/Rust/JS/TS shim and no compiler feature were added. Four GPU C shims
remain migration debt: `vulkan_texture.c`, `vulkan_rect.c`, `vulkan_glyph.c`,
`vulkan_image.c` (plus the three UI CPU C shims tracked separately).
`lang/libs/ui_gpu/shaders/fullscreen_spv.h` stays until P9.5b/P9.6 because
those four C shims still include it; it is no longer used by the pipeline.

## Chemical-only mechanism

- Reuses the P9.1 loader (`@extern @no_mangle` `dlopen`/`dlsym`/`dlclose`,
  `unsafe (...) => ...` Vulkan pointers), the P9.2/P9.3/P9.4 shared
  instance/device helpers and `@repr("C")` records.
- `vulkan_dyn.ch` additions:
  - `VkStructureType` values 16, 18–20, 22–26, 28, 30,
  - `VkShaderModuleCreateInfo`, `VkPipelineShaderStageCreateInfo`,
    `VkPipelineVertexInputStateCreateInfo`,
    `VkPipelineInputAssemblyStateCreateInfo`, `VkViewport`,
    `VkPipelineViewportStateCreateInfo`,
    `VkPipelineRasterizationStateCreateInfo`,
    `VkPipelineMultisampleStateCreateInfo`,
    `VkPipelineDepthStencilStateCreateInfo`,
    `VkPipelineColorBlendAttachmentState`,
    `VkPipelineColorBlendStateCreateInfo`, `VkPushConstantRange`,
    `VkPipelineLayoutCreateInfo`, `VkGraphicsPipelineCreateInfo`,
  - `PFN_vkCreate/DestroyShaderModule`, `PFN_vkCreate/DestroyPipelineLayout`,
    `PFN_vkCreateGraphicsPipelines`, `PFN_vkDestroyPipeline`,
    `PFN_vkCmdBindPipeline`, `PFN_vkCmdPushConstants`, `PFN_vkCmdDraw` and
    their entries in the shared `VkDeviceFunctions` table,
  - `vulkan_select_physical_device` (the shared auto/hardware/software/index
    policy with the offscreen scoring), so the pipeline does not duplicate
    device selection,
  - `vulkan_pipeline_layout_ok()`, the exact `sizeof`/`offsetof` guard below.
- `VkPipelineContext` owns every device handle plus the resolved entry-point
  table. Its `@delete` destructor is the single cleanup path: unmap → idle →
  pipeline → pipeline layout → fragment/vertex shader module → fence → command
  pool → readback buffer → readback memory → framebuffer → image view → render
  pass → image → image memory → device. `VkInstanceGuard` destroys the instance
  and `VkLoader` closes the loader in reverse declaration order, so every early
  return releases exactly what was created.
- `pipeline_draw` is a real GPU path: two `vkCreateShaderModule` calls from the
  committed words, a pipeline layout with a 16-byte fragment push-constant tint,
  a one-attachment RGBA8/BGRA8 render pass (CLEAR loadOp only), a triangle-list
  graphics pipeline with no vertex bindings and a static viewport/scissor,
  `vkCmdBeginRenderPass` → `vkCmdBindPipeline` → `vkCmdPushConstants` →
  `vkCmdDraw(3,1,0,0)` → `vkCmdEndRenderPass`, a transfer-src barrier,
  `vkCmdCopyImageToBuffer`, fence submit/wait, map/invalidate/readback and
  BGRA→RGBA byte swap. Nothing is fabricated: every returned pixel comes from
  the draw after the fence.

### ABI decisions / guards

`vulkan_pipeline_layout_ok()` checks the 64-bit System V / LP64 layout used by
Linux/BSD and fails closed (`InternalError: Vulkan ABI layout mismatch`) instead
of handing a guessed record to the loader:

| Record | `sizeof` | checked offsets |
|---|---:|---|
| `VkShaderModuleCreateInfo` | 40 | p_next 8, flags 16, code_size 24, p_code 32 |
| `VkPipelineShaderStageCreateInfo` | 48 | stage 20, module 24, p_name 32, p_specialization_info 40 |
| `VkPipelineVertexInputStateCreateInfo` | 48 | binding count 20/ptr 24, attribute count 32/ptr 40 |
| `VkPipelineInputAssemblyStateCreateInfo` | 32 | topology 20, primitive_restart_enable 24 |
| `VkViewport` / `VkRect2D` | 24 / 16 | — |
| `VkPipelineViewportStateCreateInfo` | 48 | viewport count 20/ptr 24, scissor count 32/ptr 40 |
| `VkPipelineRasterizationStateCreateInfo` | 64 | polygon_mode 28, cull_mode 32, front_face 36, line_width 56 |
| `VkPipelineMultisampleStateCreateInfo` | 48 | rasterization_samples 20, sample_shading_enable 24 |
| `VkPipelineDepthStencilStateCreateInfo` | 104 | depth_test_enable 20, depth_compare_op 28 |
| `VkPipelineColorBlendAttachmentState` | 32 | color_write_mask 28 |
| `VkPipelineColorBlendStateCreateInfo` | 56 | attachment_count 28, p_attachments 32, blend_constants 40 |
| `VkPushConstantRange` | 12 | size 8 |
| `VkPipelineLayoutCreateInfo` | 48 | set count 20/ptr 24, push count 32/ptr 40 |
| `VkGraphicsPipelineCreateInfo` | 144 | stage count 20, p_stages 24, state pointers 32–96, layout 104, render_pass 112, subpass 120, base handle/index 128/136 |

Handles are modeled as `*mut void` and `VkDeviceSize` as `u64`, matching LP64
Vulkan. The push-constant range is `VK_SHADER_STAGE_FRAGMENT_BIT`, offset 0,
size 16 — reported as `pipeline_layout_push_bytes = 16`.

## Shader blobs (generated)

`scripts/ui-gpu-shaders.sh --check` recompiles with the NDK `glslc`, runs
`spirv-val --target-env vulkan1.1`, verifies `SHA256SUMS`, and byte-compares the
generated header and Chemical module. The committed words are the same SPIR-V
that the C header carried; no hand edits.

| shader | bytes | words | FNV-1a | SHA-256 (prefix) |
|---|---:|---:|---|---|
| `fullscreen.vert.spv` | 916 | 229 | `0x931e1ed5` | `1b15a50c…` |
| `fullscreen.frag.spv` | 1108 | 277 | `0xd3f263bc` | `9758258e…` |
| `textured.vert.spv` | 916 | 229 | `0x931e1ed5` | `1b15a50c…` |
| `textured.frag.spv` | 476 | 119 | `0xb5d9dcd9` | `99d1a014…` |
| `rect.vert.spv` | 1104 | 276 | `0x14ecb52c` | `58b9e48c…` |
| `rect.frag.spv` | 312 | 78 | `0xa7d9b0f9` | `b577f9f6…` |
| `glyph.vert.spv` | 1336 | 334 | `0x37ef99c1` | `4a9574bb…` |
| `glyph.frag.spv` | 960 | 240 | `0xc07c58a9` | `b4cff632…` |
| `image.vert.spv` | 1324 | 331 | `0x290c8ae1` | `5dddd6c8…` |
| `image.frag.spv` | 1064 | 266 | `0xafdd1e22` | `6da8104b…` |

The pipeline reports only the fullscreen pair: 916/`0x931e1ed5` and
1108/`0xd3f263bc`, exactly as before.

## Real device results

Vulkan loader / Mesa 26.0.8; **AMD Radeon Graphics (RADV RENOIR)** as hardware
and **llvmpipe (LLVM 21.1.8, 256 bits)** as software. Every successful run
asserted the exact four quadrants (top-left red, top-right green, bottom-left
blue, bottom-right white), four distinct colors, one draw call / three
vertices, 16 push-constant bytes, and shader bytes/hashes.

| run | device | extent | format | init / draw / readback / total (µs) |
|---|---|---:|---|---|
| TCC hardware | RADV RENOIR | 48×32 | RGBA8 (37 / enum 1) | 45,150 / 652 / 49 / 45,853 |
| LLVM hardware | RADV RENOIR | 48×32 | RGBA8 (37 / enum 1) | 33,645 / 478 / 49 / 34,175 |
| ASAN hardware | RADV RENOIR | 48×32 | RGBA8 (37 / enum 1) | 46,537 / 564 / 45 / 47,148 |
| TCC software | llvmpipe | 24×16 | RGBA8 (37 / enum 1) | 30,086 / 6,682 / 1 / 36,773 |
| LLVM software | llvmpipe | 24×16 | RGBA8 (37 / enum 1) | 28,399 / 6,030 / 1 / 34,432 |
| ASAN software | llvmpipe | 24×16 | RGBA8 (37 / enum 1) | 52,471 / 10,723 / 2 / 63,199 |
| TCC BGRA8 | RADV RENOIR | 16×16 | BGRA8 (44 / enum 2) | 17,041 / 484 / 152 / 17,679 |
| TCC tinted | RADV RENOIR | 48×32 | RGBA8 (37 / enum 1) | 15,558 / 492 / 49 / 16,102 |

BGRA8 is read back byte-swapped to tightly packed RGBA8; the tinted draw zeroes
the red push-constant channel and asserts the top-left corner becomes black
while the top-right green corner is unchanged. `total_micros >= init_micros`
holds in every run.

### Typed failures

The test asserts, and the pipeline returns, the exact typed statuses without
pixels:

| case | status |
|---|---|
| corrupted/injected SPIR-V | `ShaderInvalid` (22) on RADV after `vkCreateShaderModule` accepts it; `ShaderModuleFailed` (18) when a driver rejects it |
| nonexistent loader path | `LoaderUnavailable` (1) |
| explicit `Index` device 99 | `NoDevice` (4) |
| `width == 0` | `InvalidArgument` (17) |
| width/height > 16384 | `InvalidArgument` (17) |
| byte count > 32-bit | `InvalidArgument` (17) |

Deep failures use the same `… failed (vk=N)` message shape as the other
primitives. No failure path draws or returns pixels (`pixels` is cleared).

## Tests and commands

Every command was run from the repository root; exit code 0, logs committed
under `logs/`.

| id | command |
|---|---|
| shaders-check | `scripts/ui-gpu-shaders.sh --check` |
| pipeline-tcc | `scripts/ui-test.sh --tcc --filter pipeline` |
| pipeline-llvm | `scripts/ui-test.sh --llvm --filter pipeline` |
| pipeline-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter pipeline` |
| gpu-tcc/llvm/asan | `scripts/ui-test.sh --{tcc,llvm} [--no-build] [--sanitize=address,undefined] --filter gpu` |
| regressions | `scripts/ui-test.sh --{tcc,llvm} --no-build [--sanitize=address,undefined] --filter {offscreen,swapchain,window,quad,gpu_glyph,gpu_image,texture}` |
| lint | `scripts/ui-lint.sh` |
| api | `scripts/ui-api-index.sh --check` |
| catalog | `scripts/ui-catalog.sh --check` |
| docs | `scripts/ui-docs-check.sh --full` |
| verify | `scripts/ui-verify.sh --packet P9.5a` |

Observed summary lines include `ui pipeline PASS`, `ui gpu PASS`,
`ui offscreen PASS`, `ui swapchain PASS`, `ui window PASS`, `ui quad PASS`,
`ui glyph_batch PASS`, `ui image_batch PASS`, `ui texture PASS`, and the TCC,
LLVM, and ASAN/UBSAN forms. No ASAN/UBSAN report was produced
(`detect_leaks=0`; GTK leaks are the known blocker).

## Verification of the C removal

```
$ test ! -e lang/libs/ui_gpu/src/vulkan_pipeline.c && echo removed   # removed
$ grep -c 'vulkan_pipeline.c' lang/libs/ui_gpu/chemical.mod          # 0
$ grep -c '^link c' lang/libs/ui_gpu/chemical.mod                     # 4
```

`git show HEAD:lang/libs/ui_gpu/src/vulkan_pipeline.c | wc -l` = **2,166**.
`chemical.mod` lost exactly the one `link c "src/vulkan_pipeline.c"` line.
`ui_gpu` now links only `vulkan_texture.c`, `vulkan_rect.c`,
`vulkan_glyph.c`, `vulkan_image.c`.

## Limits / remaining risks

- Linux/BSD only (the ABI guard is 64-bit LP64; other targets fail closed).
- The pipeline is still not the UI renderer: it draws a deterministic
  four-quadrant fullscreen triangle, not a display list.
- `fullscreen_spv.h` remains because four C shims still include it; P9.5b/P9.6
  must delete both the shims and the header.
- No device-loss recovery, swapchain resize supervision, GPU benchmarks/CI, or
  Windows/macOS/WASM backend is claimed.
- The injected bad shader is accepted at module creation by RADV, so the typed
  verdict is `ShaderInvalid` (the draw is never recorded); other drivers may
  reject it earlier as `ShaderModuleFailed`.
