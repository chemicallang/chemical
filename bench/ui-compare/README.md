# P6.7 — same-scenario UI comparison harness

This directory compares Chemical's UI benchmark scenes with egui, iced, Qt,
GTK and Flutter **only when each toolkit is actually installed and can run on
the same host**. It is intentionally not a dependency of the library and is not
built by the normal test suite.

## Claims policy (binding)

1. **No comparison claim without same-scenario raw data.** A README, report or
   release note may cite a number only when the report links the exact scenario
   contract, the toolkit raw JSON, the Chemical result JSON, the host
   fingerprint and the commit.
2. **Absent toolkits are `unavailable`, not zero.** A missing toolchain is
   recorded with its failed probes and the exact minimum install commands. No
   timing, binary size, RSS or chart value is estimated, copied from another
   machine, or filled with `0`.
3. **No normalised score.** The report shows raw microseconds, bytes and
   kilobytes per scenario. There is no rank, index, "speed factor" or aggregate
   winner.
4. **No cross-machine comparison.** Chemical results carry their own machine
   fingerprint. A pair is only comparable when both sides ran on the recorded
   host; otherwise it is labelled and not used for a claim.
5. **No universal-win language.** If a toolkit wins a scenario, state it and
   link the raw record. If the comparison is blocked, the report says `blocked`.
6. **Scenario fairness.** A toolkit that cannot express a scenario (for example
   a retained-widget toolkit forced to build 10k chart widgets) is marked
   `not-expressible` instead of being pushed into a misleading path.

## Scenario contract

The four contracts in `scenarios/` mirror the committed Chemical bench scenes:

| Contract | Chemical scene | Shape |
|---|---|---|
| `static-1k` | `static-1k` | 1000 48×24 cards, 1920×1080, no scroll, no text |
| `list-100k` | `list-100k` | 100000 logical 28 px rows, visible-only + 4 overscan, 1200 px/s scroll, 13 px text |
| `chart-10k` | `chart-10k` | 10000 line points over 0..9999 / 0..160, canvas path |
| `chat-10k` | `chat-10k` | 10000 logical 76 px chat rows, visible-only + 4 overscan, 900 px/s scroll, 14 px text |

Each contract embeds the complete `lang/tests/ui_bench/scenes/*.json` object and
its SHA-256 scene hash, plus a contract hash over the comparison fields. The
harness validates that the embedded scene still matches the source scene. The
contract uses the same viewport, node count, row height, font size, seed,
warmup and frame count. It does not copy Chemical timings.

`chart-10k` is `conditional`: only a native canvas/plot path is fair. The
adapters use `egui` shapes, an iced canvas, a Qt `QPainterPath`, GTK/cairo, and
a Flutter `dart:ui` path. A widget-only path would be `not-expressible`.

## Toolkit detection

`./scripts/ui-compare.sh --detect` records every required probe:

- **egui:** `cargo`, `rustc`, `pkg-config x11`, `xkbcommon`, `gl`/`egl`,
  display or `xvfb-run`, optional crate cache.
- **iced:** the same plus a Vulkan loader (`libvulkan.so`) for wgpu.
- **Qt:** `qmake`/`qmake6` or `Qt5Widgets`/`Qt6Widgets` pkg-config, CMake, g++.
- **GTK:** `pkg-config gtk+-3.0` + a C compiler for the compiled adapter,
  or the GTK3 runtime + PyGObject for the retained-widget fallback; display or
  `xvfb-run` in either case.
- **Flutter:** `flutter` and `dart`; the adapter is a headless `flutter test`
  target, so it does not need GTK/X11.

Detection writes `build/detection.json` with `available`/`unavailable`, reasons,
versions and minimum install commands. The report is generated from that file,
not from assumptions.

### Minimum installs (Ubuntu 24.04)

```bash
# GTK
sudo apt-get install -y build-essential pkg-config libgtk-3-dev xvfb

# Qt (Qt 6)
sudo apt-get install -y qt6-base-dev qt6-base-dev-tools qt6-qpa-plugins cmake g++

# egui
sudo apt-get install -y build-essential pkg-config libx11-dev libxcursor-dev \
  libxrandr-dev libxi-dev libxkbcommon-dev libwayland-dev libgl1-mesa-dev \
  libegl1-mesa-dev libgl1-mesa-dri xvfb

# iced (adds wgpu/Vulkan)
sudo apt-get install -y libvulkan-dev mesa-vulkan-drivers

# Flutter
# install the Flutter stable SDK and put flutter/dart on PATH
```

## Running

```bash
# Probe only; a blocked host is a correct detection result (exit 0).
./scripts/ui-compare.sh --detect

# Full gate: detect, run every available toolkit/scenario, render the report.
# Exit 3 when no same-scenario comparison pair exists (never a silent pass).
./scripts/ui-compare.sh --check

# Run and report one toolkit/scenario.
./scripts/ui-compare.sh --run --toolkit gtk --scenario static-1k
./scripts/ui-compare.sh --report

# Validate the committed contracts, detection and raw records.
./scripts/ui-compare.sh --validate
./scripts/ui-compare.sh --self-test
```

Artifacts:

```text
bench/ui-compare/build/
  detection.json                 # probe evidence
  raw/<toolkit>/<scenario>.json  # one raw record per real run
  run-summary.json
  report/report.md
  report/report.html
  report/report.json
  report/chart-data.json         # only when a real pair exists
```

`build/` is ignored by git. When a packet closes, copy the detection record,
report and logs into `lang/docs/ui/evidence/<packet>/`.

## Measurement scopes (honest differences)

| Toolkit | What the `frame_us` sample includes |
|---|---|
| Chemical | full headless `view → reconcile → layout → display → paint → CPU raster` frame |
| egui | wall-clock interval between eframe `App::update` calls, vsync disabled |
| iced | CPU-side `Canvas::draw` geometry build; GPU submit/present excluded |
| Qt | offscreen `QImage`/`QPainter` paint and raster; compositor excluded |
| GTK (compiled) | `GtkDrawingArea` draw through GTK/cairo/Pango into an image surface; compositor excluded |
| GTK (runtime fallback) | GTK3 retained widget tree in an `OffscreenWindow` snapshotted by `Gdk.pixbuf_get_from_window`; includes layout/draw/readback and Python host overhead |
| Flutter | headless `Picture.toImage` + `rawRgba` readback; process startup/compositor excluded |

These are not interchangeable. The report prints the scope next to every row
and never combines them into a score.

## Raw data schema

Each `raw/<toolkit>/<scenario>.json` follows `raw.schema.json`:

- `status`: `ok`, `unavailable`, `not-expressible` or `error`.
- `ok` records have `frame_us` (`samples`, `p50`, `p95`, `p99`, `max`, `mean`),
  `samples_us`, `startup_ms`, `rss_kb` and optional `binary_bytes`.
- non-`ok` records **must not** carry `frame_us`; they carry `reasons`.
- every record carries the scenario contract hash, the Chemical scene hash,
  host fingerprint, measurement scope, command and timestamp.

The Chemical side is read from the P6.4 result directory
(`lang/tests/ui_bench/build/results` by default); it contributes `frame_us`,
`binary_bytes`, profile, commit and machine fingerprint. P6.4 does not measure
startup/RSS for the headless scenes, so those stay `null` and are printed as
`not measured`.

## CI

`.github/workflows/ui-compare.yml` is a separate, opt-in matrix. It installs the
toolchain for each matrix entry, runs `scripts/ui-compare.sh --check`, and
uploads the detection record + raw JSON + report. A run with no dataset exits 3
and fails the job; the workflow does not use `continue-on-error` or a silent
skip. The report job only consumes real uploaded records.

## Current host status (2026-12-11)

On the P6.7 development host (Linux x86_64), GTK3 runtime 3.24.52 and PyGObject
3.56 are installed, but the GTK development headers are not. The harness uses
the PyGObject retained-widget fallback and produced real same-scenario records
for `static-1k`, `list-100k` and `chat-10k`; `chart-10k` is `not-expressible`
for that widget path. egui/iced lack the X11/xkbcommon/GL development packages,
Qt lacks qmake/the Qt dev module, and Flutter/Dart are absent, so those four are
`unavailable`.

This is a `review` dataset, not a completed comparison: only one competitor
implementation ran, the GTK sample is a Python runtime snapshot rather than the
compiled C adapter, and the chart scenario is missing. The report links the
same-host raw records and states the caveats. See
`lang/docs/ui/evidence/P6.7/REPORT.md`.
