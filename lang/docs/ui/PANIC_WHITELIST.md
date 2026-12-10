# Chemical UI — panic whitelist

**Status:** P7.6 reviewed (line by line) from the P5.9 baseline. `lang/libs/ui*`
has no `unreachable`/`panic` sites. The transitive UI dependencies `font`,
`image`, and `window` contain 30 `else unsafe { unreachable }` guards, plus one
`ui_probe` guard. Each is listed below with its same-function proof. A new or
moved site is not suppressed: the linter fails until it is removed or this
table is updated with a fresh proof.

P7.6 removed eight avoidable traps by replacing the
`if(check is Err) { var Err(e) = check else unsafe { unreachable }; ... }`
pattern with an exhaustive `switch(check) { Err(e) => return ...; Ok(_) => {} }`
in `font/src/ttf.ch` (`glyph`, `glyph_metrics`, `glyph_outline`) and
`image/src/safe.ch`/`image/src/types.ch` (`encode_*_bytes`, `pixel`, `crop`).
Those callsites no longer contain a trap and are not whitelisted. The remaining
30 font/image guards plus the probe guard were re-verified against their
current source lines; no stale entries were found.

Every UI failure path is expected to return a typed `UiError`/library error and
degrade to a safe placeholder or the standard keyed error card. The runtime does
not catch a panic (Chemical has no unwinding), so an unguarded abort is a
release-blocking defect.

The table is parsed by `scripts/ui-lint.sh` (`UI-PANIC-003`). The parser requires
a concrete `path:line`, a mechanical proof, and a test/guard column; stale rows
whose line no longer contains a trap also fail the lint.

| ID | Callsite | Invariant | Mechanical proof | Test keeping it unreachable | Owner | Expiry | Approval |
|----|----------|-----------|------------------|-----------------------------|-------|--------|----------|
| UI-PANIC-003-001 | `lang/libs/font/src/safe.ch:31` | `fs::read` error is returned before the `Ok` binding | Lines 28-30: `if(read is Result.Err) { return Err(...) }`, then line 31 `var Ok(data) = read` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-005 | `lang/libs/font/src/ttf.ch:232` | `read_result` error is returned before the `Ok` binding | Lines 230-232: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-006 | `lang/libs/font/src/ttf.ch:285` | `find_table` result is only destructured in the `Ok` branch | Line 284 `if(head_result is Result.Ok)`, line 285 `var Ok(head) = head_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-007 | `lang/libs/font/src/ttf.ch:297` | `find_table` result is only destructured in the `Ok` branch | Line 296 `if(hhea_result is Result.Ok)`, line 297 `var Ok(hhea) = hhea_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-008 | `lang/libs/font/src/ttf.ch:309` | `find_table` result is only destructured in the `Ok` branch | Line 308 `if(os2_result is Result.Ok)`, line 309 `var Ok(os2) = os2_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-009 | `lang/libs/font/src/ttf.ch:339` | `find_table` result is only destructured in the `Ok` branch | Line 338 `if(maxp_result is Result.Ok)`, line 339 `var Ok(maxp) = maxp_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-010 | `lang/libs/font/src/ttf.ch:352` | `find_table` result is only destructured in the `Ok` branch | Line 351 `if(os2_result is Result.Ok)`, line 352 `var Ok(os2b) = os2_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-011 | `lang/libs/font/src/ttf.ch:363` | `head2` is only destructured in the `Ok` branch | Line 362 `if(head2 is Result.Ok)`, line 363 `var Ok(head3) = head2` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-012 | `lang/libs/font/src/ttf.ch:515` | `cmap` error is returned before the `Ok` binding | Line 514 `if(cmap_result is Result.Err) { return 0 }`, line 515 `var Ok(cmap) = cmap_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-013 | `lang/libs/font/src/ttf.ch:663` | `hmtx` error is returned before the `Ok` binding | Lines 661-663: `if(hmtx_result is Result.Err) { return Err(...) }`, then `var Ok(hmtx) = hmtx_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-014 | `lang/libs/font/src/ttf.ch:669` | `hhea` is only destructured in the `Ok` branch | Line 668 `if(hhea_result is Result.Ok)`, line 669 `var Ok(hhea) = hhea_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-015 | `lang/libs/font/src/ttf.ch:1009` | `glyph` is only destructured in the `Ok` branch | Line 1008 `if(glyph_result is Result.Ok)`, line 1009 `var Ok(glyph_id) = glyph_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-016 | `lang/libs/font/src/ttf.ch:1012` | `metrics` is only destructured in the `Ok` branch | Line 1011 `if(metrics_result is Result.Ok)`, line 1012 `var Ok(metrics) = metrics_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-017 | `lang/libs/image/src/bmp.ch:14` | `read_result` error is returned before the `Ok` binding | Lines 11-14: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-018 | `lang/libs/image/src/png.ch:626` | `zlib` error is returned before extracting `Err` | Line 625 `if(zlib_result is Result.Err)`, line 626 `var Err(e) = zlib_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-019 | `lang/libs/image/src/png.ch:712` | `read_result` error is returned before the `Ok` binding | Lines 709-711: `if(read_result is Result.Err) { return Err(...) }`, then line 712 `var Ok(data) = read_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-020 | `lang/libs/image/src/png.ch:832` | `def_result` error is returned before the `Ok` binding | Lines 829-831: `if(def_result is Result.Err) { return Err(...) }`, then line 832 `var Ok(def_len) = def_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-021 | `lang/libs/image/src/png.ch:911` | `def_result` error is returned before the `Ok` binding | Lines 908-910: `if(def_result is Result.Err) { return Err(...) }`, then line 911 `var Ok(def_len) = def_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-022 | `lang/libs/image/src/ppm.ch:12` | `read_result` error is returned before the `Ok` binding | Lines 9-12: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-023 | `lang/libs/image/src/ppm.ch:72` | `width` error is returned before the `Ok` binding | Lines 60-63: `if(width is Result.Err) { return Err(...) }`, then line 72 `var Ok(w) = width` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-024 | `lang/libs/image/src/ppm.ch:73` | `height` error is returned before the `Ok` binding | Lines 64-67: `if(height is Result.Err) { return Err(...) }`, then line 73 `var Ok(h) = height` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-025 | `lang/libs/image/src/ppm.ch:90` | `max_val` error is returned before the `Ok` binding | Lines 68-70: `if(max_val is Result.Err) { return Err(...) }`, then line 90 `var Ok(mv) = max_val` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-026 | `lang/libs/image/src/ppm.ch:99` | All three channel parses are checked before the `Ok` bindings | Lines 96-98 check `r`, `g`, and `b` for `Result.Err` and return, then lines 99-101 destructure Ok | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-027 | `lang/libs/image/src/ppm.ch:100` | All three channel parses are checked before the `Ok` bindings | Lines 96-98 check `r`, `g`, and `b` for `Result.Err` and return, then lines 99-101 destructure Ok | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-028 | `lang/libs/image/src/ppm.ch:101` | All three channel parses are checked before the `Ok` bindings | Lines 96-98 check `r`, `g`, and `b` for `Result.Err` and return, then lines 99-101 destructure Ok | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-029 | `lang/libs/image/src/safe.ch:18` | `fs::read` error is returned before the `Ok` binding | Lines 15-17: `if(read is Result.Err) { return Err(...) }`, then line 18 `var Ok(data) = read` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-033 | `lang/libs/image/src/safe.ch:89` | `extension()` is `Some` before the `Some` binding | Lines 86-88 `if(ext_path is Option.None) { return Err(...) }`, then line 89 `var Some(ext_buf) = ext_path` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-034 | `lang/libs/image/src/safe.ch:104` | `encoded` error is returned before extracting `Err` | Lines 102-104: `if(encoded is Result.Err) { var Err(e) = encoded; return Err(e) }` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-035 | `lang/libs/image/src/safe.ch:107` | `encoded` error is returned before the `Ok` binding | Lines 102-105 return on `encoded is Result.Err`; line 107 then destructures the remaining `Ok` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-038 | `lang/libs/window/src/safe.ch:189` | `window_create` error is returned before extracting `Err` | Lines 187-189: `if(created is Result.Err) { var Err(err) = created; return Err(err) }` | `lang/tests/ui_probe/window_probe/src/main.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-039 | `lang/compiled/ui_probe/window1/src/main.ch:7` | `Window.new` error is returned before the `Ok` binding | Lines 5-7: `if(c is Result.Err) { ... return 0 }`, then `var Ok(w) = c` | `lang/tests/ui_probe/window_probe/src/main.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |

The audit commands below scan `lang/libs/ui*` plus the transitive UI
dependencies `font`, `image`, and `window` for `panic`/`unreachable`/trap sites,
and the UI tree for unchecked access (`unchecked`/`take_unchecked`/
`get_unchecked`) and raw-pointer patterns in safe paths. P1.13 removed the only
unchecked access in the UI library (`semantics.ch` string escaping) rather than
whitelisting it; P5.9 replaced the last unchecked access in the UI tests
(`lang/tests/ui/src/semantics.ch`) with a checked `Some` binding.

```bash
./scripts/ui-lint.sh
./scripts/ui-lint.sh --fixtures
./scripts/ui-lint.sh --json
```

The fault-injection suite exercises callback, allocation/OOM, font/image decode,
layout, stale identity, protocol and missing-resource failures; all must return
a typed value or error card without reaching an abort.
