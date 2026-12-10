# P6.7 — same-scenario UI comparison harness: report

**State:** `review` (not done)  
**Date:** 2026-12-11  
**Branch:** `main` · **Commit:** `39cdea63c` · tag `ui-P6.7`  
**Host:** AMD Ryzen 5 7430U with Radeon Graphics · Linux 7.0.0-44-generic x86_64 ·
fingerprint `1fc9ed4bdd651955`  
**Display:** `DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0` (GNOME/Wayland); `xvfb-run`
is missing on this host.

P6.7 now has **one real same-scenario dataset**: GTK3 through the PyGObject
retained-widget runtime fallback. It produced `ok` raw records for `static-1k`,
`list-100k` and `chat-10k`, paired against the P6.4 `release_fast-llvm` Chemical
results on the same machine fingerprint. `chart-10k` is
**not-expressible** for that retained-widget probe. egui, iced, Qt and Flutter
are still `unavailable`.

This is `review`, not `done`:

- only one competitor implementation ran;
- the GTK sample is a Python/PyGObject `OffscreenWindow` snapshot, not the
  compiled C GTK adapter and not a windowed app;
- `chart-10k` has no fair GTK runtime widget expression;
- the Chemical side is read from existing P6.4 JSON, not rebuilt in this run.

No timing, binary-size, RSS or chart value has been invented. Missing toolkits
are printed as `unavailable`.

---

## 1. What was added

| Path | Purpose |
|---|---|
| `bench/ui-compare/scenarios/*.json` | Same-scenario contracts for `static-1k`, `list-100k`, `chart-10k`, `chat-10k`; each embeds the exact P6.4 scene and hash. |
| `bench/ui-compare/scenarios/schema.json` | Contract schema; hashes are validated against the committed scene. |
| `bench/ui-compare/raw.schema.json` | Per-toolkit raw schema; non-`ok` records must not carry `frame_us`/`samples_us`. |
| `bench/ui-compare/detection.schema.json` | Detection record schema. |
| `bench/ui-compare/adapters/egui/` | Real eframe/glow app; vsync disabled; interval between `App::update` calls. |
| `bench/ui-compare/adapters/iced/` | Real iced 0.12 canvas app; CPU-side `Canvas::draw` sample. |
| `bench/ui-compare/adapters/qt/` | Qt `QImage`/`QPainter` offscreen raster (`QT_QPA_PLATFORM=offscreen`). |
| `bench/ui-compare/adapters/gtk/main.c` | Compiled GTK3/cairo adapter, used when dev headers exist. |
| `bench/ui-compare/adapters/gtk/runtime_probe.py` | GTK3 + PyGObject retained-widget snapshot fallback (used here). |
| `bench/ui-compare/adapters/flutter/` | Headless `flutter test` `dart:ui` `Picture.toImage` + readback. |
| `bench/ui-compare/tools/ui_compare.py` | Detection, run, report, validate, merge-detection, self-test. |
| `bench/ui-compare/README.md` | Binding claims policy, scenario semantics, measurement scopes, installs. |
| `scripts/ui-compare.sh` | Local entry point; exit 3 when blocked, 0 only with a real same-scenario pair. |
| `.github/workflows/ui-compare.yml` | Matrix for egui/iced/Qt/GTK/Flutter, Chemical reference job, merged report gate. |

## 2. Real detection on this host

Full evidence: `logs/detection.json`, `logs/toolchain-probe.log`,
`logs/detect.log`.

| Toolkit | Status | Detail |
|---|---|---|
| egui | **unavailable** | `pkg-config x11: missing`; `pkg-config xkbcommon: missing`; `pkg-config gl/egl: missing` |
| iced | **unavailable** | `pkg-config x11: missing`; `pkg-config xkbcommon: missing` (Vulkan runtime loader is present) |
| Qt | **unavailable** | no `qmake`/`qmake6` and no `Qt5Gui`/`Qt6Gui`/`Qt5Widgets`/`Qt6Widgets` pkg-config module |
| GTK | **available** | GTK 3.24.52 + PyGObject 3.56 runtime; **`pkg-config gtk+-3.0` is missing** |
| Flutter | **unavailable** | `flutter: missing`; `dart: missing` |

Runtime libraries for GTK3/GTK4 and Qt5/Qt6 GUI exist, but their development
packages do not. GTK was still usable through PyGObject; its fallback is
labelled explicitly in every raw record and in the report. The missing
`python3-gi-cairo` converter is why the fallback uses a widget-tree
`Gdk.pixbuf_get_from_window` snapshot rather than a Python cairo draw signal.

## 3. Scenario contract

Each contract embeds the complete committed P6.4 scene and that scene's
SHA-256; `ui-compare --validate` fails if the embedded scene or contract hash
drifts. The contract uses the same viewport, node count, row height, font size,
seed, warmup and frame count.

| Scenario | Nodes | Layout | Text | Scroll | Contract hash (12) |
|---|---:|---|---:|---:|---|
| `static-1k` | 1000 | wrap | none | 0 | `9517bbbf8daf` |
| `list-100k` | 100000 | virtualized | 13 px | -1200 px/s | `69999a64629c` |
| `chart-10k` | 10000 | canvas | 13 px | 0 | `736985ea6cf7` |
| `chat-10k` | 10000 | virtualized | 14 px | -900 px/s | `a208a524010b` |

## 4. Real comparison dataset

Source: `logs/report.json`; raw records in `logs/raw/gtk/`. Chemical profile
`release_fast-llvm-linux-x86_64`, same host fingerprint
`1fc9ed4bdd651955`, commit `bf0c5e6993bc0423ec36142fedad8489a5c0b76f`,
generated 2026-12-10T18:34:18–20Z. The Chemical results were read from the P6.4
result JSON; this run did not rebuild or re-time Chemical.

| Scenario | Chemical p50 µs | Chemical p99 µs | GTK p50 µs | GTK p99 µs | GTK startup ms | GTK RSS kB |
|---|---:|---:|---:|---:|---:|---:|
| `static-1k` | 6115 | 8418 | 33255.998 | 35361.583 | 255.727 | 90392 |
| `list-100k` | 3207 | 4605 | 3834.863 | 4290.055 | 15176.470 | 116488 |
| `chat-10k` | 1515 | 1842 | 3736.801 | 4340.818 | 1426.859 | 83236 |

`chart-10k`: **not-expressible** for the GTK runtime retained-widget probe
(install `libgtk-3-dev` to use the cairo C adapter, which does support the
chart path).

On these raw p50 values, Chemical is lower on all three scenarios. That is a
same-host, same-scenario observation, not a universal claim:

- Chemical is a full headless `view → reconcile → layout → display → paint →
  CPU raster` frame; GTK is a GTK3 retained-widget build/update plus
  `Gdk.pixbuf_get_from_window` readback with Python/PyGObject overhead.
- GTK `startup_ms` includes building the 1000-widget tree or the 100k/10k
  `Gtk.ListStore`; it is not a compiled app's cold-start number.
- GTK has no binary-size number here because the probe is a Python script, not
  a single compiled binary. Chemical startup/RSS are not measured by P6.4, so
  they are printed `not measured`, not zero.

The generated report (`logs/report.md`, `.html`, `.json`) includes the raw table,
three real SVG charts, the Chemical provenance table, caveats, and the claims
policy. `logs/report.html` renders the charts.

## 5. Commands run and results

| Command | Result | Log |
|---|---|---|
| `./scripts/ui-compare.sh --detect` | detection complete; `state=available`, `available=["gtk"]`; exit 0 | `logs/detect.log` |
| `./scripts/ui-compare.sh --check` | GTK raw records + report `state=comparison`; **exit 0** | `logs/check.log` |
| `./scripts/ui-compare.sh --self-test` | PASS (13 checks; blocked and comparison paths) | `logs/self-test.log` |
| `./scripts/ui-compare.sh --validate` | PASS (4 contracts, detection, raw records) | `logs/validate.log` |
| `./scripts/ui-lint.sh` | PASS (0 findings) | `logs/ui-lint.log` |
| `./scripts/ui-api-index.sh --check` | PASS (index matches baseline) | `logs/ui-api-index.log` |
| `./scripts/ui-catalog.sh --check` | PASS | `logs/ui-catalog.log` |
| `./scripts/ui-docs-check.sh` | PASS (links/anchors/commands) | `logs/ui-docs-check.log` |
| `./scripts/ui-verify.sh --packet P6.7` | PASS (manifest + evidence) | `logs/ui-verify.log` |
| `./scripts/ui-verify.sh --self-test` | PASS (137 STATUS entries; all manifests valid) | `logs/ui-verify-self-test.log` |
| `./scripts/ui-ci-check.sh --check` | PASS (including the `ui-compare.yml` matrix shape) | `logs/ui-ci-check.log` |

`--check` exit 0 is earned by a real pair. The blocked path remains tested and
exits 3 (see `--self-test`); it is not a silent pass.

## 6. Exact blockers / minimum installs

Ubuntu 24.04 / `ubuntu-24.04`:

```bash
# GTK compiled adapter (also unlocks the chart path)
sudo apt-get install -y build-essential pkg-config libgtk-3-dev xvfb

# egui (eframe/glow)
sudo apt-get install -y build-essential pkg-config libx11-dev libxcursor-dev \
  libxrandr-dev libxi-dev libxkbcommon-dev libwayland-dev libgl1-mesa-dev \
  libegl1-mesa-dev libgl1-mesa-dri xvfb

# iced (adds wgpu/Vulkan)
sudo apt-get install -y libvulkan-dev mesa-vulkan-drivers

# Qt 6 (QGuiApplication + QImage/QPainter)
sudo apt-get install -y qt6-base-dev qt6-base-dev-tools qt6-qpa-plugins cmake g++

# Flutter SDK (the adapter is a headless flutter test; no GTK window needed)
# install Flutter stable and put flutter/dart on PATH
```

Then run `./scripts/ui-compare.sh --check`. The packet stays `review` until
more toolkits run, the GTK compiled adapter is exercised (so `chart-10k` is
covered), and a fresh same-run Chemical reference is produced if a claim needs
it.

## 7. CI matrix

`.github/workflows/ui-compare.yml` has:

- `compare` matrix: `egui`, `iced`, `qt`, `gtk`, `flutter`; each job installs
  that toolkit's real dependencies, runs `scripts/ui-compare.sh --detect
  --strict` and `--run --toolkit <name>`, and uploads raw records.
- `chemical`: builds TCCCompiler and runs the P6.4 `release_fast` scene set,
  uploading the Chemical reference results.
- `report`: downloads the per-toolkit raw records + Chemical results, merges the
  detection records, runs `scripts/ui-compare.sh --report --strict`, and fails
  when no same-scenario pair exists. Report/raw/detection artifacts are retained
  for 30 days.

The workflow does not use `continue-on-error`, a silent `if: false`, or
`|| true`. `scripts/ui-ci-check.sh` now validates the `ui-compare.yml` matrix
shape and action/retention policy as part of its local check.

## 8. Honest limitations

- Measurement scopes differ by toolkit (documented in the report and README).
- The GTK record is the PyGObject retained-widget fallback, not the compiled C
  adapter; `chart-10k` is not-expressible there.
- GTK row height is approximated with `CellRendererText` ypad instead of the
  contract's exact 28/76 px; GTK startup includes widget/model construction.
- Chemical startup/RSS are not measured by the P6.4 scene runner.
- Adapter fonts are host fonts (except Flutter's test font), not the Chemical
  pinned test font.
- No GPU path is claimed. Qt/GTK/Flutter samples are CPU/offscreen; egui/iced
  are windowed backends when available.
- Only one competitor ran, so this is not a cross-toolkit ranking.

## 9. Files

```
bench/ui-compare/
  README.md
  detection.schema.json
  raw.schema.json
  scenarios/{schema.json,static-1k.json,list-100k.json,chart-10k.json,chat-10k.json}
  adapters/{egui,iced,qt,gtk,flutter}/
  tools/ui_compare.py
scripts/ui-compare.sh
.github/workflows/ui-compare.yml
lang/docs/ui/evidence/P6.7/
  REPORT.md
  logs/detect.log
  logs/detection.json
  logs/toolchain-probe.log
  logs/check.log
  logs/self-test.log
  logs/validate.log
  logs/run-summary.json
  logs/report.md
  logs/report.html
  logs/report.json
  logs/raw/gtk/{static-1k,list-100k,chart-10k,chat-10k}.json
  logs/ui-lint.log
  logs/ui-api-index.log
  logs/ui-catalog.log
  logs/ui-docs-check.log
  logs/ui-verify.log
  logs/ui-verify-self-test.log
  logs/ui-ci-check.log
```

No commit, tag, merge or push was made. No unrelated working-tree change was
touched. No budget was lowered.
