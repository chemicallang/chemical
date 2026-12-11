# P2.5d — Production Auto shaping (per-run HarfBuzz)

**Status:** done for the Linux/GTK3 + HarfBuzz scope.
**Date:** 2026-12-11
**Branch:** `main` · **Commit:** `b5de980f7` · **Tag:** `ui-P2.5d`
**P2.5b:** still **BLOCKED** — no Windows DirectWrite SDK/runner and no macOS
CoreText SDK/runner. No fake native shaper is claimed.

## What changed

- Appended `ShaperKind.Auto` at the **end** of the enum so existing numeric
  values stay stable. `Options.shaper` remains `Builtin` by default: existing
  Latin/CJK goldens do not churn. Apps opt in with
  `options.shaper = ShaperKind.Auto`.
- `shaper_shape(..., Auto, ...)` in `lang/libs/ui/src/shaper.ch`:
  - A cheap byte gate returns the **exact** `Builtin` result when the text has
    no complex-script codepoint and the style requests no OpenType feature.
    ASCII takes a one-byte fast path, so Auto Latin pays only the scan plus the
    normal shaped-run cache path.
  - Otherwise the text is split into contiguous runs by face + script. Plain
    runs are copied from the built-in glyph list unchanged; complex runs
    (Arabic, Hebrew, Syriac, Thaana, NKo, Indic blocks, Thai/Lao, Tibetan,
    Myanmar, Khmer, Hangul, Kana, Han) are shaped by the existing runtime
    `ui_hb_shape` bridge with the correct HB script tag and RTL direction for
    Arabic/Hebrew/Syriac/Thaana/NKo.
  - Requested features (`liga`, `tnum`, `zero`, `ss01`) force the HB path for
    the whole run set, preserving the P2.6 explicit-feature behavior.
  - The built-in result supplies line breaks/metrics shell; only the glyphs
    inside HB runs are replaced and each line's glyph range/width is rebuilt
    from the new glyph stream. The built-in ellipsis glyph is detached and
    reattached so cluster `0` cannot be consumed by a complex run.
  - Missing `libharfbuzz.so.0`, a failed `hb_shape`, or a missing face falls
    back to the built-in glyphs. A per-run failure keeps only that run built-in.
- `lang/libs/ui/src/shaping_ext.c` gains a test-only
  `ui_hb_test_force_unavailable(int)` switch; it does not unload the library and
  is reset by the test. This is not used by production code.
- No line-breaking, theme, bidi-ordering, or renderer changes outside the Auto
  glyph splice.

## Runtime libraries / fonts

| Item | Value |
|---|---|
| HarfBuzz package | `libharfbuzz0b 12.3.2-2` (Debian/Ubuntu) |
| HarfBuzz library | `/usr/lib/x86_64-linux-gnu/libharfbuzz.so.0.61232.0` (soname `.so.0`) |
| FriBidi package | `libfribidi0 1.0.16-5` |
| FriBidi library | `/usr/lib/x86_64-linux-gnu/libfribidi.so.0.4.0` |
| Latin | `lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf` `075e71be4c58beda172ecb574a799308f04c3d054c6a5b7434954d3b0f1b28d8` |
| Arabic | `/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf` `504d7407d86875acf7d04dfaa0fd7524d0b8797723bc4aa18022f29db25b0b6e` |
| Hebrew | `/usr/share/fonts/truetype/noto/NotoSansHebrew-Regular.ttf` `436900d5ad77d33e4234247f3076eaecd25b92b9bea0519514f684140e3566a7` |
| Devanagari | `/usr/share/fonts/truetype/noto/NotoSansDevanagari-Regular.ttf` `79a470365ccb210fa3c7d8d8ff2e005ef9d983cfd067f735a0caf7e15070ca9f` |
| CJK | `/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf` `acb6440a713d880a13a21b468ba7cd43f5a2b2934972e51be791c880730777b8` |

The C bridge still uses only `dlopen`/`dlsym`; no HarfBuzz/FriBidi headers or
link dependencies were added.

## Tests

All commands are in `logs/`. Targeted filters are green on TCC, LLVM, and LLVM
ASAN; the explicit P2.6 complex goldens are unchanged.

| Test | Result |
|---|---|
| `ui-test.sh --tcc --filter shaper` | PASS |
| `ui-test.sh --tcc --filter complex_text` | PASS |
| `ui-test.sh --tcc --filter shaping` | PASS |
| `ui-test.sh --tcc --filter text` | PASS (`text_pipeline`) |
| `ui-test.sh --tcc --filter golden` | PASS |
| `ui-test.sh --llvm --filter shaper/complex_text/shaping/text/golden` | PASS |
| `ui-test.sh --llvm --sanitize=address --filter shaper` | PASS, no ASAN/LSan report |
| `ui-test.sh --llvm --sanitize=address --filter complex_text` | PASS, no ASAN/LSan report |
| `scripts/ui-lint.sh` | PASS (0 findings; 31 whitelisted) |
| `scripts/ui-api-index.sh --check` | PASS |
| `scripts/ui-catalog.sh --check` | PASS (73 components) |
| `scripts/ui-docs-check.sh --full` | PASS after this REPORT exists |
| `scripts/ui-verify.sh --self-test` and `--packet P2.5d` | PASS |

### Auto assertions (`lang/tests/ui/src/shaper.ch`)

- Latin corpus (7 samples, NoWrap + wrapped): Auto glyph list, line list,
  metrics, and measured width/height are **exactly** equal to Builtin
  (bitwise float compare). A 420×180 @2x scene renders **byte-identical PNGs**
  (1,210,118 bytes) under Builtin and Auto.
- Pure Arabic `مرحبا`, Devanagari `नमस्ते`, and Han `世` under Auto are exactly
  equal to the explicit `ShaperKind.HarfBuzz` result (glyph IDs, advances,
  clusters, offsets, metrics).
- Explicit `liga`+`tnum` on `fi 1234` under Auto is exactly equal to the explicit
  HarfBuzz feature result (7 glyphs, width 42.016), proving the feature path is
  real and not silently Builtin.
- Mixed `Hello مرحبا שלום नमस्ते 世界`: the first six Latin glyphs are exactly
  the Builtin glyphs; 19 complex-cluster glyphs are real HB glyphs (non-zero
  IDs, `kind=1`), differ from the Builtin fallback, and the advance sum equals
  `metrics.width` at 1/64 px. Arabic=5, Hebrew=4, Devanagari=5, Han=1 glyphs.
- Forced-unavailable HB: Auto returns exactly the Builtin result for mixed and
  pure Arabic samples (deterministic fallback, no false HB claim).
- Auto name/caps/availability: `auto`, available, complex/features/bidi caps
  when HB is present.

### Full-suite caveat

`scripts/ui-test.sh --tcc --filter '*'` and `--llvm --filter '*'` reach
`text_pipeline FAIL png`. This is **pre-existing and test-order dependent**:
the same failure was reproduced on a clean `HEAD` checkout with this packet
stashed (`logs/baseline_full_tcc.log`), while `--filter text` and
`--filter golden` pass individually on both backends. The failing scene is
`latin_1x.png` (one anti-aliased glyph region differs in RGB, alpha identical),
not complex/Auto text. Logs: `logs/full_tcc.log`, `logs/full_llvm.log`.

## Real app-scene dogfood

`AutoSceneApp` in `lang/tests/ui/src/complex.ch` is a real headless application
scene (title + mixed Arabic/Hebrew/Devanagari/CJK/Latin line + three script
lines) rendered through `Options.shaper = ShaperKind.Auto`:

| File | Size | SHA-256 |
|---|---|---|
| `lang/tests/ui/fixtures/complex/auto_1x.png` | 520×220 | `8da2420ec49429938d0b23d2e5262c4cbc83e4e5ee76bbb87586bc73f1965ba6` |
| `lang/tests/ui/fixtures/complex/auto_2x.png` | 1040×440 | `60d6711c7d351b2849552d987bbab42e9f4c9c5de87cb3a5de887c78a001088c` |

Visual review: Arabic `مرحبا بالعالم ١٢٣`, Hebrew `שלום עולם 123`,
Devanagari `नमस्ते दुनिया १२३`, CJK `世界`, and the mixed line all render as
real glyphs (no tofu); the Arabic/Hebrew lines read RTL with digits on the
left. Latin `Hello` is visually identical to the built-in path.

## Measurements (warm, 10 iterations; from `logs/shaper_*.log`)

| Text | TCC Builtin | TCC Auto | LLVM Builtin | LLVM Auto |
|---|---|---|---|---|
| Latin 1k | ~64 µs | ~71 µs | ~24 µs | ~29 µs |
| Latin 2k | ~119 µs | ~134 µs | ~48 µs | ~57 µs |
| Mixed 1k | ~36 µs | ~12.3 ms | ~17 µs | ~5.0 ms |
| Mixed 2k | ~71 µs | ~23.8 ms | ~30 µs | ~9.7 ms |

Run-to-run TCC variance was large on the shared host (earlier Latin 1k was
38→47 µs and mixed 1k 7.7 ms); the table is the final captured evidence run.
Latin Auto overhead is the byte scan plus the normal cache path (about 1.1–1.2×
on the final run; 1.2–1.3× earlier), and output is bit-identical. Mixed text is
new work — one `hb_shape` per complex face+script run per call, so it is
expected to be slower than the cached built-in path. ASAN adds overhead
(LLVM shaper final run: Latin 1k 80→87 µs, mixed 1k 46 µs→9.5 ms). No timing
gate is asserted; the functional tests are deterministic.

## Limits / remaining gaps

- Auto keeps the **Builtin line-break/ellipsis shell**; only glyphs are
  replaced. Wrapping decisions therefore use built-in metrics, which is stable
  but may not match a full HB line-breaker for pathological complex text.
- One HB call per contiguous complex face+script run; alternating scripts and
  spaces make heavy mixed text slower than a whole-paragraph HB call.
- `Options.shaper` is still `Builtin` by default (deliberate: no golden churn).
- DirectWrite/CoreText remain P2.5b blocked; no Windows/macOS SDK/runner.
- No CFF/color glyph rendering change; no new HB feature tags beyond
  `liga/tnum/zero/ss01`.
- The full-suite `text_pipeline` order-dependent failure is pre-existing and
  reproduced on `HEAD`; targeted text/golden filters pass.
