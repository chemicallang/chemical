# P7.5 — Performance hardening (UI CPU/Linux slice)

**State:** `review` (measured, real optimizations, all targeted tests green; the
frozen v1 CPU/PSS gates are still missed, so this is not `done`)
**Commit:** `c85f1f1b4` · tag `ui-P7.5` · **Date:** 2026-12-10
**Branch / HEAD:** `main` / `bf0c5e699` + this working tree (uncommitted P7.5
changes). The before/after binaries were built by temporarily restoring only
the five P7.5 UI files to their committed state, so both sides share the same
surrounding tree.
**Host:** AMD Ryzen 5 7430U, 12 threads, Linux x86_64, `DISPLAY=:0`,
`WAYLAND_DISPLAY=wayland-0`. The host was shared/loaded during parts of the
run; every before/after number below is an **interleaved 3-run median** on the
same host, and the absolute values move with load.

No commit, tag, merge, or push was made. The parent reviews this tree.

> **Surrounding-tree note.** The parent landed concurrent component/page
> commits (`19ac04685`, `641e6a72e`, ...) while this packet ran. Those changes
> were present in **both** the before and after builds; they are not part of
> P7.5. They do move example/app binary sizes and tour screenshots, so §5
> separates them from this packet's +25 KB.

---

## 0. Verdict

Four measured hot paths were fixed; the wins are large and reproducible:

| Scene (LLVM `release_fast`) | before p50 | after p50 | speedup | before p99 | after p99 |
|---|---:|---:|---:|---:|---:|
| static-1k | 30.48 ms | **5.64 ms** | **5.41×** | 33.64 ms | **6.22 ms** |
| components-1k | 124.1 ms | **21.4 ms** | **5.79×** | 125.3 ms | **22.8 ms** |
| list-100k | 13.16 ms | **3.52 ms** | **3.74×** | 13.98 ms | **3.89 ms** |
| media-grid | 59.18 ms | **3.57 ms** | **16.6×** | 63.45 ms | **3.79 ms** |
| chart-10k | 4.12 ms | **2.71 ms** | 1.52× | 4.95 ms | **3.37 ms** |
| chat-10k | 16.79 ms | **1.61 ms** | **10.5×** | 18.51 ms | **1.78 ms** |

TCC shows the same direction (static 7.13×, components 5.25×, list 2.17×,
media 14.6×, chat 5.08×; see `logs/ab-tcc.txt`).

What is **not** met, and is not claimed:

1. **static-1k full repaint**: **5.64 ms p50 / 6.22 ms p99** in the final
   interleaved run (best seen 4.93 / 5.14; loaded runs up to 8.4 / 13.9)
   against **≤3 ms p50 / ≤6 ms p99**. p50 is still ~1.9× the budget and p99 is
   right at/above the 6 ms line depending on load.
2. **components-1k full repaint**: ~18.5–21.4 ms p50 against **≤3/6 ms**. The
   remaining cost is view construction + display text work, not raster.
3. **list-100k**: the final interleaved run is **3.52 ms p50 / 3.89 ms p99**,
   inside the **≤4/8 ms** budget; earlier loaded runs were 3.0–4.2 / 3.9–7.5.
   It is called at-budget rather than a robust pass because p50 straddles
   4 ms under load.
4. **GTK PSS**: ~82–94 MB vs the **12/24 MB** empty-window gate. The process
   holds two full-size RGBA/BGRA buffers plus GTK/Pango/fontconfig; PSS is
   stable after first frames (no leak found).
5. **TCC example binaries**: 5.32–5.43 MB vs the 4 MB TCC goal (already
   failing before this packet). `TCCCompiler` is unchanged at 4,001,592 B and
   still passes the 5 MB hard ceiling.

Budgets, goldens, and tests were not lowered or weakened.

---

## 1. Profiling method

`perf` is installed but unusable (`/proc/sys/kernel/perf_event_paranoid = 4`,
no `CAP_PERFMON`), and `valgrind` is absent. The profile is therefore real but
toolchain-independent:

1. **gprof on the generated C.** `TCCCompiler --emit-c` produces
   `Translated.c`; it is compiled with `gcc -pg -O2` together with the in-tree
   `raster_simd.c`, `image_simd.c`, `shaping_ext.c`, then the release bench
   scenes are run and `gprof` is read. `-O2` inlines small helpers and makes
   call attribution unreliable for a few symbols, so the decisive table-rebuild
   finding was repeated with `-fno-inline` (which put `ui_build_alpha_table`
   at 13 % of samples, called ~3,500×/frame).
2. **Pipeline stage timings.** The bench runner now emits the real
   `FrameStats.build_us` / `layout_us` / `paint_us` (build+reconcile,
   layout, display+canvas paint). `rest` = sample − those three, i.e. raster,
   stats and present. This is additive telemetry; no budget or comparison key
   changed (`results.schema.json` gained three optional number fields; the
   counter gate iterates baseline keys only).
3. **PSS** from `/proc/<pid>/smaps_rollup` on the real GTK examples, sampled
   at 2/4/6/9/12 s.
4. **Binary sections** from `size`/`nm --size-sort`.

Representative gprof flat profiles (TCC-generated C, release scene):

- static-1k (before): `ui_raster_rounded_border` 42–50 %,
  `ui_raster_rounded_rect` 29 %, plus per-pixel `Rect.new` / `ColorBuffer.pixel`.
- components-1k (before): `ui_raster_blend_alpha_mask` 28 % (led by the
  256 KiB table rebuild), `text_shape_run` 16 %.
- media-grid (before): `ui_raster_blend_alpha_mask` 24 %,
  `text_shape_run` 3.6 %.
- components-1k (after): `style_intern` 21 %, `AnimationState.find_color` 11 %,
  no raster helper in the top three.

---

## 2. Hot paths found and fixed

### 2.1 R8 alpha-mask blit rebuilt a 256 KiB table (`raster_simd.c`)

`ui_raster_blend_alpha_mask` built `ui_alpha_table[256][256][4]` (256 KiB) and
recomputed 65,536 entries (four div-by-255 each) whenever the text/icon colour
or opacity changed. Real frames alternate colours run-by-run, so this ran
thousands of times per frame. Text scenes spent ~25–30 % of CPU here.

**Fix:** keep only per-coverage source terms (`ui_alpha_src[256][4]` +
`ui_alpha_ia[256]`, 1.25 KiB) and do the four div-by-255 blends per covered
pixel with the same integer arithmetic. The result is byte-identical; BSS drops
by 260 KiB.

### 2.2 Rounded-rect border/fill used a per-pixel scalar SDF (`raster_simd.c`, `raster.ch`)

Border rendering ran the scalar Chemical loop for every pixel with two
`ui_round_cov` calls (42–50 % of static-1k CPU). Rounded-rect fill was the next
largest cost.

**Fix:** a new `ui_raster_rounded_border` C helper (and an integer fast path in
`ui_raster_rounded_rect`) splits an integral, fully visible rect into

- four fully covered straight spans written with the existing solid-span
  writer, and
- four mirrored corners generated from **one** radial coverage table.

Coverage is the same analytic SDF as `ui_round_cov`, so pixels are identical.
Fractional, clipped, odd-radius, or `new_scalar` paths still take the original
general loop. A `ui_blend_cov` fast path also makes fully covered opaque edge
pixels a direct 32-bit store.

### 2.3 Single-entry text shaping cache thrashed (`text.ch`, `text_shape.ch`)

The old cache held one `(key, glyphs, lines)` run. A frame that alternates
label/body/caption or button/icon/label evicted on every switch. Layout also
re-shaped text a second time just to read metrics, cloning glyph vectors.

**Fix:** a bounded **64-entry / 1 MiB LRU** (parallel `cache_keys`,
`cache_ages`, `cache_results: TextShapeResult`) with:

- metrics-only lookup for layout (`text_measure_cached`) that does not clone
  glyph/line vectors on a hit, and
- `reserve()` before clone/insert to avoid geometric reallocations.

Semantics of the existing shaping test are preserved: a repeated run hits, a
style change misses. A new regression test alternates two runs and requires
hits with no new misses (`cache-multi-entry`).

### 2.4 Headless canvas paint was O(n²) over wide parents (`app.ch`)

`headless_paint_node` looked up child *i* with `layout_child_at`, which rescans
from `first_child` each time. A 1000-child wrap therefore walked ~500k links
per frame (3.7 ms in components-1k).

**Fix:** walk the sibling chain directly (`first_child` → `next_sibling`). The
public `layout_child_at` API is unchanged.

---

## 3. Changes (all in the working tree, uncommitted)

| File | Change |
|---|---|
| `lang/libs/ui/src/raster_simd.c` | small alpha tables; border helper; integer rounded-rect fast path; opaque-cov store; `#include <math.h>` |
| `lang/libs/ui/src/raster.ch` | extern `ui_raster_rounded_border`; route `Border` through it under the existing `use_simd` split |
| `lang/libs/ui/src/app.ch` | sibling-chain canvas traversal |
| `lang/libs/ui/src/text.ch` | bounded multi-entry shaping cache fields; metrics-only hook; close frees entries |
| `lang/libs/ui/src/text_shape.ch` | LRU find/evict/put; metrics-only cache lookup; reserve on clone/insert |
| `lang/tests/ui/src/raster.ch` | `fast_parity()` renders integral rounded rects/borders through SIMD and scalar paths and requires identical pixels/stats |
| `lang/tests/ui/src/shaping.ch` | `cache-multi-entry` alternating-run regression |
| `lang/tests/ui_bench/src/main.ch` | emit real `build_us`/`layout_us`/`paint_us` in bench counters |
| `lang/tests/ui_bench/results.schema.json` | three optional number fields for the timing counters |

No API declaration was added: `ui-api-index.sh --check` still matches the
baseline (508 declarations).

---

## 4. Before/after measurements

Binaries: HEAD sources vs this working tree, same compiler, same host, scenes
run alternately. Full logs: `logs/ab-llvm.txt`, `logs/ab-tcc.txt`.

### 4.1 LLVM `release_fast` (3-run medians)

| Scene | before p50 | after p50 | speedup | before p99 | after p99 | p99 speedup |
|---|---:|---:|---:|---:|---:|---:|
| empty | 0.474 ms | 0.465 ms | — (noise) | 0.474 | 0.465 | — |
| static-1k | 30.48 ms | **5.64 ms** | 5.41× | 33.64 | **6.22** | 5.41× |
| components-1k | 124.1 ms | **21.4 ms** | 5.79× | 125.3 | **22.8** | 5.49× |
| list-100k | 13.16 ms | **3.52 ms** | 3.74× | 13.98 | **3.89** | 3.59× |
| media-grid | 59.18 ms | **3.57 ms** | 16.6× | 63.45 | **3.79** | 16.7× |
| chart-10k | 4.12 ms | **2.71 ms** | 1.52× | 4.95 | **3.37** | 1.47× |
| chat-10k | 16.79 ms | **1.61 ms** | 10.5× | 18.51 | **1.78** | 10.4× |

Earlier interleaved runs on a more loaded host measured static 30.6→5.98 ms,
components 123.9→21.3 ms, list 15.2→4.15 ms, media 64.2→4.15 ms. The absolute
values move with host load; the direction and size of the wins do not.

### 4.2 TCC `release_fast` (3-run medians, functional/no gate)

| Scene | before p50 | after p50 | speedup | before p99 | after p99 |
|---|---:|---:|---:|---:|---:|
| static-1k | 383.6 ms | **53.8 ms** | 7.13× | 397.1 | **57.4** |
| components-1k | 905.6 ms | **172.4 ms** | 5.25× | 926.0 | **178.6** |
| list-100k | 101.4 ms | **46.6 ms** | 2.17× | 109.6 | **50.1** |
| media-grid | 692.2 ms | **47.4 ms** | 14.6× | 709.4 | **50.8** |
| chart-10k | 35.9 ms | **26.7 ms** | 1.34× | 41.1 | **30.1** |
| chat-10k | 120.7 ms | **23.8 ms** | 5.08× | 128.2 | **26.5** |

### 4.3 After stage split (best of 5 runs, LLVM `release_fast`)

`rest` = sample − (`build_us` + `layout_us` + `paint_us`) = raster + stats +
present.

| Scene | p50 | build | layout | paint | rest | commands | glyphs |
|---|---:|---:|---:|---:|---:|---:|---:|
| empty | 444 µs | 12 | 9 | 6 | 417 | 3 | 0 |
| static-1k | 5.66 ms | 1.54 | 0.58 | 0.78 | 2.76 | 4006 | 0 |
| components-1k | 19.9 ms | 6.25 | 3.03 | 9.16 | 1.51 | 1662 | 2626 |
| list-100k | 3.48 ms | 0.88 | 0.22 | 0.34 | 2.04 | 895 | 1137 |
| media-grid | 3.56 ms | 0.42 | 0.22 | 0.42 | 2.51 | 756 | 1529 |
| chart-10k | 2.67 ms | 0.03 | 0.02 | 0.25 | 2.37 | 75 | 94 |
| chat-10k | 1.59 ms | 0.11 | 0.09 | 0.17 | 1.21 | 178 | 959 |

The `rest` floor is the full 1920×1080 clear plus raster writes; `empty` shows
the clear at ~0.2–0.3 ms on this host. static-1k is now dominated by its real
1.15 M opaque card pixels; components-1k by view construction
(`style_intern`/semantics) and display text work.

### 4.4 Gate reading

| Gate | Budget | After (best) | Verdict |
|---|---|---:|---|
| static-1k full repaint | ≤3 ms p50 / ≤6 ms p99 | 4.93–6.5 ms p50 / 5.14–8.97 ms p99 (final 5.64/6.22) | **miss** (p50); p99 run-dependent |
| components-1k full repaint | ≤3 ms p50 / ≤6 ms p99 | 17.1–21.4 ms p50 / 18.7–22.8 ms p99 | **miss** |
| list-100k scrolling/full | ≤4 ms p50 / ≤8 ms p99 | 3.0–4.2 ms p50 / 3.9–7.5 ms p99 (final 3.52/3.89) | **at budget**; not declared robust across load |
| chat-10k (P7.3) | p99 ≤8 ms | 1.48–3.16 ms p99 | **pass** |
| media-grid frame (P7.8a target) | p99 ≤8 ms | 3.5–5.5 ms p99 | **pass** (frame only; visualizer not in this scene) |
| empty frame | — | 0.21–0.44 ms | baseline |
| Paint 10k AA quads (P1.9c, unchanged) | ≤6 ms hard | 4.47/4.77 ms | pass (quoted) |
| Display build 10k (P1.8b, unchanged) | ≤3/7 ms | 2.29/5.49 ms | pass (quoted) |

`scripts/ui-bench.sh --all --both --mode release_fast --compare --report`
passes the deterministic **counter gate 14/14**; the wall-clock values are
reported, not gated (`logs/bench-release-both.log`).

### 4.5 Example-app headless benches (informational, not a before/after claim)

The four example bench apps were rebuilt on the current tree and run once under
the same loaded host (`logs/app-bench-after.txt`):

| App | headless full frame (after) |
|---|---:|
| settings | 75.7 ms p50 / 103.4 ms p99 |
| dashboard overview / table | 145.1 / 89.4 ms p50 |
| chat | 70.9 ms p50 / 99.5 ms p99 |
| media | 55.0 ms p50 / 57.5 ms p99; visualizer 10 µs p50; 1 image cache entry |

These are **not** compared against the P8.1 app numbers because the host load
and run count differ (P8.1: 48.9/89.2/45.9/72.3 ms). The interleaved bench-scene
table in §4.1 is the controlled comparison. The app benches still show the
event paths at <1 µs (`scroll_update`/`keystroke_update` p50 = 0 µs) and the
media image/visualizer paths working.

---

## 5. Memory and binary size

### 5.1 GTK PSS (`/proc/<pid>/smaps_rollup`, after 5 s)

| App | PSS | RSS | Private_Dirty |
|---|---:|---:|---:|
| settings | 82.2 MB | 156.8 MB | 60.8 MB |
| dashboard | 94.3 MB | 174.3 MB | 74.5 MB |
| chat | 94.4 MB | 174.5 MB | 74.8 MB |
| media | 84.6 MB | 160.8 MB | 65.2 MB |

A 12 s sample of Settings settled at 80.1 MB PSS / 160.0 MB RSS after the
first frames and did not grow (110.9 MB at 2 s while fonts/window initialise,
then flat from 6 s; `logs/pss-stability.txt`); the earlier 75 MB P1.14 figure
is the same class of toolkit baseline. The dominant private regions are two full-size buffers
(the raster `ColorBuffer` plus the BGRA cairo staging buffer) and the
GTK/Pango/fontconfig working set. The 12/24 MB gate is not reachable without a
buffer/present redesign (or a different toolkit).

### 5.2 Binary sizes

| Artifact | before | after | Δ |
|---|---:|---:|---:|
| bench TCC | 3,849,900 B | 3,874,556 B | +24.7 KB |
| bench LLVM | 2,873,896 B | 2,894,448 B | +20.6 KB |
| settings TCC (interleaved HEAD vs tree) | 5,297,756 B | 5,322,524 B | +24.8 KB |
| `TCCCompiler` release | 4,001,592 B | 4,001,592 B | 0 |
| example TCC (settings/dashboard/chat/media) | — | 5.32/5.43/5.34/5.34 MB | (4 MB goal already failing) |
| example LLVM stripped (settings/dashboard) | — | 3.37/3.43 MB | 3.5 MB hard pass, 2.5 MB target miss |

The most useful size result is BSS, not `.text`:

| Bench binary | BSS before | BSS after | Δ |
|---|---:|---:|---:|
| TCC `size` | 426,768 B | 165,920 B | **−260,848 B** |
| LLVM `size` | 426,296 B | 165,432 B | **−260,864 B** |

That is the removed 256 KiB alpha table. Top LLVM symbols remain
`ui_kit_components` (366,390 B), `ui_headless_run_impl` (67,543 B),
`ui_ui_internaldisplay_build_node` (15,575 B), `ui_STYLE_STORE` (159,744 B
BSS). Full output: `logs/sizes.txt`.

The example TCC 5.32–5.43 MB is **not** caused by this packet: an interleaved
HEAD build of the same Settings app is 5,297,756 B, i.e. the tree already added
~300 KB before P7.5 (unrelated `lang/libs/components/*` / `page` changes), and
P7.5 adds ~25 KB.

---

## 6. Correctness and regression tests

New regression coverage:

- `lang/tests/ui/src/raster.ch::fast_parity` — integral, fully visible rounded
  rect + border rendered by the C fast paths vs the scalar Chemical path must
  be byte-identical (catches the exact bug found during development where a
  local radius variable shadowed the red channel).
- `lang/tests/ui/src/shaping.ch::cache-multi-entry` — alternating two runs must
  hit the multi-entry cache without new misses.

Run in this packet (logs in `logs/`):

- **TCC:** raster, shaping, kit, media, table, effects, display, damage,
  headless, glyph, atlas, text, scroll, layout, layout_v2, virtual, tree,
  charts, patterns, forms, inputs, pickers, overlays, dialogs, navigation,
  settings, dashboard, chat, gtk, a11y, uitest — PASS. `dashboard` chart10k
  p99 is 3.27–3.63 ms when the host has settled
  (`logs/dashboard-tcc-earlier-pass.log`, `logs/dashboard-tcc.log`); one
  heavily loaded re-run exceeded the 4 ms TCC chart-paint budget (p99
  4.18–4.38 ms, `logs/dashboard-tcc-loadfail.log`). Chart paint and the
  gradient/path raster paths are untouched by this packet; the failure tracks
  load.
- **LLVM:** raster, shaping, kit, media, table, effects, display, damage,
  headless, glyph, atlas, text, layout, virtual, charts, settings, dashboard,
  chat — all PASS.
- **Full `--filter '*'`:** see `logs/full-suites.log`. The full TCC run was
  SIGKILLed by the environment (exit 137) after `ui raster PASS`, exactly as
  P8.1-cleanup recorded. The full LLVM run got through the suite and stopped at
  `chat FAIL audit-errors` (2 errors, 6 warnings); the **targeted** `chat`
  filter passes on both TCC and LLVM, so this is an all-in-one
  ordering/state-sensitive failure (and the tree has unrelated component
  changes), not reproduced by the packet filters. It is not claimed as a green
  full run.
- `scripts/ui-lint.sh` — 0 findings, 39/39 panic guards whitelisted.
- `scripts/ui-api-index.sh --check` — 508 declarations, matches baseline.
- `scripts/ui-catalog.sh --check` — 73 components OK.
- `scripts/ui-gen-theme.sh --check` — tokens unchanged.
- `scripts/ui-docs-check.sh` — PASS (13 files, 329 links).
- `scripts/ui-verify.sh --self-test` — PASS (109 manifests).
- `scripts/ui-bench.sh --all --both --mode release_fast --compare --report` —
  counter gate 14/14 PASS.

Golden note: `ui-goldens.sh --check --tcc` reports drift **only** for
`lang/examples/*/screenshots/*.png`, because the committed
`lang/tests/ui_goldens/corpus.json` predates the P7.4b screenshot commit (the
files at HEAD hash to the newer values). The golden-bearing tour filters pass;
no golden was modified and no corpus entry was regenerated.

Damage present is unchanged and still covered by the `damage` filter:
501-command update ~3.2 ms, damage raster 0.46–0.48 ms, changed rect 336 px vs
480,000 full. The optimizations apply to both full and damage raster because
they are shared helpers.

---

## 7. Remaining misses / blockers (precise)

1. **static-1k ≤3/6 ms**: after ~6 ms p50. The frame is clear + 1.15 M opaque
   card pixels + border; the 3 ms p50 budget is below the full-frame clear +
   write cost on this CPU raster path. Closing it needs a different
   full-frame strategy (e.g. avoiding a full clear for opaque full-frame
   scenes or a damage/partial path in the gate), not a budget edit.
2. **components-1k ≤3/6 ms**: after ~18–21 ms. Raster is no longer dominant;
   `style_intern`/view construction (~6.7 ms), display text work (~7 ms) and
   layout (~2.2 ms) are. A style-interning hash index and avoiding display
   clone work are plausible next steps but were not implemented here because
   they did not fit the “safe, measurable, no visual change” scope of this
   pass.
3. **list-100k ≤4/8 ms**: p50 straddles 4 ms (3.0–4.2) and p99 is 3.9–7.5;
   the frame is at the budget but not robustly under it on a loaded host.
4. **PSS ≤12/24 MB**: ~82–94 MB. Two full-size buffers + GTK/Pango is the
   floor; no leak/growth was found. A present-path redesign (direct BGRA
   raster or a smaller staging buffer) is required.
5. **TCC example 4 MB goal**: unchanged failure (5.32–5.43 MB); `TCCCompiler`
   itself stays under the 5 MB hard ceiling.
6. **perf/valgrind**: perf events are blocked by host policy; valgrind is not
   installed. CPU attribution uses gprof on generated C plus stage counters.

---

## 8. Reproduction

```bash
# Interleaved before/after (committed UI files vs this tree, same compiler).
# Build the "before" binaries by temporarily restoring the five P7.5 UI files
# to HEAD, building the bench to /tmp/opencode/before_{llvm,tcc}.exe, then
# restoring the working-tree versions. The scripts live in logs/.
python3 lang/docs/ui/evidence/P7.5/logs/ab_llvm.py   # see logs/ab-llvm.txt
python3 lang/docs/ui/evidence/P7.5/logs/ab_tcc.py    # see logs/ab-tcc.txt

# Canonical bench gate + report
scripts/ui-bench.sh --all --both --mode release_fast --compare --report

# CPU profile (perf is unavailable)
cmake-build-debug/TCCCompiler lang/tests/ui_bench/chemical.mod \
    -o /tmp/bench_tcc.exe --mode release_fast --emit-c
gcc -std=gnu11 -pg -O2 -g -fcommon -fno-strict-aliasing \
    -I lang/libs/ui/src -o /tmp/bench_pg lang/tests/ui_bench/build/Translated.c \
    lang/libs/ui/src/raster_simd.c lang/libs/ui/src/image_simd.c \
    lang/libs/ui/src/shaping_ext.c -lm -ldl -lpthread
cd /tmp && /tmp/bench_pg --scenario components-1k --json ... --frames 60
gprof /tmp/bench_pg gmon.out | head -40

# PSS
CHEMICAL_UI_ASSETS_DEV=1 DISPLAY=:0 /tmp/ui_settings-tcc --ui-renderer=cpu &
grep -E '^(Rss|Pss|Private_Dirty):' /proc/$!/smaps_rollup
```

## P9.7c follow-up note (2026-12-15)

The raster hot-loop fixes in §2.1/§2.2 (`ui_alpha_src`/`ui_alpha_ia` 1.25 KiB
cache, rounded-border/fill fast paths, direct opaque stores) were migrated
unchanged from `raster_simd.c` to Chemical `lang/libs/ui/src/raster_ops.ch` in
P9.7c; `raster_simd.c` and its `link c` line are gone. The bench counter gate
is still 14/14 PASS and interleaved release_fast scene medians are 0.85–0.95×
the former C-helper baseline on LLVM and 0.90–0.99× on TCC (see
`lang/docs/ui/evidence/P9.7c/REPORT.md`). No budget was changed.
