# P9.6b — Chemical-only Vulkan glyph-atlas batch

**State:** done · **Date:** 2026-12-14 ·
**Base:** `a1c89761b` · **Commit:** `116355fe1` · **Tag:** `ui-P9.6b`.

## What changed

`lang/libs/ui_gpu/src/vulkan_glyph.c` (**2,948 lines**) is deleted and its one
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
P3.11g R8 glyph-atlas batch is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_glyph.ch` | 2,101 | glyph validation/skip/page policy, R8 atlas staging upload, device-local sampled image, nearest/clamp sampler and descriptor set, glyph vertex/index buffers, committed glyph SPIR-V pipeline, dynamic scissor, one `vkCmdDrawIndexed`, offscreen readback, timings, cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 2,241 | shared loader/ABI/instance+device helpers, extended with `VK_FORMAT_R8_UNORM` (9) and `VK_FORMAT_R32_SFLOAT` (100) |
| `lang/libs/ui_gpu/src/spirv_embed.ch` | 469 | **generated** committed SPIR-V words + byte/FNV-1a constants (glyph pair used here) |
| `lang/libs/ui_gpu/chemical.mod` | — | `vulkan_glyph.c` link removed; one C shim remains (`vulkan_image.c`) |

`scripts/ui-gpu-shaders.sh --update` now touches only the last remaining C
shim (`vulkan_image.c`) after regenerating the header, so it can no longer
recreate `vulkan_glyph.c`.

The public surface is unchanged: `GpuGlyph`, `GpuGlyphBatchDesc`,
`GpuGlyphBatch`, `GpuGlyphStatus`, `GPU_GLYPH_MAX_COUNT`,
`GPU_GLYPH_VERTEX_STRIDE`, `GPU_GLYPH_SAMPLER_NEAREST`, `glyph_batch_draw`,
`glyph_batch_capabilities`, `glyph_batch_available`, and every `GpuGlyphBatch`
accessor. `GpuProbe.renderer_implemented` remains `false`; no UI display-list,
acceleration, device-loss, benchmark or Windows/macOS claim is made.

No C/C++/Rust/JS/TS shim and no compiler feature were added. The C ABI mirror
records (`VkGlyph`/`VkGlyphDesc`/`VkGlyphResult`) and the `@extern`
`ui_gpu_vk_glyph_batch` bridge are gone because no record crosses the C
boundary any more. One GPU C shim remains migration debt: `vulkan_image.c`.
`lang/libs/ui_gpu/shaders/fullscreen_spv.h` stays only for that shim; the
image migration owns its deletion.

## Chemical-only mechanism

- Reuses the P9.1–P9.6a loader (`@extern @no_mangle`
  `dlopen`/`dlsym`/`dlclose`, `unsafe (...) => ...` Vulkan pointers),
  `@repr("C")` records, the shared instance/device helpers, `VkInstanceGuard`,
  `VkLoader`, the shared `VkDeviceFunctions` table,
  `vulkan_select_physical_device`, `vulkan_memory_type`,
  `vulkan_format_supported`, and the generated glyph shader words.
- `vulkan_dyn.ch` additions: `VK_FORMAT_R8_UNORM` (9) and
  `VK_FORMAT_R32_SFLOAT` (100). Sampler/descriptor, vertex/index, copy-buffer
  and dynamic-scissor records/entry points were already shared from P9.5b and
  P9.6a.
- `VkGlyphContext` owns every device handle plus the resolved entry-point
  table. Its `@delete` destructor is the single cleanup path: unmap → device
  idle → pipeline → pipeline layout → fragment/vertex shader module →
  descriptor pool → descriptor set layout → sampler → fence → command pool →
  vertex buffer/memory → index buffer/memory → staging buffer/memory →
  readback buffer/memory → framebuffer → atlas view/target view → render pass
  → atlas image/memory → target image/memory → device. `VkInstanceGuard`
  destroys the instance and `VkLoader` closes the loader in reverse
  declaration order.
- `glyph_batch_draw` is a real GPU path: it validates the target/batch/page,
  stages the caller's R8 atlas bytes through a host-visible buffer, copies them
  with `vkCmdCopyBufferToImage` into a device-local `R8_UNORM` sampled image
  (`UNDEFINED → TRANSFER_DST_OPTIMAL → SHADER_READ_ONLY_OPTIMAL`), creates a
  nearest/clamp sampler and combined-image-sampler descriptor set, fills a
  vertex buffer (4 vertices/glyph, stride 36: position + UV + straight RGBA +
  opacity) and 32-bit index buffer, builds the committed glyph SPIR-V graphics
  pipeline (16-byte vertex push constant, descriptor set 0, dynamic scissor,
  `(ONE, ONE_MINUS_SRC_ALPHA)` blend), records one indexed draw with an
  integer scissor, transitions to `TRANSFER_SRC_OPTIMAL`, copies to a
  host-visible readback buffer, submits/waits on a fence, and maps/invalidates
  the result (BGRA8 swapped to RGBA8). Every returned pixel comes from the
  render target after the fence; nothing is fabricated. An empty or fully
  clipped batch still clears and reads back with `draw_calls == 0`.

### ABI decisions / guards

`vulkan_glyph_layout_ok()` checks the 64-bit System V / LP64 layout used by
Linux/BSD and fails closed (`InternalError: Vulkan ABI layout mismatch`) instead
of handing a guessed record to the loader. It is checked with the
probe/offscreen/pipeline/texture/rect guards, and the glyph test asserts it
directly (`glyph-abi-layout`).

| Record | `sizeof` | checked offsets |
|---|---:|---|
| `VkExtent3D` | 12 | — |
| `VkRect2D` | 16 | — |
| `VkImageCreateInfo` | 88 | format 24, extent 28, usage 56, initial_layout 80 |
| `VkBufferImageCopy` | 56 | image_subresource 16, image_extent 44 |
| `VkSamplerCreateInfo` | 80 | p_next 8, mag_filter 20, address_mode_w 40, border_color 72 |
| `VkDescriptorSetLayoutBinding` | 24 | descriptor_type 4, stage_flags 12 |
| `VkDescriptorSetLayoutCreateInfo` | 32 | p_bindings 24 |
| `VkDescriptorPoolSize` | 8 | — |
| `VkDescriptorPoolCreateInfo` | 40 | p_pool_sizes 32 |
| `VkDescriptorSetAllocateInfo` | 40 | p_set_layouts 32 |
| `VkDescriptorImageInfo` | 24 | image_view 8, image_layout 16 |
| `VkWriteDescriptorSet` | 64 | dst_set 16, descriptor_count 32, p_image_info 40 |
| `VkVertexInputBindingDescription` | 12 | stride 4, input_rate 8 |
| `VkVertexInputAttributeDescription` | 16 | location 0, binding 4, format 8, offset 12 |
| `VkPipelineDynamicStateCreateInfo` | 32 | dynamic_state_count 20, p_dynamic_states 24 |

Handles are modeled as `*mut void` / `u64`, `VkDeviceSize` as `u64`, matching
LP64 Vulkan.

### Behavior preserved from the C path

- Skip/keep: a glyph is submitted only when `alpha*opacity > 0`, its logical
  `x/y/width/height` are finite with positive size, and `u0..v1` are finite;
  otherwise it is counted in `glyphs_skipped`. A non-finite or non-positive
  `scale` falls back to 1.0.
- Page policy: only `desc.atlas_page` is uploaded; a drawable quad naming a
  different page fails with `PageMismatch` (empty pixels). Skipped/zero-size
  quads are not page-checked.
- Atlas validation (when at least one glyph is kept): extent non-zero and
  ≤16384, `atlas_width*atlas_height == atlas_pixels.size()`, non-null bytes;
  otherwise `AtlasInvalid`. Zero-glyph batches skip atlas upload/validation.
- Vertex layout: 4 vertices per glyph, stride 36 (`vec2` position, `vec2` UV,
  `vec4` straight RGBA, `float` opacity); scaled device position is
  `x/y/width/height * scale`. Index layout: 6 `u32` indices per glyph,
  `[0,1,2,2,3,0]`.
- Pipeline: committed `glyph.vert`/`glyph.frag` SPIR-V, 4 vertex attributes
  (R32G32 @0, R32G32 @8, R32G32B32A32 @16, R32 @32), 16-byte vertex push
  constant (target width/height), static viewport/scissor plus
  `VK_DYNAMIC_STATE_SCISSOR`, triangle list, no cull, one sample, no depth,
  descriptor set 0 binding 0 = combined image sampler, nearest/clamp sampler
  and premultiplied `(ONE, ONE_MINUS_SRC_ALPHA)` blending.
- Clip: `has_clip` uses floor(left/top) and ceil(right/bottom), clamps to the
  target extent, records the applied integer bounds, and skips the draw on an
  empty/inverted clip.
- Format: explicit RGBA8 (37) / BGRA8 (44); `Auto` prefers RGBA8 and falls back
  to BGRA8 when RGBA8 lacks color-attachment + transfer-src support. Atlas
  requires `SAMPLED_IMAGE | TRANSFER_DST` support for `R8_UNORM`.
- Readback is tightly packed RGBA8; BGRA8 target bytes are swapped. Timings
  keep the C buckets: init (before submit), draw (submit + fence), readback
  (map through unmap), total (from entry).
- Typed failures and messages keep the C path's shape: injected vertex/index
  buffers, invalid SPIR-V, invalid sampler/descriptor/topology, a draw that
  records no vertices, and injected readback failures each return their
  distinct status with an empty pixel buffer.

## Real device results

Vulkan loader 1.4.341 / Mesa 26.0.8; **AMD Radeon Graphics (RADV RENOIR)** as
hardware and **llvmpipe (LLVM 21.1.8, 256 bits)** as software. Every successful
run asserts shader bytes/hashes **1336 / 0x37ef99c1** and **960 / 0xc07c58a9**,
push bytes 16, vertex stride 36, sampler filter 0, descriptor bindings 1, the
expected submitted/skipped/vertex/index counts, and `total_micros >=
init_micros`. Fully covered opaque cases assert `diff == 0`; coverage/alpha
cases assert `over == 0` and `max <= 1`.

### TCC parity matrix (final TCC run; LLVM matches)

| case | target | scale / clip | glyphs (sub/skip) | atlas page | verts / idx / draws | RADV parity | llvmpipe parity |
|---|---|---|---|---:|---|---|---|---|
| synthetic pattern | 64×16 | 1× / none | 4 (4/0) | 64×64 R8 (4096 B) | 16 / 24 / 1 | diff 659, max 1, over 0 | diff 848, max 1, over 0 |
| synthetic pattern 2× | 128×32 | 2× / none | 4 (4/0) | 64×64 R8 | 16 / 24 / 1 | diff 2636, max 1, over 0 | diff 3392, max 1, over 0 |
| overlapping alpha/opacity | 32×32 | 1× / none | 3 (3/0) | 64×64 R8 | 12 / 18 / 1 | diff 768, max 1, over 0 | diff 752, max 1, over 0 |
| clip | 64×16 | 1× / `[6,3,26,13]` | 4 (4/0) | 64×64 R8 | 16 / 24 / 1 | diff 133, max 1, over 0 | diff 142, max 1, over 0 |
| real LiberationSans | 160×48 | 1× / none | 4 (4/0) | 1024×1024 R8 (1,048,576 B) | 16 / 24 / 1 | diff 985, max 1, over 0 | diff 733, max 1, over 0 |
| large-N solid | 256×256 | 1× / none | 4096 (4096/0) | 64×64 R8 | 16384 / 24576 / 1 | **diff 0** | **diff 0** |
| zero-size mixed | 16×16 | 1× / none | 3 (1/2) | 32×32 R8 (1024 B) | 4 / 6 / 1 | **diff 0** | **diff 0** |
| production shaped text | 280×100 | 1× / none | 23 (21/2) | 1024×1024 R8 | 84 / 126 / 1 | diff 1322, max 1, over 0 | diff 1322, max 1, over 0 |

Additional assertions (covered by `ui glyph_batch PASS`):

- **zero-glyph batch**: `Ok`, `glyph_count = glyphs_submitted = glyphs_skipped =
  index_count = draw_calls = 0`, every pixel is the clear color.
- **empty clip**: `Ok`, `draw_calls = 0`, clear color only.
- **capability**: real 16×16 all-255 R8 page with red/green 8×16 glyph quads
  returns exact red at (4,8) and green at (12,8); `glyph_batch_available` is
  true.
- **typed failures**: `CountTooLarge`, `Overflow`, `PageMismatch` (two pages in
  one batch), `AtlasInvalid` (wrong byte count / missing page), `SamplerFailed`,
  `DescriptorFailed`, `VertexBufferFailed`, `IndexBufferFailed`,
  `ShaderModuleFailed`/`ShaderInvalid`, `PipelineFailed`, `DrawFailed`,
  `ReadbackFailed`, `InvalidArgument` (zero/huge target), `LoaderUnavailable`
  (injected missing loader), `NoDevice` (device index 99).
- **renderer-neutral probe**: `GpuProbe.renderer_implemented` stays `false`.

### Real production DisplayList scene + committed PNGs

`glyph_production_scene()` builds a 280×100 `DisplayList` through the real
`ViewBuilder`/layout/display pipeline with `LiberationSans-Regular.ttf` at the
theme H1/body sizes (`Vulkan glyphs` + `Alpha 0123`). It renders the CPU
reference with `Rasterizer.new_with_atlas`, extracts every `GlyphQuad` from the
emitted `Text` commands, uploads `GlyphAtlas.page_view(0)` (1024×1024 R8), and
draws the same quads on both Vulkan devices. The CPU/GPU PNGs are non-identical
for real font coverage (CPU integer div-255 vs GPU float blend): 1,322
differing channels, maximum delta 1, zero channels over tolerance 1.

| artifact | size | SHA-256 |
|---|---:|---|
| `p3.11g-text-scene-cpu.png` (CPU DisplayList) | 112,173 | `b77972e580e949f53fe949b9ac133260b2db932a87c7b9554eb7ca8458418a35` |
| `p3.11g-text-scene-gpu.png` (Vulkan readback) | 112,173 | `9e9b7eeed6b6042772e5fdf9bb31d758dd963b2146cd3809d79c425417257f8d` |

### Timings (microseconds; one device create/destroy per call)

| run | case | device | init | draw | readback | total |
|---|---|---|---:|---:|---:|---:|
| TCC | synthetic 1× 64×16 | RADV RENOIR | 41,863 | 654 | 29 | 42,549 |
| TCC | synthetic 1× 64×16 | llvmpipe | 29,612 | 7,100 | 1 | 36,715 |
| TCC | synthetic 2× 128×32 | RADV RENOIR | 16,391 | 585 | 78 | 17,056 |
| TCC | synthetic 2× 128×32 | llvmpipe | 26,865 | 6,226 | 2 | 33,096 |
| TCC | alpha 32×32 | RADV RENOIR | 17,244 | 531 | 39 | 17,816 |
| TCC | alpha 32×32 | llvmpipe | 25,654 | 6,473 | 1 | 32,131 |
| TCC | clip 64×16 | RADV RENOIR | 17,244 | 536 | 38 | 17,819 |
| TCC | clip 64×16 | llvmpipe | 25,032 | 6,174 | 1 | 31,209 |
| TCC | LiberationSans 160×48 | RADV RENOIR | 19,819 | 729 | 139 | 20,689 |
| TCC | LiberationSans 160×48 | llvmpipe | 25,994 | 7,820 | 4 | 33,819 |
| TCC | 4096 glyphs 256×256 | RADV RENOIR | 20,357 | 680 | 1,110 | 22,148 |
| TCC | 4096 glyphs 256×256 | llvmpipe | 29,277 | 9,166 | 24 | 38,470 |
| TCC | production 280×100 | RADV RENOIR | 20,361 | 709 | 721 | 21,794 |
| TCC | production 280×100 | llvmpipe | 26,384 | 7,259 | 11 | 33,656 |
| LLVM | production 280×100 | RADV RENOIR | 17,409 | 809 | 472 | 18,692 |
| LLVM | production 280×100 | llvmpipe | 24,679 | 7,212 | 12 | 31,905 |
| ASAN | 4096 glyphs 256×256 | RADV RENOIR | 25,003 | 680 | 1,040 | 26,724 |
| ASAN | 4096 glyphs 256×256 | llvmpipe | 48,841 | 15,194 | 33 | 64,070 |

## Tests and commands

Every command was run from the repository root; exit code 0, logs committed
under `logs/`.

| id | command | log |
|---|---|---|
| shaders-check | `scripts/ui-gpu-shaders.sh --check` | `logs/shaders-check.log` |
| glyph-tcc | `scripts/ui-test.sh --tcc --filter gpu_glyph` | `logs/glyph-tcc.log` |
| glyph-llvm | `scripts/ui-test.sh --llvm --filter gpu_glyph` | `logs/glyph-llvm.log` |
| glyph-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter gpu_glyph` | `logs/glyph-asan.log` |
| gpu-tcc | `scripts/ui-test.sh --tcc --no-build --filter gpu` | `logs/gpu-tcc.log` |
| gpu-llvm | `scripts/ui-test.sh --llvm --no-build --filter gpu` | `logs/gpu-llvm.log` |
| gpu-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter gpu` | `logs/gpu-asan.log` |
| reg-tcc | `for f in offscreen swapchain window pipeline texture quad gpu_image; do scripts/ui-test.sh --tcc --no-build --filter "$f"; done` | `logs/reg-tcc.log` |
| reg-llvm | `for f in offscreen swapchain window pipeline texture quad gpu_image; do scripts/ui-test.sh --llvm --no-build --filter "$f"; done` | `logs/reg-llvm.log` |
| lint | `scripts/ui-lint.sh` | `logs/lint.log` |
| api | `scripts/ui-api-index.sh --check` | `logs/api.log` |
| catalog | `scripts/ui-catalog.sh --check` | `logs/catalog.log` |
| docs | `scripts/ui-docs-check.sh --full` | `logs/docs.log` |
| verify | `scripts/ui-verify.sh --packet P9.6b` | `logs/verification.log` |

`--filter gpu_glyph` executes the full synthetic 1×/2×, alpha/opacity, clip,
empty/zero-size/zero-count, 4096-glyph, real LiberationSans and production
DisplayList parity matrix, capabilities, typed failures, `renderer_implemented`
and `glyph-abi-layout` assertions. `--filter gpu` executes all GPU primitives
(probe, offscreen, swapchain, window, pipeline, texture, rect, glyph, image)
and passed on TCC, LLVM and LLVM ASAN/UBSAN. Individual offscreen/swapchain/
window/pipeline/texture/quad/image filters also passed on TCC and LLVM. No
glyph C file or `link c` entry remains (`chemical.mod` links only
`src/vulkan_image.c`).

## Deleted lines / non-claims

- Deleted `lang/libs/ui_gpu/src/vulkan_glyph.c` (2,948 lines) and its
  `link c "src/vulkan_glyph.c"` entry.
- Not migrated: `lang/libs/ui_gpu/src/vulkan_image.c` (image batch) and the
  C-generated `lang/libs/ui_gpu/shaders/fullscreen_spv.h` that it still
  includes; three UI CPU C shims are tracked separately.
- Not claimed: text shaping/line layout, multi-page atlas batches, linear/
  mipmapped sampling, rounded rects/borders/lines/paths, full CPU/GPU golden
  parity for production scenes, device-loss recovery, swapchain resize
  supervision, GPU benchmarks/CI performance claims, Windows/macOS backends.
- `GpuProbe.renderer_implemented` remains `false`; P3.11 and P3.11g remain
  `review`.
