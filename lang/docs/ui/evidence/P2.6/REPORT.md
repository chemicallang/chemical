# P2.6a — HarfBuzz complex shaping and FriBidi maps

**Status:** P2.6a HarfBuzz bridge + complex-script PNGs green; **P2.6b bidi visual reorder/caret mapping remains pending**.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.5a/c committed:** `5277a53e6`; P2.5b DirectWrite/CoreText blocked.
**No commit:** this checkpoint is uncommitted.

## Bridge / ABI

`lang/libs/ui/src/shaping_ext.c` is an in-tree runtime bridge with **no
third-party headers or build dependency**. It resolves:

HarfBuzz (`libharfbuzz.so.0`):
`hb_blob_create`, `hb_face_create`, `hb_font_create`, `hb_font_set_scale`,
`hb_buffer_create`, `hb_buffer_destroy`, `hb_buffer_add_codepoints`,
`hb_buffer_guess_segment_properties`, `hb_buffer_set_direction`,
`hb_buffer_set_script`, `hb_shape`, `hb_buffer_get_length`,
`hb_buffer_get_glyph_infos`, `hb_buffer_get_glyph_positions`,
`hb_blob_destroy`, `hb_face_destroy`, `hb_font_destroy`.

FriBidi (`libfribidi.so.0`):
`fribidi_log2vis`.

ABI values are hardcoded and documented:

- HB direction LTR=4, RTL=5; memory mode READONLY=1.
- Feature tags: `liga`, `tnum`, `zero`, `ss01`.
- FriBidi paragraph type LTR=0, RTL=1; `FriBidiChar`=u32,
  `FriBidiStrIndex`=i32, level=u8.
- No `hb.h`/`fribidi.h`; no link-soname requirement, so the built-in shaper can
  still load if a library is absent.

## Backend matrix

| Backend | Result |
|---|---|
| Built-in | working fallback |
| HarfBuzz | **working when `libharfbuzz.so.0` is present** |
| FriBidi | **working when `libfribidi.so.0` is present**; maps exposed |
| DirectWrite/CoreText | inherited P2.5b **BLOCKED** |

HarfBuzz/Linux is selected by `Options.shaper = ShaperKind.HarfBuzz`; if the
bridge is unavailable or shape fails, the built-in shaper is used. Arabic and
Hebrew use system Noto TTFs added as lazy fallback faces; no font is bundled.

## Complex results

- Latin `fi` is passed through the feature map and shaped by HarfBuzz when
  selected; built-in remains the fallback.
- Arabic sample `مرحبا بالعالم`: HarfBuzz produced 5 shaped glyphs; rendered.
- Hebrew sample `שלום עולם`: rendered.
- Mixed `Hello مرحبا / שלום`: per-face fallback runs removed the tofu; mixed
  visual order is still LTR run order, not full FriBidi visual reorder.
- FriBidi maps `visual`, logical↔visual, visual↔logical and levels are exposed;
  a mixed string produced 9 entries and a total map.
- No full bidi painter/caret integration yet (P2.6b).

## PNGs

| File | Size | SHA-256 |
|---|---|---|
| `fixtures/complex/complex_1x.png` | 420×180 | `2016d5073cf801c38b6e89650481e5cc3a32fd56289cc94c03d2fe182acf4116` |
| `fixtures/complex/complex_2x.png` | 840×360 | `766bedbf8672b3ebe223a1cc84bf880044ee15d490f7c95ffbdcfea57c50cc5e` |

Review: Arabic and Hebrew render as real glyphs, not tofu; the mixed line
shows Latin, Arabic and Hebrew fallback runs with correct per-face glyphs. The
2x sample is sharp. Mixed bidi ordering is an explicit limitation.

## Tests / performance

- `--tcc/--llvm/--sanitize=address --filter complex_text` and `bidi`: PASS.
- `--filter shaper`, `shaping`, `edit`, full TCC, GTK: PASS.
- No LeakSanitizer/ASAN report.
- HarfBuzz shape is not currently in the P2.3 cached shaping table; cached
  shaping remains built-in-only. Complex shaping is measured functionally, not
  as a gated performance claim.

## Remaining

- **P2.6b:** full FriBidi visual run reorder, mixed-direction paragraph painter,
  and logical↔visual caret/selection mapping in the edit overlay.
- No GSUB/GPOS feature parity beyond the mapped tags; no CFF/color rendering.
- DirectWrite/CoreText remain P2.5b blocked.
- Mixed bidi ordering is LTR run order; Arabic/Hebrew single-script samples are
  visually correct for the tested lines.
- No platform-specific bidi/caret goldens.
