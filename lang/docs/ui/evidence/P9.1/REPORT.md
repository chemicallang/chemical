# P9.1 — Chemical-only Vulkan loader and device probe

**State:** done · **Date:** 2026-12-14 · **Base:** `c97588a6a` ·
**Commit:** uncommitted worktree · **Tag:** none.

## What changed

`vulkan_probe.c` (610 lines) is deleted. The P3.10 loader/device probe is now
implemented in Chemical in:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui_gpu/src/vulkan_dyn.ch` | 475 | `dlopen`/`dlsym`/`dlclose`, `@repr("C")` Vulkan records, function-pointer types, loader/dispatch, ABI layout guard |
| `lang/libs/ui_gpu/src/vulkan_probe.ch` | 393 | real instance/physical-device enumeration, properties/queues/memory mapping, typed loader errors |

`lang/libs/ui_gpu/chemical.mod` no longer has
`link c "src/vulkan_probe.c"`. The other eight GPU C shims and the three CPU
C shims remain listed as migration debt in `lang/docs/ui/CHEMICAL_ONLY.md`.

## Chemical-only mechanism

- `@extern @no_mangle unsafe func dlopen/dlsym/dlclose` bind libc directly.
- Vulkan entry points are `unsafe (...) => ...` function-pointer types resolved
  with `dlsym`/`vkGetInstanceProcAddr`.
- Vulkan records use `@repr("C")` with exact field order and width.
- `VkLoader` and `VkInstanceGuard` have `@delete` destructors so every return
  path closes the loader and destroys the instance.
- `vulkan_probe_layout_ok()` checks exact `sizeof`/`offsetof` values for the
  Vulkan 1.0 records before dereferencing them. It fails closed on a non-64-bit
  or changed ABI instead of reading guessed memory.

No C helper, generated C shim, or new compiler feature was needed for this
packet.

## Real probe result

`libvulkan.so.1.4.341` reports:

- `AMD Radeon Graphics (RADV RENOIR)` — integrated hardware, API 1.4.335,
  vendor `0x1002`, device `0x15e7`, 5 queue families, graphics family 0,
  5297 MB device-local / 7946 MB total.
- `llvmpipe (LLVM 21.1.8, 256 bits)` — software, API 1.4.335, 1 queue family,
  graphics family 0, 14868 MB device-local / 14868 MB total.

The test also exercises:

- injected missing loader path → typed `LoaderUnavailable`, zero devices;
- real loader + missing entry point → typed `MissingSymbol`;
- exact ABI layout guard;
- the existing selection/fallback policy.

## Verification

| command | result | log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter gpu` | PASS | `logs/gpu-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gpu` | PASS | `logs/gpu-llvm.log` |
| `ASAN_OPTIONS=detect_leaks=0 scripts/ui-test.sh --llvm --sanitize=address,undefined --filter gpu` | PASS | `logs/gpu-asan.log` |
| `scripts/ui-lint.sh` | PASS (0 findings) | `logs/verification.log` |
| `scripts/ui-api-index.sh --check` | PASS (579 declarations) | `logs/verification.log` |
| `scripts/ui-catalog.sh --check` | PASS (73 components) | `logs/verification.log` |
| `scripts/ui-docs-check.sh --full` | PASS | `logs/verification.log` |
| `scripts/ui-verify.sh --packet P9.1` | PASS | `logs/verification.log` |

The TCC and LLVM logs both contain:

```text
gpu loader=libvulkan.so.1 api=1.4.341 devices=2
gpu device[0] ... AMD Radeon Graphics (RADV RENOIR)
gpu device[1] ... llvmpipe ...
gpu probe layout=1 missing-loader=1 missing-entry-typed=1
ui gpu PASS
```

## Limits / next migration packets

- This packet migrates the probe only. The still-C shims are:
  `vulkan_offscreen.c`, `vulkan_swapchain.c`, `vulkan_window.c`,
  `vulkan_pipeline.c`, `vulkan_texture.c`, `vulkan_rect.c`,
  `vulkan_glyph.c`, `vulkan_image.c`, plus `raster_simd.c`,
  `image_simd.c`, and `shaping_ext.c` under `ui`.
- `renderer_implemented` remains `false`; no acceleration claim.
- The probe is Linux/BSD only (`dlopen`), matching the P3.10 scope. Windows
  loader binding remains part of P3.12.
- P3.11 remains `review`; the next migration packet is P9.2 (offscreen core,
  removing `vulkan_offscreen.c`).
