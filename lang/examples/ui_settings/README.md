# Chemical UI — Settings example

A real Settings application built with the public first-party UI stack:
`ui`, `ui_kit`, `ui_host`, `ui_fonts`, `ui_images`, and `ui_settings`.

## Run

Build with the TCC/native C path:

```bash
cmake-build-debug/TCCCompiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_tcc --mode debug_quick --no-cache
/tmp/ui_settings_tcc
```

Build with the LLVM path:

```bash
cmake-build-debug/Compiler lang/examples/ui_settings/app/chemical.mod \
    -o /tmp/ui_settings_llvm --mode release_fast --no-cache
/tmp/ui_settings_llvm
```

Headless smoke run (one deterministic frame; useful in CI):

```bash
/tmp/ui_settings_llvm --ui-headless
```

Benchmark:

```bash
cmake-build-debug/Compiler lang/examples/ui_settings/bench/chemical.mod \
    -o /tmp/ui_settings_bench --mode release_fast --no-cache
/tmp/ui_settings_bench
```

The app has no network or audio dependencies. The Delete account flow is a local
confirmation demo and does not modify a remote account.

## Features

- Sidebar navigation: Profile, Appearance, Notifications, Security.
- Search field and command palette (`Ctrl+K`), including save/navigation commands.
- Profile: display name, email, role and time zone fields with validation,
  save/discard, dirty state and save feedback.
- Appearance: Light/Dark/High contrast, comfortable/compact density,
  1x/1.25x/2x text scale, reduced-motion preference and accent swatches with labels and a selected ring; no duplicate accent radio list.
- Notifications: four independent switches with command routing.
- Security: 2FA switch, revocable active sessions and a dangerous-action
  confirmation dialog.
- Keyboard shortcuts: `Ctrl+K` palette, `Ctrl+S` save, `Alt+1..4` pages,
  `Ctrl+Shift+D` dark theme, `Ctrl+Shift+N` notification toggle,
  `Ctrl+Shift+X` danger dialog, `Ctrl+Shift+Delete` confirm local deletion.
- Light/dark themes, compact density, focusable controls and semantic roles.

## Screenshots

| file | what it shows |
|---|---|
| `screenshots/profile_light.png` | Profile form, light theme, sidebar, search |
| `screenshots/profile_dark.png` | Same profile in dark theme |
| `screenshots/profile_high_contrast.png` | Profile page in high-contrast theme |
| `screenshots/profile_errors.png` | Profile validation errors |
| `screenshots/profile_compact_200.png` | Compact profile at 2× raster scale |
| `screenshots/profile_text_200.png` | Profile page at 200% text scale |
| `screenshots/profile_640_text_200.png` | Narrow profile page at 200% text scale |
| `screenshots/appearance_light.png` | Theme, density, text-scale and accent controls |
| `screenshots/appearance_dark.png` | Appearance page in dark theme |
| `screenshots/appearance_640_text_200.png` | Narrow appearance page at 200% text |
| `screenshots/notifications_light.png` | Notification switches |
| `screenshots/notifications_640_text_200.png` | Narrow notifications page at 200% text |
| `screenshots/security_dialog.png` | Security page with delete confirmation dialog |
| `screenshots/security_dialog_text_200.png` | Security confirmation dialog at 200% text |
| `screenshots/security_light.png` | Security page without scrim: 2FA, sessions and danger action |
| `screenshots/security_640_text_200.png` | Narrow security page at 200% text |
| `screenshots/palette_light.png` | Settings command palette |

The compact/200 screenshot is a 2× raster capture (2400×1800) of the compact
layout. The headless host does not propagate runtime text-scale changes into
`FrameInfo.text_scale`; that is recorded as an API gap for P7.4 rather than
worked around with raw UI internals.

## Benchmark

`bench.json` contains the measured LLVM release values:

- binary: **2,927,248 bytes**
- headless startup: **70 ms**
- max RSS: **40,048 KB**
- full headless frame (5 runs): **p50 48,895 µs, p95/p99 63,790 µs**

TCC release build smoke run: **3,784,060 bytes**, **420 ms**, **40,948 KB**. No
budget was changed or invented; these are measured on the machine in
`bench.json`.

## Tests

```bash
./scripts/ui-test.sh --tcc --filter settings
./scripts/ui-test.sh --llvm --filter settings
./scripts/ui-test.sh --llvm --filter settings --sanitize=address,undefined
./scripts/ui-test.sh --tcc --filter settings_tour   # regenerate screenshots
```

The settings test covers semantic audit, field input, save, navigation, palette,
theme/notification/danger shortcuts, dialog confirmation and screenshot
generation. Native GTK tests in `lang/tests/ui/src/gtk.ch` also cover real event
navigation, search typing/clear, palette, appearance controls, profile
validation/save/discard, security 2FA/revoke/dialog, hover cursors and real GDK
scrolling at 1× and 2× scale.
