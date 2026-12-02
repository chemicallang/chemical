# P4.12 — charts v1 (Stage 4 gate)

**Status:** green. **Date:** 2026-12-03.

## Delivered
`ui_charts` provides line, area, grouped/stacked bar, scatter, pie/donut and
heatmap charts on the existing Canvas/Painter path. Axes, ticks, grid, legend,
tooltip, controlled selection/selection command, empty/loading/error states,
reduced-motion animation and theme/density modes are wired. Keyboard
selection/activation and an accessible table/description fallback are present.

The Dashboard scene now uses the chart engine instead of a hand-drawn gradient
plot.

## Performance
10k-point chart paint, LLVM release (5 runs): `p50 771 µs / p95 894 µs /
p99 894 µs`, under the 4 ms gate. TCC is functional.

## Visual
- `lang/tests/ui/fixtures/kit/chart_light_1x.png` — line/area/bar/scatter/pie/
  donut/heatmap plus loading/empty/error. All series/legends/axes render without
  overlap; inspected light/dark/high-contrast/compact at 1x/2x.
- `lang/tests/ui/fixtures/design/dashboard_light.png` — real Request volume
  area chart with axes/ticks; no placeholder plot.
- SHA: chart_light_1x `1f03fd542b3776243c7b313c82c4a74a0f3d840f28dae74b60dec0019fc35929`;
  dashboard_light `1fafb3742f806ea1e9e221a10c7ccb96c3f9802f4860ea5a95e9fe5bccb4eb76`.

## Verification
`ui-test --llvm --filter charts` PASS; `ui-catalog.sh --check` PASS;
`ui-api-index.sh --check` PASS (476 declarations); TCC/LLVM/full/design/table/
feedback regressions PASS in the packet logs.

## Limitations
Charts do not yet provide zoom/brush, stacked-area, annotations, or a separate
chart data-source abstraction; data is app-provided. Native GTK command routing
remains pending.
