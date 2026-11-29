# P2.4a — text editing core and IME state

**Status:** P2.4a editing/IME core green; **P2.4b display caret/selection and host IME integration pending**.
**Date:** 2026-11-29
**Branch:** `feature/ui-v1`
**P2.3 committed:** `e653da904`
**No commit:** this checkpoint is uncommitted.

## Implemented

- `lang/libs/ui/src/edit.ch`: owned UTF-8 buffer with strict validation, CRLF
  normalization, cluster-safe caret/selection, insertion/replacement,
  backspace/delete, word/line navigation, select word/line/all, undo/redo
  bounded history, max length, read-only and secure snapshots.
- `TextEditState`/`ImeComposition`/`Range`/`ImeTestEvent` types.
- `UiCtx.set_text`, `text_state`, `set_selection`, `select_all`, `set_secure`,
  `ime`, clipboard, and key/text routing; headless TextInput/KeyDown updates are
  applied before app update.
- IME preedit/candidate/commit/cancel; stale commit rejection; no commit on
  cancel; no text mutation during preedit.
- Secure snapshot masks plaintext with `••••`; raw text is only available through
  the internal test API.
- No host IME and no GTK IME bridge, as specified.

## Edit / IME matrix

| Check | Result |
|---|---|
| ASCII insert/replace/backspace/delete | PASS |
| Undo/redo | PASS |
| Combining mark `e` + U+0301 deleted as one cluster | PASS |
| Emoji ZWJ family deleted as one cluster | PASS |
| Word left/right, select word/line | PASS |
| CRLF → LF; invalid overlong UTF-8 rejected | PASS |
| Max length, read-only, secure masking | PASS |
| IME preedit leaves text untouched | PASS |
| IME commit replaces range and sets caret | PASS |
| IME cancel leaves text untouched | PASS |
| Stale IME commit rejected | PASS |
| Headless TextInput routes to edit state | PASS (`abc` + `X`) |

No caret/selection PNG is claimed; display integration is P2.4b.

## Performance

5-run LLVM `release_fast` edit test, 100,000-character buffer:

| Work | p50 | p95 |
|---|---:|---:|
| 100 insert+backspace cycles | **447.4 ms** | 466.6 ms |
| 50 undo+redo cycles | **0.86 ms** | 0.93 ms |

TCC functional: ~4.07 s typing / ~0.10 s undo-redo. No budget is claimed; the
buffer operations currently copy the full buffer.

## Verification

- `--tcc --filter edit` / `text_edit`: PASS.
- `--llvm --filter edit`: PASS.
- `--llvm --release --filter edit`: PASS.
- `--llvm --sanitize=address --filter edit`: PASS, no LeakSanitizer.
- Full TCC UI suite: PASS.
- `ui-lint`: 0 findings; API index: 438 unchanged.

## Remaining / blockers

- **P2.4b:** caret/selection/composition display in headless/GTK, real caret
  blink timing (data-only), text-field component, host IME (P3.5), GTK IME.
- No full UAX #29 word/grapheme tables; emoji ZWJ/combining subset only.
- No bidi/Arabic/Indic editing behavior.
- Clipboard is in-memory only; no OS clipboard bridge.
- Buffer replacement is O(n); performance not gated/optimized yet.
- macOS/Windows host editing/IME remains BLOCKED on this Linux host.
