# Chemical UI — panic whitelist

**Status:** P5.9 reviewed. `lang/libs/ui*` has no `unreachable`/`panic` sites.
The transitive UI dependencies `font`, `image`, and `window` contain 38
`else unsafe { unreachable }` guards, plus one `ui_probe` guard. Each is listed
below with its same-function proof. A new or moved site is not suppressed: the
linter fails until it is removed or this table is updated with a fresh proof.

Every UI failure path is expected to return a typed `UiError`/library error and
degrade to a safe placeholder or the standard keyed error card. The runtime does
not catch a panic (Chemical has no unwinding), so an unguarded abort is a
release-blocking defect.

The table is parsed by `scripts/ui-lint.sh` (`UI-PANIC-003`). The parser requires
a concrete `path:line`, a mechanical proof, and a test/guard column; stale rows
whose line no longer contains a trap also fail the lint.

| ID | Callsite | Invariant | Mechanical proof | Test keeping it unreachable | Owner | Expiry | Approval |
|----|----------|-----------|------------------|-----------------------------|-------|--------|----------|
| UI-PANIC-003-001 | `lang/libs/font/src/safe.ch:31` | `fs::read` error is returned before the `Ok` binding | Lines 29-31: `if(read is Result.Err) { return Err(...) }`, then `var Ok(data) = read` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-002 | `lang/libs/font/src/ttf.ch:183` | `validate()` is checked before extracting its `Err` | Line 182 `if(check is Err)` guards the `var Err(e) = check` on line 183 | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-003 | `lang/libs/font/src/ttf.ch:189` | `validate()` is checked before extracting its `Err` | Line 188 `if(check is Err)` guards the `var Err(e) = check` on line 189 | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-004 | `lang/libs/font/src/ttf.ch:195` | `validate()` is checked before extracting its `Err` | Line 194 `if(check is Err)` guards the `var Err(e) = check` on line 195 | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-005 | `lang/libs/font/src/ttf.ch:223` | `read_result` error is returned before the `Ok` binding | Lines 221-223: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-006 | `lang/libs/font/src/ttf.ch:276` | `find_table` result is only destructured in the `Ok` branch | Line 275 `if(head_result is Result.Ok)`, line 276 `var Ok(head) = head_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-007 | `lang/libs/font/src/ttf.ch:288` | `find_table` result is only destructured in the `Ok` branch | Line 287 `if(hhea_result is Result.Ok)`, line 288 `var Ok(hhea) = hhea_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-008 | `lang/libs/font/src/ttf.ch:300` | `find_table` result is only destructured in the `Ok` branch | Line 299 `if(os2_result is Result.Ok)`, line 300 `var Ok(os2) = os2_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-009 | `lang/libs/font/src/ttf.ch:330` | `find_table` result is only destructured in the `Ok` branch | Line 329 `if(maxp_result is Result.Ok)`, line 330 `var Ok(maxp) = maxp_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-010 | `lang/libs/font/src/ttf.ch:343` | `find_table` result is only destructured in the `Ok` branch | Line 342 `if(os2_result is Result.Ok)`, line 343 `var Ok(os2b) = os2_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-011 | `lang/libs/font/src/ttf.ch:354` | `head2` is only destructured in the `Ok` branch | Line 353 `if(head2 is Result.Ok)`, line 354 `var Ok(head3) = head2` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-012 | `lang/libs/font/src/ttf.ch:506` | `cmap` error is returned before the `Ok` binding | Line 505 `if(cmap_result is Result.Err) { return 0 }`, line 506 `var Ok(cmap) = cmap_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-013 | `lang/libs/font/src/ttf.ch:654` | `hmtx` error is returned before the `Ok` binding | Lines 652-654: `if(hmtx_result is Result.Err) { return Err(...) }`, then `var Ok(hmtx) = hmtx_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-014 | `lang/libs/font/src/ttf.ch:660` | `hhea` is only destructured in the `Ok` branch | Line 659 `if(hhea_result is Result.Ok)`, line 660 `var Ok(hhea) = hhea_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-015 | `lang/libs/font/src/ttf.ch:1000` | `glyph` is only destructured in the `Ok` branch | Line 999 `if(glyph_result is Result.Ok)`, line 1000 `var Ok(glyph_id) = glyph_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-016 | `lang/libs/font/src/ttf.ch:1003` | `metrics` is only destructured in the `Ok` branch | Line 1002 `if(metrics_result is Result.Ok)`, line 1003 `var Ok(metrics) = metrics_result` | `lang/tests/libs/font/tests.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-017 | `lang/libs/image/src/bmp.ch:14` | `read_result` error is returned before the `Ok` binding | Lines 11-14: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-018 | `lang/libs/image/src/png.ch:626` | `zlib` error is returned before extracting `Err` | Line 625 `if(zlib_result is Result.Err)`, line 626 `var Err(e) = zlib_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-019 | `lang/libs/image/src/png.ch:712` | `read_result` error is returned before the `Ok` binding | Lines 710-712: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-020 | `lang/libs/image/src/png.ch:832` | `def_result` error is returned before the `Ok` binding | Lines 830-832: `if(def_result is Result.Err) { return Err(...) }`, then `var Ok(def_len) = def_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-021 | `lang/libs/image/src/png.ch:911` | `def_result` error is returned before the `Ok` binding | Lines 909-911: `if(def_result is Result.Err) { return Err(...) }`, then `var Ok(def_len) = def_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-022 | `lang/libs/image/src/ppm.ch:12` | `read_result` error is returned before the `Ok` binding | Lines 9-12: `if(read_result is Result.Err) { return Err(...) }`, then `var Ok(data) = read_result` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-023 | `lang/libs/image/src/ppm.ch:72` | `width` error is returned before the `Ok` binding | Lines 66-72: `if(width is Result.Err) { return Err(...) }`, then `var Ok(w) = width` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-024 | `lang/libs/image/src/ppm.ch:73` | `height` error is returned before the `Ok` binding | Lines 69-73: `if(height is Result.Err) { return Err(...) }`, then `var Ok(h) = height` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-025 | `lang/libs/image/src/ppm.ch:90` | `max_val` error is returned before the `Ok` binding | Lines 87-90: `if(max_val is Result.Err) { return Err(...) }`, then `var Ok(mv) = max_val` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-026 | `lang/libs/image/src/ppm.ch:99` | All three channel parses are checked before the `Ok` bindings | Lines 94-98 `if(r is Err or g is Err or b is Err) { return Err(...) }`, then lines 99-101 destructure Ok | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-027 | `lang/libs/image/src/ppm.ch:100` | All three channel parses are checked before the `Ok` bindings | Lines 94-98 `if(r is Err or g is Err or b is Err) { return Err(...) }`, then lines 99-101 destructure Ok | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-028 | `lang/libs/image/src/ppm.ch:101` | All three channel parses are checked before the `Ok` bindings | Lines 94-98 `if(r is Err or g is Err or b is Err) { return Err(...) }`, then lines 99-101 destructure Ok | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-029 | `lang/libs/image/src/safe.ch:18` | `fs::read` error is returned before the `Ok` binding | Lines 16-18: `if(read is Result.Err) { return Err(...) }`, then `var Ok(data) = read` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-030 | `lang/libs/image/src/safe.ch:57` | `validate()` is checked before extracting its `Err` | Line 56 `if(check is Result.Err)` guards `var Err(e) = check` on line 57 | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-031 | `lang/libs/image/src/safe.ch:63` | `validate()` is checked before extracting its `Err` | Line 62 `if(check is Result.Err)` guards `var Err(e) = check` on line 63 | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-032 | `lang/libs/image/src/safe.ch:69` | `validate()` is checked before extracting its `Err` | Line 68 `if(check is Result.Err)` guards `var Err(e) = check` on line 69 | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-033 | `lang/libs/image/src/safe.ch:80` | `extension()` is `Some` before the `Some` binding | Lines 77-79 `if(ext_path is Option.None) { return Err(...) }`, then line 80 `var Some(ext_buf) = ext_path` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-034 | `lang/libs/image/src/safe.ch:95` | `encoded` error is returned before extracting `Err` | Lines 93-95: `if(encoded is Result.Err) { var Err(e) = encoded; return Err(e) }` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-035 | `lang/libs/image/src/safe.ch:98` | `encoded` error is returned before the `Ok` binding | Lines 93-96 return on `encoded is Result.Err`; line 98 then destructures the remaining `Ok` | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-036 | `lang/libs/image/src/types.ch:223` | `validate()` is checked before extracting its `Err` | Line 222 `if(check is Result.Err)` guards `var Err(e) = check` on line 223 | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
| UI-PANIC-003-037 | `lang/libs/image/src/types.ch:242` | `validate()` is checked before extracting its `Err` | Line 241 `if(check is Result.Err)` guards `var Err(e) = check` on line 242 | `lang/tests/libs/image/safe_api_test.ch` | ui/P5.9 | 2027-06-01 | P5.9 parent review |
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
