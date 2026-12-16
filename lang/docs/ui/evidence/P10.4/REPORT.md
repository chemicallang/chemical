# P10.4 — Remove residual manual text lifts after baseline fix

**State:** done · **Date:** 2026-12-16 · **Base:** `abc42ed1f` ·
**Commit:** `98e2b6885` · **Tag:** `ui-P10.4`.

## Root cause

P10.2 fixed the shared text display baseline so text runs are placed from their
layout box top with the first baseline applied once. P10.1 had added manual
`Transform2D.translate(0, -px)` "lifts" to compensate for the old doubled
baseline in several components. P10.2 removed the lifts from buttons/inputs/kit
components but missed three remaining sites:

- `lang/examples/ui_dashboard/src/dashboard.ch` (`dash_lift_text` / `dash_lift_key`)
- `lang/libs/ui_charts/src/charts.ch` (`chart_lift_text`)
- `lang/libs/ui_kit/src/pickers.ch` (`pickers_lift_text`)

With the corrected baseline, those residual lifts pushed dashboard headings,
KPI/chart/button labels, sidebar labels, and picker/calendar text upward into
clipping (clearly visible in the live Dashboard window).

## Fix

- Removed all dashboard, chart, and picker lift helpers/calls; wrappers now
  simply forward to their component builders.
- Updated picker layout assertions to assert the correct baseline-aligned
  behavior (no synthetic lift transform) instead of expecting the obsolete lift.
- Refreshed affected fixtures and screenshots intentionally: pickers, forms,
  patterns, kit (charts/pickers galleries), and Dashboard tour screenshots,
  then rebuilt `golden_hashes.ch`, corpus/report/gallery and hard-coded per-filter
  hash tables from the real refreshed PNGs.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter dashboard` / `--llvm` | PASS | `logs/dashboard-tcc.log`, `dashboard-llvm.log` |
| `scripts/ui-test.sh --tcc --filter dashboard_tour` / `--llvm` | PASS | `logs/dashboard-tour-tcc.log`, `dashboard-tour-llvm.log` |
| `scripts/ui-test.sh --tcc --filter pickers` / `--llvm` | PASS | `logs/pickers-tcc.log`, `pickers-llvm.log` |
| `scripts/ui-test.sh --tcc --filter charts` / `--llvm` | PASS | `logs/charts-tcc.log`, `charts-llvm.log` |
| `scripts/ui-test.sh --tcc --filter kit` / `--llvm` | PASS | `logs/kit-tcc.log`, `kit-llvm.log` |
| `scripts/ui-test.sh --tcc --filter forms` / `--llvm` | PASS | `logs/forms-tcc.log`, `forms-llvm.log` |
| `scripts/ui-test.sh --tcc --filter patterns` / `--llvm` | PASS | `logs/patterns-tcc.log`, `patterns-llvm.log` |
| `ui-lint`, `ui-api-index --check`, `ui-catalog --check`, `ui_goldens.py check`, `ui-docs-check --full`, `ui-verify --packet P10.4`, `ui-verify --self-test` | PASS | `logs/verification.log` |

## Live verification

Rebuilt `/tmp/opencode/ui_launch/final/ui_dashboard_tcc` from current source and
relaunched it; the actual GTK window now shows un-clipped "Pulse", "Analytics",
sidebar labels, segmented range buttons, Custom range/Refresh/Export, and KPI
text. Chat live pointer/keyboard interaction was also verified on the rebuilt
binary (click Threads, type in search, Ctrl+K palette, Escape, wheel offset).

## Limits

- No full `*` suite rerun on the desktop after the earlier host/desktop kill
  recorded in P10.2; every affected filter passed individually on TCC and LLVM.
- No budgets or tests were lowered; only obsolete transforms were removed.
