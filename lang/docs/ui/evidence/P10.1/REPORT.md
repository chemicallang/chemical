# P10.1 — Dashboard demo readiness and shared layout/interaction fixes

**State:** done · **Date:** 2026-12-16 · **Base:** `4c64c1f62` ·
**Commit:** `ddb6f9a38` · **Tag:** `ui-P10.1`.

## Scope

The live Dashboard was interactive but brittle and visually rough. This packet
turns it into a demo-ready example and fixes the shared UI/kit/chart/picker
root causes found while doing so.

## Interaction and native GTK coverage

P3.9c fixed HiDPI hit-testing and cursors; P10.1 adds native app-level
regressions using the real GTK event path (`gtk_main_do_event` / GDK click,
key, scroll and motion) instead of debug-only injection:

| Test | Result |
|---|---|
| `dash_native_click_releases` | PASS — nav Releases, 7d range, Export, Refresh from error state, Custom range (`cmds=5`) at 2× |
| `dash_native_table` | PASS — sort Service, select row 1, pin release (`cmds=3`) |
| `dash_native_search` | PASS — native click field, type `api`, 12,500 rows, clear restores 100,000 |
| `dash_native_scroll` | PASS — real GDK smooth wheel scroll to offset 200 |
| `dash_native_cursor` | PASS — IBeam over search, Hand over button, changing real GDK cursor objects |
| `dash_native_keys` | PASS — Ctrl+K opens command palette, Escape closes it |
| `dash_native_palette` | PASS — query `rel`, activate Releases, closes palette and changes page |
| `gtk_native_canvas_probe` | PASS — real painted canvas pixels visible at 2× |

The scripted key helper now resolves **device hit records** for transformed /
virtualized nodes (table rows, scroll content) and falls back to layout rects;
this fixed a real LLVM-only failure where a raw layout rectangle missed the
virtualized row. Window wheel events now carry separate `scroll_dx/scroll_dy`
(tested through real GDK smooth scroll); the Windows path was updated for the
same `Event` struct.

## Visual/layout fixes

- Dashboard: one-row header controls at wide width and stacked controls at
  narrow/200%; Search field sized/aligned at the right edge with its label
  inside the field; KPI card spacing/typography; chart titles/legends/axes/ticks
  and footer labels no longer collide (compact human-readable axis labels);
  release table header border/separators, percentage-width columns, row
  alignment and selected-row/pin detail panel; compact/narrow scrolling keeps
  the whole page reachable; text-scale 200% layout keeps controls and rows
  inside viewport.
- Shared `ui`: canvas commands are painted and spliced into the UI display list
  for headless, GTK, extra windows, and `UiHarness` (charts/visualizers no
  longer disappear under UI chrome); device-space clip conversion in the
  rasterizer fixes 2× clipped scroll/table/card content; `Fill`/`Percent`
  sizing in stack and scroll layout; window scroll deltas in `Event`.
- Shared `ui_charts`: compact axis labels and chart frame/label geometry fixes.
- Shared `ui_kit`/pickers: text baseline/vertical centering helpers used by
  fixed-height buttons, fields, table headers and picker rows; date-range picker
  month navigation and reset/clear action wiring; table header radius so its
  border renders.
- Regenerated affected Dashboard screenshots and all shared golden fixtures
  (kit/pickers/patterns/design/eval); no intentional pixel fixture was left
  stale. New Dashboard states: `overview_text_200.png`,
  `overview_640_text_200.png`, `releases_text_200.png`, `palette_light.png`.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter dashboard` | PASS | `logs/dashboard-tcc.log` |
| `scripts/ui-test.sh --llvm --filter dashboard` | PASS | `logs/dashboard-llvm.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS — all Dashboard native tests + scale-2/cursor tests | `logs/gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS — same native suite | `logs/gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --filter dashboard_tour` | PASS — regenerated screenshots | `logs/dashboard-tour-tcc.log` |
| `scripts/ui-test.sh --tcc --filter '*'` | PASS — full TCC suite | `logs/full-tcc.log` |
| `ui-lint`, `ui-api-index --check`, `ui-catalog --check`, `ui-docs-check --full`, `ui-verify --packet P10.1`, `ui-verify --self-test` | PASS | `logs/verification.log` |

## Notes / limits

- The native interaction tests use real GTK/GDK events through
  `gtk_main_do_event`; hardware/compositor pointer delivery is still covered by
  the P3.9c scale-2 tests and not claimed for a physical warp.
- Table/pin/scroll native tests use a 1440×900 scale-1 window because a 2×
  1440×900 logical window does not fit a 1080p desktop; scale-2 interaction is
  covered by the top-control click test, search/cursor tests, and P3.9c.
- No test or budget was lowered. Existing `ui_dashboard` behavior and data
  remain deterministic and local.
