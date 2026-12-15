# P9.7a — Chemical-only HarfBuzz/FriBidi shaping bridge

**State:** done · **Date:** 2026-12-15 ·
**Base:** `c1be02ce3` · **Commit:** `b99e0b0cd` · **Tag:** `ui-P9.7a`.

## What changed

`lang/libs/ui/src/shaping_ext.c` (**128 lines**) is deleted, its one
`link c "src/shaping_ext.c"` entry is removed from
`lang/libs/ui/chemical.mod`, and the obsolete `@extern` declarations in
`lang/libs/ui/src/shaper.ch` are removed. The optional runtime HarfBuzz/FriBidi
bridge is now Chemical:

| File | Lines | Role |
|---|---:|---|
| `lang/libs/ui/src/shaping_ext.ch` | 372 | `@extern dlopen`/`dlsym`/`dlclose`, `@repr("C")` HarfBuzz/FriBidi records, unsafe function-pointer state, loaded-once handles, exact `ui_hb_*` / `ui_ext_fribidi_*` behavior, layout/null-argument test hooks |
| `lang/libs/ui/src/shaper.ch` | 445 | calls the Chemical bridge; internal output-vector call sites use `mutable_data()`; public shaper/bidi API unchanged |
| `lang/libs/ui/chemical.mod` | — | `source "src"`, imports and **two** remaining `link c` entries (`raster_simd.c`, `image_simd.c`) |
| `lang/tests/ui/src/shaper.ch` | — | layout guard, null-argument return-code 1, forced-unavailable flag/no-unload assertions |
| `lang/tests/ui/src/complex.ch` | — | exact FriBidi Latin/Hebrew `visual`/`l2v`/`v2l`/`levels` reorder assertions |

No C/C++/Rust/JS/TS shim was added, and no compiler feature was required.
`lang/libs/ui/src/shaping_ext.c` is absent; the only `.c` files under
`lang/libs/ui/src` are the two remaining CPU SIMD hot loops
`raster_simd.c` (724 lines) and `image_simd.c` (222 lines). The TCC/LLVM build
logs compile only those two C files (`ui_cfile_0`, `ui_cfile_1`).

Deleted lines / symbols:

- `lang/libs/ui/src/shaping_ext.c` — 128 lines deleted.
- `link c "src/shaping_ext.c"` in `lang/libs/ui/chemical.mod` — 1 line deleted.
- `@extern func ui_hb_available/test_unavailable/shape` and
  `@extern func ui_ext_fribidi_available/reorder` declarations in
  `lang/libs/ui/src/shaper.ch` — 5 declarations removed (plus their obsolete
  comment block was reduced to the force-flag note).

## Chemical-only mechanism

- libc dynamic-loader bindings are
  `@extern @no_mangle unsafe func dlopen(filename : *char, flag : i32) : *mut void`,
  `dlsym(handle : *mut void, symbol : *char) : *mut void`, and
  `dlclose(handle : *mut void) : i32`. Both optional libraries are loaded with
  `RTLD_LAZY` (1), matching the former C bridge (`libharfbuzz.so.0`,
  `libfribidi.so.0`); there are no third-party headers or link dependencies.
- HarfBuzz entry points are 17 `unsafe (...) => ...` Chemical function-pointer
  types resolved with `dlsym`. FriBidi resolves only `fribidi_log2vis`.
- Handles are loaded lazily once and kept open for the process lifetime. The
  tried flags are set before `dlopen`, so a missing library is not retried. On a
  missing symbol the handle is closed with `dlclose` and reset to `null`, with
  the tried flag left set (same as the C bridge).
- `ui_hb_test_force_unavailable(on : int)` sets a process flag only; it never
  unloads the handle. `ui_hb_available()` checks the force flag before calling
  `hb_load()`; `ui_hb_shape()` calls `hb_load()` directly (the former bridge's
  exact behavior, so the force switch cannot corrupt a currently-loading host
  shape call).
- Exact return codes preserved: `ui_hb_shape` returns `1` for load failure or
  any null input/output pointer, `2` blob create, `3` face create, `4` font
  create, `5` buffer create, `6` `hb_shape` failure, `7` null glyph info/pos
  pointers, `0` success. `ui_ext_fribidi_reorder` returns `1` for unavailable
  or any null argument, `2` when `fribidi_log2vis` returns 0, `0` success.
- Every failure path destroys handles in reverse creation order:
  face failure destroys blob; font failure destroys face+blob; buffer failure
  destroys font+face+blob; shape/info/position failures destroy
  buffer+font+face+blob; success destroys the same four handles before return.
  No handle is closed twice and none is leaked.
- Shaping details preserved exactly: `hb_blob_create` is called with memory mode
  `READONLY` (1), scale is `(scale_q, scale_q)`, `hb_buffer_add_codepoints` is
  called with `(count as int, 0, count as int)`, direction `4`/`5` calls
  `hb_buffer_set_direction` while any other value calls
  `hb_buffer_guess_segment_properties`, nonzero `script` calls
  `hb_buffer_set_script`, and features `1/2/4/8` map to tags `liga`
  `0x6C696761` / `numr` `0x746E756D` / `zero` `0x7A65726F` / `ss01`
  `0x73733031` with value 1 and range `[0, 0xFFFFFFFF]`. Glyph count is capped
  at `*out_count`; only the capped `n` entries are written and `*out_count` is
  updated to `n`; `y_advance` remains unused exactly as before.
- FriBidi base direction is `1` (RTL) when `base_dir == 1`, otherwise `0`
  (LTR); the returned visual/logical maps and levels are copied directly by the
  library into caller buffers.

## ABI decisions / guard

The C bridge's hand-written ABI is mirrored by `@repr("C")` records in
`shaping_ext.ch`:

| Record / type | Chemical representation | Size / notes |
|---|---|---:|
| `hb_blob_t` / `hb_face_t` / `hb_font_t` / `hb_buffer_t` | `*mut void` | opaque handles |
| `hb_glyph_info_t` | `HbGlyphInfo { codepoint, mask, cluster, var1, var2 : u32 }` | 20 bytes, offsets 0/4/8/12/16 |
| `hb_glyph_position_t` | `HbGlyphPosition { x_advance, y_advance, x_offset, y_offset : i32, var_ : u32 }` | 20 bytes, offsets 0/4/8/12/16; reserved C field `var` is spelled `var_` because `var` is a Chemical keyword |
| `hb_feature_t` | `HbFeature { tag, value, start, end : u32 }` | 16 bytes, offsets 0/4/8/12 |
| HarfBuzz bool / direction / script | `i32` / `i32` / `u32` | matches `int`, `hb_direction_t`, `hb_script_t` |
| `hb_blob_create` destroy slot | `*mut void` | former C bridge declared it `void*` and always passes NULL; ABI-identical on the supported LP64 target |
| FriBidi `FbChar` / `FbIndex` / `FbPar` / `FbLevel` | `u32` / `i32` / `i32` / `u8` | `fribidi_log2vis` returns `i32` in the bridge |

`ui_internal::shaping_ext_layout_ok()` checks `sizeof(*void) == 8`, the three
record sizes and every field offset; the `shaper` test asserts it. The layout is
the same 64-bit System V/LP64 ABI target as the other UI packets. The internal
`ui_hb_shape` output parameters are `*mut` in Chemical, so `shaper.ch` passes
`mutable_data()` for the output vectors (and `&raw mut oc`); the public shaper
and bidi APIs are unchanged. A test-only safe helper
`ui_internal::shaping_ext_null_args_ok()` verifies the `1` return code for
null arguments without dereferencing caller storage.

## Host HarfBuzz/FriBidi facts

`environment.txt` records the exact host facts:

| Item | Fact |
|---|---|
| HarfBuzz package | `libharfbuzz0b:amd64 12.3.2-2` |
| HarfBuzz library | `/usr/lib/x86_64-linux-gnu/libharfbuzz.so.0` → `libharfbuzz.so.0.61232.0` |
| HarfBuzz SHA-256 | `b330ca2b82b22fbce5e1a15dabfeffdd97e9976c3a3e48a2696628bfd34526d5` |
| FriBidi package | `libfribidi0:amd64 1.0.16-5` |
| FriBidi library | `/usr/lib/x86_64-linux-gnu/libfribidi.so.0` → `libfribidi.so.0.4.0` |
| FriBidi SHA-256 | `c122a34c3e9cab264c9a07b21b75f16443a646cc8db4e84ac91e800daa7e03ce` |
| Host | Linux 7.0.0-48-generic x86_64, AMD Ryzen 5 7430U |

Both libs were really loaded and used by the tests (`harfbuzz=1`,
`fribidi_available=1`), not faked.

## Tests and results

All logs are in `logs/`. TCC, LLVM and LLVM ASAN/UBSAN focused tests pass; no
ASAN/LSan/UBSan report was emitted.

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter shaper` | PASS | `logs/tcc-shaper.log` |
| `scripts/ui-test.sh --tcc --no-build --filter complex_text` | PASS | `logs/tcc-complex-text.log` |
| `scripts/ui-test.sh --tcc --no-build --filter bidi` | PASS | `logs/tcc-bidi.log` |
| `scripts/ui-test.sh --tcc --no-build --filter text` | PASS | `logs/tcc-text.log` |
| `scripts/ui-test.sh --tcc --no-build --filter glyph` | PASS | `logs/tcc-glyph.log` |
| `scripts/ui-test.sh --tcc --no-build --filter shaping` | PASS | `logs/tcc-shaping.log` |
| `scripts/ui-test.sh --tcc --no-build --filter edit` | PASS | `logs/tcc-edit.log` |
| `scripts/ui-test.sh --tcc --no-build --filter fallback` | PASS | `logs/tcc-fallback.log` |
| `scripts/ui-test.sh --tcc --no-build --filter '*'` | PASS (one run; rerun seed SIGKILL, see limits) | `logs/tcc-full.log`, `logs/tcc-full-rerun-sigkill.log` |
| `scripts/ui-test.sh --llvm --filter shaper` | PASS | `logs/llvm-shaper.log` |
| `scripts/ui-test.sh --llvm --no-build --filter complex_text` | PASS | `logs/llvm-complex-text.log` |
| `scripts/ui-test.sh --llvm --no-build --filter bidi` | PASS | `logs/llvm-bidi.log` |
| `scripts/ui-test.sh --llvm --no-build --filter text` | PASS | `logs/llvm-text.log` |
| `scripts/ui-test.sh --llvm --no-build --filter glyph` | PASS | `logs/llvm-glyph.log` |
| `scripts/ui-test.sh --llvm --no-build --filter shaping` | PASS | `logs/llvm-shaping.log` |
| `scripts/ui-test.sh --llvm --no-build --filter edit` | PASS | `logs/llvm-edit.log` |
| `scripts/ui-test.sh --llvm --no-build --filter fallback` | PASS | `logs/llvm-fallback.log` |
| `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter shaper` | PASS, no sanitizer report | `logs/asan-shaper.log` |
| `scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter complex_text` | PASS, no sanitizer report | `logs/asan-complex-text.log` |
| `scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter bidi` | PASS, no sanitizer report | `logs/asan-bidi.log` |
| `scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter glyph` | PASS, no sanitizer report | `logs/asan-glyph.log` |
| `scripts/ui-test.sh --llvm --no-build --sanitize=address,undefined --filter text` | PASS, no sanitizer report | `logs/asan-text.log` |
| `scripts/ui-lint.sh` | PASS (0 findings) | `logs/lint.log` |
| `scripts/ui-api-index.sh --check` | PASS | `logs/api.log` |
| `scripts/ui-catalog.sh --check` | PASS | `logs/catalog.log` |
| `scripts/ui-docs-check.sh --full` | PASS | `logs/docs.log` |
| `scripts/ui-verify.sh --packet P9.7a` | PASS | `logs/verification.log` |

Observed shaping/bidi values (identical across TCC/LLVM/ASAN runs; timings vary):

- `shaper builtin=builtin fallback=builtin-fallback width=17.640625 harfbuzz=1`
- `shaper harfbuzz_arabic_glyphs=5 width=29.453`
- `shaper fribidi_available=1 base_level=0`
- `shaper auto_features fi_tnum_glyphs=7 builtin_glyphs=7 width=42.016`
- `shaper auto_complex arabic=5 hebrew=4 deva=5 han=1 mixed_glyphs=25 complex=19 width=165.266 hash=3027387112050337296`
- `shaper auto fallback forced_unavailable matched builtin samples=2 hb_reloaded=1`
- `shaper auto_latin_png identical bytes=1210118`
- `complex bidi visual=22 levels=22`, `complex hit x0=0 x40=4 glyphs=18`

The new exact FriBidi assertions pin Latin `abc` visual `[97,98,99]` with
levels 0 and Hebrew `אבג` visual `[1490,1489,1488]` with logical→visual and
visual→logical `[2,1,0]` and level 1.

### Pre-existing full LLVM suite failure

`scripts/ui-test.sh --llvm --no-build --filter kit` stops at
`chart chart_light_1x.png got=f0b158268790f711` / `kit FAIL chart-golden`.
The same failure reproduces on clean `HEAD` `c1be02ce3` with this packet
stashed (`logs/llvm-kit-baseline.log`; current tree `logs/llvm-kit.log`).
It is unrelated to the shaping bridge; focused LLVM filters above pass.

The full TCC `*` run passed once in this session (`logs/tcc-full.log`). A
subsequent rebuild with a different randomized file-order seed was SIGKILLed
(exit 137) at the GPU→Media boundary without any test assertion failure
(`logs/tcc-full-rerun-sigkill.log`); this matches the known full-suite seed
instability recorded in P7.5. All focused TCC suites pass.

## Limits / non-claims

- Remaining UI C shims are `lang/libs/ui/src/raster_simd.c` (724 lines) and
  `lang/libs/ui/src/image_simd.c` (222 lines); `lang/libs/ui/chemical.mod`
  keeps their two `link c` lines. They are not migrated here.
- The dynamic loader binding is Linux/BSD (`dlopen`) exactly like the former C
  bridge; Windows/macOS shapers remain P2.5b blocked (no fake availability).
- Loaded-once globals keep the former C bridge's process-global, non-atomic
  initialization semantics (no new locking or per-thread reload); the UI test
  harness is single-threaded.
- Feature tags remain only `liga`, `numr`, `zero`, `ss01`; no CFF/color glyph
  rendering, no new GSUB/GPOS claims, no DirectWrite/CoreText.
- P3.11 remains review; no new acceleration or benchmark claim is made. The
  bridge performs the same 17 HarfBuzz and 1 FriBidi calls as before.
