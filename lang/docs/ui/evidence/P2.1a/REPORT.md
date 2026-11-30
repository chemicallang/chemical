# P2.1a — font-provider memory leak fix: report

**Date:** 2026-11-28 · **Branch:** `feature/ui-v1` · **State:** green, no leak suppression.
No commit; P2.1b not started.

## Root cause

The original no-suppression run failed LeakSanitizer:

```text
Direct leak of 1572864 byte(s) in 2 object(s)
#1 std_stdvector<u8>::try_reserve
Direct leak of 768 byte(s) in 2 object(s)
#1 std_stdvector<FontTable>::try_reserve
SUMMARY: AddressSanitizer: 1573632 byte(s) leaked in 4 allocation(s).
```

The debug-symbol run attributed the data allocations to
`font::decode_font_face → FontProvider.load_font`, called from
`lang/tests/ui/src/fonts.ch` lines 62 and 172. Both were test calls shaped as:

```chemical
if(p.load_font(handle) is Result.Err) { ... }
```

`load_font` returns an owned `Result<font::Font, font::FontError>`. The temporary
was inspected without being bound, so the returned `Font` was never dropped.
Its two owned vectors account exactly for the report:

- `1,048,576` + `524,288` bytes = DejaVu Sans + Liberation Sans file-data vectors.
- `384` + `384` bytes = their `vector<FontTable>` table directories.

This was a **test fixture ownership bug**, not a process-lifetime provider font
cache. `FontProvider` already retained only face metadata and generational
handles; it did not retain font bytes.

## Fix

- Bound every `load_font` result to an owning local in `fonts.ch`, use it, and
  let it drop at scope end.
- Added `FontProvider.close()`: clears discovered faces, loaded handles,
  counters, and bumps the handle generation; idempotent.
- Added `FontProvider` `@delete`, which calls `close()`.
- Added `ui_fonts::shutdown()` for the intentional process-global provider; it
  closes/clears the global registry and resets the default handle. The test
  exercises global `add_file` followed by `shutdown()`.
- Added repeated open/load/close cycles and asserts provider counters are zero
  after close; a second `close()` is idempotent and a handle obtained before
  close returns `Err` afterward.
- Added `loaded-glyph` assertion for the bound regular font so the loaded Font
  is actually consumed.

Ownership rules are now explicit:

1. `FontProvider` owns face metadata and handles, never caller font bytes.
2. `FontProvider.load_font(handle)` returns a caller-owned `font::Font`; bind or
   otherwise drop it.
3. `close()`/`@delete` invalidates all handles and releases provider tables.
4. The global `ui_fonts` registry is cleared with `shutdown()` in test teardown;
   no suppression is used.

## Before/after ASAN

Before (without suppression):

```text
SUMMARY: AddressSanitizer: 1573632 byte(s) leaked in 4 allocation(s).
ui-test: FAIL (exit 1)
```

After (without `ASAN_OPTIONS`, leak detection remains enabled):

```text
ui fonts PASS
ui-test: PASS (llvm, filter=fonts)
```

No `LeakSanitizer` output, no `detect_leaks=0`.

## Verification

PASS without leak suppression:

- `./scripts/ui-test.sh --llvm --sanitize=address,undefined --filter fonts`
- `./scripts/ui-test.sh --llvm --sanitize=address,undefined --filter text_metrics`
- `./scripts/ui-test.sh --tcc --filter fonts`
- `./scripts/ui-test.sh --llvm --filter fonts`
- `./scripts/ui-test.sh --tcc --filter text_metrics`
- TCC headless and real GTK regressions
- `./scripts/ui-lint.sh` — 0 findings
- `./scripts/ui-api-index.sh --check` — 438 declarations, unchanged
- `./scripts/ui-verify.sh --packet P2.1a`

Logs are in `lang/docs/ui/evidence/P2.1a/logs/`.

## Limitations

- No P2.1b cache/download work.
- `FontProvider` still retains discovered metadata in a local provider until
  `close()`; global metadata is cleared by `shutdown()`. This is bounded and
  explicit, not a font-byte cache.
- The caller remains responsible for dropping an owned `font::Font` returned by
  `load_font`; this is documented in `P2.1/REPORT.md` and covered by ASAN.
