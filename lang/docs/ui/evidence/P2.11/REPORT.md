# P2.11 / P2.11b — design conformance, runtime themes and visual polish

**State:** done (Stage 2 gate review) · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P2.10 `f43e6cbbc`

## Root causes fixed

1. **Cross-axis `Dim.Fill` did not fill.** `layout_cross_size` passed `Fill`
   through `layout_dim_value`, which returns the intrinsic fallback; a column
   child with `width: Fill` stayed at its intrinsic width. Cards, headers,
   banners, danger zones and text columns therefore collapsed or clipped. The
   cross-axis path now assigns `content_cross` for `Fill`; `layout` has a
   `cross_fill` regression test.
2. **Text/line-box heights were not consistently carried into scene rows.**
   The scene rows and text nodes now set heights from the actual line box
   (`frame_data.text_scale`), and title/description/caption blocks have explicit
   vertical boxes. The scene layout contract asserts caption height ≥ line box
   and that a field box starts after its label.
3. **Wrapped text in a `Fill` column cannot know the parent’s cross width
   during the intrinsic pass**, so its first measure is one line. Message bodies
   now use an explicit content width before wrapping; the layout contract keeps
   the label/field case honest. Full “wrapped Fill text” intrinsic sizing is a
   layout follow-up, not silently faked.
4. **Header groups were auto-width.** Chat header is a full-width row with the
   action group at the end; settings/dashboard headers use explicit title and
   action columns. The channel/member panes have fixed widths and control row
   heights; chat messages wrap inside the content column.
5. **The chart was a bare gradient.** It is now a framed plot with a title,
   x-axis ticks (`00:00`, `12:00`, `24:00`), a y-axis summary (`Requests per
   5 min · p95 184ms`) and a bordered plot area; still primitive/canvas only.
6. **Danger-zone hierarchy** uses H3 plus a caption, not H1; it no longer
   dominates or collides with the action.

## Theme/runtime

- `UiCtx.set_theme_mode` applies Light/Dark/HighContrast, preserves density and
  text scale, dirties the frame, and `System` deterministically falls back to
  Light (no OS query).
- `UiCtx.set_text_scale` updates theme and frame scale without restart.
- Disabled nodes apply `theme.disabled_opacity()`.
- Focus rings use `focus_width(mode)`/`focus_offset(mode)`: 2/2 px Light/Dark,
  3/2 px HighContrast.
- Active navigation and selection use `Primary` + `OnPrimary`; high contrast no
  longer draws yellow-on-yellow.
- Runtime theme switch test verifies dark and high-contrast frames plus a final
  black high-contrast pixel; density/scale survive mode changes.

### Contrast (WCAG sRGB)

| pair | light | dark | high-contrast |
|---|---:|---:|---:|
| OnSurface / Surface | 17.06 | 17.89 | 21.00 |
| OnSurfaceMuted / Surface | 7.24 | 12.61 | 21.00 |
| OnPrimary / Primary | 5.17 | 7.36 | 14.67 |
| FocusRing / Surface | 4.94 | 10.38 | 14.67 |
| OnDanger / Danger | 4.83 | 6.77 | 7.57 |
| OnSuccess / Success | 5.02 | 10.74 | 14.68 |
| OnPrimary / Selection | 1.22 | 1.81 | 14.67 |

Selection text uses OnSurface in light/dark (14.63/9.90) and OnPrimary in high
contrast (14.67); no `OnSelection` token was added.

## Scene matrix / review

15 goldens, optimized total **760 KiB**:

- Settings/Dashboard/Chat × {light, dark, high-contrast, light compact}.
- Type scale {light 1×, dark 1.25×, high-contrast 2×}.

Reviewed all images:

- Settings: title/subtitle stack without overlap; saved banner text clears the
  pill; profile labels sit above fields; Appearance/Security cards have
  consistent padding; Danger zone is H3 + caption + right-aligned action; sidebar
  selected label fits.
- Dashboard: title/subtitle stack; actions at the right; KPI cards fill the row;
  release rows have consistent 30 px height; chart has frame, x ticks and axis
  summary; activity card is not cramped.
- Chat: full-width header with actions at the end; channel/DM rows have fixed
  height; message headers/bodies are separated; bodies wrap in the content
  column; avatars 32 px; composer spans the content column; members/threads pane
  fills the right side.
- Compact: spacing reduces without label overlap; high contrast keeps black
  surfaces, white text, yellow primary/focus and readable selection/nav text.
- Type scale: 1×/1.25×/2× roles show readable line boxes; 2× is a dedicated
  type sheet because full complex scenes at 2× need Stage 4 component work.

Representative hashes (full list `scene-hashes.txt`):

| fixture | sha256 |
|---|---|
| `settings_light.png` | `82ccd261006f14ff6b3826158ab69fc94f40eaa86f0c56a3fc2a613dca4e1f94` |
| `settings_high_contrast.png` | `51b8ed01dcef5a933a72f604ec763bfeb34fbafb24d4bb5261e19f102513e569` |
| `dashboard_light.png` | `d797a6189051e1f88340a1ffdb3f767df1fef0581395131e4beaf49c21029ae7` |
| `chat_dark.png` | `8c72e7d79b95c654e11adc2730643564a655c4922bb22cea5edfd130538ac349` |
| `type_scale_high_contrast_2x.png` | `750e3e533b84c96eb4f80d001ae38effd26b005fd97812ac2b16ea0469ea1f5a` |

## Golden/token churn

- New: 15 design scene PNGs under `lang/tests/ui/fixtures/design/`.
- Changed: `lang/tests/ui/fixtures/input/focus_hover.png` — disabled opacity and
  cross-fill layout; reviewed.
- `theme.ch` regenerated for the generator’s `elevation_data`/shadow
  representation; **no token values changed**, `tokens.json` untouched.
- Reference screens and `tokens.png`: regenerated, byte-identical.
- `scripts/ui-design-goldens.sh` compresses scene PNGs and regenerates
  `design_hashes.ch`; tests compare raw-buffer FNV hashes.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter design` | PASS |
| `ui-test --llvm --filter design` | PASS |
| `ui-test --tcc --filter theme` | PASS |
| `ui-test --llvm --filter theme` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `DISPLAY=:0 ui-test --tcc --filter gtk` | PASS |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |
| `ui-render-design.sh` | PASS |
| `ui-api-index.sh --check` | PASS, 457 declarations |
| `ui-lint` | PASS, 0 findings |

## Limitations / blockers

1. `ThemeMode.System` has no OS query; Light fallback is deterministic.
2. Full complex scenes are 1×; 1.25×/2× is validated on the type sheet.
3. Intrinsic measurement of wrapped text whose width is `Fill` still needs an
   explicit width (message bodies use 740 px); a layout follow-up should pass
   parent cross size into the intrinsic pass.
4. Selection has no dedicated foreground token; mode-specific foreground is
   documented, no token added.
5. Scenes use fixture image assets; no external decoder/asset was introduced.
