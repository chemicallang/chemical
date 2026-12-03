# P4.8b — table and tree interactions

**State:** done (documented limitations) · **Date:** 2026-12-02
**Branch:** `feature/ui-v1` · **Base:** P4.7 `f9e1adb60`
**Predecessor:** P4.8 core (same uncommitted tree)

## Interaction matrix

| surface | implemented | verification |
|---|---|---|
| Table header sort | focusable column headers, `command_base + column` command, `sort_column`/`sort_desc` indicator (`▲`/`▼`), `Role.ColumnHeader` + selected state | builder test checks header command + semantics; gallery shows sorted Name |
| Table filter | `text_input` filter row (`show_filter`), controlled `filter`, clear command `command_base + 900`, active text visible | gallery shows active `row` filter; builder diagnostic check |
| Column resize | focusable resize handle per column, command `command_base + 200 + column`, `table_resize(width, delta, minimum)` helper | helper test; header resize handle command is focusable |
| Pinned columns | `DataColumn.pinned` renders a distinct `SurfaceSunken` header/cell background | gallery pins Name; limitation: visual pin only, not fixed against horizontal scroll |
| Horizontal/vertical scroll | controlled `offset_x`/`offset_y`, body translate on `offset_x`, sticky header | table app scroll/offset test; gallery anchored at row 50k |
| Row keyboard navigation | rows are focusable `ControlKind.Menu` controls; Up/Down/Home/End/PageUp/PageDown focus traversal (Page maps to the visible window endpoints); Enter dispatches `command_base + 1000 + row` | headless test: focus row 0, Down, Enter selects row 1; PageDown, Enter selects visible row 12 |
| Selection | controlled single selection, selected row background + `Role.Row` selected state; `SelectionMode` prop | table app selection test; gallery selected row 50,000 |
| Activate / scroll into view | row command base; `table_ensure_visible(row, offset, row_height, viewport)` helper | helper test (row 10 → offset 252) |
| Empty/loading/error | `empty` (`No rows`), `loading` (`Loading…`), `error` text states | builder path covered; no fake data |
| Table a11y | `Role.Table`, `Role.ColumnHeader`, `Role.Row`, sort/selected states | builder semantics test |
| Tree expand/collapse | app-owned expanded state; Left/Right keys toggle; tree rows focusable `ControlKind.Tree`; row command `command_base + row` | headless test: Right toggles expanded false |
| Tree keyboard | Up/Down/Home/End/PageUp/PageDown focus traversal; Left/Right reserved for tree toggle; Enter row command | tree keyboard test; 100k flattened source |
| Tree selection | controlled selected row, `Role.TreeItem`, level/expanded/selected states | tree gallery selected row 3; 100k source |
| Tree virtualization | visible+overscan window, only visible rows built | test asserts <100 item builds for 100k |
| Variable-height VirtualList | fixed-height path is production; variable-height scan remains functional for small lists | documented limitation; no 100k variable claim |

Core types: `TableSource`, `TableColumn`, `SelectionMode`, `SortSpec` in `ui`;
`DataColumn`, `TableProps`, `TreeSource`, `TreeProps`, `VirtualListProps` in
`ui_kit`. Sources and selection/offset state are app-owned and controlled.

## Performance / memory

Standalone LLVM `release_fast` benchmark (`lang/compiled/table_perf`, 100k rows,
offset row 50k, 5 runs, build + layout of the visible window):

| metric | value |
|---|---|
| p50 | 120 µs |
| p95 | 251 µs |
| p99 | 251 µs |
| max RSS | 20,020 KB |

The 8 ms gate is met on the scroll frame build+layout path. The full headless
debug screenshot path is ~284 ms p50 (startup, raster, PNG encode) and is not
the scroll gate. Tests still assert fewer than 100 item/cell builds for 100k
sources.

## Gallery

16 new/updated goldens: 8 table (sorted/filtered/pinned, selected row 50,000)
and 8 tree (expanded, selected row 3), at light/dark, comfortable/compact,
1×/2×. All inspected; no overlap or clipping. Table compact uses a shorter
header; tree compact currently uses the same row height as comfortable because
24 px clips text in the compact theme.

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
| `tree_light_1x.png` | `0xaf478d944aafb33a` | `c08da717a79f2ad5420b78dc09dc6e594d3244150bea1490900b94dbcfffad44` |
| `tree_light_2x.png` | `0xa23f8d32494cea6a` | `50b0189b3e963cd5965b4b3ec23fc51ec6320752180cd654b50a907fe6de3a8a` |
| `tree_light_compact_1x.png` | `0xaf478d944aafb33a` | `c08da717a79f2ad5420b78dc09dc6e594d3244150bea1490900b94dbcfffad44` |
| `tree_light_compact_2x.png` | `0xa23f8d32494cea6a` | `50b0189b3e963cd5965b4b3ec23fc51ec6320752180cd654b50a907fe6de3a8a` |
| `tree_dark_1x.png` | `0x440ba344dc868a80` | `215436a23df723233ac55efe6a9c16dab69d46c5d9f52d05934ee77e710e2b52` |
| `tree_dark_2x.png` | `0x7d136fe04ee494c9` | `519ff86208ec661c4700327e63006289eea7c24852bef13f5010995fb78b460b` |
| `tree_dark_compact_1x.png` | `0x440ba344dc868a80` | `215436a23df723233ac55efe6a9c16dab69d46c5d9f52d05934ee77e710e2b52` |
| `tree_dark_compact_2x.png` | `0x7d136fe04ee494c9` | `519ff86208ec661c4700327e63006289eea7c24852bef13f5010995fb78b460b` |

All 64 kit goldens were hashed; see `gallery-sha256-all.txt`.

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
- Variable-height VirtualList keeps the O(n) prefix scan; the 100k gate is
  fixed-height only.
- Tree compact uses comfortable row height (smaller heights clip text).
- Native GTK command routing remains pending; no charts/forms or native menus.
- TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
  const-qualified font-cache assignments; LLVM ASAN is the sanitizer evidence.
