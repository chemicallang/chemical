# P7.1 — real Settings example app

**State:** done (P7.1b visual review complete; audit 0 errors; justified target warnings documented) · **Date:** 2026-12-03
**Branch:** `feature/ui-v1` · **Base:** P4.12 `126e1c8da`

## Build and run

```bash
# TCC/C path
cmake-build-debug/TCCCompiler lang/compiled/ui_settings/chemical.mod \
    --mode release_fast --no-cache -o /tmp/ui_settings_tcc
/tmp/ui_settings_tcc --ui-headless

# LLVM path
cmake-build-debug/Compiler lang/compiled/ui_settings/chemical.mod \
    --mode release_fast --no-cache -o /tmp/ui_settings_llvm
/tmp/ui_settings_llvm --ui-headless
```

The app uses `ui`, `ui_kit`, `ui_host`, `ui_fonts`, `ui_images` and a real
`ui_settings` app module. It has no network or audio dependency and no
`ui::raw` chrome. The Delete account path is a local confirmation demo.

## What is implemented

- Sidebar navigation for Profile, Appearance, Notifications, Security.
- Search field and command palette (`Ctrl+K`) with navigation/save commands.
- Profile form: display name, email, role, time zone, validation, save/discard,
  dirty state and save feedback.
- Appearance: Light/Dark/High contrast, comfortable/compact density,
  1x/1.25x/2x text scale, reduced motion and accent selection through a single labelled swatch chooser with a selected ring; no duplicate radio list.
- Notifications: four independent switches with command routing.
- Security: 2FA, revocable sessions and a dangerous-action confirmation dialog.
- Shortcuts: `Ctrl+K`, `Ctrl+S`, `Alt+1..4`, `Ctrl+Shift+D`,
  `Ctrl+Shift+N`, `Ctrl+Shift+X`, `Ctrl+Shift+Delete`.
- Responsive header/profile layout and scrollable content at normal scale.

## Audit root causes and fixes

1. **Duplicate semantic keys.** Repeated `ui_kit` roots created with
   `key("...")` have id 0, so their child keys (buttons, radio rows, panel
   titles) collided across sibling components. The app now uses unique
   `key_of(..., id)` roots for buttons, radio groups, switches, panels,
   dialogs and sidebar; duplicate-key findings are gone.
2. **Contrast false positives and missing background inheritance.** The audit
   used linear byte values as luminance (mid-tones appeared much darker than
   they are), and text nodes inherited the page surface instead of the nearest
   colored parent. `sem_lum_channel` now uses a deterministic gamma-2 integer
   square approximation, and `sem_visit` propagates the resolved parent
   background. A nested-background contrast test was added to
   `lang/tests/ui/src/semantics.ch`.
3. **Headless flag bug.** `ui_host::run` compared `--ui-headless` with length
   12 instead of 13; headless launches opened a native window. Fixed.
4. **Visual clipping.** Text-input labels now have app-owned line boxes with
   adequate height; the header/profile stack at large scale; appearance uses
   compact segmented controls with selected-row foregrounds; accent selection is
   one labelled swatch chooser with a selected ring; the danger action uses a
   short safe label. Content scrolls at normal scale and stays full-width at 2×
   raster. P7.1b replaced the last radio rows and fixed the danger contrast and
   dialog body; see `evidence/P7.1b/REPORT.md`.

## Audit result

Default `AuditOptions.make()` (no thresholds lowered):

| scene | findings | errors | warnings |
|---|---:|---:|---:|
| Profile light 1x | 8 | **0** | 8 |
| Appearance dark compact 1.25x | 11 | **0** | 11 |
| Security light/dialog | 9 | **0** | 9 |

All findings are `UI-A11Y-006`, “interactive target below the preferred 44px
target”. The minimum 24px rule passes. These are justified by the 1x/compact
density product surface; there are **no contrast, missing-name/role, duplicate
key, clipped, image-alt or secure-value errors**.

## Screenshots

| file | review |
|---|---|
| `screenshots/profile_light.png` | Sidebar, search, full-width profile form, all labels/values visible, Save/Discard inside card |
| `screenshots/profile_dark.png` | Same form with dark tokens; labels and controls legible |
| `screenshots/appearance_light.png` | Complete theme/density/text-scale/reduced-motion/accent surface, no clipping |
| `screenshots/notifications_light.png` | Four switches, active page and card within viewport |
| `screenshots/security_dialog.png` | 2FA, session revoke rows, danger zone and full confirmation dialog; description/buttons visible |
| `screenshots/security_light.png` | Security page without scrim, showing 2FA, Revoke actions and danger button contrast |
| `screenshots/profile_compact_200.png` | Compact profile at 2× raster scale; full card, labels and actions visible |

Hashes are in `screenshot-hashes.txt`.

## Benchmark (LLVM release; machine in bench.json)

| metric | value |
|---|---|
| binary | 2,927,248 bytes |
| startup (`--ui-headless`) | 70 ms |
| max RSS | 40,048 KB |
| full headless frame, 5 runs | p50 48,895 µs; p95/p99 63,790 µs |
| TCC release binary | 3,784,012 bytes |
| TCC headless startup / RSS | 420 ms / 40,948 KB |

`lang/compiled/ui_settings/bench.json` contains these measured values. No budget
was invented or changed.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter settings` | PASS (0 audit errors, 8/11/9 target warnings) |
| `ui-test --llvm --filter settings` | PASS |
| `ui-test --llvm --filter settings --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter settings_tour` | PASS, 7 screenshots |
| `ui-test --tcc/--llvm --filter semantics` | PASS |
| `ui-test --tcc/--llvm --filter kit` | PASS |
| `ui-test --tcc/--llvm/--llvm ASAN --filter '*'` | PASS |
| `ui-catalog.sh --check`, `ui-lint`, fixtures, API 476, theme/design checks | PASS |

TCC and LLVM app builds/runs completed; the GTK app opened for 10 seconds and
was terminated by the timeout (no crash/error; no interactive display driver was
used for automated GTK actions).

## API gaps recorded for P7.4

- `UiCtx.set_text_scale` updates the context but the headless `FrameInfo.text_scale`
  stays at the options value; a true runtime 200%-text headless frame does not
  recompute all component line boxes. The compact/200 screenshot therefore uses
  2× raster scale; this is a host/frame propagation gap, not an app workaround
  with raw internals.
- Preferred 44px target is not met by the 24–38px compact/1x controls; the
  audit reports the justified `UI-A11Y-006` warnings. This is a kit target-size
  policy gap for P7.4 rather than a rule suppression.
- No `UiCtx.set_density` method exists despite the API draft mentioning it;
  density is applied through the app theme and `set_theme`.

## Limitations

- No real remote account/network operations; deletion is local demo state.
- Native GTK automation was not scripted; headless interaction tests cover the
  app behavior.
- The screenshots are deterministic headless renders, not mock images.
