# P6.4 — Bench harness, baselines, CI gates: report

**Branch:** `main` (no commit/tag/push made by this subagent)  
**State:** `review`  
**Date:** 2026-12-08  
**Host:** AMD Ryzen 5 7430U with Radeon Graphics · Linux 7.0.0-44-generic x86_64 · fingerprint `1fc9ed4bdd651955`  
**Packet commit:** `acc61bb54` · tag `ui-P6.4a`  
**Bench base commit:** `a260cbb10c9f602b06aa1b664c1178cba53e9716` (working tree dirty)  
**Backends:** TCCCompiler (TinyCC/C) and Compiler (LLVM), `debug_quick` and `release_fast`  
**Renderer:** CPU headless only (`renderer:"cpu"`); fixed time; pinned Liberation Sans font

The CPU Linux counter gate, per-profile baselines, report generator, PR counter
job and nightly wall-clock/report job are real and green. GPU scenarios and WASM
size are **not** real in this packet and are reported as explicit limits, never
fabricated. The packet therefore stays `review`.

---

## 1. What replaced the P0.3b scaffold

`lang/tests/ui_bench` was a counter-only scaffold (`renderer:"none"`, no timing).
P6.4 replaces it with real scenes driven through the production pipeline:

```
Application.view -> reconcile -> layout -> display -> Application.paint (Canvas)
                 -> CPU rasterizer (ColorBuffer)
```

The runner (`lang/tests/ui_bench/src/main.ch`) builds each scene with the real
`ui`/`ui_kit`/`ui_charts` components and calls `run_headless` with
`headless=true`, `fixed_time=true`, theme Light, scene scale, and the pinned test
font. Each post-warmup frame's wall-clock is sampled from the application's
`update` callback (called at the end of every frame); the first post-warmup frame's
`FrameStats` supplies `nodes`, `visited`, `relaid_out`, `layout_nodes`,
`commands`, `glyphs`, `paint_bytes`, and `frames`. Nothing is synthesized.

Scenes committed (7):

| Scene | What it runs | Nodes/commands/glyphs |
|---|---|---|
| `empty` | one styled root | 1 / 3 / 0 |
| `static-1k` | 1,000 real card nodes in a wrap (no text) | 1,002 / 4,006 / 0 |
| `list-100k` | 100k-row virtualised `table_view` with text, overscan 4, synthetic scroll | 403 / 895 / 1,137 |
| `components-1k` | 1,000 mixed kit buttons/toggles/rows with text | 2,668 / 1,662 / 2,626 |
| `chart-10k` | 10k-point line chart through `chart_view` + real `chart_paint` on the Canvas | 24 / 75 / 94 |
| `chat-10k` | 10k-message virtual message list with avatars/text, synthetic scroll | 93 / 178 / 959 |
| `media-grid` | 60-card album grid (cover/title/artist) | 242 / 756 / 1,529 |

Counters are **identical** across TCC and LLVM and across `debug_quick` and
`release_fast` for the same scene, which is what the counter gate relies on.

Scene schema: `lang/tests/ui_bench/scenes/schema.json` (strict; unknown fields
fail). Result schema: `lang/tests/ui_bench/results.schema.json` (strict).
Scene hashes are canonical SHA-256 over the manifest without `scene_hash`;
`validate-scene` rejects a stale hash.

---

## 2. Profiles and baselines

Committed per-profile baselines:

- `debug_quick-tcc-linux-x86_64.json`
- `debug_quick-llvm-linux-x86_64.json`
- `release_fast-tcc-linux-x86_64.json`
- `release_fast-llvm-linux-x86_64.json`
- `reference-linux-x86_64.json` (legacy P0.3b artifact alias of debug/TCC)

Gate rule per counter:

```
fail if candidate > max(baseline * 1.02, baseline + absolute_floor)
absolute floors: nodes/visited/relaid_out/layout_nodes 1, commands 2,
                 glyphs 4, paint_bytes 4096, frames 0
```

A changed `scene_hash`, a missing counter, or a missing baseline also fails
(`--compare` exits 2/1/3 respectively; 3 = no baseline). The runtime `frames`
field is recorded but excluded from the performance gate so a longer nightly
wall-clock run cannot fail the counter baseline. `--update-baseline`
requires `CHEMICAL_UI_UPDATE_BASELINE=1` (parent approval); the self-test proves
the refusal without approval.

**Gate result:** all 28 scene/profile results pass; the report has **196 counter
delta rows, 0 regressions**. Every counter measured exactly the baseline value
in this run (0.000% delta).

---

## 3. Measured frame times

All values are microseconds per full frame (view → reconcile → layout → display
→ canvas paint → CPU raster), one wall-clock sample per post-warmup frame.
`empty` has 1 sample, `components-1k` 10, `static-1k`/`media-grid` 20, and the
key `list-100k`/`chat-10k`/`chart-10k` scenes 200 samples in the release
profiles (the nightly-style pass). `p99.9` is reported only for ≥2000 samples,
so it is `null`; p99 from these sample counts is labelled with the sample count.

### `release_fast` LLVM (headline CPU profile)

| Scenario | Frames | p50 | p95 | p99 | Nodes | Commands | Stripped binary |
|---|---:|---:|---:|---:|---:|---:|---:|
| empty | 1 | 127 | 127 | 127 | 1 | 3 | 2,293,096 B |
| static-1k | 20 | 18,562 | 19,010 | 19,129 | 1,002 | 4,006 | 2,293,096 B |
| list-100k | 200 | 7,856 | 8,938 | 9,287 | 403 | 895 | 2,293,096 B |
| components-1k | 10 | 72,881 | 73,534 | 73,534 | 2,668 | 1,662 | 2,293,096 B |
| chart-10k | 200 | 2,258 | 2,898 | 3,033 | 24 | 75 | 2,293,096 B |
| chat-10k | 200 | 10,210 | 10,587 | 11,253 | 93 | 178 | 2,293,096 B |
| media-grid | 20 | 38,862 | 40,799 | 41,390 | 242 | 756 | 2,293,096 B |

### `release_fast` TCC

| Scenario | Frames | p50 | p95 | p99 | Stripped binary |
|---|---:|---:|---:|---:|---:|
| empty | 1 | 2,027 | 2,027 | 2,027 | 3,756,268 B |
| static-1k | 20 | 230,066 | 231,335 | 231,453 | 3,756,268 B |
| list-100k | 200 | 60,519 | 103,735 | 104,761 | 3,756,268 B |
| components-1k | 10 | 515,078 | 519,389 | 519,389 | 3,756,268 B |
| chart-10k | 200 | 21,574 | 22,453 | 22,789 | 3,756,268 B |
| chat-10k | 200 | 72,079 | 73,186 | 73,489 | 3,756,268 B |
| media-grid | 20 | 402,202 | 419,424 | 419,857 | 3,756,268 B |

### `debug_quick`

| Profile | static-1k p50 | list-100k p50 | chart-10k p50 | media-grid p50 | Binary (stripped) |
|---|---:|---:|---:|---:|---:|
| TCC | 235,319 | 56,550 | 18,807 | 433,317 | 10,415,568 B |
| LLVM | 105,290 | 23,120 | 5,700 | 153,170 | 3,362,128 B |

The full 28-row table, p95/p99/max and counter deltas are in
`report.generated.md` / `report.json` / `results/<profile>/<scene>.json`.

**Honesty notes:**

- These are **not** 2000-sample frame gates. The hard PR gate is deterministic
  counters. The release key scenes have a real 200-frame wall-clock pass; a
  ≥2000-frame pinned-runner run remains a later activity.
- Counters are captured on the **first post-warmup frame**, so a longer
  wall-clock sample pass does not move the counter baseline.
- `release_fast` TCC `list-100k` shows a real p50 60,519 µs with a p95/p99
  near 104 ms (outlier tail); it is reported, not smoothed.
- `components-1k` and `media-grid` are expensive in TCC release
  (≈0.52 ms and ≈0.40 ms per frame for the measured scene). No budget was
  lowered or invented to hide this.
- The TCC release binary is 3.76 MB, under the AGENTS hard 5 MB ceiling; the
  LLVM release binary is 2.29 MB. Debug binaries are larger and are not release
  claims.
- Pinned test font asset: 410,820 bytes (SHA-256 recorded per result). This is
  the deterministic benchmark font, not an embedded app font. WASM bytes are
  `null` (no WASM backend); the report prints `n/a`, never a guess.

---

## 4. Gate, schema and report self-test

`./scripts/ui-bench.sh --self-test` → **PASS (17 checks)**:

- all 7 committed scenes validate against `scenes/schema.json` and their
  canonical hashes match;
- a valid result passes `results.schema.json`; a non-integer counter fails;
- a clean result passes the counter gate;
- a 5%+ counter regression fails;
- a changed scene hash fails;
- `compare` exits 0 clean, 1 on regression, 3 without a baseline;
- `update-baseline` refuses without approval and writes when approved;
- report generation produces non-empty `report.md`, `report.html`,
  `report.json`.

Log: `logs/self-test.log`.

---

## 5. CI

`.github/workflows/ui.yml` now includes:

- the existing contracts/scaffold jobs;
- `UI bench scene/schema/gate self-test` in the contracts job;
- **`bench-counters`** (Linux CPU, TCC + LLVM): builds both compilers, runs
  `./scripts/ui-bench.sh --all --both --mode debug_quick --compare --report
  --json`, and uploads result JSON, report, build logs and run log. Hard gate;
  no `continue-on-error`, no silent skip.

New `.github/workflows/ui-bench-nightly.yml` (schedule + manual):

- Linux CPU only, TCC + LLVM, `debug_quick` and `release_fast`;
- hard counter gate in both modes;
- generates the wall-clock/report artifacts and uploads results, report,
  build/run/env logs;
- explicitly records that shared GitHub runners are **not** a pinned reference
  machine, so wall-clock samples are published but not cross-run gated. No
  flake is silently skipped.

No Windows/macOS/GPU/WASM CI run or claim is made.

---

## 6. Files

New/changed:

- `lang/tests/ui_bench/src/main.ch` — real scenes, timing + counters, JSON emitter
- `lang/tests/ui_bench/chemical.mod` — imports `core`, `ui`, `ui_kit`, `ui_charts`
- `lang/tests/ui_bench/scenes/{empty,static-1k,list-100k,components-1k,chart-10k,chat-10k,media-grid}.json`
- `lang/tests/ui_bench/results.schema.json`
- `lang/tests/ui_bench/baselines/` — 4 profiles + legacy alias
- `lang/tests/ui_bench/README.md`
- `scripts/ui-bench.sh` — build once per backend, scene flags, schema validate,
  finalize, compare, update gate, report, self-test, run log
- `scripts/ui_bench.py` — validator, finalizer, counter gate, baseline update,
  report generator, self-test
- `.github/workflows/ui.yml`, `.github/workflows/ui-bench-nightly.yml`
- `lang/docs/ui/BENCHMARKS.md`, `lang/docs/ui/STATUS.md`, `STATUS.json`
- `lang/docs/ui/packets/P6.4.json`
- evidence: `report.generated.md`, `report.html`, `report.json`, `results/**` (28 JSON),
  `logs/**`

---

## 7. Exact limits (why `review`, not `done`)

1. **GPU is not measured.** P3.11 (Vulkan backend) and P3.15 (GPU benchmarks)
   are not implemented; there is no GPU renderer, device/queue/swapchain path or
   GPU readback. No GPU number is emitted. P3.10 only proved a libvulkan probe
   and CPU fallback.
2. **WASM size is not measured.** There is no WASM backend/bundle in this packet
   (P3.7/P3.13). `wasm_bytes` is `null` and the report shows `n/a`.
3. **Wall-clock is not a shared-CI gate.** Nightly records and uploads real
   samples, but cross-run p99 gating needs a pinned reference runner; a shared
   GitHub runner is not comparable. The hard gate is deterministic counters.
4. **No ≥2000-frame p99.9.** Samples are 1 (empty), 10 (components), 20
   (static/media/debug key scenes) and 200 (release key scenes); `p99.9` is
   `null`. This is documented, not hidden.
5. **Windows/macOS** benchmarks are not run or claimed (P3.3/P3.4/P6.5).
6. Component/media scenes are deliberately expensive in TCC; the numbers above
   are the measured truth, not amended budgets.
