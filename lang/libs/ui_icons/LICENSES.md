# ui_icons path-data provenance

All built-in icon geometry in `src/scaffold.ch` is original simple geometric
path data authored for Chemical. It is not copied from an icon font, a
third-party icon set, or a network asset. The paths are dedicated to the public
domain under CC0-1.0; the surrounding source remains under the repository's
MIT license (see the root `LICENSE`). No image files, fonts, or network
resources are used.

Icon ids 1..24, names, and 24x24 viewBox are stable registry metadata. Aliases
are limited to `gear -> settings`, `close -> x`, `add -> plus`, and
`delete -> trash`. The zero id is reserved for "missing" and is never returned
by `ui_icons.find`.
