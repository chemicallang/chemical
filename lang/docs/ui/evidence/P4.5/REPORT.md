# P4.5 — menus, popovers, tooltips and command palette

**State:** done · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P4.4 `0cbce6e3b`

## Overlay matrix

| component | controlled state | behavior / a11y | placement |
|---|---|---|---|
| Menu | `open`, `selected`, items, close command | sections/separators, icons, shortcuts, checked/disabled/danger, command dispatch, arrows/Home/End/Enter/Escape, roving focus, Menu/MenuItem semantics | Bottom/Top/Left/Right/Center with gap, flip and clamp |
| Popover | `open`, modal, close command | anchored overlay, Escape/click-outside close in app, modal focus trap, focus restore app-owned | placement, gap, flip, clamp |
| Tooltip | `visible`, delay data | hover/focus delay helper, max width, Tooltip semantics, no focus trap | placement, gap, flip, clamp |
| CommandPalette | `open`, `query`, `selected` | search field, filtered groups, icons/shortcuts, empty state, command dispatch, focus trap, Escape/close | anchored or centered |

`ViewBuilder.overlay_options(node, placement, gap, clamp, flip, trap)` stores
placement/focus-trap metadata; `layout_place_overlay` flips/clamps against the
viewport. Default `OverlayPlacement.AnchorStart` preserves legacy overlay
placement for existing tests. Menu/palette items use `ControlKind.Menu` for
arrow navigation without selecting; Enter dispatches the command. Overlay
layers are Tooltip < Popover < Menu < Dialog < Toast, so cross-overlay z-order
is deterministic.

Focus trap is enforced by overlay metadata plus
`ui_internal::focus_next_in_scope`; the app restores focus on close. Click
outside and Escape are app-controlled through the controlled `open` prop.

## Catalog / docs

`ui-catalog.sh --check` passes. The catalog now covers 33 components, including
Menu, Popover, Tooltip and CommandPalette. Compile-checked overlay examples are
in `catalog_snippets::overlay_check`.

## Gallery

The `Overlays` section uses four separate anchor rows so the open menu,
anchored popover, tooltip and command palette do not overlap one another or the
form/state sections. The palette shows query `file` and a filtered command
list; empty-state behavior is covered by the builder test and overlay suite.

All light/dark, comfortable/compact, 1×/2× gallery modes were inspected:

- menu open with checked/danger/disabled items and shortcuts
- popover anchored below its button
- tooltip below its anchor
- command palette with search query and filtered command list
- no text clipping, sibling overlap or child overflow in the dedicated overlay
  demo; overlay nodes are intentionally outside normal flow.

| file | raw FNV | sha256 |
|---|---|---|
| `gallery_light_1x.png` | `0xcc8f5a2af15c1870` | `dd5e8aaff2038294de76af0dfae22942330d39fbd10d75188658f152b59ce92d` |
| `gallery_light_2x.png` | `0xeda4566dafad156c` | `6ac187aa45a6aa49a6ba3b46af00978c0c15eb0a576d89b2c4cc5deae77391da` |
| `gallery_light_compact_1x.png` | `0x8b82a716837247ec` | `a72abec46d5ea3d9c30aa6950078f6bebff3c3f9a949efbfba356319b96ef582` |
| `gallery_light_compact_2x.png` | `0x4a2cf36dddd22ebc` | `553bf5cf2a2db2f0ed34bbef3680d3dcf9a0179f2c40f373fcb27738fbb8ba3c` |
| `gallery_dark_1x.png` | `0x866ecfdaa9cd200a` | `b1a0ef0e7cf09aa5873491c21ade81e545ba30ad57af35b9e116a9138a71542d` |
| `gallery_dark_2x.png` | `0xa3f1aa8b7d274ed1` | `4226048df4d220f3aa97725961737e62b9f8d5e36a726ed9b75396798376b1d4` |
| `gallery_dark_compact_1x.png` | `0x24a817ffd86b42db` | `2c86cbe20ccc50e16e9c58eca2d09e523fb9ee8c5400e1c6cf65faf4a84829b7` |
| `gallery_dark_compact_2x.png` | `0xf735f998bc0c1ec6` | `d3fba2cf63a3c58fc1284a159e300f830c4c1c3da6fed44049b30702368e3971` |

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter overlays` | PASS |
| `ui-test --llvm --filter overlays` | PASS |
| `ui-test --llvm --filter overlays --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter controls` | PASS |
| `ui-test --tcc --filter inputs` | PASS |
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

Tests cover menu arrows/Enter/Escape/Tab trap/click outside/disabled/checked,
popover Escape/click outside/modal trap, tooltip delay, placement flip/clamp,
palette filtering/empty/keyboard/focus trap/command dispatch, a11y roles, and
command counts.

## Blockers / limitations

- Native GTK command routing remains pending; headless command routing is green.
- Click-outside, Escape, open/close and focus restore are app-controlled through
  controlled props/commands; there is no hidden global overlay manager.
- The gallery demonstrates palette query/filter; palette empty state is covered
  by the builder/overlay tests rather than a second simultaneous overlay.
- No dialogs, sheets, toasts, charts, or P4.6 work.
- TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
  const-qualified font-cache assignments; LLVM ASAN is the sanitizer evidence.
