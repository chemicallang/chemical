# 3. Component gallery index

There are **73 catalogued components**. Each has a generated page with props,
types/defaults, a usage example, semantics/a11y, keyboard behavior, do/don't,
and the real test/golden reference. The pages are generated from
[`../catalog.json`](../catalog.json) — do not hand-edit them.

- Entry point: [`../components/README.md`](../components/README.md)
- Machine catalog: [`../catalog.json`](../catalog.json), [`../llms.txt`](../llms.txt)
- Schema/discovery rules: [`../CATALOG.md`](../CATALOG.md)
- Regenerate/check: `scripts/ui-catalog.sh` / `scripts/ui-catalog.sh --check`

**No per-component fake screenshots are used here.** The visual references below
are real committed app screenshots and real golden fixtures. Component pages
link their own real test/golden reference; read the page for the exact filter.

## 3.1 Primitives & controls (24)

| Component | Page |
|---|---|
| Badge | [`badge.md`](../components/badge.md) |
| Divider | [`divider.md`](../components/divider.md) |
| Card | [`card.md`](../components/card.md) |
| Text | [`text.md`](../components/text.md) |
| Heading | [`heading.md`](../components/heading.md) |
| Label | [`label.md`](../components/label.md) |
| Icon | [`icon.md`](../components/icon.md) |
| Image | [`image.md`](../components/image.md) |
| Avatar | [`avatar.md`](../components/avatar.md) |
| Spacer | [`spacer.md`](../components/spacer.md) |
| Surface | [`surface.md`](../components/surface.md) |
| Skeleton | [`skeleton.md`](../components/skeleton.md) |
| Link | [`link.md`](../components/link.md) |
| Code | [`code.md`](../components/code.md) |
| Button | [`button.md`](../components/button.md) |
| IconButton | [`icon-button.md`](../components/icon-button.md) |
| Toggle | [`toggle.md`](../components/toggle.md) |
| Checkbox | [`checkbox.md`](../components/checkbox.md) |
| Radio | [`radio.md`](../components/radio.md) |
| RadioGroup | [`radio-group.md`](../components/radio-group.md) |
| Switch | [`switch.md`](../components/switch.md) |
| Slider | [`slider.md`](../components/slider.md) |
| SegmentedControl | [`segmented-control.md`](../components/segmented-control.md) |
| ToggleGroup | [`toggle-group.md`](../components/toggle-group.md) |

## 3.2 Forms & inputs (10)

| Component | Page |
|---|---|
| TextInput | [`text-input.md`](../components/text-input.md) |
| TextArea | [`text-area.md`](../components/text-area.md) |
| SearchField | [`search-field.md`](../components/search-field.md) |
| PasswordField | [`password-field.md`](../components/password-field.md) |
| NumberField | [`number-field.md`](../components/number-field.md) |
| Form | [`form.md`](../components/form.md) |
| FormSection | [`form-section.md`](../components/form-section.md) |
| FormField | [`form-field.md`](../components/form-field.md) |
| FormActions | [`form-actions.md`](../components/form-actions.md) |
| FormErrorSummary | [`form-error-summary.md`](../components/form-error-summary.md) |

## 3.3 Overlays (4)

| Component | Page |
|---|---|
| Menu | [`menu.md`](../components/menu.md) |
| Popover | [`popover.md`](../components/popover.md) |
| Tooltip | [`tooltip.md`](../components/tooltip.md) |
| CommandPalette | [`command-palette.md`](../components/command-palette.md) |

## 3.4 Dialogs, sheets & toasts (7)

| Component | Page |
|---|---|
| Dialog | [`dialog.md`](../components/dialog.md) |
| AlertDialog | [`alert-dialog.md`](../components/alert-dialog.md) |
| ConfirmDialog | [`confirm-dialog.md`](../components/confirm-dialog.md) |
| Sheet | [`sheet.md`](../components/sheet.md) |
| Toast | [`toast.md`](../components/toast.md) |
| ToastHost | [`toast-host.md`](../components/toast-host.md) |
| Scrim | [`scrim.md`](../components/scrim.md) |

## 3.5 Layout (3)

| Component | Page |
|---|---|
| Grid | [`grid.md`](../components/grid.md) |
| Wrap | [`wrap.md`](../components/wrap.md) |
| SplitPane | [`split-pane.md`](../components/split-pane.md) |

## 3.6 Navigation (8)

| Component | Page |
|---|---|
| Sidebar | [`sidebar.md`](../components/sidebar.md) |
| Shell | [`shell.md`](../components/shell.md) |
| Tabs | [`tabs.md`](../components/tabs.md) |
| Navbar | [`navbar.md`](../components/navbar.md) |
| Breadcrumb | [`breadcrumb.md`](../components/breadcrumb.md) |
| Pagination | [`pagination.md`](../components/pagination.md) |
| Toolbar | [`toolbar.md`](../components/toolbar.md) |
| StatusBar | [`status-bar.md`](../components/status-bar.md) |

## 3.7 Data views (3)

| Component | Page |
|---|---|
| VirtualList | [`virtual-list.md`](../components/virtual-list.md) |
| Table | [`table.md`](../components/table.md) |
| Tree | [`tree.md`](../components/tree.md) |

## 3.8 Pickers (5)

| Component | Page |
|---|---|
| Calendar | [`calendar.md`](../components/calendar.md) |
| DatePicker | [`date-picker.md`](../components/date-picker.md) |
| DateRangePicker | [`date-range-picker.md`](../components/date-range-picker.md) |
| TimePicker | [`time-picker.md`](../components/time-picker.md) |
| ColorPicker | [`color-picker.md`](../components/color-picker.md) |

## 3.9 Feedback & status (9)

| Component | Page |
|---|---|
| Alert | [`alert.md`](../components/alert.md) |
| Callout | [`callout.md`](../components/callout.md) |
| ProgressBar | [`progress-bar.md`](../components/progress-bar.md) |
| Spinner | [`spinner.md`](../components/spinner.md) |
| EmptyState | [`empty-state.md`](../components/empty-state.md) |
| ErrorState | [`error-state.md`](../components/error-state.md) |
| Stat | [`stat.md`](../components/stat.md) |
| Kbd | [`kbd.md`](../components/kbd.md) |
| StatusDot | [`status-dot.md`](../components/status-dot.md) |

## 3.10 Real visual references: apps

These are real headless renders committed with the examples. They demonstrate
composition, not a promise that every component has a dedicated thumbnail.

| App | Light | Dark |
|---|---|---|
| Settings | [`profile_light.png`](../../../examples/ui_settings/screenshots/profile_light.png) | [`profile_dark.png`](../../../examples/ui_settings/screenshots/profile_dark.png) |
| Dashboard | [`overview_light.png`](../../../examples/ui_dashboard/screenshots/overview_light.png) | [`overview_dark.png`](../../../examples/ui_dashboard/screenshots/overview_dark.png) |
| Chat | [`conversation_light.png`](../../../examples/ui_chat/screenshots/conversation_light.png) | [`conversation_dark.png`](../../../examples/ui_chat/screenshots/conversation_dark.png) |
| Media Library | [`library_light.png`](../../../examples/ui_media/screenshots/library_light.png) | [`library_dark.png`](../../../examples/ui_media/screenshots/library_dark.png) |

Gallery previews (click for the full committed PNG):

| Settings | Dashboard |
|---|---|
| [![Settings profile](../../../examples/ui_settings/screenshots/profile_light.png)](../../../examples/ui_settings/screenshots/profile_light.png) | [![Dashboard overview](../../../examples/ui_dashboard/screenshots/overview_light.png)](../../../examples/ui_dashboard/screenshots/overview_light.png) |
| **Chat** | **Media Library** |
| [![Chat conversation](../../../examples/ui_chat/screenshots/conversation_light.png)](../../../examples/ui_chat/screenshots/conversation_light.png) | [![Media library](../../../examples/ui_media/screenshots/library_light.png)](../../../examples/ui_media/screenshots/library_light.png) |

Regenerate with the real tours (they write the committed screenshots):

```bash
scripts/ui-test.sh --tcc --filter settings_tour
scripts/ui-test.sh --tcc --filter dashboard_tour
scripts/ui-test.sh --tcc --filter chat_tour
scripts/ui-test.sh --tcc --filter media_tour
```

## 3.11 Real visual references: page patterns

Page-pattern goldens are produced by the real layout/raster pipeline:
[`../patterns/`](../patterns/).

| Pattern | Light | Notes |
|---|---|---|
| Dashboard shell | [`dashboard_light_1x.png`](../patterns/dashboard_light_1x.png) | sidebar + KPIs + charts |
| Settings page | [`settings_light_1x.png`](../patterns/settings_light_1x.png) | header + section nav + form |
| Chat page | [`chat_light_1x.png`](../patterns/chat_light_1x.png) | nav + messages + composer |
| Auth page | [`auth_light_1x.png`](../patterns/auth_light_1x.png) | centered card |
| Master–detail | [`master_detail_light_1x.png`](../patterns/master_detail_light_1x.png) | list + detail |
| Data table | [`data_table_light_1x.png`](../patterns/data_table_light_1x.png) | toolbar + table |
| States | [`states_light_1x.png`](../patterns/states_light_1x.png) | loading/empty/error |
| Text 200% | [`settings_light_text200_1x.png`](../patterns/settings_light_text200_1x.png) | 200% golden build (not runtime reflow) |

## 3.12 Real visual references: component fixtures

These are real test fixtures under
[`lang/tests/ui/fixtures/`](../../../tests/ui/fixtures/), not mock images:

| Area | Golden |
|---|---|
| Kit gallery | [`gallery_light_1x.png`](../../../tests/ui/fixtures/kit/gallery_light_1x.png) |
| Charts | [`chart_light_1x.png`](../../../tests/ui/fixtures/kit/chart_light_1x.png) |
| Dialog | [`dialog_light_1x.png`](../../../tests/ui/fixtures/kit/dialog_light_1x.png) |
| Feedback | [`feedback_light_1x.png`](../../../tests/ui/fixtures/kit/feedback_light_1x.png) |
| Table | [`table_light_1x.png`](../../../tests/ui/fixtures/kit/table_light_1x.png) |
| Tree | [`tree_light_1x.png`](../../../tests/ui/fixtures/kit/tree_light_1x.png) |
| Navigation at 1440 | [`nav_1440_light_1x.png`](../../../tests/ui/fixtures/kit/nav_1440_light_1x.png) |
| Sheet | [`sheet_light_1x.png`](../../../tests/ui/fixtures/kit/sheet_light_1x.png) |
| Forms | [`forms_light_1x.png`](../../../tests/ui/fixtures/forms/forms_light_1x.png) |

Dark/compact/variant files sit next to each golden. The exact filters are
`kit`, `charts`, `dialogs`, `feedback`, `table`, `tree`, `navigation`, and
`forms`.

## 3.13 Discover and verify

```bash
# Read the generated index (73 pages)
sed -n '1,40p' lang/docs/ui/components/README.md

# Re-generate all pages/catalog/llms.txt, then drift-check
scripts/ui-catalog.sh
scripts/ui-catalog.sh --check
```

If you add or rename a component, update `scripts/ui_catalog.py` metadata,
regenerate, add a real test/golden, and update `../CATALOG.md`/`../API.md` per
[`lang/libs/ui/AGENTS.md`](../../../libs/ui/AGENTS.md). Do not hand-edit generated
pages or invent a thumbnail.
