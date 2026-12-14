# P3.10 — GPU backend interface, selection and Vulkan probe

**State:** review / partial · **Date:** 2026-12-07 · **Branch:** `feature/ui-linux-completion`

## What is implemented

- `lang/libs/ui_gpu/src/gpu.ch`: backend/device metadata, capabilities, typed
  init/device-loss errors, `GpuSelection`, deterministic `Renderer.Auto|Cpu|Gpu`
  and `GpuBackend.Auto|Vulkan` selection, preference/software policy, CPU
  fallback and visible warning/error reasons.
- `lang/libs/ui_gpu/src/vulkan_dyn.ch` + `vulkan_probe.ch`: a real Chemical-only
  `dlopen`-based Vulkan loader/physical-device probe (P9.1 replaced the former
  `vulkan_probe.c`; no C shim remains for the probe). No Vulkan headers or dev package are required;
  it enumerates loader/device names, API versions, device kinds, queue families,
  memory heaps and limits with a bounded result.
- `ui_host`/`ui_native` resolve the selection before a GTK frame and copy the
  resolved `renderer`/`gpu_backend` into `FrameInfo`. `Renderer.Gpu` with no
  renderer returns CPU with a typed `RendererPending` error and a visible warning;
  `Renderer.Auto` falls back without claiming acceleration.
- `lang/tests/ui/src/gpu.ch` covers the selection matrix, fallback/errors,
  software policy, and the real probe. `gpu` filter is wired into the test suite.

## Real probe on this host

`libvulkan.so.1` loader API **1.4.341** enumerated:

- `AMD Radeon Graphics (RADV RENOIR)` — integrated, hardware, API 1.4.335,
  vendor 0x1002, device 0x15e7, 5297 MB device-local / 7946 MB total.
- `llvmpipe (LLVM 21.1.8, 256 bits)` — software, API 1.4.335.

The logs print `gpu loader=... devices=2` and `gpu hardware devices=1`.

## What is not implemented (not claimed)

P3.10's swapchain/surface/present, buffers/textures/pipelines/samplers/fences/
descriptor layouts, resource caches, GPU render backend, device-loss recovery
and GPU golden parity remain **not done**. P3.11a (added after this report)
proves logical device + graphics queue + image + CLEAR render pass + readback on
RADV and llvmpipe; see `evidence/P3.11a/`. Swapchain/present, shaders/pipelines
and the UI frame remain P3.11b. P3.12–P3.13 (other GPU backends), P3.14
(parity/device loss) and P3.15 (benchmarks/CI) stay pending. The CPU rasterizer
remains the only renderer.

## Verification

| command | result |
|---|---|
| `--tcc --filter gpu` | PASS; real probe, devices=2 |
| `--llvm --filter gpu` | PASS; real probe, devices=2 |
| `--tcc/llvm --filter gtk` | PASS (host integration regression) |
| `--tcc --filter headless` | PASS |
| `--llvm --filter gpu --sanitize=address,undefined` | PASS (logs; no GPU render) |
| `--tcc/llvm --filter '*'` | PASS (logs) |
| `ui-lint`, `ui-api-index --check`, `ui-catalog --check` | PASS |

Logs: `gpu-tcc.log`, `gpu-llvm.log`, `gpu-asan-*.log`, `gtk-*.log`,
`headless-*.log`, `full-*.log`, `probe-loader-unavailable-tcc.log`.

## Honest next steps

1. P3.10 remainder: create instance/device/queue, swapchain abstraction, resource
   descriptors and caches; add simulated device-loss fallback.
2. P3.11: SPIR-V/Vulkan renderer for quads/rounded rects/text/images/clips and
   CPU-vs-GPU golden tolerance.
3. P3.14/P3.15: device-loss parity and measured budgets; only then can a hardware
   acceleration claim be made.
