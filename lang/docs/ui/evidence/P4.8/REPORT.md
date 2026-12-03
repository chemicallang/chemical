# P4.8 — virtual list, table and tree

**State:** done (documented limitations) · **Date:** 2026-12-02
**Branch:** `feature/ui-v1` · **Base:** P4.7 `f9e1adb60`
**Interaction follow-up:** [`P4.8b/REPORT.md`](../P4.8b/REPORT.md)

## Data-view matrix

| view | implemented | remaining |
|---|---|---|
| VirtualList | fixed-height visible+overscan window, controlled offset, 100k source, only visible items built; variable-height functional scan | variable-height prefix scan is O(n); no built-in scrollbar |
| Table | 100k source, sticky header, sort/filter header UI, resize handles, pinned visual columns, horizontal/vertical offsets, row keyboard nav/selection/activate, empty/loading/error, a11y roles, only visible cells built | true fixed pinned pane, multi/range selection, pointer-drag resize |
| Tree | 100k flattened source, expand/collapse + keyboard nav, selection/activate, virtualization, only visible rows built | compact density row height not reduced (text clipping) |

Core additions: `TableSource`, `TableColumn`, `SelectionMode`, `SortSpec` in
`ui`; `VirtualListProps`, `DataColumn`, `TableProps`, `TreeSource`,
`TreeProps` in `ui_kit`. Data sources and offset/selection state are app-owned;
component state is controlled.

## Performance / memory

Standalone LLVM `release_fast` benchmark (`lang/compiled/table_perf`, 100k
rows, offset row 50k, 5 runs, build + layout of the visible window):

| metric | value |
|---|---|
| p50 | 120 µs |
| p95 | 251 µs |
| p99 | 251 µs |
| max RSS | 20,020 KB |

The 8 ms gate is measured on the table scroll frame's **build + layout** path;
the full headless debug screenshot path was ~284 ms p50 (startup, raster, PNG
encode) and is not comparable to the scroll gate.

Only visible + overscan rows/cells are requested from the source; tests assert
fewer than 100 item/cell builds for 100k sources. Variable VirtualList remains
an O(n) prefix scan and is tested functionally, not as the 100k gate.

## Gallery

8 table goldens at light/dark, comfortable/compact, 1×/2× show a 100k table
anchored at row 50k, sticky headers, sorted `Name`, active `row` filter, pinned
Name column and selected row 50,000. All were inspected; no overlap/clipping.

| file | raw FNV | sha256 |
|---|---|---|
| `table_light_1x.png` | `0x8fec309a39ccada1` | `356d429da36d51194c818d6f33767e0c937e5d3ab7b6f107eb2dc6fc9f2be49d` |
| `table_light_2x.png` | `0xa8e6a0dd584047a8` | `77f6a8c8360c4da9cd2645cfa5cbce143ce06659d2235588f81de3f8ef9b8f21` |
| `table_light_compact_1x.png` | `0xd9e76896e6651d59` | `8ada9b0f205a9399f0be2afedf2a2cce36eb8ea95c6fb71dd308cf6ce79d2760` |
| `table_light_compact_2x.png` | `0x036940f948e2f4bb` | `dbaef0b9ba2ae80846c7501ce423f50f55e6130d73d9ea0653f1f04811184162` |
| `table_dark_1x.png` | `0xa7084ba1bac2a8b3` | `ff6dafc30f3147e34e1deae36d979eaa82f06e9739a6b113c3a10c8a9a30e16b` |
| `table_dark_2x.png` | `0x907b4d6cf86ec227` | `a33299786a68175d407b507ee6624298a0f7d93653b282d6bddb0ef8618c9a5c` |
| `table_dark_compact_1x.png` | `0x29c1f87e5a006e48` | `06946dda5d927c5218149d3d7a8bba32237423015bf00835175425a3e69b2ff2` |
| `table_dark_compact_2x.png` | `0x7c7a6633fd81d17e` | `6b7332a6762220a7142623a3e854c512039fc2f6aad1f23c49a95036cd0c4121` |

Tree and P4.8b interaction goldens are in
[`P4.8b/REPORT.md`](../P4.8b/REPORT.md).

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter table` | PASS |
| `ui-test --llvm --filter table` | PASS |
| `ui-test --llvm --filter table --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter tree` | PASS |
| `ui-test --tcc --filter virtual` | PASS |
| `ui-test --tcc --filter kit` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-test --tcc --filter controls` | PASS |
| `ui-test --tcc --filter inputs` | PASS |
| `ui-test --tcc --filter overlays` | PASS |
| `ui-test --tcc --filter dialogs` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-catalog.sh --check` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 476 declarations |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |

## Limitations / follow-ups

- Pinned columns are visually distinguished but still scroll with the body; a
  true fixed-pane implementation remains.
- Selection is single-row; multi/range selection is not implemented.
- Resize is command/helper driven; pointer drag is not wired.
- Variable-height VirtualList keeps the O(n) prefix scan; 100k is fixed-height.
- Tree compact uses comfortable row height (smaller heights clip text).
- The 8 ms gate is build+layout; full screenshot startup/raster is excluded.
- Native GTK command routing remains pending; no charts/forms or native menus.
- TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
  const-qualified font-cache assignments; LLVM ASAN is the sanitizer evidence.
