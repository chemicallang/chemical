# P6.3 — Fuzzers and sanitizer campaign (bounded)

**Packet:** P6.3 · **State:** review · **Date:** 2026-12-11
**Branch:** `main` · **Commit:** `7b046b888` · tag `ui-P6.3` · **Head during run:** `a67a50d55` + harnesses
**Scope:** Linux/headless UI plus the real GTK debug server. Not a 24h campaign.

## Result

`scripts/ui-fuzz.sh` ran a bounded, fixed-seed campaign for **1198 s (19m58s)**,
including builds. Every recorded check passed; one OOM child was bounded and is
documented rather than counted as a failure. This is **not** the required 24h
campaign, so P6.3 stays `review`.

```text
iterations: windows=1024 keys=1024 text=1500 atlas=500 image=500
debug cases: protocol=143 (+32 corpus) state=118 (+33 corpus)
             path=79 transport=3
TCC fuzz 151.7s, LLVM fuzz 321.0s, ASAN fuzz 321.7s
TCC/LLVM regressions windows/edit/ime/atlas/state/safety PASS
debug probe under ASAN 87.2s PASS; TSAN 4.2s clean
oom-high-cap PASS; oom-low-cap INFO (bounded child terminated)
```

## New harnesses

`lang/tests/ui/src/fuzz.ch` (`--filter fuzz`) covers:

- window create/destroy/close/focus churn and the 16-window limit, including
  stale focus clearing;
- NodeId/Key generation, arena reuse, stale/forged ids, collision checks;
- text editing/IME fuzz: UTF-8, max-length clipping, preedit ranges, caret
  bounds;
- glyph-atlas eviction and zero-page invariants;
- image-cache churn.

`scripts/ui_debug_probe.py` extends the real GTK TCP/NDJSON probe with protocol,
transport, malformed state.restore and capture path/symlink traversal corpora.
Corpora are under `lang/tests/ui/fuzz/corpus/`. `scripts/ui-fuzz.sh` and
`scripts/ui-safety.sh --fuzz` reproduce the campaign.

## Findings fixed

- window-capacity churn now clears stale focus when a window is evicted;
- `max_len` clipping now cuts at grapheme/UTF-8 cluster boundaries, never in the
  middle of a codepoint;
- IME preedit selection/caret is validated against the normalized preedit;
- zero-page atlas construction is clamped to a valid page configuration;
- capture-root start on a regular file is rejected;
- regression assertions added in `windows.ch`, `edit.ch`, `ime.ch`, `atlas.ch`
  and the font safe-API test.

## Honest limits

- No 24h campaign; this is a bounded fixed-seed run, not coverage-guided fuzzing.
- GTK/Pango/fontconfig leak detection remains blocked; RSS is used as a proxy.
- Debug protocol/state fuzz remains single-client/native-TCP.
- No Windows/macOS/JVM/WASM host or GPU fault injection.
- TSAN covers the M6 smoke module only.
- UI-PANIC remains a source-level heuristic, not a compiler-enforced effect.

## Verification

All 25 recorded campaign checks PASS (0 failures, 0 blocked), plus `ui-lint`,
`--fixtures`, API index, catalog, and `ui-verify` on the resulting tree.
Logs and `summary.json` are in `logs/`; the campaign output is
`logs/summary.txt`.
