# P4.7 — layout and navigation components

**Status:** green (single-window host path). **Date:** 2026-12-02.

## Components
Grid, Wrap, SplitPane (drag/keyboard/min), Sidebar (collapsible sections/items),
Page/Shell (header/nav/content/aside/footer), Tabs (controlled, keyboard,
overflow), Navbar, Breadcrumb, Pagination, Toolbar, StatusBar. All use tokens,
`CommandId` dispatch and a11y roles.

## Responsive / visual
- 640 / 1024 / 1440 nav scenes, light/dark, comfortable/compact, 1x/2x.
- Sidebar collapses, breadcrumb truncates, tabs keep keyboard selection,
  pagination clamps, split pane respects minimum sizes, status bar remains
  readable.
- Parent review: `nav_1024_light_1x.png` shows the shell, tabs, breadcrumb,
  cards, toolbar, pagination, details panel and status bar without sibling
  overlap or child overflow.

## Verification
- `ui-test --tcc --filter navigation` — PASS
- `ui-test --llvm --filter navigation` — PASS
- `ui-catalog.sh --check`, `ui-lint`, `ui-api-index --check` — PASS.

## Goldens
`sha256(nav_1024_light_1x.png) = 66c66ae21999ff1bbc498d2da656ce28dae42e8e9c0ae8ab312c9d6927c0c3ed`
`sha256(nav_1440_dark_1x.png) = f8a9158c5d3ce77a4448f91fc4d984fd8f1b3c538edfb7ee82e113ece0849973`
PNG goldens are recompressed losslessly; raw-pixel FNV hashes are unchanged.

## Limitations
- Native GTK command routing remains pending (headless navigation tests are green).
- Split-pane persistence and open/active state are app-controlled.
- No virtual table/tree (P4.8), charts, or native menus.
