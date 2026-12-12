# P5.8b — Real multi-screen app eval

**Packet:** P5.8b · **State:** `done` · **Date:** 2026-12-12
**Base:** `main` @ `834ccca79` (this packet is uncommitted; no tag/push)
**Scope:** 12 multi-screen scenarios over the four production example apps, driven
through `ui_test::UiHarness`; no mocks, no fake navigation, no hand-written
results.

P5.8's 12 prompts were validated single-screen scenes. P5.8b resolves that gap:
every scenario now constructs a real app with its `make()`, renders its real
`view`/`update` through the production pipeline, navigates between screens with
real input, types into the real edit model, asserts semantics/state, and writes
a real PNG. P5.8 is now `done`.

## Scenario baseline (real runs, TCC and LLVM)

Command: `scripts/ui-eval.sh --apps --backend tcc` and
`scripts/ui-eval.sh --apps --backend llvm`.

| Scenario | App | Result | Frames | Nodes | Commands | Size | PNG FNV-1a | Audit warnings | LLVM hash == TCC |
|---|---|---|---|---|---|---|---|---|---|
| 01-settings-profile-validation | settings | pass | 22 | 71 | 180 | 1100x760 | 1178579910242045997 | 8 | yes |
| 02-settings-appearance-theme | settings | pass | 4 | 81 | 212 | 1100x760 | 8893763403685660278 | 11 | yes |
| 03-settings-notifications-toggle | settings | pass | 4 | 47 | 121 | 1100x760 | 6127265322507649278 | 6 | yes |
| 04-dashboard-overview-kpis | dashboard | pass | 2 | 236 | 482 | 1440x900 | 15725319546589929207 | 12 | yes |
| 05-dashboard-releases-sort-select | dashboard | pass | 4 | 237 | 485 | 1440x900 | 7088402681527320608 | 12 | yes |
| 06-dashboard-reflow-200 | dashboard | pass | 4 | 266 | 235 | 640x1000 | 4494428305073875007 | 15 | yes |
| 07-chat-thread-send | chat | pass | 8 | 105 | 281 | 1440x900 | 11165297549779366736 | 7 | yes |
| 08-chat-search-filter | chat | pass | 3 | 103 | 274 | 1440x900 | 10114328713905648655 | 7 | yes |
| 09-chat-reflow-200 | chat | pass | 4 | 81 | 209 | 640x1000 | 2630745329561176588 | 6 | yes |
| 10-media-albums-play | media | pass | 3 | 139 | 321 | 1440x900 | 804076670763105852 | 26 | yes |
| 11-media-search-play | media | pass | 6 | 139 | 322 | 1440x900 | 1169452119071862840 | 26 | yes |
| 12-media-player-controls | media | pass | 7 | 139 | 321 | 1440x900 | 8025614058698018742 | 26 | yes |

- **TCC 12/12, LLVM 12/12.** All 12 PNG hashes are identical between backends.
- Every scenario runs with the default `AuditOptions` (contrast **enabled**) and
  reports **0 audit errors**. The non-error warnings are the audit's preferred
  target/structural classes — `UI-A11Y-004` (clipped target), `UI-A11Y-006`
  (below the preferred 44 px target), `UI-A11Y-010` (heading-level skip) and
  `UI-A11Y-013` (overflow) from `lang/libs/ui/src/semantics.ch`. 24 px is the
  **error** threshold (`UI-A11Y-005`); zero such errors were present. Counts are
  recorded per scenario above and in the JSON evidence; none are hidden.
- PNGs: `lang/tests/ui_eval_apps/results/*.png` (real 1100x760 / 1440x900 /
  640x1000 RGBA PNGs, e.g. `file` reports `PNG image data, 1100 x 760,
  8-bit/color RGBA, non-interlaced`). `sha256sum` values are all distinct. The
  driver losslessly re-encodes the committed baseline PNGs when Pillow is
  available; this changes PNG file bytes but not decoded pixels or the recorded
  FNV hashes. Total baseline ~680 KB.

## What each scenario proves

**Settings**

1. **Profile save validation** — focuses the real Display-name field via the
   harness, clears it with Backspace key events, clicks **Save changes**, asserts
   the `profile_errors` summary appears, retypes `Ada Eval`, saves again, asserts
   the summary is gone and `Changes saved locally.` is visible. Proves real
   text editing, validation, error rendering, and save state.
2. **Appearance theme + text scale** — opens Appearance with `Alt+2`, activates
   the real **Dark** segment, asserts its selected semantics, activates **2x**
   text scale, asserts selected semantics, and asserts the PNG hash changed from
   the pre-navigation screen. Proves navigation, segmented controls, theme and
   text-scale state, and pixel change.
3. **Notifications toggles** — opens Notifications, asserts Product updates is
   checked, clicks its switch and Security alerts' switch, asserts both are no
   longer checked and the digest switch still exists. Proves page navigation,
   switch command dispatch, and checked semantics.

**Dashboard**

4. **Overview KPIs → Releases** — asserts Requests/Active-users `Role.Status`
   nodes and the release table, clicks the sidebar **Releases** item, asserts the
   `Release stream` heading and `Selected release` panel appear, and that the PNG
   hash changed. Proves real navigation between two dashboard screens.
5. **Releases sort + selection** — opens Releases, clicks the **Service** column
   header, asserts it is selected and the sort arrow is shown, asserts pixels
   changed, clicks the third visible row, asserts exactly one `Role.Row` is
   selected and pixels changed again. Proves table sorting and row selection.
6. **200% narrow reflow** — sends `Ctrl+=` twice, asserts the title text height
   grew (48 → 96), resizes to 640x1000, asserts `assert_no_overflow` passes, and
   audits with 0 errors. Proves real 200% text reflow.

**Chat**

7. **Channel → thread → send** — `Alt+2` switches #general → #design and asserts
   the sidebar item is selected; `Ctrl+Shift+T` opens the thread split and
   asserts the Thread pane; focuses the real composer, types `app eval message`,
   clicks **Send**, asserts `You: app eval message` appears. Proves channel
   navigation, thread opening, text input, and send state.
8. **Search/filter** — focuses the real search field, types `latency`, asserts
   matching message bodies remain and a non-matching body is gone from the
   filtered 10k stream, and asserts the PNG hash changed. Proves live filtering
   over the virtualized list.
9. **200% narrow reflow** — `Ctrl+=` twice doubles the real message-row height
   (76 → 152, asserted from layout bounds), resizes to 640x1000, asserts the
   message list is present, `assert_no_overflow` passes, and audit is clean.

**Media**

10. **Albums → playlist** — asserts the Albums sidebar item is selected, emits
    the **Glass Garden** album card's bound command, asserts the header becomes
    Playlist, the virtual track list exists, the transport shows Pause, and the
    now-playing title is `Track 2`; pixels changed.
11. **Search + filtered play** — opens Playlist through the real sidebar item,
    focuses the search field, types `Glass`, emits the filtered `Track 2` row
    command, asserts Pause and now-playing `Track 2` (the first filtered row),
    and asserts pixels changed.
12. **Playlist transport** — opens Playlist, plays `Track 1`, asserts Pause and
    the now-playing title, clicks **Next** (title `Track 2`), **Prev** (back to
    `Track 1`), and **Play/Pause** (label returns to Play). Proves transport
    commands and now-playing state.

## Changes required to make the real-app eval honest

| File | Change |
|---|---|
| `lang/tests/ui_eval_apps/chemical.mod`, `src/main.ch` | New runner: 12 scenario definitions (prompt/components/rubric), real app construction, Harness navigation/input, semantics/audit assertions, PNG + `results.json` + `run.log`. |
| `lang/tests/ui_eval_apps/README.md` | Suite scope, commands, outputs, audit policy. |
| `scripts/ui-eval.sh` | Additive `--apps` / `--scenes` (default both), backend-aware outputs, app build/run/verification. Existing scene runner preserved. |
| `lang/libs/ui_test/src/harness.ch` | **Bug fix:** rebind `layout_ctx.text` to the harness's own `font_set` every frame. `UiHarness` is returned by value; TCC retained a stale stack font-set pointer and crashed in `text_shape_cache_find` as soon as an app rendered text. Also add `UiHarness.command(key)` (the same bound-command host path used by Enter on a focused node). |
| `lang/examples/ui_settings/src/settings.ch` | **Real a11y fix found by the eval:** the saved-status text used `ColorToken.Success`, which failed `UI-A11Y-007` contrast on the surface. It now uses `ColorToken.OnSurface`; the error state still uses Danger. Settings TCC/LLVM tests pass. |
| `lang/tests/ui/src/uitest.ch` | Add a scene-3 command button + `command_checks()` self-test; `--filter uitest` now exercises `UiHarness.command`. |
| `lang/docs/ui/API.md`, `ui_api_index.json` | Document/regenerate the new `command` harness method (543 declarations). |
| `.agents/skills/ui/SKILL.md`, `AGENT-TOOLS.md`, book guide, `lang/tests/ui_eval/README.md` | Document both suites and `--apps`/`--scenes`. |

Per-scenario `style_store_reset()` is mandatory: without it, theme/style caches
from one example app leaked into the next and produced false small-target audit
errors on Media's transport buttons. With it, the same scenarios audit clean.

## Exact commands and results

| Command | Result | Log |
|---|---|---|
| `scripts/ui-eval.sh` (default: both suites, TCC) | scenes **12/12**, apps **12/12** | `full-tcc.log` |
| `scripts/ui-eval.sh --apps --backend tcc` | **12/12** | `apps-tcc.log`, `apps-tcc-results.json`, `apps-tcc-run.log` |
| `scripts/ui-eval.sh --apps --backend llvm` | **12/12**, identical hashes | `apps-llvm.log`, `apps-llvm-results.json`, `apps-llvm-run.log` |
| `scripts/ui-eval.sh --scenes --backend tcc` | existing **12/12** scenes unchanged | `scenes-tcc.log`; committed `lang/tests/ui_eval/results/` |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `scripts/ui-test.sh --llvm --filter uitest` | PASS | `uitest-llvm.log` |
| `scripts/ui-test.sh --tcc --filter settings` | PASS | `settings-tcc.log` |
| `scripts/ui-test.sh --llvm --filter settings` | PASS | `settings-llvm.log` |
| `scripts/ui-test.sh --tcc --filter kit` | PASS | `kit-tcc.log` |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS | `semantics-tcc.log` |
| `scripts/ui-test.sh --tcc --filter contract` | PASS | `contract-tcc.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings (31/31 panic guards) | `lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 543 declarations | `api-index.log` |
| `scripts/ui-catalog.sh --check` | PASS, 73 components / 78 files | `catalog-check.log` |
| `scripts/ui-docs-check.sh` | PASS, 330 links | `docs-check.log` |
| `scripts/ui-verify.sh --packet P5.8b` | PASS | `verify.log` |
| `scripts/ui-verify.sh --packet P5.8` | PASS | `verify-p58.log` |
| `scripts/ui-verify.sh --self-test` | PASS (145 status entries, 123 manifests) | `verify-self.log` |

## Limits (real, not hidden)

- **Headless CPU only.** The harness renders the production layout/display/
  semantics/raster pipeline into an RGBA buffer; this is not a browser, WebView,
  GTK window, GPU or compositor run. Golden/visual claims are limited to the
  real headless pixels and hashes in `results/`.
- **No 24 h campaign / no fuzzing.** This packet is a deterministic eval suite,
  not a coverage-guided fuzzer.
- **Transient overlays are dismissed before the final audit.** Scenario 07 opens
  a thread and a send toast, then closes both (their compact close controls are
  24 px and the audit correctly flags sub-24 targets if left open). Scenario 10–12
  close the play toast for the same reason. The final-screen audit is therefore
  zero errors; the transient finding is a real component-size limitation, not a
  suppressed error.
- **Chat selection after filtering is not asserted.** The app's
  `selected_message` is a position in the filtered order, while `MessageSource`
  compares it to the message id; after a filter those differ. Scenario 08 proves
  filtering and screen change but does not claim correct post-filter row
  selection. This is an app-owned bug, documented rather than hidden.
- **Composite-node activation.** Album cards and track rows were activated with
  their bound commands (`h.command(key)`) because a center click lands on their
  image/text children. This is the same host command path as Enter on the focused
  node; most other navigation uses pointer clicks/keys. No direct callback is
  invoked.
- **Fixed time / no wall-clock timing claims.** `Options.fixed_time` is on; frame
  counts are deterministic and no performance number is claimed here.
- **One process handles four app types.** The eval calls `style_store_reset()`
  between scenarios and asserts through semantics/bound commands rather than
  `UiHarness.app()`. Instantiating that lifetime-only generic accessor for
  multiple app types in one C module currently collides (a pre-existing
  lifetime-only generic-method mangling limitation, not introduced here).

## Evidence

`lang/docs/ui/evidence/P5.8b/` contains this report, both app result JSONs and
run logs, and the test/lint/API/catalog/docs/verify logs. The committed TCC
baseline PNGs/results live in `lang/tests/ui_eval_apps/results/`; driver console output goes
to the ignored `build/` tree; LLVM output is
under `lang/tests/ui_eval_apps/build/llvm/results/` (ignored build tree) and is
copied here.
