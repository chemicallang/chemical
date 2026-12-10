# P6.3 — Fuzzers and sanitizer campaign (bounded)

**Packet:** P6.3 · **State:** review · **Date:** 2026-12-11
**Branch:** `main` · **Commit:** `7b046b888` · tag `ui-P6.3` · **Head during run:** `a67a50d55` + harnesses
**Scope:** Linux/headless UI plus the real GTK debug server. Not a 24h campaign.

## Result

`scripts/ui-fuzz.sh` ran a bounded, fixed-seed campaign for **1198 s (19m58s)**,
including builds. Every recorded check passed (0 failures, 0 blocked). This is
**not** the required 24h campaign, so P6.3 stays `review`.

```text
iterations: windows=1024 keys=1024 text=1500 atlas=500 image=500
debug cases: protocol=143 (+32 corpus) state=118 (+33 corpus)
             path=79 transport=3
TCC fuzz 151.7s, LLVM fuzz 321.0s, ASAN fuzz 321.7s
TCC/LLVM regressions windows/edit/ime/atlas/state/safety PASS
debug probe under ASAN 87.2s PASS; TSAN 4.2s clean
oom-high-cap (256 MiB RLIMIT_AS) PASS; oom-low-cap (96 MiB) PASS rc=0
```

**Log correction.** The first summary revision classified the low-cap OOM
probe as `INFO`/finding even though the child exited 0. The raw
`logs/oom-low-cap.log` shows `ui fuzz PASS`; `scripts/ui-fuzz.sh` now treats
`rc=0` as PASS, and `summary.txt`/`summary.json` record `findings=0` with a
`log_correction` note. No test result changed.

## New harnesses

`lang/tests/ui/src/fuzz.ch` (`--filter fuzz`) covers:

- window create/destroy/close/focus churn and the 16-window live limit,
  including closed-slot reuse without stale-id aliasing and stale/forged focus
  as a no-op;
- NodeId/Key generation, arena reuse, stale/forged ids, collision checks;
- text editing/IME fuzz: UTF-8, max-length clipping, preedit ranges, caret
  bounds, secure buffers;
- glyph-atlas eviction and zero-page invariants;
- image-cache churn, dedup, release and budget invariants.

`scripts/ui_debug_probe.py` extends the real GTK TCP/NDJSON probe with protocol,
transport, malformed state.restore and capture path/symlink traversal corpora.
Corpora are under `lang/tests/ui/fuzz/corpus/`. `scripts/ui-fuzz.sh` and
`scripts/ui-safety.sh --fuzz` reproduce the campaign.

## Findings fixed

- `UiCtx.open_window` counted closed registry rows, so 16 create/close cycles
  exhausted capacity. Closed rows are now reused with a bumped generation.
- `UiCtx.focus_window` cleared every entry's focus when given a stale/forged id
  and left `focused_window()` pointing at an unfocused id. It now returns
  without mutating when the target is not live.
- `max_len` clipping cut at raw byte offsets and could split a UTF-8 sequence.
  Clipping now uses grapheme-cluster boundaries in both `edit_replace` and
  `edit_set_text`.
- IME preedit selection/caret is validated against the normalized preedit.
- zero-page `GlyphAtlas` construction is clamped to a valid page configuration
  so `pages <= max_pages` holds.
- `capture.start` accepted a regular file as a capture directory because
  `create_dir_all` treats an existing file as success. Capture start now checks
  that the root and final component are real directories.
- regression assertions added in `windows.ch`, `edit.ch`, `ime.ch`, `atlas.ch`.

## Honest limits

- No 24h campaign; this is a bounded fixed-seed run, not coverage-guided fuzzing.
- The corpus is small and not libFuzzer/AFL-integrated; no automatic crash triage.
- GTK/Pango/fontconfig leak detection remains blocked; ASAN uses
  `detect_leaks=0` and RSS is only checked by the existing safety long-run.
- Debug protocol/state/path fuzz remains single-client/native-TCP; no concurrent
  clients, WebSocket/WASM relay, or transport abstraction.
- Window/timer fuzz is the headless registry plus the deterministic animation
  clock; native GTK window/timer creation and destruction are not fuzzed.
- No Windows/macOS/JVM/WASM host or GPU fault injection.
- TSAN covers the M6 smoke module only, not the full compiler/thread suite.
- TCC has no sanitizer instrumentation; TCC coverage is functional only.
- UI-PANIC remains a source-level heuristic, not a compiler-enforced effect.
- The low-cap OOM probe completes at 96 MiB; it does not force an allocation
  failure, so the allocation-failure error path is not proven.

## Verification

All 25 recorded campaign checks PASS (0 failures, 0 blocked), plus `ui-lint`,
`--fixtures`, API index, catalog, and `ui-verify` on the resulting tree.
Logs and `summary.json` are in `logs/`; the campaign output is
`logs/summary.txt`.
