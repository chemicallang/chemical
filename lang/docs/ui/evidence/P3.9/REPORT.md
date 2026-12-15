# P3.9 — Frame pacing, damage tiles, present optimization

**Packet:** P3.9 · **State:** review (awaiting parent audit) · **Date:** 2026-12-06
**Branch:** `feature/ui-linux-completion` · **Head:** `28e8581d3ee37c362a1a1dce6f4958852df5fbf8`
**Scope:** Linux GTK3 host real damage-only frame/present path; no visual change.

## Files changed

| File | Change |
|---|---|
| `lang/libs/ui/src/display.ch` | `DamageState`/`DamageTrack`: per-command snapshot, multiset change detection, coalescing, tile alignment, full-frame triggers, conservative scroll-translation detection, accessors. |
| `lang/libs/ui/src/raster.ch` | `ColorBuffer.clear_rect`/`blit_offset`/`present_convert`; `Rasterizer.render_damage` (64×64 tile clear+replay); top-level helpers (`raster_render_damage`, `raster_scroll_blit`, `raster_present_convert`). |
| `lang/libs/ui/src/raster_simd.c` | `ui_raster_clear_rect`, `ui_raster_blit_offset` (overlap-safe integer scroll blit), `ui_raster_to_bgra` (per-region conversion). |
| `lang/libs/ui_native/src/gtk.ch` | `GtkHost` damage state + stats; damage-only raster and Cairo-clipped present; full fallback; `GtkHostStats`/`gtk_last_host_stats`; `HostCaps.partial_present = true`; self-draw vs OS-expose tracking; idle scheduling unchanged. |
| `lang/libs/ui_native/src/presenter.ch` | `GtkPresenter` partial-present conversion, BGRA buffer, pixel/present counters, `HostCaps.partial_present = true`. |
| `lang/tests/ui/src/damage.ch` | New damage filter: bounds/coalescing/full triggers, reorder/removal, scroll blit equivalence + rejection, tile seams, per-region conversion, measured path, optional heatmap. |
| `lang/tests/ui/src/raster.ch` | `damage_tiles`: reverse-order non-overlapping/overlapping/out-of-bounds tile damage must equal the full render byte-for-byte. |
| `lang/tests/ui/src/gtk.ch` | GTK partial-vs-full screenshot equivalence, real-GTK stats, idle single-frame test, presenter partial assertions. |
| `lang/tests/ui/src/main.ch`, `scripts/ui-test.sh` | `damage` filter + PASS line. |
| `lang/docs/ui/HOST.md` | Real GTK3 damage/present behavior, scroll-blit conditions and exact limitations. |
| `lang/docs/ui/packets/P3.9.json`, `STATUS.md`, `STATUS.json` | Packet/status. |

## What is real

- **Change detection:** command signatures are compared as a multiset. Unchanged commands reordered produce zero damage; an inserted/changed/removed command damages only its old/new bounds. Damage is clamped to the viewport, coalesced (touching rects merge), and capped; a near-full aggregate is reported as a full frame.
- **Full-frame triggers:** first frame, resize/DPI, theme mode, text-scale, any clip/scroll-container geometry change, explicit force, and a near-full damage aggregate.
- **Tiled raster:** only damaged 64×64 tiles are cleared and replayed with the existing absolute-device tile clip. A shape crossing a tile boundary is split using the same per-pixel geometry, so there are no seams or double-blended pixels. Out-of-bounds/overlapping tile rects are clamped/replayed safely.
- **Partial present:** only damaged rects are RGBA8→Cairo ARGB32 converted and painted through `cairo_clip`. The full-present fallback covers first frame, OS expose repair, and too-fragmented changes. `HostCaps.partial_present` is true for GTK3; this is backed by pixel-identical partial-vs-full screenshots and by the presenter’s own damage-only conversion.
- **Scroll blit:** accepted only for one integer translation under one fixed shared clip, with no command add/remove and only uniform opaque rects behind the translated content. The buffer’s overlap is blitted and only exposed strips are re-rasterized; the whole translated region is presented because those pixels changed on screen. Everything else falls back (see limitations).
- **Idle:** no timer is scheduled unless an animation is active; an idle window presents exactly one frame and then waits for OS events.

## Verification

All commands use `scripts/ui-test.sh` unless noted; logs are in this directory.

| Command | Result |
|---|---|
| `--tcc --filter damage` | PASS |
| `--llvm --filter damage` | PASS |
| `--llvm --filter damage --sanitize=address,undefined` | PASS |
| `--tcc --filter raster` | PASS |
| `--llvm --filter raster --sanitize=address,undefined` | PASS |
| `--llvm --filter headless --sanitize=address,undefined` | PASS |
| `--tcc --filter gtk` | PASS (real Wayland GTK3) |
| `--llvm --filter gtk` | PASS (real Wayland GTK3) |
| `--tcc --filter '*'` | PASS |
| `--llvm --filter '*'` | PASS |
| `scripts/ui-lint.sh` | PASS, 0 findings |
| `scripts/ui-api-index.sh --check` | PASS, 476 declarations |
| `scripts/ui-catalog.sh --check` | OK |
| `scripts/ui-verify.sh --packet P3.9` | PASS |

### Measured damage path

From `damage measured ...` lines:

| Backend | Full render | Idle update | Changed update | Damage raster | Changed pixels | Full pixels |
|---|---:|---:|---:|---:|---:|---:|
| TCC `debug_quick` | 2,299 µs | 1,855 µs | 1,855 µs | 295 µs | 336 | 480,000 |
| LLVM `debug_quick` | 319 µs | 719 µs | 718 µs | 157 µs | 336 | 480,000 |
| LLVM ASAN/UBSAN | 357 µs | 868 µs | 1,335 µs | 160 µs | 336 | 480,000 |

The scenario has 501 display commands; only one 24×14 rect changes colour. Damage is 0.07% of the full surface. The update pass is O(commands) and is intentionally reported separately from raster/present. No 8 ms full-frame scroll claim is made.

### Real GTK partial present

`gtk partial-present PASS partial_presents=1 full_presents=2 partial_px=13284 full_px=307200` (TCC) and `partial_presents=1 full_presents=3 partial_px=13284 full_px=307200` (LLVM). `gtk-partial.png` and `gtk-full.png` have the same SHA-256 (`e362e249…`), i.e. the damage-only path is pixel-identical to a forced full-present run on the real window. `gtk idle-frame PASS renders=1 presents=1`. Text typing (`NativeTextApp` receives `A`) also reports `partial=1`, so a keystroke updates only its changed region rather than forcing a full present.

## Screenshots inspected

- `damage-heatmap.png` — 240×160 crop of the 800×600 measured frame with exactly the one changed 24×14 rect highlighted red; the other 499 command bounds are untouched.
- `gtk-partial.png` / `gtk-full.png` — identical 640×480 real GTK captures after a direct click toggle.
- `gtk-before.png`, `gtk-after-click.png`, `gtk-after-resize.png` — existing real-window click/resize path; no seams or clipping artifacts. Text clipped at the smaller resize height is the pre-existing layout behaviour, not a damage/present defect.
- Hashes: `screenshot-hashes.txt`.

## Scroll-blit limitations (exact)

The blit path is **not** a general scroll optimizer. It is accepted only when all of the following hold for one frame:

1. command count is unchanged, no command was added/removed;
2. every changed command keeps its non-translational shape (kind, size, clip, colour, text/style, linear transform) and is translated by the same **integer** `(dx,dy)`;
3. all translated commands share one fixed clip rect (no nested/animated clip);
4. unchanged commands drawn before the translated content that intersect the region are uniform opaque `Rect`s covering the region;
5. unchanged commands intersecting the region after the translated content are repainted as damage, not blitted over.

Failing any condition (subpixel offsets, virtualized list enter/leave, animated clips, gradients/borders/scrollbars under content, text content changes, etc.) falls back to ordinary changed-command damage, which may be a full frame. The present damage for an accepted blit is the whole translated region; only the raster pass is limited to exposed strips. External GTK exposes/window moves use a full present.

## Known blockers / not done

- No 8 ms full-frame scroll claim; full rebuild and damage present are reported separately.
- Headless still full-renders; damage is tested directly and on GTK.
- TCC `--emit-c --cc-sanitize` is blocked by pre-existing read-only-object C errors in font_cache tests (`emit-c-sanitizer-blocker.log`); LLVM ASAN/UBSAN covers headless/raster/damage. TCC itself is never claimed instrumented.
- GTK ASAN leak detection remains blocked by upstream GTK/Pango/fontconfig process-global allocations.
- No vsync-alignment claim.

## Self-review

- No test was deleted, weakened, or skipped; the `damage` filter and new assertions are additive.
- Damage is a measured changed-region path, not a fake full-frame claim: the heatmap and logs show one small rect for a one-rect change.
- Correctness is checked against full renders byte-for-byte for tiles, scroll blit, and partial present.
- `HostCaps.partial_present` was only flipped because the GTK host now really converts/presents only damaged pixels and the real-window partial/full captures are identical.
- The remaining limitation (conservative scroll blit) is documented in `HOST.md` and the packet stubs instead of being overstated.

## P3.9b correction (2026-12-16)

The GTK partial-present claim above is superseded. GTK3/Wayland can start a
whole-widget draw with a cleared/replaced target; painting only `present_damage`
left the rest of the window blank after pointer motion. `GtkHost` and
`GtkPresenter` now convert and present the complete frame, set
`HostCaps.partial_present = false`, and keep damage only for raster tile replay
and scroll blit. See `evidence/P3.9b/REPORT.md` and `packets/P3.9b.json`.
