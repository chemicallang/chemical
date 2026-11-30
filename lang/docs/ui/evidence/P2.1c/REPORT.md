# P2.1c — font determinism and fallback policy: report

**Date:** 2026-11-28 · **Branch:** `feature/ui-v1` · **State:** green on Linux.
No commit; P2.2 not started.

## 1. Deterministic fallback

`lang/libs/ui_fonts/src/fallback.ch` adds `FontStyleSpec`, per-codepoint
`fallback_for`, `FallbackOutcome`, and `fallback_report`:

- Candidate chain priority: explicit `family_name`, selected UI/mono stack,
  script fallback families, then all discovered faces.
- Ties break deterministically by family, style/weight/italic, stable path,
  face index, then SHA-256. Discovery records are sorted by the same fields.
- Script groups: Latin/UI, Arabic, Devanagari, CJK, emoji.
- `FallbackOutcome` records `Covered`, `Missing`, `Unsupported`, `ColorBitmap`
  and `Exhausted`; no fake glyph is manufactured.
- `FallbackRun` reports the chosen family, path, SHA-256, glyph id, outline
  kind, and whether it came from a pin or fallback.
- The test providers are discovered twice; the first 32 face records and the
  Latin fallback key are identical:

```text
fallback order stable keys=Noto Sans|/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf|89c3c497f618fdaa0b2d1e98fef93582f28c71debd2c4a8cdf41f190ced2909d faces=377
```

On a given host system mode is deterministic. Cross-host system-font selection
is tolerance-only; pinned mode is the bit-exact contract.

## 2. Pinned policy

`fallback_for(provider, codepoint, style, pin, strict)`:

- Tries the pinned handle first.
- `strict=true`: a missing pinned glyph returns `Missing` with
  `pinned=true`, `strict=true`, `notdef=true`; no system face is substituted.
- `strict=false`: after a pinned miss, the deterministic chain may run; the
  result records `from_pin=false`/`from_fallback=true`.
- Pinned CFF/composite and color-bitmap faces return typed
  `Unsupported`/`ColorBitmap`, not a fake outline.
- Closed providers return `Missing`; stale handles return typed font errors.

The pinned Latin handle covered `A`; a strict pinned Latin lookup for `中`
returned `Missing/notdef` instead of silently using a system CJK face.

## 3. Coverage and missing/unsupported table

Actual Linux results:

| Case | Result |
|---|---|
| Latin `A` | Covered: `Noto Sans`, SHA `89c3…`, glyf outline |
| CJK `中` system mode | `Unsupported`: first covering face `Noto Sans CJK JP` is CFF; typed, not a fake glyph |
| CJK with pinned Liberation, strict | `Missing`: `pinned=true`, `strict=true`, `notdef=true` |
| CJK with pinned Liberation, non-strict | deterministic system fallback allowed and marked `from_pin=false` |
| Emoji with pinned `Noto Color Emoji` | `ColorBitmap`, `kind=2` |
| CJK with pinned `Noto Sans CJK KR` | `Unsupported`, `kind=1` CFF/composite |
| U+10FFFF system mode | `Exhausted` with attempted faces > 0 |
| U+10FFFF strict pinned | `Missing`, notdef policy |
| Closed provider | `Missing`; stale handle is rejected |

`fallback_report("A中😀")` produced three per-codepoint records; counts cover
Covered/Unsupported/ColorBitmap/Missing/Exhausted without aborting. P2.3 will
consume these records for shaping and line breaking.

## 4. Verification

PASS:

- `scripts/ui-test.sh --tcc --filter fallback`
- `scripts/ui-test.sh --llvm --filter fallback`
- `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter fallback`
- `scripts/ui-test.sh --tcc --filter fonts`
- `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter fonts`
- `scripts/ui-test.sh --tcc --filter text_metrics`
- `scripts/ui-test.sh --tcc --filter font_cache`
- TCC headless and real GTK regressions
- `scripts/ui-lint.sh` — 0 findings
- `scripts/ui-api-index.sh --check` — 438 declarations, unchanged

ASAN reports no LeakSanitizer output for the fallback suite.

## 5. Files

- `lang/libs/ui_fonts/src/fallback.ch` (new)
- `lang/libs/ui_fonts/src/provider.ch` — stable face sorting, per-face SHA-256,
  deterministic handle access
- `lang/tests/ui/src/fallback.ch` (new)
- `lang/tests/ui/src/main.ch`, `scripts/ui-test.sh`
- `lang/docs/ui/evidence/P2.1c/REPORT.md` + logs

## 6. Limitations and BLOCKED items

- **macOS/Windows determinism: BLOCKED** — only a Linux host is available in
  this environment; there is no macOS/Windows runner or target display to
  exercise their system font directories. The code paths are additive and
  documented but not measured here.
- System-mode selection is deterministic on a given host, not identical across
  hosts; pinned fonts are the bit-exact contract.
- CFF/composite outline support is typed `Unsupported`; rasterization/platform
  CFF fallback is P2.2/P2.5.
- Color-bitmap emoji is typed `ColorBitmap`; rasterization is P2.2.
- `FallbackReport` is the P2.3 input; `TextContext.measure` still uses its
  existing single-font metric path, and shaping/line breaking is not P2.1c.
- No network, bundled default font, rasterization, or shaping was added.
