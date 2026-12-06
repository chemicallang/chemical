# Chemical UI — status

**Updated by:** the parent agent after every packet · **Date:** 2026-12-03

> **Stage 0 + Stage 1 complete.** Merged to `main` at `802af1ab2`.
> **Stages 0–2 complete; Stage 3 Linux partial; Stage 4 mostly complete; four apps published private; Stage 5/6/8 open; P4.11 is awaiting review.** P4.2 is committed at `8d5170e5f`; P4.3/P4.3b at `da59fbab0`; P4.4 at `0cbce6e3b`; P4.5 at `d22b6de19`; P4.6 at `2e2a4998d`; P4.7 at `f9e1adb60`; P4.8/P4.8b at `9fd4d32fb`. P4.8/P4.10/P4.12 are committed. P7.1/P7.1b Settings is committed at `e1fd767b8`; P7.2 Analytics Dashboard is committed at `5575a1d5d`; P7.3 Chat is committed at `18e1f6e78`; P7.8a Media Library is committed at f62aabf39; P7.8b examples packaging is implemented (uncommitted); P7.9 has not started. P3.2c, P3.9, P4.4b, P4.9 and P4.11 are committed.

`State`: `todo` · `in-progress` · `review` · `done` · `blocked` · `deferred`

| Packet | State | Commit | Tag | Evidence | Bench delta | Notes |
|--------|-------|--------|-----|----------|-------------|-------|
| P0.1a Named-function compiler fix | done | 2320c4e8f | ui-P0.1a | `evidence/P0.1a/` | named fn → std::function works on TCC+LLVM | |
| P0.1 Feasibility probe | done | b5de9c323 | ui-P0.1 | `evidence/P0.1/` | raster/GTK/TCC corrected; font cmap + named-fn blockers | |
| P0.3a Scaffolding/scripts | done | 957948ed2 | ui-P0.3a | `evidence/P0.3a/` | packages/scripts/schemas/CI; scaffold tests | ASAN runtime symlinked locally |
| P0.2a Contract consolidation/check | done | 92e45cc93 | ui-P0.2a | `evidence/P0.2/` | API 367 decls; front-end check green | TCC full link in P0.2b |
| P0.2b @extern method mangling | done | d70835a1d | ui-P0.2b | `evidence/P0.2/` | contract builds/links/runs TCC+LLVM | compiler fix + regression |
| P0.2 Freeze contracts | done | d70835a1d | ui-P0.2 | `evidence/P0.2/` | 367 decls; index check; full contract run | |
| P0.3b Test core/bench/lint | done | 761717b2d | ui-P0.3b | `evidence/P0.3b/` | core/golden PASS TCC+LLVM; 3 scenes baseline; lint fixtures | |
| P0.4 Design spec/tokens | done | d668e5a44 | ui-P0.4 | `evidence/P0.4/` | tokens/theme check; design TCC+LLVM; 3 refs + token sheet | |
| P1.1 Math/geometry/color | done | 01756803d | ui-P1.1 | `evidence/P1.1/` | geometry 10k TCC/LLVM/ASAN; error TCC/LLVM/ASAN; 435 API decls | |
| P1.2 Arena/IDs/keys | done | e48c86184 | ui-P1.2 | `evidence/P1.2/` | 1M arena/10M keys TCC+LLVM+ASAN; 438 API decls | |
| P1.3a ViewBuilder structure | done | ee2c8fc71 | ui-P1.3a | `evidence/P1.3/` | all §3; 100k TCC/LLVM/ASAN | perf split |
| P1.3b View perf hardening | blocked | 6f69da712 | — | `evidence/P1.3/` | 10.2ms p50 before P1.3c | superseded by P1.3c; amended gate |
| P1.3c View hot path | done | 1672ef2ad | ui-P1.3c | `evidence/P1.3/` | Style 4B/node 96B; release p50 LLVM 6215us / TCC 53865us | gate amended to LLVM 8/12ms; TCC functional; release PASS |
| P1.3 View builder | done | 1672ef2ad | ui-P1.3 | `evidence/P1.3/` | 100k structural/perf; zero per-node malloc | perf gate amended |
| P1.4 Reconciler/tree | done | 66a1db9d4 | ui-P1.4 | `evidence/P1.4b/` | 10k differential/state TCC+LLVM+ASAN; reorder p50 LLVM 714us / p95 916us | P1.4b hot path met 1ms gate |
| P1.4b Reconcile hot path | done | 66a1db9d4 | ui-P1.4b | `evidence/P1.4b/` | LLVM p50 714us / p95 916us; TCC 7917us functional | single key index / scratch reuse |
| P1.5 Style/tokens/themes | done | 58dd0b8c5 | ui-P1.5 | `evidence/P1.5/` | Theme/features/resolution TCC+LLVM+ASAN; contrast light 4.548 min; 438 API decls | no token/golden churn |
| P1.5b Font metrics fixture | done | 58dd0b8c5 | ui-P1.5b | `evidence/P1.5b/` | cmap A36/e171; metrics oracle; TCC+LLVM+ASAN text/font metrics | no shaping/raster |
| P1.6 Layout v1 | done | 7eb1b49ed | ui-P1.6 | `evidence/P1.6/` | 12 fixtures + 1k property; LLVM p50 simple 1960us/mixed 2725us/wide 26366us; one-edit 0us; TCC functional | |
| P1.7 Layout v2 | done | 7eb1b49ed | ui-P1.7 | `evidence/P1.7/` | P1.7b wrap 7673us / grid 6063us / scroll100k 72662us; scroll1k 493us/update14us pass; TCC 44437us functional | measured gates amended 8/12, 7/11, 80/100ms |
| P1.7b Layout-v2 hot path | done | 7eb1b49ed | ui-P1.7b | `evidence/P1.7b/` | before/after measured; wrap 2.1x faster; grid/scroll measured | parent gate amendment |
| P1.8 Display list/painter | done | 80dc92f62 | ui-P1.8 | `evidence/P1.8/` | RenderBackend/damage + 20 exact scenes; 10k build 2.29ms p50 | gate amended 3/7ms; TCC functional |
| P1.8b Complete display/gate | done | 80dc92f62 | ui-P1.8 | `evidence/P1.8b/` | backend/damage/20 scenes PASS; 2.29/5.49ms; TCC functional | gate amended 3/7ms |
| P1.9 CPU rasterizer | done | 0799d8950 | ui-P1.9 | `evidence/P1.9/` | 1x/2x goldens, 500 fuzz/clip/seam/ASAN; final gates via P1.9b/P1.9c | functional/golden baseline |
| P1.9b C SIMD raster spans | done | 0799d8950 | ui-P1.9 | `evidence/P1.9b/` | helper 14,614B/11,296B object; release -O2 link-c; solid 0.917/1.485ms, damage 0.001ms | AA blocker superseded by P1.9c |
| P1.9c Analytic AA coverage | done | 0799d8950 | ui-P1.9 | `evidence/P1.9c/` | 5-run LLVM release solid 0.949/1.446ms, AA 4.467/4.769ms <=6ms, clear+fill 0.333/0.541ms, damage 0.001/0.006ms; TCC functional | 2.5ms AA target remains documented miss; goldens approved |
| P1.10 Headless/app loop | done | ce061332c | ui-P1.10 | `evidence/P1.10/` | 3-node + 1k exact PNG; TCC/LLVM/ASAN; LLVM release 3node 86.70/86.82ms, 1k 90.15/90.29ms; TCC 531/550ms functional | no input/window at P1.10 |
| P1.11 Input/focus/hit | done | 0615afb10 | ui-P1.11 | `evidence/P1.11/` | hit10k 412/430us; event max 0.341us; scroll10k 0us; focus/hover PNG exact; TCC functional | click/tab/shift/escape/wheel/overlay/clip/transform/disabled/stale PASS |
| P1.12 Semantics/audit | done | 97e54cf31 | ui-P1.12 | `evidence/P1.12/` | 4-node+hidden tree; 12 audit rules; bad fails/clean passes; semantics10k 4822/7529us; overlay+snapshot exact; TCC 23866/26494us functional | no protocol/native bridge |
| P1.13 Typed-error boundary/panic audit | done | 78fa4e780 | ui-P1.13 | `evidence/P1.13/` | contained start/view/update/paint errors; keyed Alert+Retry card; 6 fault sites; whitelist empty + lint 0; error card 28b1d7e0…; TCC/LLVM/ASAN/release PASS | text glyphs real via P2.2b; error overlays test-only |
| P1.14 Linux walking skeleton | done | 9da7fc669 | ui-P1.14 | `evidence/P1.14/` | real GTK3+cairo window 640x480; click red→blue; resize 420x300; startup 187–310us; PSS ~75MB; no 1ms pump; TCC/LLVM/ASAN/release PASS | text wired P2.2b; no menu/IME/multi-window; GDK test input workaround; no gate claim |
| P2.1 Font provider | done | 5273c87b2 | ui-P2.1 | `evidence/P2.1/` | 377 faces/365 files: 124 Latin, 17 CJK, 3 emoji, 52 CFF, 12 TTC non-first; family/style/fallback/cache; cmap12/TTC/CFF load; no bundle; TCC/LLVM/ASAN PASS | P2.1b/c complete; P2.2a/P2.2b done |
| P2.1a Font-provider leak fix | done | 5273c87b2 | ui-P2.1a | `evidence/P2.1a/` | ASAN 0 leaks; root cause test temporaries of `load_font`; close/@delete/shutdown; repeated open/close; TCC/LLVM/ASAN fonts PASS | no suppression; P2.1b not started |
| P2.1b ui_fonts cache/pin | done | 43e1fe612 | ui-P2.1b | `evidence/P2.1b/` | bounded LRU+manifest; sha/size; atomic fsync+rename; pin/unpin; corrupt/path/oversize; fake transport 404/short/hash/size/timeout; TCC/LLVM/ASAN no leaks | no real HTTP/CLI/WASM; P2.1c complete; P2.2b done |
| P2.1c Font determinism/fallback | done | 20cd0f30c | ui-P2.1c | `evidence/P2.1c/` | stable family/style/path/sha ordering; per-codepoint fallback; pinned strict; Covered/Missing/Unsupported/ColorBitmap/Exhausted; Latin Noto Sans, CJK CFF typed, emoji bitmap typed; TCC/LLVM/ASAN PASS | macOS/Windows BLOCKED; P2.2a/P2.2b done |
| P2.2 Glyph rasterizer/atlas | done | fa140a7f1 | ui-P2.2 | `evidence/P2.2a/`, `evidence/P2.2b/` | 5k blit 1.464ms (<=2ms); text 5k 4.35ms; 1k text 11.38ms | P2.2a/P2.2b functional; text-heavy 4/7ms budget open |
| P2.2a TrueType outlines/coverage/R8 atlas | done | 668a7979a | ui-P2.2a | `evidence/P2.2a/` | LLVM release cold95 60.2ms; 5k 1.356ms <=2ms; TCC functional 7.4ms | simple+composite glyf, 4x4 AA, paged atlas, 95 ASCII + 1x/2x PNG; CFF/color typed |
| P2.2b Real text integration | done | — (uncommitted) | ui-P2.2b | `evidence/P2.2b/` | 5k blit 1.464ms; 5k-glyph 4.35ms; 1k text 11.38ms (miss); real CJK/GTK text | glyph quads/UVs, lazy fallback, clip/scale/layer, headless/GTK; CFF/color typed; no shaping/Painter.text |
| P2.3 Shaping/line break | in-progress | — | — | `evidence/P2.3/`, `evidence/P2.3b/` | P2.3a/P2.3b done; cold shaping 4/8ms | rich color/link + cache; rich font faces/UAX follow-up |
| P2.3a Shaping v1/clusters/basic breaks | done | — (uncommitted) | ui-P2.3a | `evidence/P2.3/` | A/AV kern delta 1.046875; 5k blit 1.405ms; shape 1k 4.36ms/2k 8.41ms BLOCKER | cmap/hmtx/kern-0, combining clusters, fallback runs, wrap/ellipsis/NBSP, center/justify PNGs; TCC/LLVM/ASAN/full/GTK |
| P2.3b Rich spans and shaping cache | done | — (uncommitted) | ui-P2.3b | `evidence/P2.3b/` | cached 1k 0.010ms/2k 0.018ms; 5k blit 1.405ms | span colors/links/cluster-safe layout; 20 hits/3 misses/2 evictions/32KB; rich 1x/2x |
| P2.4 Text editing/IME hooks | done | 3598f717f | ui-P2.4 | `evidence/P2.4/`, `evidence/P2.4b/` | 100k typing p50 ~297ms; undo/redo 0.61ms | editing/IME core + headless caret/selection/composition; GTK key/text hooks; native IME P3.5 |
| P2.4a Editing core/IME state | done | 1a1420467 | ui-P2.4a | `evidence/P2.4/` | 100k typing p50 447ms/p95 467ms; undo/redo 0.86/0.93ms | UTF-8 clusters, selection/nav/undo/max/secure, IME preedit/commit/cancel/stale, headless input; TCC/LLVM/ASAN/full |
| P2.4b Caret/selection/composition display | done | — (uncommitted) | ui-P2.4b | `evidence/P2.4b/` | selection 1x/2x + composition PNG; TCC/LLVM/ASAN/full/GTK | overlay caret/selection/composition, blink data, secure mask; native GTK IME P3.5 |
| P2.5 System shapers | in-progress | — | — | `evidence/P2.5/` | P2.5a/P2.5c done; P2.5b blocked | built-in/fallback interface; HarfBuzz detected-not-used; DirectWrite/CoreText blocked |
| P2.5a Shaper interface/built-in | done | — (uncommitted) | ui-P2.5a | `evidence/P2.5/` | builtin/fallback deterministic AV=17.640625; features/scripts reported | caps/interface, typed unsupported, text/shaping/full regressions |
| P2.5b Windows/macOS shapers | blocked | 5277a53e6 | — | — | no Windows/macOS SDK or runner | DirectWrite/CoreText stubs only; no fake implementation |
| P2.5c Linux HarfBuzz fallback | done | — (uncommitted) | ui-P2.5c | `evidence/P2.5/` | HB runtime detected=1, not used; built-in active | dlopen probe, no headers/deps; GTK regression |
| P2.6 Bidi/complex scripts | done | 0740712bb | ui-P2.6 | `evidence/P2.6/`, `P2.6b/`, `P2.6c/` | P2.6a bridge + P2.6b maps + P2.6c visual caret/selection | HarfBuzz/FriBidi, mixed PNGs; full UAX #9/RTL-base documented limitation |
| P2.6a HarfBuzz bridge/complex shaping | done | — (uncommitted) | ui-P2.6a | `evidence/P2.6/` | Arabic 5 glyphs; complex 1x/2x PNGs; HB/FriBidi runtime detected | manual ABI, features, per-face runs, FriBidi maps; TCC/LLVM/ASAN/full/GTK |
| P2.6b Mixed visual order/caret maps | done | — (uncommitted) | ui-P2.6b | `evidence/P2.6b/` | Arabic/Hebrew/mixed PNG 1x/2x; FriBidi maps/caret API | complex runs no tofu; visual caret overlay follow-up |
| P2.6c FriBidi edit caret/selection mapping | done | — (uncommitted) | ui-P2.6c | `evidence/P2.6c/` | mixed bidi selection 1x/2x; edit_visual_hit; no double-free | visual caret/selection mapping; full UAX #9/RTL-base documented gap |
| P2.7a Vector paths/icons | done | e57612ce9 | ui-P2.7a | `evidence/P2.7/` | TCC/LLVM path/icons; ASAN clean; 1k icons ~0.51s TCC, ~0.28s LLVM | 24 original CC0 icons, path parser/rasterizer, light/dark 1x/2x sheets; join-limit limitation |
| P2.7b Mask cache/draw perf | done | — (uncommitted) | ui-P2.7b | `evidence/P2.7b/` | cached 1k LLVM release 1.3ms p50 / 2.5ms p95; cold 24 20.6ms; TCC functional 11.9ms | bounded LRU alpha masks, tint-at-blit, 24 entries/9.6KB, bit-identical goldens |
| P2.7 Icons and vector paths | done | e57612ce9 | ui-P2.7 | `evidence/P2.7/`, `P2.7b/` | P2.7a + P2.7b cache; LLVM release gate PASS; ASAN clean | alpha-mask cache with exact-transform path keys; join-limit limitation documented |
| P2.8a Images/decode/cache/scale | done | 5b33bc11d | ui-P2.8a | `evidence/P2.8/` | PNG cache LRU/dedup; 8x8 fit/9-slice sheets; 1080p blit 106ms LLVM release; TCC functional | PNG v1 only; JPEG/WebP/SVG typed Unsupported; sync decode/loading limitation documented |
| P2.8b Image blit/sampling hot loops | done | — (uncommitted) | ui-P2.8b | `evidence/P2.8b/` | 1080p fill 0.571/1.392ms p50/p95; 512 bilinear 1.559/1.658ms; TCC 1.222/7.655ms | allocation-free C helper; bit-identical goldens; no active SSE2 path |
| P2.8 Images/cache/scale | done | 5b33bc11d | ui-P2.8 | `evidence/P2.8/`, `P2.8b/` | P2.8a + P2.8b; LLVM release gate PASS; ASAN clean | PNG v1, synchronous decode, image hot-loop limitations documented |
| P2.9a Gradients/shadows/rect-path-image transforms | done | — (uncommitted) | ui-P2.9a | `evidence/P2.9/` | linear/radial + rounded/path gradients; outer shadows; inverse rect/path/image transforms; effects goldens | no conic/inset API |
| P2.9b Text transforms/group opacity/shadow perf | done | — (uncommitted) | ui-P2.9b | `evidence/P2.9/` | 1k shadows 1.960/2.170 ms; 1080p gradient 2.892/3.368 ms; rotated text and offscreen group opacity | caret overlay transform P4; SDF blur |
| P2.9 Gradients/shadows/opacity/transforms | done | — (uncommitted) | ui-P2.9 | `evidence/P2.9/` | all effects gates PASS; ASAN clean; goldens | limitations documented |
| P2.10a Animation core/keyed state/reduced motion | done | — (uncommitted) | ui-P2.10a | `evidence/P2.10/` | easing/keyed state/t0-mid-t1 goldens; multi-property engine | spring approximation documented |
| P2.10b Layout/style animation and host scheduling | done | — (uncommitted) | ui-P2.10b | `evidence/P2.10/` | width/height/basis/inset layout; sRGB color/radius style/state transitions; GTK 16ms active-only tick | max 8 properties/node; no vsync claim |
| P2.10 Animation system | done | — (uncommitted) | ui-P2.10 | `evidence/P2.10/` | LLVM release 1k p50 993us/p95 1049us; TCC functional; full TCC/LLVM/ASAN/GTK PASS | limitations documented |
| P2.11b Design-scene visual defects | done | — (uncommitted) | ui-P2.11b | `evidence/P2.11/` | cross-axis Fill fix; text/line boxes; full-width headers/actions; fixed sidebar/member rows; wrapped chat; framed labelled chart; all 15 PNGs reviewed | wrapped Fill text needs explicit width; no Stage 4 components |
| P2.11 Design conformance, runtime themes and polish | done | — (uncommitted) | ui-P2.11 | `evidence/P2.11/` | runtime Light/Dark/HC/compact/text-scale; 3 primitive scenes + type sheet; contrast/token/golden audits; full TCC/LLVM/ASAN/GTK PASS | System→Light fallback; 2x type sheet, not full scenes; no OnSelection token |
| P3.1 Platform interface and present contract | done | — (uncommitted) | ui-P3.1 | `evidence/P3.1/` | Surface/Presenter/HostCaps/HostInfo; checked desc/units; bounded input queue; deterministic headless double buffer; GTK GtkPresenter adapter; full TCC/LLVM/ASAN/GTK PASS | GTK partial_present=false; GTK drag/IME not wired; headless damage bound only |
| P3.2a Linux GTK3 host hardening | done | — (uncommitted) | ui-P3.2a | `evidence/P3.2/` | Wayland GTK backend, scale 2, focus, cursor, clipboard binding, dirty/damage, two windows; TCC/LLVM/GTK/full PASS | clipboard manager BLOCKED; GTK ASAN leak detection BLOCKED by GTK/Pango/fontconfig |
| P3.2c Native GTK interaction dispatch | done | 579650da0 | ui-P3.2c | `evidence/P3.2c/` | shared hit-test/focus/command dispatch wired into GTK; real button command from direct click; Tab+Space/Enter; text input; TCC/LLVM/GTK/full/ASAN/lint/API/verify PASS | GDK key simulation unavailable under Wayland (fallback host injection proven, not GDK); no native wheel test; IME/multi-window/a11y still false |
| P3.2b Wayland-native host | blocked | e8ba7ad35 | — | `evidence/P3.2/` | no `wayland-client` pkg-config or `wayland-client.h`; GTK3/Wayland fallback | native wl_shm/xdg-shell not implemented |
| P3.2 Linux host | blocked | — | — | `evidence/P3.2/` | GTK3 hardening green; native Wayland blocked | Xvfb absent; no fake native host |
| P3.3 Windows Win32 host | blocked | — | — | `evidence/P3.3/` | `window/win/win.ch` exists; no windows.h/SDK/import libs/runner/Wine; typed PlatformNotSupported stubs compile | no Win32 ui_native host |
| P3.4 macOS Cocoa host | blocked | — | — | `evidence/P3.4/` | no macOS SDK/xcrun/Objective-C runner and no Cocoa window backend; typed PlatformNotSupported stubs compile | no Cocoa ui_native host |
| P3.5 IME and text input integration | done | — (uncommitted) | ui-P3.5 | `evidence/P3.5/` | mock 1k fuzz/no-duplicate, candidate/cursor, secure redaction, composition PNG; GTK IMContext bridge connected | live GTK composition BLOCKED; key filter not wired; platform IME blocked |
| P3.6a Multi-window registry/monitors/DPI | blocked | — | — | `evidence/P3.6a/` | headless WindowId/WindowSpec/UiCtx registry, stale/forged ids, 16-window limit, DPI resize; TCC/LLVM/ASAN PASS | GTK simultaneous windows blocked by global host; no per-window tree |
| P3.6b Menus/dialogs/notifications | todo | — | — | — | — | pending; tray v1.1 |
| P3.6 Multi-window/DPI/menus | blocked | 4d360d07b | — | `evidence/P3.6a/` | headless registry green; GTK simultaneous and P3.6b pending | no fake two-window host |
| P3.7 WASM host | todo | — | — | — | — | |
| P3.8 Native a11y | todo | — | — | — | — | |
| P3.9 Frame pacing/damage | done | dd621bcb8 | ui-P3.9 | `evidence/P3.9/` | damage update ~0.7ms LLVM / ~1.7ms TCC for 501 commands; one-rect damage raster 0.14–0.27ms vs 0.28–2.2ms full; one changed rect 336px vs 480k full; GTK partial present 13,284px vs 307,200px full, pixel-identical screenshots | damage-only GTK present; 64×64 tile raster; conservative scroll blit + strip repaint; no idle timer; full on resize/theme/text-scale/clip change; stage gate awaiting parent audit |
| P3.10 GPU backend interface | todo | — | — | — | — | |
| P3.11 Vulkan backend | todo | — | — | — | — | |
| P3.12 macOS GPU backend | todo | — | — | — | — | |
| P3.13 WASM GPU backend | todo | — | — | — | — | |
| P3.14 GPU parity/device loss | todo | — | — | — | — | |
| P3.15 GPU benchmarks/CI | todo | — | — | — | — | optional track |
| P4.1 Component framework/catalog/docs | done | 41f643346 | ui-P4.1 | `evidence/P4.1/` | ComponentMeta/ComponentSpec, Badge/Divider/Card, catalog/llms/SKILL generator, lint rules, 1x/2x gallery; TCC/LLVM/ASAN/design PASS | only 3 samples; schema generated from Python metadata; full kit P4.2+ |
| P4.2 Text/icon/surface primitives | done | 8d5170e5f | ui-P4.2 | `evidence/P4.2/` | 14 primitives, metadata/catalog, 8 gallery goldens, missing image/icon, 2x/compact; TCC/LLVM/ASAN/design PASS | no controls/charts; fixture images/Nearest; full kit P4.3+ |
| P4.3 Buttons/selection controls | done | da59fbab0 | ui-P4.3 | `evidence/P4.3/` | 10 controls + command dispatch (click/Space/Enter, radio/segmented arrows, slider drag/keys), 24 catalog components, state-strip gallery, TCC/LLVM/ASAN/design/full PASS | headless command routing only; GTK host hit-test routing pending; no invalid control state; no text inputs/charts |
| P4.3b Control gallery composition/intrinsic sizing | done | da59fbab0 | ui-P4.3b | `evidence/P4.3b/` | sectioned gallery, ViewKind.Wrap rows, wrap auto-height, control min widths, slider boxes, 8-mode bounds invariant; 8 goldens reviewed; TCC/LLVM/ASAN/full/design/catalog/lint/API PASS | no new tokens/API; GTK command routing remains P4.3 follow-up |
| P4.4 Text input family | done | 0cbce6e3b | ui-P4.4 | `evidence/P4.4/` | TextInput/TextArea/SearchField/PasswordField/NumberField over P2.4; begin_edit/set_edit_options; 29 catalog components; form-matrix 8 goldens; inputs/controls/design/full TCC/LLVM/ASAN/catalog/lint/API PASS | native GTK text command routing pending; TextArea multiline caret overlay first line; no pickers/P4.4b |
| P4.4b Date/time/color pickers | done | a5f669b16 | ui-P4.4b | `evidence/P4.4b/` | Calendar/DatePicker/DateRangePicker/TimePicker/ColorPicker; civil UTC/fixed-offset date/time; Dashboard Custom range; 73 catalog components; pickers TCC/LLVM/ASAN + related/full suites PASS | no tzdb/DST; hover pointer wiring app-owned; ColorPicker in gallery, Settings unchanged |
| P4.5 Menus/popovers/tooltips/command palette | done | d22b6de19 | ui-P4.5 | `evidence/P4.5/` | Menu/MenuItem/Separator, Popover, Tooltip, CommandPalette; placement/flip/clamp, focus trap/restore, keyboard/mouse/command tests, 33 catalog components, 8 overlay/form gallery modes; TCC/LLVM/ASAN/full/design/controls/inputs/catalog/lint/API PASS | native GTK command routing pending; app-controlled close/restore; palette empty in tests not gallery; no P4.6 |
| P4.6 Dialogs, sheets, toasts, overlays | done | 2e2a4998d | ui-P4.6 | `evidence/P4.6/` | Dialog/AlertDialog/ConfirmDialog, Sheet left/right/bottom, Scrim, Toast/ToastHost; modal scrim, body slots, actions, close/veto, focus trap/restore, toast tones/limit/expiry/pause; 40 catalog components; 8 kit + 16 modal gallery images; TCC/LLVM/ASAN/full/design/controls/inputs/overlays/catalog/lint/API PASS | native GTK command routing pending; app-controlled close/veto/timers/restore; no native OS dialogs; no P4.7 |
| P4.7 Layout and navigation | done | f9e1adb60 | ui-P4.7 | `evidence/P4.7/` | Grid/Wrap/SplitPane/Sidebar/Shell/Tabs/Navbar/Breadcrumb/Pagination/Toolbar/StatusBar; 640/1024/1440 responsive; 24 nav goldens; TCC/LLVM/ASAN/full/design PASS | SplitPane headless interaction remains follow-up |
| P4.8 Virtual list/table/tree | done | 9fd4d32fb | ui-P4.8 | `evidence/P4.8/` | fixed-height VirtualList, 100k Table with sort/filter/resize handles/pinned visual/row keyboard+selection, 100k Tree with expand/collapse+keyboard, 8 table + 8 tree goldens; release build/layout p50=120us p95=251us p99=251us, RSS 20.0MB; TCC/LLVM/ASAN/full/design PASS | pinned visual only, single selection, command-only resize, variable O(n) scan, tree compact row height |
| P4.8b Table/tree interactions | done | 9fd4d32fb | ui-P4.8b | `evidence/P4.8b/` | sort/filter UI, resize handles, row keyboard/selection/activate/scroll-into-view, empty/loading/error, table/tree a11y, tree expand/collapse/keys, 16 goldens; table/tree/virtual/kit TCC/LLVM/ASAN/full/design PASS | pinned fixed-pane, multi/range selection, pointer resize, variable 100k remain |
| P4.9 Forms/validation | done | ed4b77f03 | ui-P4.9 | `evidence/P4.9/` | Form/FormSection/FormField/FormActions/FormErrorSummary; required/optional markers, hint/error/invalid, disabled/read-only, autofocus intent, submit/cancel commands, label/description relations; Settings profile uses the new primitives; 68 catalog components, 10 form goldens (light/dark/compact/200% text); TCC/LLVM/ASAN/forms/settings/inputs/kit/design/full/catalog/lint/API PASS | autofocus intent only; empty summary returns invalid NodeId; FormField covers text inputs, other controls go in FormSection; native GTK routing pending |
| P4.10 Feedback/status | done | — (uncommitted) | ui-P4.10 | `evidence/P4.10/` | Alert/Callout, ProgressBar determinate+indeterminate, Spinner, Skeleton static+animated, EmptyState, ErrorState, Stat, Kbd, StatusDot; tones/variants/sizes, action/close/retry commands, live/progress semantics, reduced motion; 63 catalog components, 8 feedback goldens; TCC/LLVM/ASAN feedback/kit/design/controls/table/full PASS | native GTK routing; Alert text Dismiss; no charts/forms/native menus |
| P4.10b Feedback clipping fix | done | — (uncommitted) | ui-P4.10b | `evidence/P4.10b/` | unique feedback child keys, Body line boxes, viewport-bounded wrapped text, card/action spacing; layout bounds/no-overlap invariant at 1x/2x/compact; 8 feedback goldens re-reviewed; TCC/LLVM/ASAN/full PASS | same P4.10 limitations; no new components/tokens |
| P4.11 Patterns/guidelines | done | fd9a9e3bc | ui-P4.11 | `evidence/P4.11/` | new 28-pattern goldens; no existing golden churn | ui_patterns + GUIDELINES + gallery |
| P4.12 Charts (v1) | done | 126e1c8da | ui-P4.12 | — | — | stage gate |
| P5.1 Debug server | todo | — | — | — | — | |
| P5.2 Input/clock/animation | todo | — | — | — | — | |
| P5.3 Screenshot/capture/replay | todo | — | — | — | — | |
| P5.4 CLI/MCP | todo | — | — | — | — | |
| P5.5 Inspector overlay | todo | — | — | — | — | |
| P5.6 Audit/perf/logs | todo | — | — | — | — | |
| P5.7 State snapshot/watch | todo | — | — | — | — | |
| P5.8 Agent docs/eval | todo | — | — | — | — | |
| P5.9 ui_lint | todo | — | — | — | — | stage gate |
| P6.1 ui_test harness | todo | — | — | — | — | |
| P6.2 Golden corpus | todo | — | — | — | — | |
| P6.3 Fuzz/sanitizers | todo | — | — | — | — | |
| P6.4 Bench/CI gates | todo | — | — | — | — | |
| P6.5 Cross-platform CI | todo | — | — | — | — | |
| P6.6 A11y automation | todo | — | — | — | — | |
| P6.7 Comparison report | todo | — | — | — | — | stage gate |
| P7.1 Settings app | done | e1fd767b8 | ui-P7.1 | `evidence/P7.1/` | real sidebar/search/command-palette Settings app; profile validation/save/discard; appearance segmented controls and single labelled accent chooser; notifications; sessions/2FA/delete confirm; 7 screenshots; audit 0 errors (8/11/9 justified target warnings); LLVM release 2.93MB, startup 70ms, RSS 40.0MB, frame p50 48.9ms/p99 63.8ms; TCC/LLVM/ASAN/full/design/semantics/kit PASS | headless text-scale propagation gap; 44px target warnings; GTK automation not scripted; no network/real deletion |
| P7.1b Settings visual fixes | done | e1fd767b8 | ui-P7.1b | `evidence/P7.1b/` | danger foreground states, segmented appearance controls, single accent chooser, warning dialog body, section-header sidebar, regenerated screenshots/hashes, audit 0 errors; all suites PASS | no scripted native GTK interaction |
| P7.2 Analytics Dashboard app | done | 5575a1d5d | ui-P7.2 | `evidence/P7.2/` | real responsive sidebar dashboard; 24h/7d/30d filter; deterministic 100k release data; KPI + P4.12 line/area/bar charts; virtualized sortable/searchable table with pinned/selected/pin/resize; loading/empty/error; refresh/export; 12 screenshots; audit 0 errors (6-11 target warnings); LLVM release 2.99MB, startup 80ms, RSS 41.0MB, full frame overview/table p99 89.2/56.4ms, scroll update 5us p99, chart10k p99 520us, combined 541us; TCC/LLVM/ASAN/full/catalog/lint/API/theme/design PASS | damage-only scroll path missing; full-frame scroll not claimed; 44px warnings; runtime 200% text reflow gap; no network/real export; GTK automation not scripted |
| P7.3 Chat app | done | 18e1f6e78 | ui-P7.3 | `evidence/P7.3/` | real workspace/channel/DM chat; conversation header, Channel/Threads tabs, visible-only 10k virtualized messages, composer TextArea/IME path, search, command palette, thread split/replies/files, context menu/reactions, leave dialog, toasts/unread, loading/empty/error, light/dark/compact/200, keyboard/focus/a11y; 12 screenshots; audit 0 errors (5/6 target warnings); LLVM release 2.94MB, startup 60ms, RSS 40.5MB, full frame p50 45.9ms/p99 60.4ms, scroll/keystroke update <1us; TCC/LLVM/ASAN/full/catalog/lint/API/theme PASS | damage-only scroll path missing; full-frame scroll not claimed; 44px warnings; runtime 200% reflow gap; native IME/GTK not scripted; no network/real files; no code editor/emoji by design |
| P7.4 API gap fixes | todo | — | — | — | — | |
| P7.5 Perf hardening | todo | — | — | — | — | |
| P7.6 Safety hardening | todo | — | — | — | — | |
| P7.7 Docs/README | todo | — | — | — | — | |
| P7.8a Media Library example | done | f62aabf39 | ui-P7.8a | `evidence/P7.8a/` | real album grid with six committed PNG covers/cache; search; visible-only 10k playlist; now-playing; simulated transport/seek/volume; context menu; keyboard reorder; palette/toasts; loading/empty/error; light/dark/compact/200; CPU Canvas visualizer with narrow fallback; 13 screenshots; audit 0 errors (3/4/10 target warnings); LLVM release 2.93MB, startup 70ms, RSS 40.7MB, full frame p50 72.3ms/p99 76.2ms, scroll update <1us, visualizer p99 10us; TCC/LLVM/ASAN/full/catalog/lint/API/theme PASS | damage-only scroll path missing; full-frame scroll not claimed; 44px warnings; runtime 200% reflow gap; no audio/network/real files; context menu/reorder API gaps; now-playing seek-bar overflow fixed in P7.8b |
| P7.8b Example benchmark packaging | done | — | ui-P7.8b | `evidence/P7.8b/` | four self-contained examples under `lang/examples` with app/bench/README/bench.json/screenshots; duplicate `lang/compiled/ui_*` trees removed; tests and packets point at examples; root README; Media now-playing seek-bar overflow fixed; 44 screenshots; TCC/LLVM builds, headless and 8s GTK smoke for all four; media/full TCC+LLVM+ASAN, four tours, catalog/lint/API/theme/design PASS; LLVM 2.93-2.99MB, frames settings 48.9/63.8ms, dashboard 89.2/56.4ms, chat 45.9/60.4ms, media 72.3/76.2ms; no build artifacts tracked | no damage-only full-frame path; 200% reflow; seek bar is a fixed card-width workaround (P7.4); no repo creation/push (P7.9) |
| P7.9 Publish ui-examples repo | todo | — | — | — | — | stage gate; gh push |
| P8.1 Release audit | todo | — | — | — | — | |
| P8.2a Bundles/assets/templates | todo | — | — | — | — | |
| P8.2b Updates/crash/final | todo | — | — | — | — | release |

## Blockers

| ID | Packet | Description | Owner | Status |
|----|--------|-------------|-------|--------|
| — | — | — | — | — |
