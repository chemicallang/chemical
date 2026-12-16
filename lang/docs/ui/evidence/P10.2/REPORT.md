# P10.2 — Settings demo readiness and shared text/picker fixes

**State:** done · **Date:** 2026-12-16 · **Base:** `f18b99b1c` ·
**Commit:** `c2bb1e10d` · **Tag:** `ui-P10.2`.

## Scope

Settings was functional in headless tests but needed real native interaction
coverage and visual cleanup. While auditing it, shared text layout/baseline and
tile-raster bugs were fixed that also affected the other examples and kit
goldens.

## Native Settings interaction tests

Real GTK event tests added to `lang/tests/ui/src/gtk.ch`:

| Test | Result |
|---|---|
| `settings_native_nav` | PASS — scale 2 pages Profile/Appearance/Notifications/Security and commands |
| `settings_native_search` | PASS — scale 2 click/type `api`, clear, retype, IBeam/Hand cursor |
| `settings_native_palette` | PASS — Ctrl+K open, Escape close, query `sec`, activate Security |
| `settings_native_appearance` | PASS — dark/light, compact/comfortable, 125/200/100 text scale, reduced motion, accent Teal |
| `settings_native_profile` | PASS — invalid→valid validation, save, typed/discard |
| `settings_native_security` | PASS — 2FA enable, revoke 2→3→2, dialog open/cancel/Escape/confirm |
| `settings_native_scroll` | PASS — scale 2 wheel scrolling exposes the delete action; real GDK scroll path |

## Visual/layout fixes

- Settings profile: two-column form spacing, search row width/alignment, inline
  field hints, Save/Discard alignment, and compact/200% reflow; section/card
  paddings and row heights corrected.
- Appearance and notifications: segmented controls, switches, accent swatches,
  and label/control alignment; responsive stacked rows on narrow/200% layouts.
- Security: 2FA and session rows, revoke actions, confirmation dialog control
  spacing and 200% text layout.
- New/updated Settings screenshots: `appearance_light`, `appearance_dark`,
  `notifications_light`, `profile_light`, `profile_dark`,
  `profile_high_contrast`, `profile_compact_200`, `security_light`,
  `security_dialog`, plus 200%/narrow state captures and `palette_light`.
- Shared UI/kit fixes:
  - `display_build_text_run` / rich text no longer adds the first baseline twice
    (text and edit overlays were pushed about one ascent low);
  - layout intrinsic/row measurement handles wrapped Fill text at real width;
  - tile raster glyph clipping snaps visible regions to whole pixels so damage
    tiles do not drop a glyph row;
  - switch/checkbox/radio, text input, menu/tooltip/palette/dialog, sidebar and
    table header spacing/alignment corrected;
  - layout finite/zero handling and edit overlay/Display geometry aligned.

Shared kit/pattern/design/eval goldens were regenerated for the real text/layout
changes (no pixel-identical re-encode bloat).

## Shared golden/isolation notes

- The baseline/text-layout fix changed real rendered pixels, so the golden-bearing
  filters were refreshed intentionally and verified individually: design, display,
  errors, text_pipeline, kit, forms, pickers, patterns, table, inputs, overlays,
  complex_text, shaper. Hand-coded per-gallery hash tables (kit, forms, pickers,
  patterns) were updated from the refreshed PNGs; stale header/search lift
  assertions in `table.ch`, `inputs.ch`, and `overlays.ch` now assert the correct
  baseline-aligned behavior (no synthetic lift transform).
- `complex_checks()` in `lang/tests/ui/src/main.ch` now resets the process-global
  style store, matching the other scene checks so complex PNG goldens do not depend
  on earlier suites' style-store pressure.
- Screenshots affected by the shared baseline/layout fixes were regenerated
  across Dashboard, Chat, Media and Settings; no pixel-identical PNG re-encodes
  were committed.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter settings` | PASS | `logs/settings-tcc.log` |
| `scripts/ui-test.sh --llvm --filter settings` | PASS | `logs/settings-llvm.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS — all Settings + Dashboard native tests | `logs/gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `logs/gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --no-build --filter complex_text` | PASS — after style-store isolation | `logs/complex-tcc.log` |
| `scripts/ui-test.sh --tcc --no-build --filter gpu` | PASS | `logs/gpu-tcc.log` |
| `scripts/ui-test.sh --tcc --no-build --filter media` | PASS | `logs/media-tcc.log` |
| `scripts/ui-test.sh --tcc --filter design/display/errors/text_pipeline/kit/forms/pickers/patterns/table/inputs/overlays/shaper` | PASS — refreshed fixtures and hashes | `logs/golden-refresh.log` |
| `scripts/ui-test.sh --tcc --no-build --filter '*'` | Interrupted by host/desktop kill (exit 137) during GPU scene benchmarks; no test failure observed; standalone GPU + media pass above | `logs/full-tcc-attempt.log` |
| `ui-lint`, `ui-api-index --check`, `ui-catalog --check`, `ui-docs-check --full`, `ui-verify --packet P10.2`, `ui-verify --self-test` | PASS | `logs/verification.log` |

## Limits

- Native event tests use real GTK/GDK event dispatch through `gtk_main_do_event`;
  hardware pointer delivery is covered by P3.9c scale-2 tests, not a physical
  pointer warp.
- No budgets/tests were lowered; appearance/security/profile behavior remains
  local deterministic demo behavior.
