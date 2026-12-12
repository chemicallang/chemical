# Multi-screen app eval (P5.8b)

Twelve scenarios (three per app) over the four production example libraries:

| App | Source | Scenarios |
|---|---|---|
| Settings | `lang/examples/ui_settings` | profile validation/save; Appearance theme + 2x text; Notifications toggles |
| Dashboard | `lang/examples/ui_dashboard` | Overview KPIs → Releases; table sort + row selection; 200% narrow reflow |
| Chat | `lang/examples/ui_chat` | #general → #design, thread + composer send; message search/filter; 200% narrow reflow |
| Media | `lang/examples/ui_media` | Albums → playlist playback; search + filtered play; Playlist transport |

Each scenario constructs the app with its real `make()`, drives it through
`ui_test::UiHarness` (real view → reconcile → layout → display → semantics),
navigates with real clicks / key events / bound commands, types into the real
edit model, asserts semantics + app-visible state, writes a real PNG, and
records results. It is not a mock scene and does not call app callbacks as a
navigation shortcut.

## Run

```bash
scripts/ui-eval.sh --apps                 # TCC build + run (committed baseline)
scripts/ui-eval.sh --apps --backend llvm  # LLVM build; writes build/llvm/results/
scripts/ui-eval.sh                        # both single-screen scenes and apps
```

Outputs (TCC):

- `results/results.json` — 12 scenario records: prompt, components, rubric,
  checks (frames/nodes/commands/size/FNV hash/audit errors+warnings), proof.
- `results/run.log` — runner log (written by the app-eval runner).
- `build/app-eval-console.log` (TCC) — driver stdout/stderr; ignored build tree.
- `results/<scenario>.png` — real headless RGBA PNG per scenario. When Pillow is
  available the driver losslessly re-encodes the committed baseline PNGs
  (pixels and recorded FNV hashes are unchanged; total baseline ~680 KB).

The driver verifies the JSON backend/counts and exits non-zero when any
scenario fails. Screenshot hashes are expected to match TCC and LLVM; the
LLVM run writes under `build/llvm/results/` so it never overwrites the
committed TCC baseline.

## Audit policy

`UiHarness.audit()` runs with the default `AuditOptions` (contrast **enabled**).
Every scenario must report **zero audit errors**. Non-error warnings (preferred
44 px target, clipped target, heading level, overflow) are recorded per scenario
and are not hidden. The 24 px minimum is enforced as an error (`UI-A11Y-005`);
the runner prints every error code/key/message before failing.

`style_store_reset()` runs before each scenario so app style/theme caches from
one example cannot leak into another (this is required for deterministic audit
results across four apps in one process).
