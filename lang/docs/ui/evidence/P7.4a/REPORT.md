# P7.4a — True pinned table pane and Media seek fill

**Date:** 2026-12-07 · **Branch:** `main` · **State:** review · **Commit:** `b78c60f13` · tag `ui-P7.4a`
**Parent action:** review. No commit or tag was created by the implementing
agent.

## Scope

P7.4a fixes the two API gaps that the four dogfood apps actually exercised:

1. `ui_kit::table_view` pinned columns were only a `SurfaceSunken` background,
   and `offset_x` translated the whole body (header did not move).
2. The Media now-playing seek bar was a hardcoded 292px track that overflowed
   the card at some widths; P7.8b had bounded it to the card but it still did
   not fill the available width.

No speculative API was added. Multi/range selection, pointer drag-resize,
variable-height 100k tables and runtime 200% text reflow remain separate gaps.

## 1. Pinned prefix in `table_view`

`lang/libs/ui_kit/src/component.ch`

- A **leading prefix** of `DataColumn.pinned == true` with explicit `Px` widths
  becomes a real fixed pane. The pinned group occupies its natural width at
  `x = 0`; the remaining columns live in a clipped scroll viewport.
- The header and every row use the same partition: pinned cells are direct
  children of the fixed group, unpinned cells are inside a clipped content row.
  The scroll content row is translated by `-offset_x`, so pinned header/cells
  do not move while unpinned header/cells do.
- The row container remains one semantic `Role.Row`; pinned and unpinned cells
  are still descendants of that row. Header sort/command IDs, resize command
  IDs and cell keys are unchanged.
- `source.cell` is called exactly once per visible row/column; the cell is built
  once and attached to the pinned or scrolling group.
- The scroll viewport uses real layout clip (`clip(true)` +
  `overflow(Overflow.Clip)`) and a paint transform. Content cannot paint over
  the pinned pane.
- If the leading pinned prefix contains a non-`Px` width (e.g. `Fill`), the
  table falls back to the previous all-columns-scroll behavior rather than
  pretending to pin without a determinate width. A pinned column that appears
  after an unpinned column keeps its pin background but scrolls with the
  content. This is documented in a source comment; apps use a pinned prefix.
- `table_column_px` is the only additive public helper; it is a small `Px`
  probe needed because variant pattern binding inside the generic
  `table_view` instantiation is not currently supported by the compiler.

### Display clip fix (required for real clipping)

`lang/libs/ui/src/display.ch`

Text commands previously transformed their clip by the full accumulated
transform, including content translation. That let translated unpinned text
drag its ancestor viewport clip with it, so text could paint over the pinned
pane despite the viewport clip. Clip rects now use the transform's linear part
only (DPR scale/rotation) and ignore translation (`display_clip_xf`). This also
fixes hit records' `device_clip`.

Four display fixtures encoded the old translated-clip value for text inside a
translated node and were regenerated with `CHEMICAL_UI_UPDATE_GOLDENS=1`:
`scene01`, `scene07`, `scene13`, `scene19`. The change is a one-line clip
origin correction per scene (`1,2` → `0,0` in the fixture), not a visual
redesign.

### Regression test

`lang/tests/ui/src/table.ch` adds `PinnedTable` and `pinned_probe`:

- 3 rows × 3 columns, pinned `id` (120px), `name` (180px), `status` (140px),
  viewport 160px, `offset_x = 40`.
- Asserts pinned header and pinned body text do not move; unpinned header and
  body text move exactly 40px.
- Asserts the unpinned text clip remains at the pinned boundary (`x = 120`).
- Asserts zero builder diagnostics.
- Asserts exactly 9 `cell` calls for 3×3 rows, proving no duplicate cell build.

## 2. Media seek bar

`lang/examples/ui_media/src/ui.ch`

- Track is `Dim.Fill()` with a 120px minimum instead of a fixed 292px width.
- Fill is `Dim.Percent(pct / 100)` with real progress semantics preserved; no
  fake slider behavior was added.
- `lang/tests/ui/src/media.ch` adds `seek_check`, which probes 640/1024/1440:
  the track is 120–340px, never overflows the viewport, and the fill is the
  real `position / duration` fraction.
- Layout probe at 1440: track `x=1100, w=308` (previously 292), fill
  `w=69.4` for the default 42/150s position.

## Screenshots

`media_tour` was run on TCC (and the suite also on LLVM). Ten of the 13 Media
screenshots change by the 16px seek-fill extension (852 px at 2×); three
loading/empty/error screenshots are pixel-identical. Pixel diffs are confined
to the seek-bar strip. The debug PNG writer currently emits stored-block PNGs
(~5MB per 1440×900 frame), so the regenerated images were re-encoded with
PIL's optimizer from the actual tour pixels; no pixels were fabricated.
Hashes/dimensions are in `screenshot-hashes.txt`.

## Verification (all PASS)

| Command | Result |
|---|---|
| `scripts/ui-test.sh --tcc --filter table` | PASS |
| `scripts/ui-test.sh --llvm --filter table` | PASS |
| `scripts/ui-test.sh --llvm --filter table --sanitize=address,undefined` | PASS |
| `scripts/ui-test.sh --tcc --filter kit` | PASS |
| `scripts/ui-test.sh --llvm --filter kit` | PASS |
| `scripts/ui-test.sh --llvm --filter kit --sanitize=address,undefined` | PASS |
| `scripts/ui-test.sh --tcc/--llvm --filter tree` | PASS |
| `scripts/ui-test.sh --tcc/--llvm --filter virtual` | PASS |
| `scripts/ui-test.sh --tcc/--llvm --filter dashboard` | PASS |
| `scripts/ui-test.sh --tcc/--llvm --filter media` | PASS |
| `scripts/ui-test.sh --tcc --filter media_tour` | PASS |
| `scripts/ui-test.sh --tcc/--llvm --filter patterns` | PASS |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `scripts/ui-catalog.sh --check` | OK |
| `scripts/ui-lint.sh` | 0 findings |
| `scripts/ui-api-index.sh --check` | 485 declarations, OK |
| `scripts/ui-gen-theme.sh --check` | OK |
| `scripts/ui-gen-design.sh --check` | OK |
| `scripts/ui-verify.sh --self-test` | PASS |

Raw logs are in this directory (`table-*`, `kit-*`, `dashboard-*`, `media-*`,
`patterns-*`, `tree-*`, `virtual-*`, `full-*`, `catalog-check.log`, etc.).

## Honest limits

- Only a **leading pinned prefix with determinate `Px` widths** is a true fixed
  pane. A pinned column after an unpinned column is not reordered into the pane;
  it keeps the visual pin background and scrolls. Pinned `Fill`/`Percent`
  widths fall back to the previous scroll behavior.
- The table API does not own a horizontal scrollbar or wheel mapping; the app
  supplies `offset_x`. The fix is exercised by the new `offset_x > 0` test.
- Multi-selection/range selection, pointer drag-resize, variable-height 100k
  rows and runtime 200% text reflow are still separate gaps.
- Damage-only full-frame table scrolling is not claimed.
- No network, audio, real files or new app features were added.
