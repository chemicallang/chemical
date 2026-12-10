# P6.7 same-scenario UI comparison report

**State:** `comparison`  
**Generated:** 2026-12-10T21:56:03Z  
**Commit:** `3136bf568e8152220952bfb16ce435b3fe3db3b4` (dirty)  
**Host:** AMD Ryzen 5 7430U with Radeon Graphics · Linux 7.0.0-44-generic · `1fc9ed4bdd651955`

## 1. Toolkit detection

| Toolkit | Status | Version | Failed probes |
|---|---|---|---|
| egui | unavailable | cargo 1.96.0 (30a34c682 2026-05-25); rustc 1.96.0 (ac68faa20 2026-05-25) | pkg-config x11: missing<br>pkg-config xkbcommon: missing<br>pkg-config gl/egl: missing (eframe needs an OpenGL/EGL surface) |
| iced | unavailable | cargo 1.96.0 (30a34c682 2026-05-25); rustc 1.96.0 (ac68faa20 2026-05-25) | pkg-config x11: missing<br>pkg-config xkbcommon: missing |
| qt | unavailable | unavailable | no qmake/qmake6 and no Qt5Gui/Qt6Gui/Qt5Widgets/Qt6Widgets pkg-config module |
| gtk | available | GTK 3.24.52 (PyGObject) | — |
| flutter | unavailable | unavailable | flutter: missing<br>dart: missing |

**egui minimum install:**

    sudo apt-get update
    sudo apt-get install -y build-essential pkg-config libx11-dev libxcursor-dev libxrandr-dev libxi-dev libxkbcommon-dev libwayland-dev libgl1-mesa-dev libegl1-mesa-dev xvfb
    cargo build --release --manifest-path bench/ui-compare/adapters/egui/Cargo.toml

**iced minimum install:**

    sudo apt-get update
    sudo apt-get install -y build-essential pkg-config libx11-dev libxcursor-dev libxrandr-dev libxi-dev libxkbcommon-dev libwayland-dev libgl1-mesa-dev libegl1-mesa-dev libvulkan-dev mesa-vulkan-drivers xvfb
    cargo build --release --manifest-path bench/ui-compare/adapters/iced/Cargo.toml

**qt minimum install:**

    sudo apt-get update
    sudo apt-get install -y qt6-base-dev qt6-base-dev-tools qt6-qpa-plugins cmake g++
    cmake -S bench/ui-compare/adapters/qt -B bench/ui-compare/build/qt -DCMAKE_BUILD_TYPE=Release
    cmake --build bench/ui-compare/build/qt --parallel

**flutter minimum install:**

    install the Flutter SDK (stable) and put `flutter`/`dart` on PATH
    flutter config --enable-linux-desktop  # only needed if you also run the windowed Flutter path
    cd bench/ui-compare/adapters/flutter && flutter test test/ui_compare_test.dart

## 2. Scenario contract

| Scenario | Nodes | Layout | Text | Scroll px/s | Contract hash | Comparable |
|---|---:|---|---:|---:|---|---|
| chart-10k | 10000 | canvas | 13 px | 0.0 | `736985ea6cf7` | conditional |
| chat-10k | 10000 | virtualized | 14 px | -900.0 | `a208a524010b` | true |
| list-100k | 100000 | virtualized | 13 px | -1200.0 | `69999a64629c` | true |
| static-1k | 1000 | wrap | none | 0.0 | `9517bbbf8daf` | true |

Each contract embeds the exact `lang/tests/ui_bench/scenes/*.json` scene and its hash. Adapters receive the same viewport, node count, row height, font size, seed, warmup and frame count.

## 3. Comparison matrix

| Toolkit | static-1k | list-100k | chart-10k | chat-10k |
|---|---|---|---|---|
| egui | unavailable | unavailable | unavailable | unavailable |
| iced | unavailable | unavailable | unavailable | unavailable |
| qt | unavailable | unavailable | unavailable | unavailable |
| gtk | compared | compared | not-expressible | compared |
| flutter | unavailable | unavailable | unavailable | unavailable |

`compared` means both sides have a real same-scenario `ok` record. `unavailable`, `not-expressible`, `error`, `no-run` and `chemical-missing` are explicit non-results.

## 4. Raw comparison

| Scenario | Toolkit | Chemical p50 µs | Chemical p99 µs | Toolkit p50 µs | Toolkit p99 µs | Toolkit scope | Toolkit binary B | Toolkit startup ms | Toolkit RSS kB |
|---|---|---:|---:|---:|---:|---|---:|---:|---:|
| static-1k | gtk | 6115 | 8418 | 33255.99801610224 | 35361.58299539238 | GTK3 OffscreenWindow retained widget tree snapshotted by Gdk.pixbuf_get_from_window via PyGObject (no GTK dev headers; includes GTK layout/draw, readback and Python host overhead) | not measured | 255.727 | 90392 |
| list-100k | gtk | 3207 | 4605 | 3834.863018710166 | 4290.054988814518 | GTK3 OffscreenWindow retained widget tree snapshotted by Gdk.pixbuf_get_from_window via PyGObject (no GTK dev headers; includes GTK layout/draw, readback and Python host overhead) | not measured | 15176.470 | 116488 |
| chat-10k | gtk | 1515 | 1842 | 3736.8010089267045 | 4340.818006312475 | GTK3 OffscreenWindow retained widget tree snapshotted by Gdk.pixbuf_get_from_window via PyGObject (no GTK dev headers; includes GTK layout/draw, readback and Python host overhead) | not measured | 1426.859 | 83236 |

Chemical startup and RSS are `null` in the P6.4 scene JSON; they are printed as `not measured`, not as zero or an estimate.

### Chemical provenance

| Scenario | Profile | Commit | Generated | Machine fingerprint | Source |
|---|---|---|---|---|---|
| static-1k | release_fast-llvm-linux-x86_64 | `bf0c5e6993bc0423ec36142fedad8489a5c0b76f` | 2026-12-10T18:34:20Z | `1fc9ed4bdd651955` | `lang/tests/ui_bench/build/results/release_fast-llvm-linux-x86_64/static-1k.json` |
| list-100k | release_fast-llvm-linux-x86_64 | `bf0c5e6993bc0423ec36142fedad8489a5c0b76f` | 2026-12-10T18:34:19Z | `1fc9ed4bdd651955` | `lang/tests/ui_bench/build/results/release_fast-llvm-linux-x86_64/list-100k.json` |
| chart-10k | release_fast-llvm-linux-x86_64 | `bf0c5e6993bc0423ec36142fedad8489a5c0b76f` | 2026-12-10T18:34:17Z | `1fc9ed4bdd651955` | `lang/tests/ui_bench/build/results/release_fast-llvm-linux-x86_64/chart-10k.json` |
| chat-10k | release_fast-llvm-linux-x86_64 | `bf0c5e6993bc0423ec36142fedad8489a5c0b76f` | 2026-12-10T18:34:18Z | `1fc9ed4bdd651955` | `lang/tests/ui_bench/build/results/release_fast-llvm-linux-x86_64/chat-10k.json` |

The Chemical records above were read from the P6.4 result JSON; this report run did not rebuild or re-time Chemical. The host fingerprint matches the GTK probe on this run; any future comparison must keep that invariant.

### What this shows, and what it does not

- Raw same-host pairs: static-1k/gtk, list-100k/gtk, chat-10k/gtk
- Chemical side profile(s): release_fast-llvm-linux-x86_64; read from the P6.4 result JSON (not regenerated by this report run).
- GTK uses the PyGObject retained-widget runtime fallback: GTK layout/draw plus Gdk.pixbuf_get_from_window readback, with Python host overhead. It is not the compiled GTK C adapter and not a windowed app.
- Chemical p50 is lower on: static-1k, list-100k, chat-10k
- No universal claim: the scopes differ (full Chemical frame vs toolkit-native probe), only one competitor produced data, and chart-10k is not-expressible for the GTK runtime probe.

## 5. Charts

### static-1k

<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 720 240" role="img" aria-label="static-1k frame times"><text x="70" y="18" font-family="system-ui,sans-serif" font-size="14">static-1k frame time (raw µs, lower is better)</text><line x1="70" y1="190" x2="700" y2="190" stroke="#888"/><line x1="70" y1="30" x2="70" y2="190" stroke="#888"/><rect x="122.5" y="162.3" width="103.0" height="27.7" fill="#2563eb"><title>Chemical p50: 6115 µs</title></rect><rect x="227.5" y="151.9" width="103.0" height="38.1" fill="#dc2626"><title>Chemical p99: 8418 µs</title></rect><text x="227.5" y="208" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">Chemical</text><text x="227.5" y="222" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 6115 · p99 8418</text><rect x="437.5" y="39.5" width="103.0" height="150.5" fill="#2563eb"><title>gtk p50: 33255.99801610224 µs</title></rect><rect x="542.5" y="30.0" width="103.0" height="160.0" fill="#dc2626"><title>gtk p99: 35361.58299539238 µs</title></rect><text x="542.5" y="208" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">gtk</text><text x="542.5" y="222" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 33255.99801610224 · p99 35361.58299539238</text><text x="8" y="40" font-family="system-ui,sans-serif" font-size="10">35362</text><text x="8" y="190" font-family="system-ui,sans-serif" font-size="10">0</text></svg>

### list-100k

<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 720 240" role="img" aria-label="list-100k frame times"><text x="70" y="18" font-family="system-ui,sans-serif" font-size="14">list-100k frame time (raw µs, lower is better)</text><line x1="70" y1="190" x2="700" y2="190" stroke="#888"/><line x1="70" y1="30" x2="70" y2="190" stroke="#888"/><rect x="122.5" y="78.6" width="103.0" height="111.4" fill="#2563eb"><title>Chemical p50: 3207 µs</title></rect><rect x="227.5" y="30.0" width="103.0" height="160.0" fill="#dc2626"><title>Chemical p99: 4605 µs</title></rect><text x="227.5" y="208" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">Chemical</text><text x="227.5" y="222" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 3207 · p99 4605</text><rect x="437.5" y="56.8" width="103.0" height="133.2" fill="#2563eb"><title>gtk p50: 3834.863018710166 µs</title></rect><rect x="542.5" y="40.9" width="103.0" height="149.1" fill="#dc2626"><title>gtk p99: 4290.054988814518 µs</title></rect><text x="542.5" y="208" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">gtk</text><text x="542.5" y="222" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 3834.863018710166 · p99 4290.054988814518</text><text x="8" y="40" font-family="system-ui,sans-serif" font-size="10">4605</text><text x="8" y="190" font-family="system-ui,sans-serif" font-size="10">0</text></svg>

### chat-10k

<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 720 240" role="img" aria-label="chat-10k frame times"><text x="70" y="18" font-family="system-ui,sans-serif" font-size="14">chat-10k frame time (raw µs, lower is better)</text><line x1="70" y1="190" x2="700" y2="190" stroke="#888"/><line x1="70" y1="30" x2="70" y2="190" stroke="#888"/><rect x="122.5" y="134.2" width="103.0" height="55.8" fill="#2563eb"><title>Chemical p50: 1515 µs</title></rect><rect x="227.5" y="122.1" width="103.0" height="67.9" fill="#dc2626"><title>Chemical p99: 1842 µs</title></rect><text x="227.5" y="208" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">Chemical</text><text x="227.5" y="222" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 1515 · p99 1842</text><rect x="437.5" y="52.3" width="103.0" height="137.7" fill="#2563eb"><title>gtk p50: 3736.8010089267045 µs</title></rect><rect x="542.5" y="30.0" width="103.0" height="160.0" fill="#dc2626"><title>gtk p99: 4340.818006312475 µs</title></rect><text x="542.5" y="208" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">gtk</text><text x="542.5" y="222" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 3736.8010089267045 · p99 4340.818006312475</text><text x="8" y="40" font-family="system-ui,sans-serif" font-size="10">4341</text><text x="8" y="190" font-family="system-ui,sans-serif" font-size="10">0</text></svg>


## 6. Methodology

- **frame protocol:** 5 warmup frames, then the contract's 20 measured frames; per-frame samples are raw microseconds, p50/p95/p99 use nearest-rank
- **chemical side:** lang/tests/ui_bench result JSON, full view -> reconcile -> layout -> display -> paint -> CPU raster frame
- **comparison rule:** a pair is emitted only when both sides are same-scenario status=ok records; values are raw microseconds, never normalised
- **hardware rule:** never compare across machines; the report records the host fingerprint and each Chemical result's own machine fingerprint
- **absent toolkit rule:** absent/unbuildable toolkits are recorded as unavailable with failed probes and install commands; no timing or binary number is invented

### Measurement scopes

- **egui:** wall-clock interval between eframe App::update calls (vsync disabled; excludes a pinned compositor)
- **iced:** CPU-side iced Canvas::draw geometry build (excludes GPU submit/present and app update/view)
- **qt:** offscreen QImage raster (QPainter on QT_QPA_PLATFORM=offscreen; includes painting/raster, excludes compositor present)
- **gtk:** GTK3 offscreen GtkDrawingArea drawn via gtk_widget_draw into a cairo image surface (real GTK/cairo/Pango raster; excludes compositor present)
- **flutter:** headless Skia raster in flutter test (Canvas/Picture.toImage/toByteData; includes raster, excludes process startup and compositor present)
- **GTK runtime fallback:** GTK3 OffscreenWindow retained widget tree snapshotted by Gdk.pixbuf_get_from_window via PyGObject (no GTK dev headers; includes GTK layout/draw, readback and Python host overhead)

## 7. Blockers

- None for the emitted pairs. This does not imply a universal win; read the caveats and raw records.

## 8. Claims policy

- No README or release claim may cite this report unless it links a same-scenario pair with raw JSON on the same host.
- A toolkit that cannot express a scenario is marked not-expressible, not forced into a misleading widget path.
- Unavailable is not zero: every missing toolkit is printed as unavailable with the exact failed probe.
- No combined score, rank, or normalised index is computed.
- If a toolkit wins a scenario, the report states it and links the raw record.

## 9. Reproduce

```bash
./scripts/ui-compare.sh --detect
./scripts/ui-compare.sh --check
./scripts/ui-compare.sh --report
```

Raw records live under `bench/ui-compare/build/raw/` (ignored by git) and are copied into the packet evidence directory when the packet is closed.
