# P2.1 — system-first font provider: report

**Date:** 2026-11-28 · **Branch:** `feature/ui-v1` · **State:** green.
No commit; P2.1b/P2.1c/P2.2 not started.

## 1. Provider and discovery

`lang/libs/ui_fonts/src/provider.ch` adds `FontProvider`, `FontFace`, and bounded
system discovery:

- Linux: `/usr/share/fonts`, `/usr/local/share/fonts`, `~/.local/share/fonts`,
  `~/.fonts`.
- macOS: `/System/Library/Fonts`, `/Library/Fonts`, `~/Library/Fonts`.
- Windows: `%WINDIR%\Fonts`, `%LOCALAPPDATA%\Microsoft\Windows\Fonts`.
- The Linux implementation scans directories directly; it never shells out to
  `fc-list` or consults a fontconfig cache. The fontconfig cache remains an
  optional future optimization, not a correctness dependency.
- Scan limits: depth 4, 512 files in the test provider (default 1024), 32 MiB
  per file, 512 faces in the test provider (default 1024). Symlinks are skipped
  with `lstat` metadata; only regular files are read. Paths reject empty, NUL,
  over-4096-byte, and `..` traversal forms.
- No font bytes are embedded in `ui`, `ui_fonts`, or application binaries. The
  only committed font is the test-only Liberation Sans asset; `Options.make()`
  still has `font_file == ""`. `FontStack.system()` supplies family names only
  (UI, mono, and per-script Latin/Arabic/Devanagari/CJK/emoji chains).

`FontStack.system()` now carries platform UI/mono names; it does not load a
font. The provider retains only metadata/handles; `load_font(handle)` returns a
`font::Font` on demand.

## 2. Discovered system fonts

Actual Linux discovery in the test environment:

```text
365 scanned font files
377 faces
124 Latin-covered faces
17 CJK-covered faces
3 emoji-covered faces
52 CFF-outline faces
12 non-zero TTC face indices
```

Representative families: `Liberation Sans`, `DejaVu Sans`, `Noto Sans CJK
JP/KR`, `Droid Sans Fallback`, `Noto Color Emoji`, `Nimbus Sans`. The CJK
fallback selected `Droid Sans Fallback` after family-name candidates were not
present; `find_script('Hani')` returned a face whose cmap resolves U+4E2D.
Emoji faces are present and `NotoColorEmoji` resolves U+1F600 via cmap 12.
The CJK/emoji tests print `BLOCKED` with an exact reason on hosts without those
faces.

## 3. Format coverage

| Feature | Result |
|---|---|
| TTF `glyf`/`loca`, head/hhea/hmtx/maxp, cmap 4 | Tested with pinned Liberation Sans and synthetic cmap-4 font |
| cmap 12 (non-BMP) | Tested with Noto Color Emoji U+1F600 |
| OS/2 typo/win metrics, x-height, cap-height | Existing text metrics oracle |
| `name` family/style | Tested platform-1 and platform-3 names (Liberation, Noto, Nimbus) |
| TTC collection index | Tested Noto Sans CJK `face_index=1` (`Noto Sans CJK KR`) |
| CFF/OTF load, metrics, cmap, name | Tested Nimbus Sans and Noto CJK; face loads for metrics/fallback |
| CFF outline | Typed `UnsupportedFeature` from `glyph_outline`; no panic |
| CFF2 | Not exercised; no support claim |
| Composite glyphs / contour ends | P2.2 gap; `glyph_outline` returns typed Unsupported |
| Color bitmap emoji | cmap 12 and metrics load; bitmap-only flag; no raster claim |

`FontError` is typed (`NotFound`, `InvalidFormat`, `OutOfMemory`,
`CacheFailed`, etc.); zero-size, units-per-em zero, over-limit, corrupt, and
unsafe-path inputs return errors rather than aborting.

## 4. Cache and matching

The provider registry uses private generational `FontHandle` values:

- `find(family, weight, italic)` performs case-insensitive family matching and
  nearest weight/style selection.
- `find_script(script)` follows the `FontStack` fallback chain and then a
  coverage fallback.
- The test cache (limit 4, then a one-entry eviction case) reports
  `hits=1, misses=6` on the discovery path and `loaded=1, misses=2,
  evictions=1` on the eviction path.
- The one-entry test proves the old handle returns `None` after eviction and
  the live handle still loads; `FontHandle.make(999,999)` and `(0,0)` are
  rejected.
- Cache is bounded by face count and loaded handle count; no font byte cache is
  implemented in P2.1 (P2.1b).

## 5. Tests

PASS:

- `scripts/ui-test.sh --tcc --filter fonts`
- `scripts/ui-test.sh --llvm --filter fonts`
- `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter fonts`
  (no leak suppression; see P2.1a)
- `scripts/ui-test.sh --tcc --filter text_metrics`
- `scripts/ui-test.sh --llvm --filter text_metrics`
- `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter text_metrics`
- TCC regressions: headless, GTK, raster, semantics, errors
- `scripts/ui-lint.sh` — 0 findings
- `scripts/ui-api-index.sh --check` — 438 declarations, unchanged

Logs are in `lang/docs/ui/evidence/P2.1/logs/`.

## 6. Files

- `lang/libs/ui_fonts/src/provider.ch` (new)
- `lang/libs/ui_fonts/chemical.mod`
- `lang/libs/font/src/{ttf,safe}.ch` — TTC/cmap12/name/weight/outline-kind support
- `lang/libs/ui/src/{app,view_types}.ch` — system names, `FontError`, opaque handle
  registry factory and cache metadata
- `lang/tests/ui/src/fonts.ch`, `main.ch`, `scripts/ui-test.sh`
- `lang/docs/ui/evidence/P2.1/REPORT.md` + logs

## 7. Limitations / non-goals

- No font download/cache write/LRU license flow; that is P2.1b.
- No cross-platform determinism harness or pinned-system reporting; P2.1c.
- No CFF/CFF2 outline rasterization, composite-glyph resolution, contour-end
  storage, color bitmap rendering, or glyph atlas; P2.2/P2.5.
- The provider retains handles/metadata, not font bytes; repeated `load_font`
  reloads the file.
- Fontconfig cache is not parsed; system directories are scanned directly.
- macOS/Windows discovery paths are implemented but only Linux was exercised in
  this environment.
- The committed Liberation Sans asset is test-only and remains unlinked by
  default.

## 8. P2.1a leak fix

The initial unrestricted ASAN run exposed 1,572,864 bytes of font-data vectors
and 768 bytes of `FontTable` vectors leaked from test temporaries of
`FontProvider.load_font` (not from a provider byte cache). The results are now
bound to owning locals, providers have `close()`/`@delete`, and the global
registry has `ui_fonts.shutdown()`. Repeated open/load/close cycles assert zero
provider counters. The no-suppression ASAN fonts/text_metrics runs are green.
See `lang/docs/ui/evidence/P2.1a/REPORT.md`.
