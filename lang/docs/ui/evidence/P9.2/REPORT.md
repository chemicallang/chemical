# P9.2 — Chemical-only Vulkan offscreen core

**State:** done · **Date:** 2026-12-14 ·
**Base:** `52e3bccde` · **Commit:** `205748e1d` · **Tag:** `ui-P9.2`.

## What changed

`lang/libs/ui_gpu/src/vulkan_offscreen.c` (1,702 lines) is deleted and its
`link c` entry is removed from `lang/libs/ui_gpu/chemical.mod`. The complete
offscreen primitive is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_offscreen.ch` | 1,091 | offscreen device/queue/image/render-pass/command/fence/readback/cleanup |
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 1,108 | shared loader + Vulkan ABI subset (extended by this packet) |

The public surface is unchanged: `GpuOffscreenDesc`, `GpuOffscreenImage`,
`GpuOffscreenStatus`, `GpuOffscreenSelection`, `GpuOffscreenFormat`,
`offscreen_clear`, `offscreen_capabilities`, `offscreen_available`.
`GpuProbe.renderer_implemented` remains `false`; no acceleration is claimed.

No C/C++/Rust/JS/TS shim was added and no compiler feature was needed.

## Chemical-only mechanism

- The P9.1 loader is reused: `@extern @no_mangle dlopen/dlsym/dlclose` plus
  `unsafe (...) => ...` Vulkan function pointers.
- `vulkan_dyn.ch` now carries the shared Vulkan 1.0 records the offscreen path
  needs (`VkImageCreateInfo`, `VkImageViewCreateInfo`, render-pass/subpass,
  command-pool/buffer, buffer/memory, fence/submit, image-memory-barrier,
  buffer-image-copy, mapped-memory-range, clear values), all `@repr("C")`.
- Shared helpers added to the core: `resolve_loader_symbol`,
  `resolve_device_proc`, `instance_proc_or_null`, `device_proc_or_null`,
  `loader_symbol_or_null`, `vulkan_format_supported`,
  `vulkan_memory_type`, and `copy_loader_path` (used by the remaining C-shim
  `.ch` wrappers too).
- `VkOffscreenContext` owns every device-level handle and resolved entry point;
  its `@delete` destructor is the single cleanup path (unmap, fence, command
  pool, buffer, readback memory, framebuffer, image view, render pass, image,
  image memory, device). `VkInstanceGuard` (P9.1) and `VkLoader` destroy the
  instance and close the loader after the device guard.
- `vulkan_offscreen_layout_ok()` checks exact `sizeof`/`offsetof` for every
  record before any is handed to the loader; the offscreen test reports
  `gpu offscreen layout=1`.

### ABI decisions

- All Vulkan records keep their exact LP64 field order/width; enum fields use
  `u32`-backed Chemical enums (`VkStructureType`) so layout is unchanged.
- `VkClearColorValue`/`VkClearValue` are real `@repr("C")` unions; the clear
  write is inside an explicit `unsafe` block because the active union member is
  not statically tracked (`SAFE-VALID-007`).
- `vkMapMemory` and `vkInvalidateMappedMemoryRanges` use the actual buffer
  allocation size instead of `VK_WHOLE_SIZE`. Both are valid Vulkan bounds and
  avoid emitting an unsuffixed `18446744073709551615` literal that TinyCC warns
  about; the mapped/invalidated region still covers the whole readback buffer.

## Real device results

`libvulkan.so.1.4.341`, Mesa 26.0.8, on this host:

| run | device | software | format | queue family | queues | memtype | pixels | bytes |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| auto 320×200 | AMD Radeon Graphics (RADV RENOIR) | 0 | RGBA8 (1) | 0 | 1/5 | 0 | 64000 | 256000 |
| rgba8 37×23 | AMD Radeon Graphics (RADV RENOIR) | 0 | RGBA8 (1) | 0 | 1/5 | 0 | 851 | 3404 |
| bgra8 31×17 | AMD Radeon Graphics (RADV RENOIR) | 0 | BGRA8 (2) | 0 | 1/5 | 0 | 527 | 2108 |
| software 16×8 | llvmpipe (LLVM 21.1.8, 256 bits) | 1 | RGBA8 (1) | 0 | 1/1 | 0 | 128 | 512 |
| capability 4×4 | AMD Radeon Graphics (RADV RENOIR) | 0 | RGBA8 (1) | 0 | 1/5 | 0 | 16 | 64 |

Every successful run asserts `all_pixels_equal(clear)`; RGBA8 and BGRA8 read
back the same logical RGBA bytes (BGRA is swapped during readback). The typed
failure cases also pass:

| case | status | pixels | message |
|---|---|---:|---|
| injected missing loader path | `LoaderUnavailable` (1) | 0 | `requested Vulkan loader path could not be loaded` |
| device index 99 | `NoDevice` (4) | 0 | no enumerated device |
| zero width | `InvalidArgument` (17) | 0 | `width and height must be non-zero` |
| width 16385 | `InvalidArgument` (17) | 0 | `image exceeds the supported 16384x16384 bound` |

Timings (TCC / LLVM / ASAN offscreen logs; microseconds):

| run | init | render | readback | total |
|---|---:|---:|---:|---:|
| auto (RADV) | 31,384 / 32,019 / 46,426 | 547 / 570 / 576 | 2,381 / 2,253 / 1,636 | 34,313 / 34,844 / 48,640 |
| bgra8 (RADV) | 15,515 / 15,726 / 21,292 | 501 / 493 / 528 | 287 / 281 / 289 | 16,305 / 16,502 / 22,111 |
| software (llvmpipe) | 27,164 / 28,091 / 53,333 | 160 / 217 / 282 | 2 / 1 / 3 | 27,329 / 28,311 / 53,620 |

`total_micros >= init_micros` holds in every run.

## Tests

The new `--filter offscreen` runs the same real offscreen checks directly
(dispatcher, `scripts/ui-test.sh`, and PASS line added). The `gpu` filter runs
the full GPU suite (offscreen + swapchain + window + pipeline + texture + quad +
glyph + image).

| command | result | log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter gpu` | PASS | `logs/gpu-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gpu` | PASS | `logs/gpu-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter gpu` | PASS | `logs/gpu-asan.log` |
| `scripts/ui-test.sh --tcc --filter offscreen` | PASS | `logs/offscreen-tcc.log` |
| `scripts/ui-test.sh --llvm --filter offscreen` | PASS | `logs/offscreen-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter offscreen` | PASS | `logs/offscreen-asan.log` |
| `quad`, `gpu_glyph`, `gpu_image`, `pipeline`, `texture` on TCC | PASS | `logs/regressions-tcc.log` |
| `quad`, `gpu_glyph`, `gpu_image`, `pipeline`, `texture` on LLVM | PASS | `logs/regressions-llvm.log` |
| `scripts/ui-lint.sh` | PASS (0 findings) | `logs/verification.log` |
| `scripts/ui-api-index.sh --check` | PASS (579 declarations) | `logs/verification.log` |
| `scripts/ui-catalog.sh --check` | PASS (73 components) | `logs/verification.log` |
| `scripts/ui-docs-check.sh --full` | PASS | `logs/verification.log` |
| `scripts/ui-verify.sh --packet P9.2` | PASS | `logs/verification.log` |

The still-C `quad`, `gpu_glyph`, `gpu_image`, `pipeline`, and `texture` filters
remain green on both backends.

## Documentation / manifests

- `lang/docs/ui/CHEMICAL_ONLY.md`: offscreen moved to the migrated list and out
  of the debt table; P9.2 marked done in the packet plan.
- `lang/docs/ui/STATUS.md` (and regenerated `STATUS.json`): P3.10/P3.11 notes
  now record the Chemical port, and a P9.2 row was added. P3.11 stays `review`.
- Historical packet manifests that listed the now-deleted
  `vulkan_offscreen.c` as an artifact were updated so `ui-verify --self-test`
  keeps validating every packet.
- `lang/docs/ui/packets/P9.2.json` records this packet and its evidence.

## Limits / remaining risks

- The offscreen path is still Linux/BSD only (`dlopen`), matching P9.1/P3.11a.
- Device selection/format/queue behavior is preserved, but the failure-path
  `GpuOffscreenImage.device_index` stays `0xFFFFFFFF` ("no device") where the
  old zeroed C result reported `0`; no test or documented contract depended on
  that field on failure.
- `total_micros` is measured before the resource-destructor cleanup runs, so it
  excludes teardown (the C shim included it). It still includes instance/device
  creation, submit, wait and readback, and `total >= init`.
- Success path deliberately keeps the whole device, image and readback buffer
  alive until the returned image is assembled; no resource is shared or cached.
- Seven GPU C shims remain migration debt (`swapchain`, `window`, `pipeline`,
  `texture`, `rect`, `glyph`, `image`) plus three UI CPU shims. P9.3 is next.
- `renderer_implemented` remains `false`; this packet does not make the UI
  renderer or claim acceleration.
