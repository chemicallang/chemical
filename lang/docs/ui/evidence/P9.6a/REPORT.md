# P9.6a — Chemical-only Vulkan solid-rectangle batch

**State:** done · **Date:** 2026-12-14 ·
**Base:** `e0caa771f` · **Commit:** `8260556e8` · **Tag:** `ui-P9.6a`.

## What changed

`lang/libs/ui_gpu/src/vulkan_rect.c` (**2,450 lines**) is deleted and its one
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
P3.11f solid-rectangle batch is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_rect.ch` | 1,641 | rectangle validation/skip policy, vertex/index buffers, committed rect SPIR-V pipeline, dynamic scissor, one `vkCmdDrawIndexed`, offscreen readback, timings, cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 2,239 | shared loader/ABI/instance+device helpers, extended with the vertex-input/dynamic-state records, structure type 27, buffer/index/format/blend/scissor constants, indexed-draw entry points and device-function table entries |
| `lang/libs/ui_gpu/src/spirv_embed.ch` | 469 | **generated** committed SPIR-V words + byte/FNV-1a constants (rect pair used here) |
| `lang/libs/ui_gpu/chemical.mod` | — | `vulkan_rect.c` link removed; two C shims remain (glyph/image) |

`scripts/ui-gpu-shaders.sh --update` now touches only the two remaining C
shims after regenerating the header, so it can no longer recreate
`vulkan_rect.c` (or the already-migrated texture shim).

The public surface is unchanged: `GpuRect`, `GpuRectBatchDesc`, `GpuRectBatch`,
`GpuRectStatus`, `GPU_RECT_MAX_COUNT`, `rect_batch_draw`,
`rect_batch_capabilities`, `rect_batch_available`, and every `GpuRectBatch`
accessor. `GpuProbe.renderer_implemented` remains `false`; no UI display-list,
acceleration, device-loss, benchmark or Windows/macOS claim is made.

No C/C++/Rust/JS/TS shim and no compiler feature were added. Two GPU C shims
remain migration debt: `vulkan_glyph.c`, `vulkan_image.c`.
`lang/libs/ui_gpu/shaders/fullscreen_spv.h` stays only for those two batch
shims; the remaining glyph/image migrations own its deletion. The C ABI mirror records
(`VkRect`/`VkRectDesc`/`VkRectResult`) are gone because no record crosses the C
boundary any more.

## Chemical-only mechanism

- Reuses the P9.1–P9.5b loader (`@extern @no_mangle` `dlopen`/`dlsym`/`dlclose`,
  `unsafe (...) => ...` Vulkan pointers), `@repr("C")` records, the shared
  instance/device helpers, `VkInstanceGuard`, `VkLoader`, the shared
  `VkDeviceFunctions` table, `vulkan_select_physical_device`,
  `vulkan_memory_type`, `vulkan_format_supported` and the generated rect
  shader words.
- `vulkan_dyn.ch` additions:
  - `VkStructureType.PipelineDynamicStateCreateInfo = 27`,
  - `VkVertexInputBindingDescription`, `VkVertexInputAttributeDescription`,
    `VkPipelineDynamicStateCreateInfo`,
  - `PFN_vkCmdBindVertexBuffers`, `PFN_vkCmdBindIndexBuffer`,
    `PFN_vkCmdDrawIndexed`, `PFN_vkCmdSetScissor`,
    `PFN_vkFlushMappedMemoryRanges` and their `VkDeviceFunctions` entries,
  - vertex/index buffer usage, `VK_INDEX_TYPE_UINT32`,
    `VK_VERTEX_INPUT_RATE_VERTEX`, `VK_FORMAT_R32G32_SFLOAT`,
    `VK_FORMAT_R32G32B32A32_SFLOAT`, premultiplied blend factors/op,
    `VK_DYNAMIC_STATE_SCISSOR` and `VK_WHOLE_SIZE`.
- `VkRectContext` owns every device handle plus the resolved entry-point table.
  Its `@delete` destructor is the single cleanup path: unmap → device idle →
  pipeline → pipeline layout → fragment/vertex shader module → fence → command
  pool → vertex buffer/memory → index buffer/memory → readback buffer/memory →
  framebuffer → image view → render pass → image → image memory → device.
  `VkInstanceGuard` destroys the instance and `VkLoader` closes the loader in
  reverse declaration order.
- `rect_batch_draw` is a real GPU path: it validates the target/batch, builds
  the vertex/index buffers (mapped, filled, flushed, unmapped), records a
  `UNDEFINED → COLOR_ATTACHMENT_OPTIMAL` barrier, the clear render pass,
  `vkCmdBindPipeline` → `vkCmdSetScissor` → `vkCmdBindVertexBuffers` →
  `vkCmdBindIndexBuffer` → `vkCmdPushConstants` → one `vkCmdDrawIndexed` (when
  rectangles remain), a `COLOR_ATTACHMENT_OPTIMAL → TRANSFER_SRC_OPTIMAL`
  barrier, and `vkCmdCopyImageToBuffer`, then submits/fences and maps/invalidates
  the host-visible readback. Nothing is fabricated: every returned pixel comes
  from the draw after the fence. An empty/fully-clipped batch still clears and
  reads back, with `draw_calls == 0`.

### ABI decisions / guards

`vulkan_rect_layout_ok()` checks the 64-bit System V / LP64 layout used by
Linux/BSD and fails closed (`InternalError: Vulkan ABI layout mismatch`) instead
of handing a guessed record to the loader. It is checked with the
probe/offscreen guards, and the quad test asserts it directly (`quad-abi-layout`).

| Record | `sizeof` | checked offsets |
|---|---:|---|
| `VkVertexInputBindingDescription` | 12 | binding 0, stride 4, input_rate 8 |
| `VkVertexInputAttributeDescription` | 16 | location 0, binding 4, format 8, offset 12 |
| `VkPipelineDynamicStateCreateInfo` | 32 | p_next 8, dynamic_state_count 20, p_dynamic_states 24 |

Handles are modeled as `*mut void` / `u64`, `VkDeviceSize` as `u64`, matching
LP64 Vulkan. No record is read or written through a field-order assumption that
the guard does not verify.

### Behavior preserved from the C path

- Kept/skipped: a rectangle is submitted only when `alpha*opacity > 0`, its
  logical `x/y/w/h` are finite, `w/h > 0`, and its scaled device coordinates are
  finite; otherwise it is counted in `rects_skipped`. A non-finite or
  non-positive `scale` falls back to 1.0, while `GpuRectBatch.scale` reports the
  caller's value (as the C path did).
- Vertex layout: 4 vertices per rectangle, stride 24 (`vec2` position + `vec4`
  premultiplied RGBA); premultiplied color is `clamp(color) * clamp(alpha) *
  clamp(opacity)`.
- Index layout: 6 `u32` indices per rectangle, `[0,1,2,2,3,0]`.
- Pipeline: two shader modules from the committed rect SPIR-V, a 16-byte vertex
  push constant (target width/height), static viewport/scissor plus
  `VK_DYNAMIC_STATE_SCISSOR`, triangle list, no cull, one sample, no depth, and
  premultiplied `(ONE, ONE_MINUS_SRC_ALPHA)` blending for color and alpha.
- Clip: `has_clip` uses floor(left/top) and ceil(right/bottom), clamps to the
  target extent, and records the applied integer bounds; an empty/inverted clip
  records no draw. Without a clip the scissor is the full target.
- Format: explicit RGBA8 (37) / BGRA8 (44); `Auto` prefers RGBA8 and falls back
  to BGRA8 when RGBA8 lacks color-attachment + transfer-src support.
- Readback is tightly packed RGBA8; BGRA8 target bytes are swapped. Timings keep
  the same buckets: init (before submit), draw (submit + fence), readback (map
  through unmap), total (from entry).
- Typed failures and messages keep the C path's shape: injected vertex/index
  buffers, invalid SPIR-V, invalid topology, a draw that records no vertices,
  and injected readback failures each return their distinct status with an
  empty pixel buffer.

## Real device results

Vulkan loader 1.4.341 / Mesa 26.0.8; **AMD Radeon Graphics (RADV RENOIR)** as
hardware and **llvmpipe (LLVM 21.1.8, 256 bits)** as software. Every successful
run asserts shader bytes/hashes **1104 / 0x14ecb52c** and **312 / 0xa7d9b0f9**,
push bytes 16, vertex stride 24, the expected submitted/skipped/vertex/index
counts, one draw and `total_micros >= init_micros`. Opaque scenes assert
`diff == 0`. Alpha/per-opacity scenes assert `over == 0` and `max <= 1`.

| run | scene | device | extent | rects / verts / idx / draws | init / draw / readback / total (µs) | parity |
|---|---|---|---:|---|---|---|
| TCC | opaque | RADV RENOIR | 64×48 | 7 / 28 / 42 / 1 | 33,662 / 481 / 95 / 34,240 | diff 0 |
| TCC | opaque | llvmpipe | 64×48 | 7 / 28 / 42 / 1 | 27,501 / 5,728 / 3 / 33,236 | diff 0 |
| TCC | alpha | RADV RENOIR | 32×32 | 3 / 12 / 18 / 1 | 16,049 / 775 / 29 / 16,856 | diff 0 |
| TCC | alpha | llvmpipe | 32×32 | 3 / 12 / 18 / 1 | 24,965 / 4,681 / 1 / 29,648 | max 1, over 0 (diff 640) |
| TCC | per-rect opacity | RADV RENOIR | 32×32 | 3 / 12 / 18 / 1 | 14,904 / 806 / 27 / 15,739 | max 1, over 0 (diff 288) |
| TCC | per-rect opacity | llvmpipe | 32×32 | 3 / 12 / 18 / 1 | 21,090 / 4,706 / 1 / 25,799 | max 1, over 0 (diff 432) |
| TCC | clip [8,6,32,26] | RADV RENOIR | 48×40 | 3 / 12 / 18 / 1 | 14,571 / 781 / 57 / 15,412 | diff 0 |
| TCC | clip [8,6,32,26] | llvmpipe | 48×40 | 3 / 12 / 18 / 1 | 22,742 / 4,876 / 1 / 27,621 | diff 0 |
| TCC | 2× scale | RADV RENOIR | 80×60 | 4 / 16 / 24 / 1 | 15,750 / 826 / 127 / 16,705 | diff 0 |
| TCC | 2× scale | llvmpipe | 80×60 | 4 / 16 / 24 / 1 | 20,762 / 4,619 / 2 / 25,390 | diff 0 |
| TCC | 1×1 | RADV RENOIR | 1×1 | 1 / 4 / 6 / 1 | 15,906 / 775 / 13 / 16,696 | diff 0 |
| TCC | 1×1 | llvmpipe | 1×1 | 1 / 4 / 6 / 1 | 20,930 / 4,555 / 1 / 25,490 | diff 0 |
| TCC | zero-size mixed | RADV RENOIR | 16×16 | 1/3 submitted, 2 skipped / 4 / 6 / 1 | 14,581 / 783 / 16 / 15,382 | diff 0 |
| TCC | 4096 rects | RADV RENOIR | 128×128 | 4096 / 16384 / 24576 / 1 | 17,459 / 913 / 404 / 18,778 | diff 0 |
| TCC | 4096 rects | llvmpipe | 128×128 | 4096 / 16384 / 24576 / 1 | 22,179 / 6,738 / 6 / 28,925 | diff 0 |
| TCC | display scene | RADV RENOIR | 200×120 | 5 / 20 / 30 / 1 | 15,962 / 822 / 406 / 17,192 | diff 0, PNG identical |
| TCC | display scene | llvmpipe | 200×120 | 5 / 20 / 30 / 1 | 21,003 / 5,022 / 8 / 26,035 | diff 0 |
| LLVM | opaque | RADV RENOIR | 64×48 | 7 / 28 / 42 / 1 | 33,031 / 569 / 84 / 33,685 | diff 0 |
| LLVM | opaque | llvmpipe | 64×48 | 7 / 28 / 42 / 1 | 25,351 / 5,352 / 3 / 30,708 | diff 0 |
| ASAN | opaque | RADV RENOIR | 64×48 | 7 / 28 / 42 / 1 | 45,860 / 570 / 63 / 46,494 | diff 0 |
| ASAN | opaque | llvmpipe | 64×48 | 7 / 28 / 42 / 1 | 52,714 / 10,721 / 3 / 63,440 | diff 0 |
| ASAN | 4096 rects | RADV RENOIR | 128×128 | 4096 / 16384 / 24576 / 1 | 19,572 / 633 / 265 / 20,471 | diff 0 |
| ASAN | 4096 rects | llvmpipe | 128×128 | 4096 / 16384 / 24576 / 1 | 39,805 / 13,521 / 10 / 53,338 | diff 0 |

The real 200×120 scene is built by the production `Painter`/DisplayList, its
CPU reference is rendered by the real `Rasterizer`/`ColorBuffer`, and the GPU
readback PNG is byte-identical to the CPU PNG
(`p3.11f-rect-scene-cpu.png == p3.11f-rect-scene-gpu.png`, sha256
`dd609fefd24099ac4263dd47c8b46382bbdf053c54f585227cb12b2488d34a67`).

### Typed failures

The test asserts, and the Chemical path returns, the exact typed statuses with
empty pixels:

| case | status |
|---|---|
| batch count > `GPU_RECT_MAX_COUNT` | `CountTooLarge` (25) |
| `width == 0` | `InvalidArgument` (17) |
| target > 16384×16384 | `InvalidArgument` (17) |
| byte count > 32-bit result bound | `Overflow` (26) |
| nonexistent loader path | `LoaderUnavailable` (1) |
| explicit `Index` device 99 | `NoDevice` (4) |
| injected bad vertex buffer | `VertexBufferFailed` (23) |
| injected bad index buffer | `IndexBufferFailed` (24) |
| injected invalid SPIR-V accepted by RADV | `ShaderInvalid` (22) |
| injected invalid topology accepted by RADV | `PipelineFailed` (20) |
| injected bad draw (no vertices recorded) | `DrawFailed` (21) |
| injected bad readback | `ReadbackFailed` (16) |

## Tests and commands

Every command was run from the repository root; exit code 0, logs committed
under `logs/`.

| id | command |
|---|---|
| shaders-check | `scripts/ui-gpu-shaders.sh --check` |
| quad-tcc | `scripts/ui-test.sh --tcc --filter quad` |
| quad-llvm | `scripts/ui-test.sh --llvm --filter quad` |
| quad-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter quad` |
| gpu-tcc | `scripts/ui-test.sh --tcc --no-build --filter gpu` |
| gpu-llvm | `scripts/ui-test.sh --llvm --no-build --filter gpu` |
| gpu-asan | `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter gpu` |
| lint | `scripts/ui-lint.sh` |
| api | `scripts/ui-api-index.sh --check` |
| catalog | `scripts/ui-catalog.sh --check` |
| docs | `scripts/ui-docs-check.sh --full` |
| verify | `scripts/ui-verify.sh --packet P9.6a` |

`--filter quad` executes the 23-line rectangle matrix plus the ABI, typed-failure
and `renderer_implemented=false` assertions. `--filter gpu` executes the full
GPU suite in one process: probe/policy, offscreen, headless swapchain, native
window WSI, pipeline, texture, quad, glyph and image. Observed per-suite line
counts are identical on TCC/LLVM/ASAN (offscreen 8, swapchain 7, window 12,
pipeline 6, texture 31, quad 23, glyph 27, image 26), and every log ends
`ui gpu PASS` / `ui-test: PASS`. No ASAN/UBSAN report was produced
(`detect_leaks=0`; GTK leaks are the known blocker).

## Verification of the C removal

```
$ test ! -e lang/libs/ui_gpu/src/vulkan_rect.c && echo removed   # removed
$ grep -c 'vulkan_rect.c' lang/libs/ui_gpu/chemical.mod          # 0
$ grep -c '^link c' lang/libs/ui_gpu/chemical.mod               # 2
```

`git show HEAD:lang/libs/ui_gpu/src/vulkan_rect.c | wc -l` = **2,450**.
`chemical.mod` lost exactly the one `link c "src/vulkan_rect.c"` line.
`ui_gpu` now links only `vulkan_glyph.c` and `vulkan_image.c`.

## Limits / remaining risks

- Linux/BSD only (the ABI guard is 64-bit LP64; other targets fail closed).
- Still not the UI renderer: this is a solid-rectangle batch primitive, not a
  display-list rasterizer; `renderer_implemented` stays false.
- Two GPU C shims (glyph/image) and `fullscreen_spv.h` remain until
  the remaining glyph/image migrations; three UI CPU C shims remain until P9.7/P9.8.
- No device-loss recovery, swapchain resize supervision, GPU benchmarks/CI, or
  Windows/macOS/WASM backend is claimed. The rectangle batch targets an offscreen
  image only; presentation remains owned by the texture/window primitives.
- Alpha and per-rect-opacity parity is intentionally one UNORM step, because the
  CPU path uses integer div-255 while the GPU blends in floating point; the tests
  report the differing-channel count and maximum delta instead of claiming exact
  parity there.
