# P2.5b Windows text/font backend — follow-up hardening

**State:** implemented and tested on a real Windows host (uncommitted work in
`C:\Users\ACER\AppData\Local\Temp\opencode\wt-windows-text`, branch
`ui/windows-text`).
**Raw final test output:** `logs/run.log` (`UI WINDOWS TEXT PASS`, exit 0).

## What changed in this follow-up

- `lang/libs/ui/win/directwrite.ch`:
  - Added pure-Chemical `dw_layout_ok()` x64 ABI guard checking `sizeof` /
    `offsetof` for `DwGuid`, `DwScriptAnalysis`, `DwGlyphMetrics`,
    `DwFontMetrics`, `DwGlyphOffset`, `DwFontFeature`,
    `DwTypographicFeatures`, `DwIfaceVtbl`/`DwIface`, `DwTextSource`,
    `DwTextSink`, `DwTextSourceVtbl`, `DwTextSinkVtbl`, `DwFactoryVtbl`,
    `DwFactory`, `DwAnalyzerVtbl`, `DwAnalyzer`.
  - `dw_ensure`/`dw_available`/`dw_bidi_available` reject calls when the guard
    fails; availability reports typed unavailable instead of risking a bad
    call frame.
  - Hardened `IDWriteTextAnalyzer::AnalyzeScript` sink: records all script
    ranges, prefers ranges containing a strong character (non-neutral) over
    COMMON/neutral ranges, and chooses the longest strong range. Verified with
    `"،مرحبا"` (leading Arabic comma in the same DirectWrite run) and
    `"  مرحبا"` (leading spaces).
  - Implemented `dw_bidi_reorder` using
    `IDWriteTextAnalyzer::AnalyzeBidi` (`SetBidiLevel` resolved levels per
    UTF-16 unit), mapped to logical codepoints, then UAX #9 L2 reordering to
    produce `BidiResult` maps (`codepoints`, `visual`,
    `logical_to_visual`, `visual_to_logical`, `levels`, `available=true`).
  - `dw_bidi_available()` probes `AnalyzeBidi` on a small run and caches the
    result; DirectWrite caps (`shaper_caps`) report `bidi=true` only when the
    probe and layout guard succeed.
- `lang/libs/ui/src/directwrite.ch`:
  - Public `directwrite_layout_ok()`, `directwrite_bidi_available()`,
    `directwrite_bidi_reorder()` facade; `directwrite_available()` checks the
    layout guard first; blocked reason distinguishes layout-guard failure.
- `lang/libs/ui/posix/directwrite_stub.ch`:
  - POSIX stubs for the new facade (`dw_layout_ok=true`,
    `dw_bidi_available=false`, unavailable `dw_bidi_reorder`), keeping POSIX
    paths compile-clean and unchanged.
- `lang/libs/ui/src/shaper.ch`:
  - `shaper_caps(DirectWrite/Auto)` adds `bidi=true` only when DirectWrite
    bidi is verified available.
  - `bidi_reorder()` routes through DirectWrite when available + verified
    (returns its `BidiResult`); otherwise the existing POSIX FriBidi path runs
    unchanged (also used as Windows fallback when FriBidi DLL is present).
- `lang/tests/ui_windows_text/src/main.ch`:
  - Added layout guard assertions/marker, bidi tests (Latin+Arabic and
    Latin+Hebrew LTR visual order/levels/maps, RTL-base paragraph, mixed
    Latin+Arabic+Hebrew inverse maps, caret mapping),
    AnalyzeScript-hardening shaping tests (leading punctuation/space),
    forced-unavailable bidi fallback test.

## Exact command and result

```powershell
.\cmake-build-debug\Compiler.exe lang/tests/ui_windows_text/chemical.mod -o lang/tests/ui_windows_text/test.exe --mode debug_complete --assertions --no-cache
.\lang\tests\ui_windows_text\test.exe
```

`UI WINDOWS TEXT PASS` (exit 0). Key new markers in `logs/run.log`:

```text
ui_windows_text directwrite layout_ok=1 available=1 bidi=1 caps k=1 l=1 c=1 f=1 b=1
ui_windows_text directwrite lead_punct glyphs=6 gids=2247(cl=10) 3623(cl=8) 2256(cl=6) 2828(cl=4) 2287(cl=2) 2296(cl=0)
ui_windows_text directwrite lead_space glyphs=7 width=38.047 gids=3(cl=0) 3(cl=1) 2247(cl=10) 3623(cl=8) 2256(cl=6) 2828(cl=4) 2287(cl=2)
ui_windows_text bidi forced_unavailable available=0 fribidi=0
ui_windows_text bidi arabic_ltr visual=61 62 63 627 628 62d 631 645 levels=00011111 l2v3=7 l2v7=3 caret3=7 caret11=3
ui_windows_text bidi hebrew_ltr visual=61 62 63 5dd 5d5 5dc 5e9 levels=0001111
ui_windows_text bidi arabic_rtl_base visual=627 628 62d 631 645 61 62 63 levels=22211111
ui_windows_text bidi mixed_ok codepoints=16 l2v8=13 v2l8=13
UI WINDOWS TEXT PASS
```

Also cross-translated all modules for `--target x86_64-unknown-linux-gnu`
(only final link fails because no Linux linker is installed on this host); no
typecheck/parser/symres errors in the POSIX paths.

## Remaining limitations

- `IDWriteTextAnalyzer::AnalyzeScript` returns one script analysis for a run;
  when a single run contains multiple strong scripts, the longest strong range
  wins (the Auto run splitter normally separates scripts by script tag first).
- `bidi_reorder` on Windows uses DirectWrite `AnalyzeBidi` + UAX #9 L2; it is
  not a general rich-text bidi paragraph engine (no paired-bracket mirroring
  or line-level reordering policy beyond the returned character maps).
- Windows FriBidi DLL was not present on this host, so the Windows FriBidi
  fallback path was exercised only as the unavailable typed fallback.
