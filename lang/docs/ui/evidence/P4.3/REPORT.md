# P4.3 — buttons and selection controls

**State:** done · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P4.2 `8d5170e5f`

## Component matrix

Added to `lang/libs/ui_kit/src/component.ch` (10 controls, 24 catalog
components total):

| component | props / variants | semantics | keyboard |
|---|---|---|---|
| Button | label, command, primary/secondary/ghost/danger, sm/md/lg, icon, loading, disabled, test id | Button; disabled/busy, press/focus | Space/Enter, Tab |
| IconButton | icon, label, command, variant, size, disabled, test id | Button; disabled, press/focus | Space/Enter, Tab |
| Toggle | label, command, checked, disabled, test id | Switch; checked/disabled | Space/Enter, Tab |
| Checkbox | label, command, checked, disabled, test id | Checkbox; checked/disabled | Space/Enter, Tab |
| Radio | label, command, selected, disabled, test id | Radio; selected/disabled | Space/Enter, Tab |
| RadioGroup | label, options, selected, command base, disabled, test id | Group + Radio children; selected/disabled | arrows, Home/End, Space/Enter |
| Switch | label, command, checked, disabled, test id | Switch; checked/disabled | Space/Enter, Tab |
| Slider | label, value, min/max/step, command, disabled, test id | Slider; value, increment/decrement/set_value | arrows, Home/End, pointer drag |
| SegmentedControl | options, selected, command base, disabled, test id | Group + option buttons; selected/disabled | arrows, Home/End, Space/Enter |
| ToggleGroup | options, selected_mask, multiple, command base, disabled, test id | Group + option buttons; checked/disabled | arrows move focus, Space/Enter toggles |

All controls are pure builders over `ViewBuilder` with a stable `Key`, token
styling, and a `CommandId`; there is no hidden global control state. Selected,
checked, and slider values are controlled props supplied by the app.

## Interaction / dispatch

- `ViewBuilder.command(node, cmd)` publishes the command.
- Headless click dispatch emits exactly one `CommandPayload` on release; a
  disabled or busy/loading target is skipped.
- Space/Enter activate the focused command exactly once.
- RadioGroup and SegmentedControl arrows/Home/End move focus and emit the target
  option command; disabled options are skipped.
- ToggleGroup arrows/Home/End move focus only; Space/Enter toggles the focused
  option. Selection is controlled by the app's `selected_mask`.
- Slider pointer press/drag emits commands with `CommandPayload.value` and
  `has_value = true`; the value is clamped and stepped. Arrows step, Home/End
  go to bounds, and the builder exposes `slider_value` for normalization.
- `CommandPayload` carries `id`, `value`, and `has_value`; tests assert command
  counts to catch lost or duplicate commands.

Interaction tests cover click, Enter, Space, disabled skip, loading skip, radio
arrows/Home, segmented arrows/Home, toggle-group focus/toggle, slider
click/drag/arrow/End/disabled, command payloads, and a11y roles/states/actions.

## Catalog / docs

`scripts/ui-catalog.sh --check` passes. Generated artifacts cover all 24
components:

- `lang/docs/ui/catalog.json`
- `lang/docs/ui/catalog.generated.md`
- `lang/docs/ui/llms.txt`
- `.agents/skills/ui/SKILL.md`
- `lang/libs/ui_kit/src/generated_catalog.ch`

`lang/tests/ui/src/catalog_snippets.ch` compile-checks the examples for every
control, including icon buttons, groups, segmented controls, and the slider.

## Gallery

8 optimized goldens under `lang/tests/ui/fixtures/kit/` (light/dark,
comfortable/compact, 1x/2x). Tests pin raw-buffer FNV hashes, not compressed
bytes. The gallery includes a control state strip: default, hover, focus,
pressed, disabled, loading, and checked; invalid is not applicable to these
controls (validation is P4.9). Focus is also exercised by the live focused
primary button; hover/pressed state styles are registered with `animate_state`
for host state changes.

| file | raw FNV | sha256 |
|---|---|---|
| `gallery_light_1x.png` | `0x67553a86c818c4db` | `4ffac7f7f822f7761560096f6dbf4b3ed9c570d168be7d19ed6bf0cc77ce0a8a` |
| `gallery_light_2x.png` | `0xf852b50dc871d4f3` | `620c739e8c36f723ef58e7996823d599a0046f36d7e7c8b1f95795d2ac81e9f4` |
| `gallery_light_compact_1x.png` | `0xd7254f77a11f62ff` | `e28ef943e6d63ade015521f301f9e3eaa7a4a0f3c6d43e9654b4593e3c900797` |
| `gallery_light_compact_2x.png` | `0x30a28f2619b1b6ab` | `dee9230d5a3c579efed3e2a3b6f7febe65ffa07be30340be0145317d7862ff31` |
| `gallery_dark_1x.png` | `0x61aed652adea6235` | `d08159c346edf702111a8c8ce2f595f1f674e8ebae1d9e49e15fb2ef0b4cdcde` |
| `gallery_dark_2x.png` | `0x89f170b6cae15424` | `5ec381ff94f4ad51eb96a231ea26cbdaf508fee8307fbff64b24d052459997c2` |
| `gallery_dark_compact_1x.png` | `0x3a6feb6d5be03db8` | `1dd41d69eef9ac7260e2425eb7fbb0d44e9112ccdf3f579a2a2f084e905e710c` |
| `gallery_dark_compact_2x.png` | `0x2d020b3f39ae2ac7` | `f80da702b6e2e51d959dcd84e1d85cdd2a8f58dbf7a992eb76b7584d18d2a1b7` |

Review: 1x/2x light/dark and compact galleries were inspected. Buttons show
all variants, sizes, loading, disabled and focus; selection controls show
checked/selected; the slider shows track fill and numeric value; the state strip
is legible at 2x compact. Existing P4.2 primitives remain visible.

## Verification

| command | result |
|---|---|
| `ui-catalog.sh --check` | PASS |
| `ui-test --tcc --filter controls` | PASS |
| `ui-test --llvm --filter controls` | PASS |
| `ui-test --llvm --filter controls --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 472 declarations |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |

TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
`const`-qualified font-cache assignments in unrelated suites; LLVM ASAN is the
sanitizer evidence for this packet.

## Limitations / follow-ups

1. Command routing is implemented in the headless input path. The GTK host
   processes pending events before rebuilding its hit table, so native GTK
   command hit-test routing is a host integration follow-up, not a claimed
   feature of this packet.
2. No text inputs, pickers, charts, or Stage 4 components.
3. No invalid state on these controls; form validation belongs to P4.9.
4. ToggleGroup single/multiple exclusivity is controlled by the app's
   `selected_mask` and command handling; the builder renders the mask without
   owning state.
5. The gallery state strip is a visual token reference; live hover/pressed
   state is registered through `animate_state` and exercised by interaction
   tests.

## P4.3b — gallery composition follow-up

P4.3b fixed the reviewed gallery defects: rows now use `ViewKind.Wrap` (a
`Style.wrap` flag on a Row never wrapped), wrap auto-height is measured by
line-breaking instead of summing child heights, the header/sections have
explicit vertical structure, controls have scale-aware minimum widths and
bounded labels, the slider has separate track/label/value boxes, and the state
strip is its own section. The kit suite now includes an eight-mode bounds
invariant (no non-overlay child outside its parent, no overlapping sibling text,
and no control/state/slider group overlap). All final hashes above and the
P4.3b evidence logs are current. See `evidence/P4.3b/REPORT.md`.
