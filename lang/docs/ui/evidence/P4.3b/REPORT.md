# P4.3b — control gallery composition and intrinsic sizing

**State:** done · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P4.3 (uncommitted)

## Root causes

1. The gallery put `Style.wrap(WrapMode.Wrap)` on `ViewBuilder.row(...)`
   containers. Layout wrapping is implemented for `ViewKind.Wrap`, not for
   rows, so control/state children never wrapped and could run past the parent.
2. Once switched to `ViewKind.Wrap`, auto-height intrinsic measurement treated a
   wrap node as a column: it reserved the sum of every child height, producing
   large empty bands and pushing later sections out of view. Wrap intrinsic
   measurement now performs the same line breaking as placement using the
   available viewport width minus page padding.
3. The header had no sized header row or section separation. The title,
   version badge, and primitive badges shared an under-sized vertical band.
   The gallery now has a sized header row, a subtitle, page-level `LG` gaps,
   and explicit `Primitives`, `Controls`, and `State matrix` section headings.
4. Control rows had no minimum widths; the slider had an unsized track/label/
   value sequence. Button/selection rows now have scale-aware minimum widths,
   labels have bounded widths with ellipsis, and the slider uses separate
   track, label, and value boxes.
5. The state strip was appended to the control rows. It is now a separate
   wrapped section.
6. Badge height/padding was too small for 2× caption text; badge intrinsic
   height/padding was corrected. The gallery card now renders its visible
   “Card surface” label.

No tokens or public API were added. Command IDs, dispatch, keyboard behavior,
and a11y metadata are unchanged.

## Composition changes

- `lang/libs/ui/src/layout.ch`: correct auto-height intrinsic measurement for
  `ViewKind.Wrap` (line breaks, gaps, padding, min/max width).
- `lang/tests/ui/src/kit.ch`: sectioned gallery, `b.wrap` rows, sized header,
  state matrix section, stronger bounds checks, 1200px logical gallery.
- `lang/libs/ui_kit/src/component.ch`: scale-aware minimum widths, bounded
  labels with ellipsis, separate slider track/label/value boxes, badge
  padding/height, and no changes to control commands or semantics.

## Visual invariant check

`gallery_bounds_checks()` runs the gallery view through real text layout for
all eight light/dark, comfortable/compact, 1×/2× combinations. It asserts:

- every non-overlay node is contained by its parent;
- text siblings do not overlap;
- header title/version badge are contained and ordered before primitives;
- section headings precede their content;
- control, checkbox/radio/switch/toggle, state-strip, slider, and badge groups
  have no sibling overlap and remain inside their parent.

## Per-mode review

All eight goldens were inspected after regeneration:

- Light/dark 1×: header separated from badges; control rows fit; slider label
  and value separated; state strip wraps with `Checked` on its own line.
- Light/dark 2×: section gaps remain clear; buttons/selection rows fit without
  collision; badge captions are no longer clipped; state strip is separated.
- Light/dark compact 1×/2×: rows wrap and preserve gaps; no text runs under the
  previous control; state matrix is visibly independent.
- No child overflow or overlapping sibling text was observed or accepted by the
  bounds assertion.

## Gallery hashes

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

The authoritative SHA-256 values are in
`lang/docs/ui/evidence/P4.3b/gallery-hashes.txt`; the table above is
regenerated from the fixtures.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter controls` | PASS |
| `ui-test --llvm --filter controls` | PASS |
| `ui-test --llvm --filter controls --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-catalog.sh --check` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 472 declarations |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |

## Blockers / limitations

- Native GTK command hit-test routing remains a host integration follow-up
  inherited from P4.3; headless command behavior is unchanged and green.
- TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
  const-qualified font-cache assignments in unrelated suites; LLVM ASAN is the
  sanitizer evidence.
- No invalid state exists for these controls; validation belongs to P4.9.
- No text inputs, pickers, charts, or P4.4+ work was started.
