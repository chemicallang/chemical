# P9.6c — Chemical-only Vulkan image-quad batch, zero GPU C shims

**State:** done · **Date:** 2026-12-15 ·
**Base:** `7ea1f5628` · **Commit:** uncommitted (parent review) · **Tag:** —.

## What changed

`lang/libs/ui_gpu/src/vulkan_image.c` (**3,029 lines**) is deleted, its one
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`, and the
obsolete generated C shader header
`lang/libs/ui_gpu/shaders/fullscreen_spv.h` (**468 lines**) is deleted. The
complete P3.11h RGBA image-quad batch is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_image.ch` | 2,295 | source conversion/premultiplied staging upload, device-local sampled image, nearest+linear clamp samplers, two-binding descriptor set, image vertex/index buffers, committed image SPIR-V pipeline, dynamic scissor, indexed draw, offscreen readback, timings, cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 2,242 | shared loader/ABI/instance+device helpers, extended with `VK_FILTER_LINEAR` (1) |
| `lang/libs/ui_gpu/src/spirv_embed.ch` | 469 | **generated** committed SPIR-V words + byte/FNV-1a constants (image pair used here) |
| `lang/libs/ui_gpu/chemical.mod` | — | zero `link c` entries |
| `scripts/ui-gpu-shaders.sh` | — | checks/updates committed `.spv`, `SHA256SUMS` and `spirv_embed.ch`; no longer generates or checks `fullscreen_spv.h` |
| `lang/tests/ui/src/gpu.ch` | — | adds `image-abi-layout` and the R8/RG8/RGB8 source-conversion parity matrix |

`ui_gpu` now contains no C/C++/header sources and links no C helper:
`find lang/libs/ui_gpu/src -name '*.c' -o -name '*.h' -o -name '*.cpp'` is
empty, and `grep -c '^link c' lang/libs/ui_gpu/chemical.mod` is `0`. The only
generated C in the package tree lives under `lang/libs/ui_gpu/build/` as
compiler output, not UI source.

The public surface is unchanged: `GpuImageQuad`, `GpuImageBatchDesc`,
`GpuImageBatch`, `GpuImageStatus`, `GPU_IMAGE_MAX_COUNT`,
`GPU_IMAGE_VERTEX_STRIDE`, `GPU_IMAGE_SAMPLER_BINDINGS`, `image_batch_draw`,
`image_batch_capabilities`, `image_batch_available`, every `GpuImageBatch`
accessor, and `GpuImageQuad.from_display_command`. The C ABI mirror records
(`VkImageQuad`/`VkImageDesc`/`VkImageResult`) and the `@extern`
`ui_gpu_vk_image_batch` bridge are gone because no record crosses the C
boundary any more. `GpuProbe.renderer_implemented` remains `false`; no UI
display-list, acceleration, device-loss, benchmark or Windows/macOS claim is
made.

No C/C++/Rust/JS/TS shim and no compiler feature were added.

## Chemical-only mechanism

- Reuses the P9.1–P9.6b loader (`@extern @no_mangle`
  `dlopen`/`dlsym`/`dlclose`, `unsafe (...) => ...` Vulkan pointers),
  `@repr("C")` records, the shared instance/device helpers, `VkInstanceGuard`,
  `VkLoader`, the shared `VkDeviceFunctions` table,
  `vulkan_select_physical_device`, `vulkan_memory_type`,
  `vulkan_format_supported`, and the generated image shader words.
- `vulkan_dyn.ch` adds only `VK_FILTER_LINEAR` (1); sampler/descriptor,
  vertex/index, copy-buffer, two-format and dynamic-scissor records/entry
  points were already shared from P9.5b and P9.6a.
- `VkImageContext` owns every device handle plus the resolved entry-point
  table. Its `@delete` destructor is the single cleanup path: unmap → device
  idle → pipeline → pipeline layout → fragment/vertex shader module →
  descriptor pool → descriptor set layout → linear/nearest sampler → fence →
  command pool → vertex buffer/memory → index buffer/memory → staging
  buffer/memory → readback buffer/memory → framebuffer → source view/target
  view → render pass → source image/memory → target image/memory → device.
  `VkInstanceGuard` destroys the instance and `VkLoader` closes the loader in
  reverse declaration order.
- `image_batch_draw` is a real GPU path: it validates the target/batch/source,
  expands R8/RG8/RGB8/RGBA8 straight source bytes, premultiplies every texel
  (`r*a/255`, `g*a/255`, `b*a/255`, `a`, truncated) into the host-visible
  staging buffer, copies it with `vkCmdCopyBufferToImage` into a device-local
  `RGBA8_UNORM` sampled image
  (`UNDEFINED → TRANSFER_DST_OPTIMAL → SHADER_READ_ONLY_OPTIMAL`), creates a
  nearest/clamp and a linear/clamp sampler on that view, writes a
  two-binding combined-image-sampler descriptor set, fills a vertex buffer
  (4 vertices/quad, stride 24: position + UV + opacity + filter selector) and
  a 32-bit index buffer, builds the committed image SPIR-V graphics pipeline
  (16-byte vertex push constant, descriptor set 0 bindings 0/1, 3 vertex
  attributes, dynamic scissor, `(ONE, ONE_MINUS_SRC_ALPHA)` blend), records
  one indexed draw with an integer scissor, transitions to
  `TRANSFER_SRC_OPTIMAL`, copies to a host-visible readback buffer,
  submits/waits on a fence, and maps/invalidates the result (BGRA8 swapped to
  RGBA8). Every returned pixel comes from the render target after the fence;
  nothing is fabricated. An empty or fully clipped batch still clears and
  reads back with `draw_calls == 0`.

### ABI decisions / guards

`vulkan_image_layout_ok()` checks the 64-bit System V / LP64 layout used by
Linux/BSD and fails closed (`InternalError: Vulkan ABI layout mismatch`) instead
of handing a guessed record to the loader. It is checked with the
probe/offscreen/pipeline/texture/rect guards, and the image test asserts it
directly (`image-abi-layout`).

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

- Validation/order: zero width/height `InvalidArgument`; target byte overflow
  `Overflow`; target >16384 `InvalidArgument`; count >16384 `CountTooLarge`;
  source >32-bit bytes or channels outside 1..4 `SourceInvalid`; upload
  byte-bound `Overflow`; drawable quad with another source id `SourceMismatch`
  (skipped/zero-size quads are not checked).
- Skip/keep: a quad is submitted only when its clamped opacity is positive, its
  logical `dst` and `src` rects are finite with positive size, and `filter` is
  nearest or bilinear; otherwise it is counted in `quads_skipped`. A
  non-finite or non-positive `scale` falls back to 1.0.
- Source upload (when at least one quad is kept): extent non-zero and
  ≤16384, channel count 1..4, byte length exactly `w*h*channels`, non-null
  bytes; otherwise `SourceInvalid`. Source format requires
  `SAMPLED_IMAGE | TRANSFER_DST` support for `RGBA8_UNORM`.
- Vertex layout: 4 vertices per quad, stride 24 (`vec2` position, `vec2` UV,
  `float` opacity, `float` linear selector); scaled device position is
  `x/y/width/height * scale`; UVs are source-pixel rect divided by source
  extent. Index layout: 6 `u32` indices per quad, `[0,1,2,2,3,0]`.
- Pipeline: committed `image.vert`/`image.frag` SPIR-V, 3 vertex attributes
  (R32G32 @0, R32G32 @8, R32G32 @16), 16-byte vertex push constant (target
  width/height), static viewport/scissor plus `VK_DYNAMIC_STATE_SCISSOR`,
  triangle list, no cull, one sample, no depth, descriptor set 0 bindings 0/1
  = nearest/linear combined image samplers on the same view, and premultiplied
  `(ONE, ONE_MINUS_SRC_ALPHA)` blending.
- Clip: `has_clip` uses floor(left/top) and ceil(right/bottom), clamps to the
  target extent, records the applied integer bounds, and skips the draw on an
  empty/inverted clip.
- Format: explicit RGBA8 (37) / BGRA8 (44); `Auto` prefers RGBA8 and falls back
  to BGRA8 when RGBA8 lacks color-attachment + transfer-src support.
- Readback is tightly packed RGBA8; BGRA8 target bytes are swapped. Timings
  keep the C buckets: init (before submit), draw (submit + fence), readback
  (map through unmap), total (from entry).
- Typed failures and messages keep the C path's shape: injected source upload,
  vertex/index buffers, invalid SPIR-V, invalid sampler/descriptor/topology,
  a draw that records no vertices, and injected readback failures each return
  their distinct status with an empty pixel buffer.

## Real device results

Vulkan loader 1.4.341 / Mesa 26.0.8; **AMD Radeon Graphics (RADV RENOIR)** as
hardware and **llvmpipe (LLVM 21.1.8, 256 bits)** as software. Every successful
run asserts shader bytes/hashes **1324 / 0x290c8ae1** and **1064 / 0xafdd1e22**,
push bytes 16, vertex stride 24, sampler bindings 2, the expected
submitted/skipped/vertex/index counts, and `total_micros >= init_micros`.
Opaque nearest cases assert `diff == 0`; bilinear/opacity/RG8-alpha cases assert
`over == 0` and `max <= 1`.

### TCC parity matrix (final TCC run; LLVM matches)

| case | target | quads (sub/skip) | nearest/linear | verts / idx / draws | RADV parity | llvmpipe parity |
|---|---|---|---|---:|---|---|
| blocks 1× | 32×32 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| npot 2× | 34×26 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| R8 source | 12×12 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| RG8 source | 12×12 | 1 (1/0) | 1/0 | 4 / 6 / 1 | diff 9, max 1, over 0 | **diff 0** |
| RGB8 source | 12×12 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| crop src rect | 32×26 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| clip | 32×32 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| bilinear 2× | 34×26 | 1 (1/0) | 0/1 | 4 / 6 / 1 | diff 522, max 1, over 0 | diff 339, max 1, over 0 |
| opacity 0.5 | 40×40 | 1 (1/0) | 1/0 | 4 / 6 / 1 | diff 2296, max 1, over 0 | diff 2871, max 1, over 0 |
| semi-alpha | 24×20 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| zero-size mixed | 16×16 | 3 (1/2) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| 1×1 | 1×1 | 1 (1/0) | 1/0 | 4 / 6 / 1 | **diff 0** | **diff 0** |
| large-N 4096 | 128×128 | 4096 (4096/0) | 4096/0 | 16384 / 24576 / 1 | **diff 0** | **diff 0** |
| production scene | 660×280 | 4 (4/0) | 3/1 | 16 / 24 / 1 | **diff 0** | **diff 0** |

Additional assertions (covered by `ui image_batch PASS`):

- **empty/zero-count batch**: `Ok`, `quad_count = quads_submitted =
  quads_skipped = index_count = draw_calls = 0`, every pixel is clear color.
- **empty clip**: `Ok`, `draw_calls = 0`, clear color only.
- **capability**: real 16×16 all-255 RGBA source with red/green 8×16 quads
  returns exact red at (4,8) and green at (12,8); `image_batch_available` is
  true.
- **typed failures**: `CountTooLarge`, `Overflow`, `InvalidArgument`
  (zero/huge target), `SourceInvalid` (channels / source bytes), `SourceMismatch`,
  `SamplerFailed`, `DescriptorFailed`, `VertexBufferFailed`, `IndexBufferFailed`,
  `ShaderModuleFailed`/`ShaderInvalid`, `PipelineFailed`, `DrawFailed`,
  `ReadbackFailed`, `SourceUploadFailed`, `LoaderUnavailable` (injected missing
  loader), `NoDevice` (device index 99).
- **renderer-neutral probe**: `GpuProbe.renderer_implemented` stays `false`.

### Real production DisplayList scene + committed PNGs

`image_production_scene()` loads the committed 600×80 UI fixture, crops the real
300×80 source, registers it in the CPU image store, builds a 660×280
`DisplayList` through the real `Painter`/`DisplayList` path with a solid
background and four placements (natural `None` bilinear, two 300×80/300×160
nearest fills, and a 600×160 stretch), derives every `GpuImageQuad` with the
`GpuImageQuad.from_display_command` helper, renders the CPU reference and draws
the same quads on both Vulkan devices. The CPU/GPU PNGs are byte-identical
(`diff = 0`).

| artifact | size | SHA-256 |
|---|---:|---|
| `p3.11h-image-scene-cpu.png` (CPU DisplayList) | 739,603 | `ca0b753f66c955e2db716226bc437dbe5c36fd88028d87fb70fde641f7ec4332` |
| `p3.11h-image-scene-gpu.png` (Vulkan readback) | 739,603 | `ca0b753f66c955e2db716226bc437dbe5c36fd88028d87fb70fde641f7ec4332` |

### Timings (microseconds; one device create/destroy per call)

| run | case | device | init | draw | readback | total |
|---|---|---|---:|---:|---:|---:|
| TCC | blocks 1× 32×32 | RADV RENOIR | 33,079 | 840 | 32 | 33,953 |
| TCC | blocks 1× 32×32 | llvmpipe | 26,576 | 7,456 | 2 | 34,036 |
| TCC | npot 2× 34×26 | RADV RENOIR | 14,750 | 554 | 47 | 15,355 |
| TCC | npot 2× 34×26 | llvmpipe | 27,937 | 6,776 | 1 | 34,716 |
| TCC | RG8 source 12×12 | RADV RENOIR | 17,998 | 586 | 18 | 18,604 |
| TCC | RG8 source 12×12 | llvmpipe | 25,170 | 6,428 | 0 | 31,601 |
| TCC | bilinear 2× 34×26 | RADV RENOIR | 16,678 | 588 | 34 | 17,303 |
| TCC | bilinear 2× 34×26 | llvmpipe | 23,396 | 6,654 | 1 | 30,053 |
| TCC | opacity 40×40 | RADV RENOIR | 16,504 | 556 | 39 | 17,102 |
| TCC | opacity 40×40 | llvmpipe | 22,279 | 5,432 | 1 | 27,714 |
| TCC | 4096 quads 128×128 | RADV RENOIR | 18,292 | 714 | 384 | 19,392 |
| TCC | 4096 quads 128×128 | llvmpipe | 24,025 | 9,108 | 6 | 33,142 |
| TCC | production 660×280 | RADV RENOIR | 21,150 | 1,124 | 2,923 | 25,198 |
| TCC | production 660×280 | llvmpipe | 26,587 | 7,974 | 79 | 34,641 |
| LLVM | production 660×280 | RADV RENOIR | 19,298 | 723 | 4,987 | 25,010 |
| LLVM | production 660×280 | llvmpipe | 24,702 | 6,877 | 90 | 31,671 |
| ASAN | 4096 quads 128×128 | RADV RENOIR | 23,676 | 355 | 288 | 24,322 |
| ASAN | 4096 quads 128×128 | llvmpipe | 43,332 | 17,074 | 7 | 60,416 |

## Tests and commands

Every command was run from the repository root; exit code 0, logs committed
under `logs/`.

| id | command | log |
|---|---|---|
| shaders-check | `scripts/ui-gpu-shaders.sh --check` | `logs/shaders-check.log` |
| image-tcc | `scripts/ui-test.sh --tcc --filter gpu_image` | `logs/image-tcc.log` |
| image-llvm | `scripts/ui-test.sh --llvm --filter gpu_image` | `logs/image-llvm.log` |
| image-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter gpu_image` | `logs/image-asan.log` |
| image_batch-tcc | `scripts/ui-test.sh --tcc --no-build --filter image_batch` | `logs/image_batch-tcc.log` |
| image_batch-llvm | `scripts/ui-test.sh --llvm --no-build --filter image_batch` | `logs/image_batch-llvm.log` |
| gpu-tcc | `scripts/ui-test.sh --tcc --no-build --filter gpu` | `logs/gpu-tcc.log` |
| gpu-llvm | `scripts/ui-test.sh --llvm --no-build --filter gpu` | `logs/gpu-llvm.log` |
| gpu-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter gpu` | `logs/gpu-asan.log` |
| reg-tcc | `for f in offscreen swapchain window pipeline texture quad gpu_glyph; do scripts/ui-test.sh --tcc --no-build --filter "$f"; done` | `logs/reg-tcc.log` |
| reg-llvm | `for f in offscreen swapchain window pipeline texture quad gpu_glyph; do scripts/ui-test.sh --llvm --no-build --filter "$f"; done` | `logs/reg-llvm.log` |
| lint | `scripts/ui-lint.sh` | `logs/lint.log` |
| api | `scripts/ui-api-index.sh --check` | `logs/api.log` |
| catalog | `scripts/ui-catalog.sh --check` | `logs/catalog.log` |
| docs | `scripts/ui-docs-check.sh --full` | `logs/docs.log` |
| verify | `scripts/ui-verify.sh --packet P9.6c` | `logs/verification.log` |

`--filter gpu_image` and `--filter image_batch` execute the full synthetic
1×/2×/channel-conversion/crop/clip/bilinear/opacity/alpha/zero-size/1×1/4096-quad,
real production DisplayList parity matrix, capabilities, typed failures,
`renderer_implemented` and `image-abi-layout` assertions. `--filter gpu`
executes all GPU primitives (probe, offscreen, swapchain, window, pipeline,
texture, rect, glyph, image) and passed on TCC, LLVM and LLVM ASAN/UBSAN.
Individual offscreen/swapchain/window/pipeline/texture/quad/gpu_glyph filters
also passed on TCC and LLVM.

## Deleted lines / non-claims

- Deleted `lang/libs/ui_gpu/src/vulkan_image.c` (3,029 lines) and its
  `link c "src/vulkan_image.c"` entry.
- Deleted `lang/libs/ui_gpu/shaders/fullscreen_spv.h` (468 lines); the only
  shader-word source is now the generated Chemical `src/spirv_embed.ch`.
- `lang/libs/ui_gpu/chemical.mod` has zero `link c` entries and
  `lang/libs/ui_gpu` has no C/C++/header source files.
- Remaining UI C shims are the three CPU ones tracked in `CHEMICAL_ONLY.md`:
  `lang/libs/ui/src/raster_simd.c`, `image_simd.c`, `shaping_ext.c`.
- Not migrated in this packet: GPU display-list rasterization, rounded
  rects/borders/lines/paths, multi-source image batches (typed `SourceMismatch`
  today), nine-slice image commands in the helper, non-identity transforms in
  the helper, full CPU/GPU golden parity for production scenes, device-loss
  recovery/resize supervision, GPU benchmarks/CI performance claims, and
  Windows/macOS backends. GLSL sources + committed `.spv` binaries remain
  explicit non-C artifacts per `CHEMICAL_ONLY.md`.
- `GpuProbe.renderer_implemented` remains `false`; P3.11 and P3.11h remain
  `review`.
