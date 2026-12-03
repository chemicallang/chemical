# P7.8a — real Media Library example app

**State:** done (audit 0 errors; target warnings documented) · **Date:** 2026-12-03
**Branch:** `feature/ui-v1` · **Base:** P7.3 `18e1f6e78`
**Scope:** real app, tests, benchmark and screen tour; P7.8b was not started.

## Delivered

- `lang/examples/ui_media/` — app model, deterministic 10k-track data, image cover
  paths, commands, `ItemSource`, view and Canvas visualizer.
- `lang/examples/ui_media/assets/covers/` — six deterministic, committed PNG cover
  assets, encoded with stored-deflate PNGs compatible with the image decoder.
- `lang/compiled/ui_media/` — TCC/LLVM app entry, README, bench and screenshots.
- `lang/compiled/ui_media_bench/` — LLVM release benchmark app.
- `lang/tests/ui/src/media.ch` — audit, image cache, interactions, 10k
  virtualization and visualizer tests.
- `lang/tests/ui/{chemical.mod,src/main.ch}` and `scripts/ui-test.sh` — media and
  media_tour filters wired into the suite.
- `lang/docs/ui/packets/P7.8a.json`.

## Features

- Six real PNG album covers shown in an album/artist grid, loaded through the
  public image cache.
- Album selection creates a local simulated queue and opens the playlist.
- Search filters 10,000 tracks by title, artist or album.
- Visible-only virtualized playlist with cover thumbnails, track number, title,
  artist, duration, selection and context command.
- Keyboard selection, `Alt+Up`/`Alt+Down` reorder, context menu play/queue/
  favorite/move up/down.
- Simulated transport: play/pause, previous/next, seek ±10s, volume ± and
  progress display. No audio is played.
- Now-playing panel with cover, metadata, progress, controls and visualizer.
- CPU Canvas visualizer at wide layout with an animated opacity schedule while
  playing; a token-styled fallback strip keeps compact/2× layouts readable.
- Command palette (`Ctrl+K`), toast notifications, unread/sidebar badges.
- Loading, empty and error states with spinner/skeleton/clear/retry.
- Light/dark/high-contrast, compact density, keyboard/focus and semantic roles.
- No code editor, color emoji, network or audio.

## Audit

Default `AuditOptions.make()`; no rules disabled or thresholds changed.

| scene | findings | errors | warnings |
|---|---:|---:|---:|
| Library light 1440×900 | 10 | **0** | 10 |
| Library dark 1440×900 | 10 | **0** | 10 |
| Playlist 1024×768 | 10 | **0** | 10 |
| Library 640×900 | 10 | **0** | 10 |
| Library high contrast 1440×900 | 10 | **0** | 10 |
| Loading 1440×900 | 3 | **0** | 3 |
| Empty 1440×900 | 4 | **0** | 4 |
| Error 1440×900 | 4 | **0** | 4 |

All remaining findings are `UI-A11Y-006` preferred-44px target warnings for
dense controls/rows; the minimum 24px target passes. There are no contrast,
missing alt/name, duplicate-key, clipping or secure-value errors. Album covers,
now-playing cover and playlist thumbnails carry image alt names.

## Screenshots and review

| file | review | FNV-1a |
|---|---|---|
| `library_light.png` | Album grid, cover art, now-playing panel and visualizer | `0xbf16764c64ceda82` |
| `library_dark.png` | Dark cover/panel contrast and token styling | `0x9f3ae95f7e598c9e` |
| `library_hc.png` | High-contrast album grid, active nav and visualizer | `0x9fd2d55858818c63` |
| `playlist_10000.png` | Anchored near track 9,990 in the 10k virtualized list | `0x2f97ab6880574486` |
| `now_playing.png` | Metadata, progress/seek, transport and volume | `0xe1f4498cdad0a540` |
| `visualizer.png` | Canvas waveform with simulated playback | `0x73bceb0fe6bcf8cd` |
| `context_menu.png` | Play/queue/favorite/reorder context actions | `0xa0adbb969f642406` |
| `playlist_1024.png` | Responsive 1024 playlist/now-playing | `0x1138c0418b6d526b` |
| `library_640.png` | Responsive 640 album/now-playing stack | `0x7abc5babbaeba7fd` |
| `compact_200.png` | Compact 2× raster capture with fallback visualizer | `0xb9de6ec9f019f37f` |
| `loading_light.png` | Loading state | `0x9f8ca7fcc83a1678` |
| `empty_light.png` | Empty filter/library with action | `0xc4e9ad260ed863c1` |
| `error_light.png` | Error state with Retry | `0x38825ef7e2733cbd` |

Full SHA256 values are in `screenshot-hashes.txt`. Compact/200 uses a 2× raster
capture because headless runtime text-scale reflow remains incomplete.

## Benchmark

Final LLVM release measurements:

| metric | value |
|---|---:|
| LLVM binary | 2,933,688 bytes |
| headless startup (median of 3) | 80 ms |
| max RSS (median) | 40,724 KB |
| full playlist frame (5 runs) | p50 79,459 µs; p95/p99 82,241 µs |
| 10k scroll update (31 iterations) | p50/p95/p99 **0 µs** (below timer resolution) |
| visualizer paint (31 iterations) | p50 6 µs; p95/p99 **10 µs** |
| image cache | 6 covers, 294,912 bytes, 50 hits, 6 misses, 50 dedup |
| TCC binary | 3,792,092 bytes |
| TCC startup / RSS | 470 ms / 41,680 KB |

Scroll and visualizer event paths are well under 8ms. The headless full frame is
a full-tree rebuild and is not claimed as a damage-only scroll frame; this is a
P7.4/P7.5 gap. The image cache is exercised by actual cover decoding and draw
passes, not a counter stub.

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter media` | PASS; 7 audit scenes, 0 errors |
| `ui-test --llvm --filter media` | PASS |
| `ui-test --llvm --filter media --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter media_tour` | PASS; 13 screenshots |
| Full `--filter '*'` TCC/LLVM/ASAN | PASS |
| Catalog, lint, lint fixtures, API 476, theme/design | PASS |
| TCC and LLVM release app builds + headless runs | PASS |
| Native GTK launch | No error; 10s sanity timeout (124) |

The media tests cover album selection, transport, seek/volume, search, context
play, keyboard selection/reorder, visible-only 10k virtualization, image cache
stats and the visualizer paint budget. Full logs are in this directory.

## P7.4 / P7.5 API gaps recorded

1. **No damage-only scroll path in the headless harness.** Full frames rebuild
   all nodes; scroll event/update is reported separately.
2. **Virtual-list scroll remains app-owned.** Offset/clamping/input routing are
   app code.
3. **Context menu anchors to the playlist panel, not the exact virtual row.**
   Source items cannot expose their row `NodeId` to the app cleanly.
4. **Drag reorder is keyboard/context-command only.** No pointer drag gesture
   API; `Alt+Up`/`Alt+Down` and menu commands are the tested path.
5. **Canvas visualizer layout at 2×/compact.** A token-styled fallback strip is
   used at narrow/2× layouts to avoid scale-dependent canvas bounds; native
   canvas context-menu/pointer interactions remain app-level.
6. **No audio backend.** Transport, progress, seek and volume are simulated
   state; no decoder/output device.
7. **Runtime 200% text reflow.** Compact/200 evidence uses a 2× raster capture.
8. **Image assets are local files.** No network media library, upload or
   persistence; covers are six committed deterministic PNGs.

## Limitations

- No actual audio playback, network, account library or file import/export.
- Native GTK interaction is not scripted; headless tests drive behavior.
- Full-frame performance remains above 8ms on this host; only event/update and
  visualizer paint are claimed against the specific budgets.
