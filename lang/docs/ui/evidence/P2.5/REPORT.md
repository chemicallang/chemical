# P2.5 — shaper interface and platform backends

**Status:** P2.5a/P2.5c green; **P2.5b blocked** on the absence of Windows/macOS runners/SDKs.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.4 committed:** `3598f717f`
**No commit:** this checkpoint is uncommitted.

## Backend matrix

| Backend | State | Evidence |
|---|---|---|
| Built-in shaper | **working** | cmap/hmtx/kern-0, clusters, fallback runs, deterministic 1/64 advances |
| Built-in fallback (`ShaperKind.Fallback`) | **working** | same deterministic output as Builtin |
| HarfBuzz (Linux runtime) | **detected, not used** | `dlopen("libharfbuzz.so.0")` succeeded (`harfbuzz=1`); no ABI bridge, no header/build dependency, no shaping claim |
| DirectWrite | **BLOCKED** | no Windows DirectWrite SDK/runner on this Linux host |
| CoreText | **BLOCKED** | no macOS CoreText SDK/runner on this Linux host |

No system shaper is claimed as active. `shaper_backend_available` returns true
only for Builtin/Fallback; DirectWrite/CoreText/HarfBuzz shape requests return a
typed `Unsupported` error rather than being silently routed to built-in shaping.

## Shaper interface

`lang/libs/ui/src/shaper.ch` defines:

- `ShaperKind` (`Builtin`, `Fallback`, `HarfBuzz`, `DirectWrite`, `CoreText`).
- `ShaperCaps { kerning, ligatures, complex_scripts, features, bidi }`.
- `Shaper { kind, caps }` and `shaper_make`, `shaper_name`.
- `shaper_shape(ctx, text, style, constraints, script) -> Result<TextShapeResult,UiError>`.
- `shaper_report(style, text, script)` with unsupported feature bits and script
  diagnostics.
- Backend availability/blocked-reason helpers.

Built-in capabilities: kerning **yes**; ligatures/complex scripts/features/bidi
**no**. Feature bits (`ligatures`, `tabular_numbers`, `slashed_zero`,
`stylistic_set`) are parsed and reported; unsupported bits do not silently change
built-in behavior. Arabic/Indic requests report unsupported scripts rather than
claiming shaping.

`TextContext` defaults to Builtin, exposes `set_shaper`, and its font-set
measurement routes through the interface. The existing shaping/rich/text tests
remain green.

## HarfBuzz detection

`ui_native` contains a runtime-only `dlopen`/`dlclose` probe. On this host
`harfbuzz_available()` returned **true**; the library was loaded and released.
It is **not used** for shaping: there is no HarfBuzz ABI binding, no headers,
and no build dependency. This is a detected library, not a fake backend.

## Tests

- `--tcc/--llvm/--sanitize=address --filter shaper`: PASS.
- Builtin/fallback deterministic width equality: PASS (`AV` 17.640625 px).
- Caps/feature/script reports: PASS.
- DirectWrite request rejected typed: PASS.
- HarfBuzz availability probe: detected but not used.
- Shaping, rich, text, full TCC suite, GTK: PASS.
- No LeakSanitizer report.

## Limitations

- HarfBuzz has no ABI bridge; it is not a claimed shaper.
- DirectWrite/CoreText are interface stubs only; their implementation is P2.5b
  and remains **BLOCKED** without the corresponding host runners and SDKs.
- No GSUB/GPOS, ligatures, bidi, Arabic/Indic shaping (P2.6), CFF/color rendering.
- Feature toggles are parsed/reported but not implemented by the built-in shaper.
- No platform-specific shaping goldens.
