# P10.3 — Chat and Media demo readiness

**State:** done · **Date:** 2026-12-16 · **Base:** `45378858c` ·
**Commit:** `a869aa2f3` · **Tag:** `ui-P10.3`.

This packet combines the planned Chat and Media demo-readiness passes because
they share the same two search/header root causes and test-harness changes.

## Native GTK interaction tests

Added to `lang/tests/ui/src/gtk.ch` and registered as dedicated targeted filters:

| Test | Result |
|---|---|
| `chat_native` (`--filter chat_native`) | PASS — real sidebar channel click, search type `rel` + clear, composer type `ping` + Send toast, Ctrl+K palette query `des` → Design, Threads open, wheel scroll (`offset=200`), IBeam/Hand real GDK cursors |
| `media_native` (`--filter media_native`) | PASS — search type `Glass` filters to 1,667 rows with IBeam/Hand cursors; playlist/albums nav, favorite context menu, album play, Next, +10s seek, volume +5, Play/Pause toggles, wheel scroll, Ctrl+K palette open/Escape and Commands button open/Escape (`cmds=11`) |

Both native runs use real GTK/GDK dispatch helpers at scale 1 on a 1440×900
window so the complete page fits on the 1080p desktop; shared P3.9c scale-2
pointer/key/cursor tests remain the 2× device-scale coverage.

## Bugs fixed

- **Search click opened the command palette instead of focusing the field.**
  Chat and Media wired `TextInputProps.submit` to `CMD_SEARCH`; the field row
  command fires on pointer click. Both now pass an invalid submit command and
  keep palette access on Commands/Ctrl+K (matching Settings).
- **Typed search text was invisible and Clear never appeared.** Both apps
  passed `""` as the search field value instead of `search_query`; the
  controlled input displayed empty even while `app.search_query` updated.
  Both now pass `search_query.to_view()`.
- **Compact 2× header subtitle wrapped/clipped at the title width.** Chat and
  Media title columns lacked `Dim.Fill()`, constraining the subtitle to the
  title's intrinsic width. Both now give the title column fill width while the
  live badge stays right-aligned.
- Regenerated `lang/examples/ui_chat/screenshots/compact_200.png` and
  `lang/examples/ui_media/screenshots/compact_200.png`; all other captures were
  pixel-identical and not re-encoded. Updated `golden_hashes.ch`, corpus,
  report and reference gallery accordingly.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter chat` / `--llvm` | PASS | `logs/chat-tcc.log`, `chat-llvm.log` |
| `scripts/ui-test.sh --tcc --filter media` / `--llvm` | PASS | `logs/media-tcc.log`, `media-llvm.log` |
| `scripts/ui-test.sh --tcc --filter chat_tour` / `--llvm` | PASS | `logs/chat-tour-tcc.log`, `chat-tour-llvm.log` |
| `scripts/ui-test.sh --tcc --filter media_tour` / `--llvm` | PASS | `logs/media-tour-tcc.log`, `media-tour-llvm.log` |
| `scripts/ui-test.sh --tcc --filter chat_native` / `--llvm` | PASS | `logs/chat-native-tcc.log`, `chat-native-llvm.log` |
| `scripts/ui-test.sh --tcc --filter media_native` / `--llvm` | PASS | `logs/media-native-tcc.log`, `media-native-llvm.log` |
| `ui-lint`, `ui-api-index --check`, `ui-catalog --check`, `ui-docs-check --full`, `ui-verify --packet P10.3`, `ui-verify --self-test`, `ui_goldens.py check` | PASS | `logs/verification.log` |

## Limits

- Native tests use synthetic real GTK/GDK events through the production signal
  path (as in P3.9c/P10.1/P10.2); hardware pointer warping is not claimed.
- Full `*` suite was not rerun on the desktop after the earlier host/desktop
  interruption recorded in P10.2; all affected app, tour, native GTK and
  golden-manifest checks passed individually on TCC and LLVM.
- The media context menu shadow is the production Elevation.High shadow; no
  budget or test was lowered and no audio/network behavior was added.
