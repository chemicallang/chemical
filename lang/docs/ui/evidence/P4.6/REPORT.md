# P4.6 — dialogs, sheets, toasts and overlays

**State:** done · **Date:** 2026-12-02
**Branch:** `feature/ui-v1` · **Base:** P4.5 `d22b6de19`

## Dialog / sheet / toast matrix

| component | controlled state / props | behavior / a11y |
|---|---|---|
| Dialog | `open`, title, description, body slot, actions, close command, danger, modal, scrim, width, body height | full-window scrim, centered panel, scrollable body, actions, focus trap/restore app-owned, Escape/click-outside app policy, Dialog role |
| AlertDialog | same, AlertDialog role | alert variant with scrim and explicit actions |
| ConfirmDialog | same, danger variant | destructive confirmation with explicit Cancel/Confirm actions |
| Sheet | `open`, left/right/bottom, size, title/description, body, actions, close, modal/scrim | edge-anchored panel, scrim, focus trap, Escape/click-outside app policy, Dialog role |
| Toast | title/body, info/success/warning/danger, action/close commands, duration/shown-at/paused | single status row, live-region semantics, action/close buttons |
| ToastHost | toast list, max visible, placement | bounded stack, success/danger live regions, no focus trap |
| Scrim | `open` | full-window scrim overlay for modal surfaces |

Dialog/Sheet return `DialogHandle`/`SheetHandle` with root, panel, body and
actions nodes; the app injects body content into the scrollable body slot.
Open/close, veto, toast expiry/pause and focus restore are controlled by the
app; there is no hidden overlay manager. Overlay layers remain Tooltip <
Popover < Menu < Dialog < Toast.

## Interaction matrix

| event | behavior |
|---|---|
| Escape | app-controlled close; veto leaves the dialog open |
| Click outside | app-controlled close; actions/panel clicks do not close |
| Tab | focus trapped in modal dialog/sheet; restored to the prior key on close |
| Action command | one command; close/veto decision in app update |
| Sheet placement | left/right absolute edge or bottom edge; size honored |
| Toast duration | `toast_expired(now, shown_at, duration, paused)` data-only helper |
| Toast pause | app sets `paused`; no hidden timer state |
| Toast limit | host renders at most `max_visible` |
| Toast action/close | command dispatch; live-region role |

## Catalog / docs

`ui-catalog.sh --check` passes. The catalog now covers 40 components including
Dialog, AlertDialog, ConfirmDialog, Sheet, Toast, ToastHost and Scrim.
Compile-checked examples are in `catalog_snippets::modal_check`.

## Gallery

The existing 8 kit gallery modes were regenerated for the layout/overlay
changes. A separate 16-image modal gallery covers dialog/confirm-danger and
sheet/toast-stack at light/dark, comfortable/compact, 1×/2×:

- Dialog: scrim, centered panel, title/description, scrollable body, actions,
  Close, danger confirmation.
- Sheet: bottom sheet, title/description, body lines, Cancel/Apply, scrim.
- Toast stack: success + danger, title/body/action/close, top placement.
- No overlap/clipping observed; scrim is readable and panels stay in bounds.

| file | raw FNV | sha256 |
|---|---|---|
| `dialog_light_1x.png` | `0x5d35fd913f2b455f` | `575ef2448f482b2cfb5aa0b61b968d0d986d0be656e5c7275532f297890d993d` |
| `dialog_light_2x.png` | `0xb4500e3b9021d5d3` | `8cf430e0f510b45f29ebfcb14d1a44f5c30dcbab02099948cae6e68f6078569b` |
| `dialog_light_compact_1x.png` | `0xd29a69546a3a44c7` | `e87eaca5b7e2e16336386f742ddadcd013195870a7708015d9f54caca50003c2` |
| `dialog_light_compact_2x.png` | `0x926f600e65c09a13` | `9439ed7476abca43d5202ef4d361ed5f7dbb6256b9f2b971cf34a5459c032e2d` |
| `dialog_dark_1x.png` | `0x8cd5c0860b16eeb6` | `e3a0ef52395611d55349f634b82d9349847c389987c76bdb7f59c3f30258cf95` |
| `dialog_dark_2x.png` | `0x5cdac1bf9f540115` | `3593e830cd92f02e295b5043e2fee7555c10e05fb9533450432d2cf831b9f7a1` |
| `dialog_dark_compact_1x.png` | `0xcd97900791b6d3f6` | `37c4b04a975cae40258a7dd393ef2b8ead6ac9a73d07bcc63bc736245ade6e6e` |
| `dialog_dark_compact_2x.png` | `0x22488518229af045` | `c89a1898bc0533c64f898943a23e27b58aeb41161e623055f7b7ae534f84c818` |
| `sheet_light_1x.png` | `0x0e0b19b03c034fab` | `8ab4df539beaa90899d17623406116366bf928df0173787267a9730ef0215a92` |
| `sheet_light_2x.png` | `0x03c246b44fdcb8c1` | `de83d8c7f395386920bafaf876c4d15685e707266fb445828f6a51577dc7eb09` |
| `sheet_light_compact_1x.png` | `0xe996a3974ce2e079` | `eef8393fd7b20e37a4cdf773e14a5c1070d468c8e92a7d17725b6597ef516f47` |
| `sheet_light_compact_2x.png` | `0x765709aef402cdc8` | `4884adf18cc3248b311b6d4e7ff15d3089f110704a8dc5bf3ec208728cdd6b8c` |
| `sheet_dark_1x.png` | `0x5777f96f22060705` | `44fefbde1fc80d6ca3fee868d260221a46f3c74b0d313a9bac8f0d9f91e59e18` |
| `sheet_dark_2x.png` | `0xe0fe11372330633e` | `36bad543d354582ba9cfc0642064ec13d7f71326c3e5c19e5672fa5699225992` |
| `sheet_dark_compact_1x.png` | `0x3a1f01b21339ea31` | `9622ff5f7d36eeef4d205a052e7f54f4f4d82116d3601b99daea7312a3b38e9f` |
| `sheet_dark_compact_2x.png` | `0xdd3d6e831a23dff3` | `d808198606e32d8c7b50c5399281e83aeeac58d57afd741d3b81f5965c67a53e` |

The 8 existing kit gallery SHA/FNV hashes are in
`lang/docs/ui/evidence/P4.6/gallery-hashes.txt`.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter dialogs` | PASS |
| `ui-test --llvm --filter dialogs` | PASS |
| `ui-test --llvm --filter dialogs --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter overlays` | PASS |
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

Tests cover dialog open/close/action/Escape/click-outside/veto, focus trap and
restore, sheet placement/escape/trap, toast expiry/pause/limit/close, a11y
roles/live regions, scrim and command counts.

## Blockers / limitations

- Native GTK command routing remains pending; headless command routing is green.
- Open/close, veto, click-outside/Escape policy, toast expiry/pause and focus
  restore are app-controlled; there is no hidden overlay manager or timer.
- Toast auto-dismiss is a data-only helper; the app filters expired toasts and
  supplies the next controlled list.
- No native OS dialogs, menus or notifications (P3.6b); no charts or P4.7 work.
- TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
  const-qualified font-cache assignments; LLVM ASAN is the sanitizer evidence.
