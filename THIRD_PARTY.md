# Third-party notices and attribution

This file lists third-party or externally attributed material that is
**distributed in this repository**. The repository's own source is under the
root [`LICENSE`](LICENSE) (MIT). Anything below keeps its own license.

## Fonts

### Liberation Sans Regular (test fixture only)

- File: `lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf`
- Metadata: `lang/tests/ui/assets/fonts.json` (version `2.1.5`, SHA-256
  `075e71be4c58beda172ecb574a799308f04c3d054c6a5b7434954d3b0f1b28d8`)
- License: **SIL Open Font License 1.1** (`OFL-1.1`)
- License text: `lang/tests/ui/assets/fonts/LiberationSans-OFL.txt`
- Upstream: <https://github.com/liberationfonts>
- Copyright: digitized data copyright (c) 2010 Google Corporation with Reserved
  Font Arimo, Tinos and Cousine; copyright (c) 2012 Red Hat, Inc. with Reserved
  Font Name Liberation.

This font is a pinned deterministic test/golden fixture, not a font embedded in
a shipped application binary. Applications built from this tree do not
redistribute it; the runtime font cache (`ui_fonts`) downloads OFL/Apache/BSD
fonts only when an app explicitly asks, verifies them by SHA-256, and carries
their license metadata.

Rendered screenshots and golden PNGs that contain glyphs from this font are
derived works of the font and are distributed under the same OFL-1.1 terms.

## Icons

- Source: `lang/libs/ui_icons/src/scaffold.ch`
- Provenance: original simple 24×24 geometric path data authored for Chemical;
  not copied from an icon font, third-party icon set, or network asset.
- License: paths dedicated to the public domain under **CC0-1.0**; the
  surrounding source remains MIT.
- Details: `lang/libs/ui_icons/LICENSES.md`.

## Example cover art

- Files: `lang/examples/ui_media/assets/covers/cover_{0..5}.png` (128×128 RGB).
- Provenance: original synthetic gradient/orb cover art generated for the
  Chemical Media example. No third-party photograph, album art, icon, or font is
  embedded.
- License: **CC0-1.0** (public-domain dedication by the Chemical project).
- Details and per-file SHA-256: `lang/examples/ui_media/assets/covers/README.md`
  and `lang/examples/ui_media/assets/manifest.json`.

## Generated screenshots

`lang/examples/*/screenshots/`, `lang/docs/ui/goldens/`, and test golden PNGs are
renders of repository source by the Chemical UI stack. They contain no
third-party imagery; where a pinned OFL test font is used the font attribution
above applies.

## Not redistributed

The optional comparison suite (`P6.7`) and GPU/backend probes may refer to
toolkits such as Qt, GTK, Flutter, egui/iced, Vulkan or HarfBuzz. They are not
vendored into this repository and no third-party binary is redistributed.
