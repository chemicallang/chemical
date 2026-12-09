# Chemical UI examples — third-party notices

The four example applications in this directory (`ui_settings`, `ui_dashboard`,
`ui_chat`, `ui_media`) and their screenshots are original source rendered with
the Chemical UI stack. The examples tree as a whole is under the repository's
MIT license (see the root [`LICENSE`](../../LICENSE)).

Material with a different attribution:

| Material | Location | License | Notes |
|---|---|---|---|
| Liberation Sans Regular | only `lang/tests/ui/assets/fonts/` in the main repo, **not** in this examples tree | OFL-1.1 | Pinned test/golden fixture; see the root `THIRD_PARTY.md` and `LiberationSans-OFL.txt`. |
| UI icon geometry | `lang/libs/ui_icons/src/scaffold.ch` (library, not copied here) | CC0-1.0 paths, MIT source | Original 24×24 geometry; see `lang/libs/ui_icons/LICENSES.md`. |
| Media cover PNGs | `ui_media/assets/covers/cover_{0..5}.png` | CC0-1.0 | Original synthetic gradient/orb art generated for the Media example; no third-party imagery. See `ui_media/assets/covers/README.md`. |
| Screenshots (`screenshots/*.png`) | each app | MIT for the render; OFL-1.1 for any embedded OFL glyphs | Produced from the app source by Chemical; no third-party imagery. |

No third-party photographs, album art, proprietary fonts, icon fonts, or network
assets are bundled with the examples. App data (artists, tracks, messages,
metrics) is deterministic synthetic data authored for the examples.
