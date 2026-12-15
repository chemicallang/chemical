# Chemical-only UI implementation rule

**Status:** binding · **Started:** 2026-12-14

First-party UI, WebView, GPU, and UI-test implementation is written in Chemical.
C, C++, Rust, JavaScript, TypeScript, and other implementation-language shims
are not permitted in these libraries. Raw OS/GPU ABIs are bound directly in
Chemical with:

- `@extern` for libc/system symbols,
- `dlopen`/`dlsym` and `unsafe (...) => ...` function pointers for optional
  runtime libraries,
- `@repr("C")` records for exact ABI layouts,
- raw pointers, `unsafe(...)`/`unsafe { ... }`, and inline `asm` only where the
  ABI or a measured hot loop requires it.

If a needed unsafe capability is missing from Chemical, add it to the compiler
with tests rather than hiding it behind another language.

C emitted by the Chemical compiler is a build output, not UI source. Generated
SPIR-V is a GPU binary asset built by the Chemical-only SPIR-V generator
(`lang/tools/ui_shader_gen`); no C or shader-language source remains in the UI
trees.

## Migration inventory

Migrated: `lang/libs/ui_gpu/src/vulkan_probe.c` (610 lines) → `vulkan_dyn.ch` +
`vulkan_probe.ch` in P9.1; `lang/libs/ui_gpu/src/vulkan_offscreen.c` (1,702
lines) → `vulkan_offscreen.ch` on the shared Chemical Vulkan core in P9.2;
`lang/libs/ui_gpu/src/vulkan_swapchain.c` (2,154 lines) →
`vulkan_swapchain.ch` on the same core in P9.3;
`lang/libs/ui_gpu/src/vulkan_window.c` (2,399 lines) →
`vulkan_window.ch` (native Wayland/X11 WSI) on the same core in P9.4;
`lang/libs/ui_gpu/src/vulkan_pipeline.c` (2,166 lines) →
`vulkan_pipeline.ch` plus the generated `spirv_embed.ch` shader-word module
on the same core in P9.5a;
`lang/libs/ui_gpu/src/vulkan_texture.c` (3,492 lines) →
`vulkan_texture.ch` (staging upload, device-local sampled image,
nearest/clamp sampler, combined-image-sampler descriptor set, textured
pipeline, offscreen/headless/window readback/present) on the same core in
P9.5b;
`lang/libs/ui_gpu/src/vulkan_rect.c` (2,450 lines) →
`vulkan_rect.ch` (vertex/index buffers, committed rect SPIR-V pipeline,
dynamic scissor, indexed draw, premultiplied blend, offscreen readback,
scale/clip/zero-size/count-overflow, typed failures) on the same core in
P9.6a;
`lang/libs/ui_gpu/src/vulkan_glyph.c` (2,948 lines) →
`vulkan_glyph.ch` (R8 atlas staging upload, device-local R8 sampled image,
nearest/clamp sampler, descriptor set, glyph vertex/index buffers stride 36,
committed glyph SPIR-V pipeline, dynamic scissor, indexed draw, offscreen
readback, 1x/2x scale/clip/skip/overflow, typed failures) on the same core in
P9.6b;
`lang/libs/ui_gpu/src/vulkan_image.c` (3,029 lines) →
`vulkan_image.ch` (RGBA8/RGB8/R8/RG8 source conversion + premultiplied staging
upload, device-local RGBA8 sampled image, nearest+linear clamp samplers,
two-binding descriptor set, image vertex/index buffers stride 24, committed
image SPIR-V pipeline, dynamic scissor, indexed draw, offscreen readback,
1x/2x scale/clip/skip/source-mismatch/typed failures, `ImageFit` helper) on the
same core in P9.6c. The generated C header
`lang/libs/ui_gpu/shaders/fullscreen_spv.h` was deleted in P9.6c; the committed
shader words live only in the generated Chemical `src/spirv_embed.ch` module.
**`lang/libs/ui_gpu` now has no C/C++/header shims and no `link c` entries.**
`lang/libs/ui/src/shaping_ext.c` (128 lines) →
`shaping_ext.ch` (Chemical `@extern` `dlopen`/`dlsym`/`dlclose` loader,
`@repr("C")` HarfBuzz/FriBidi records, unsafe function-pointer state, exact
return codes and cleanup) in P9.7a; `lang/libs/ui/src/image_simd.c` (222 lines)
→ `image_ops.ch` (Chemical nearest/bilinear blits and two-stop gradient) in
P9.7b; `lang/libs/ui/src/raster_simd.c` (724 lines) → `raster_ops.ch`
(Chemical clear/fill/blend/alpha-mask/rounded coverage/copy/scroll/present
kernels, little-endian word stores and aligned 64-bit SWAR spans, byte-exact
analytic fast/general paths) in P9.7c. **`lang/libs/ui` has no C/C++/header
source shims and no `link c` entries.** A packet is complete only when the
file is deleted, its `link c` entry is removed, and the existing real tests
still pass on TCC and LLVM. **P9.8b:** the ten GLSL `.vert`/`.frag` shader
sources under `lang/libs/ui_gpu/shaders/` were deleted and replaced by the
Chemical SPIR-V builder/assembler under `lang/tools/ui_shader_gen/src/`
(`spirv.ch`, `shaders.ch`, `main.ch`); `scripts/ui-gpu-shaders.sh` now builds
that generator with TCCCompiler/Compiler and runs it to regenerate byte-identical
`.spv` files, `SHA256SUMS`, and `lang/libs/ui_gpu/src/spirv_embed.ch`. No
non-Chemical implementation source remains in the UI trees.

No UI C/C++/header shim or shader-language source remains after P9.8b. The
only UI link line is the system math library (`link "m" if linux or freebsd`)
used for `floorf`.

P9.1/P9.2/P9.3/P9.4/P9.5/P9.6 establish the shared Chemical Vulkan core
(`vulkan_dyn.ch` records, entry points, loader, instance/device helpers,
memory/format helpers); the GPU package no longer contains any C shim or C
header dependency.

## Packet plan

1. **P9.1 — rule + dynamic loader + probe.** Record the rule, add the Chemical
   `dlopen`/`dlsym` loader and the Vulkan ABI subset needed by the probe, port
   `vulkan_probe.c`, remove its `link c`, and keep the real RADV + llvmpipe
   probe tests green on TCC and LLVM.
2. **P9.2 — offscreen core (done).** Port device creation, queue selection,
   image, memory, render pass, command buffer, fence, readback, and cleanup.
   Remove `vulkan_offscreen.c`.
3. **P9.3 — headless swapchain (done).** Port surface/swapchain/acquire/present.
   Remove `vulkan_swapchain.c`.
4. **P9.4 — native window WSI (done).** Port Wayland/X11 surface creation from
   live GTK/GDK handles and present. Remove `vulkan_window.c`.
5. **P9.5 — pipeline and texture.** **P9.5a (done):** port the fullscreen
   SPIR-V graphics pipeline (shader modules, pipeline layout/push constants,
   render pass/framebuffer, graphics pipeline, `vkCmdDraw(3)`, submit/fence,
   exact readback, cleanup) and generate `spirv_embed.ch`; remove
   `vulkan_pipeline.c`. **P9.5b (done):** port descriptor sets and texture
   upload/sampling; remove `vulkan_texture.c`.
6. **P9.6 — rect/glyph/image batches (done).** **P9.6a (done):** port the solid
   rectangle batch (`vulkan_rect.c` → `vulkan_rect.ch`) onto the shared core
   and remove its C shim. **P9.6b (done):** port the R8 glyph-atlas batch
   (`vulkan_glyph.c` → `vulkan_glyph.ch`) onto the shared core and remove its
   C shim. **P9.6c (done):** port the RGBA image-quad batch
   (`vulkan_image.c` → `vulkan_image.ch`) onto the shared core, remove its C
   shim and `link c`, and delete the obsolete generated C header
   `lang/libs/ui_gpu/shaders/fullscreen_spv.h`.
7. **P9.7 — CPU SIMD/shaping (done).** **P9.7a (done):** port the optional
   HarfBuzz/FriBidi runtime bridge (`shaping_ext.c` → `shaping_ext.ch`) to
   Chemical, remove its `link c`, and keep the real shaping/bidi/fallback/text
   tests green on TCC, LLVM and ASAN. **P9.7b (done):** port the image
   blit/bilinear/gradient kernels (`image_simd.c` → `image_ops.ch`).
   **P9.7c (done):** port the CPU raster hot loops (`raster_simd.c` →
   `raster_ops.ch`), remove its `link c`, and keep `lang/libs/ui` free of all
   C guest shims, `link c` entries, and C/C++/header sources. Performance was
   measured against the former C helper in release_fast: pure Chemical word
   stores/SWAR borrows and rounded fast/general paths matched the C baseline
   within host noise on LLVM/TCC, so no inline-asm or compiler feature was
   required; benchmark counters are unchanged.
8. **P9.8 — audit gate and shader source (done).** **P9.8a (done):** add
   `scripts/ui-chemical-only.sh` that fails on new `.c`/`.h` files under the UI
   libraries or new `link c` entries, with self-tests and CI/docs hooks.
   **P9.8b (done):** replace the remaining GLSL shader sources with the
   Chemical-only SPIR-V generator (`lang/tools/ui_shader_gen`) that rebuilds the
   committed `.spv`/`SHA256SUMS`/`spirv_embed.ch` byte-for-byte, delete all
   `.vert`/`.frag` sources, and extend the audit gate to forbid shader-language
   source extensions (`.vert`, `.frag`, `.glsl`, `.hlsl`, `.wgsl`, `.msl`,
   `.metal`, ...), while committed generated `.spv` binaries stay allowed.

## Non-C artifacts that remain explicit

- **SPIR-V binaries** (`lang/libs/ui_gpu/shaders/*.spv`) are committed GPU
  machine-code artifacts generated by the Chemical SPIR-V generator. They are
  not source, not C, and not executed on the CPU; the audit gate explicitly
  allows generated `.spv` while rejecting shader-language source files.
- **Chemical SPIR-V generator** (`lang/tools/ui_shader_gen/`) is the only shader
  source workflow. Its named opcode/type/binding/control-flow builder emits the
  exact committed SPIR-V bytes, SHA-256 sums, and `spirv_embed.ch`
  deterministically; `scripts/ui-gpu-shaders.sh --check` rebuilds it when a
  Chemical compiler is available (and otherwise verifies the pinned hashes) and
  optional `spirv-val` validation is used only when installed. `glslc`/GLSL
  tooling is not required; do not introduce another shader DSL or shader
  source extension silently.
- **Build scripts** under `scripts/` are tooling, not UI library source. They
  may invoke system tools; all UI behavior they build remains Chemical.
