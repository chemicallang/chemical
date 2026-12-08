# UI benchmark harness (P6.4)

Scenes: `empty`, `static-1k`, `list-100k`, `components-1k`, `chart-10k`,
`chat-10k`, `media-grid` in `scenes/*.json`; scene schema in
`scenes/schema.json`; result schema in `results.schema.json`.

Every scene is built with the production library and driven through the real
headless pipeline:

```
view -> reconcile -> layout -> display -> app.paint (Canvas) -> CPU raster
```

`run_headless` is headless, fixed-time, theme Light, scale from the scene, and
uses the pinned test font
`lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf` for text scenes. The
runner records one wall-clock sample per post-warmup frame from the
application's own update callback and the real `FrameStats` counters captured on the
first post-warmup frame. No counter or timing value is synthesized.

`renderer` is `cpu`; GPU is not measured or claimed. `wasm_bytes` is `null`
because there is no WASM backend in this packet.

## Quick start

```bash
./scripts/ui-bench.sh --list
./scripts/ui-bench.sh --scenario static-1k --tcc
./scripts/ui-bench.sh --all --both --mode debug_quick --compare
./scripts/ui-bench.sh --all --both --mode release_fast --compare --report
./scripts/ui-bench.sh --report

# Nightly-style longer wall-clock sample pass (counters stay identical)
./scripts/ui-bench.sh --scenario list-100k --scenario chat-10k \
  --scenario chart-10k --both --mode release_fast --frames 200 --compare
```

## Profiles and baselines

One baseline per `(mode, backend, platform)` profile:

| Profile | Backend | Mode |
|---|---|---|
| `debug_quick-tcc-linux-x86_64` | TCCCompiler | debug_quick |
| `debug_quick-llvm-linux-x86_64` | Compiler (LLVM) | debug_quick |
| `release_fast-tcc-linux-x86_64` | TCCCompiler | release_fast |
| `release_fast-llvm-linux-x86_64` | Compiler (LLVM) | release_fast |

`baselines/reference-linux-x86_64.json` is a legacy P0.3b artifact alias.

`--compare` fails when a result's `scene_hash` changes, a baseline counter is
missing, or a counter exceeds `max(baseline * 1.02, baseline + absolute_floor)`.
The absolute floors are documented in each baseline's `tolerance` field and in
`scripts/ui_bench.py`; they prevent tiny integer counters (for example `nodes:
1`) from producing meaningless 2% failures. There is no budget lowering.

`--update-baseline` is a parent-approved data change and requires the env gate:

```bash
CHEMICAL_UI_UPDATE_BASELINE=1 ./scripts/ui-bench.sh --all --tcc \
  --mode debug_quick --update-baseline
```

## Result JSON

`scripts/ui_bench.py finalize` writes one schema-validated result per scene:

```json
{
  "schema": 1,
  "scenario": "list-100k",
  "profile": "release_fast-llvm-linux-x86_64",
  "backend": "llvm",
  "build": "release_fast",
  "renderer": "cpu",
  "scene_hash": "…",
  "frames": 20,
  "warmup_frames": 5,
  "run_total_us": 200000,
  "samples_us": [8102, 8321, 8584],
  "frame_us": {"samples": 20, "p50": 8102, "p95": 8584, "p99": 8913,
               "p999": null, "max": 8913, "mean": 8275.2},
  "counters": {"nodes": 412, "visited": 412, "relaid_out": 412,
               "layout_nodes": 412, "commands": 895, "glyphs": 1137,
               "paint_bytes": 8294400, "frames": 25},
  "scene": {"width": 1920, "height": 1080, "scale": 1.0, "node_count": 100000},
  "machine": {"os": "Linux …", "arch": "x86_64", "cpu": "…", "fingerprint": "…"},
  "commit": "…", "dirty": false, "generated_at": "2026-12-08T…Z",
  "binary_bytes": 2293088, "binary_stripped_bytes": 2200000,
  "font_bytes": 410820, "font_sha256": "…",
  "wasm_bytes": null, "wasm_note": "not measured: no WASM backend in P6.4",
  "runner": "ui_bench/1"
}
```

## Report

`--report` writes `build/report/report.md`, `report.html`, and `report.json`
with the scenario table (p50/p95/p99/max), counter deltas, binary size, pinned
font size, scene hashes, commit/profile/machine metadata. WASM is reported as
`n/a` with the reason above.

## CI

- `.github/workflows/ui.yml` `bench-counters` job: Linux CPU, TCC + LLVM,
  `debug_quick`, `--all --compare --report` on PRs/pushes. Hard gate.
- `.github/workflows/ui-bench-nightly.yml`: Linux CPU, both modes and both
  backends, hard counter gate, plus a 200-frame wall-clock sample pass for
  `list-100k`/`chat-10k`/`chart-10k` and report/artifact upload. Shared GitHub
  runners are not a pinned reference machine, so wall-clock samples are
  recorded and published, not cross-run gated.
- No Windows, macOS, GPU, or WASM CI claim is made here.

## Self-test

```bash
./scripts/ui-bench.sh --self-test
```

Covers scene schema/hash validation, result schema, clean pass, counter
regression failure, scene-hash mismatch failure, missing-baseline exit 3,
approval-gated baseline updates, and report generation.
