# P5.8 — Agent docs, component pages, catalog/llms, eval harness

> **P5.8b update (2026-12-12):** the single-screen scope gap described below is
> resolved by P5.8b's 12 real multi-screen scenarios over the four production
> example apps (TCC/LLVM 12/12, identical hashes, zero audit errors). P5.8 is now
> `done`; see `lang/docs/ui/evidence/P5.8b/REPORT.md`.

**Packet:** P5.8 · **State:** `done` (P5.8b resolved the scope gap) · **Date:** 2026-12-08
**Branch:** `main` · **Commit:** `e14badea7` · tag `ui-P5.8a` · **Scope:** docs/skill/catalog generation + a real headless eval baseline.
No compiler/runtime source was changed for this packet.

## Original scope gap (resolved by P5.8b)

All required artifacts exist and the eval baseline is real, but the 12 eval
prompts are implemented as **single-screen scenes** in `lang/tests/ui/src/eval.ch`
(not 12 full multi-screen applications). They compile, run the production UI
pipeline, pass semantic/audit checks, and produce real PNGs with stable hashes on
both TCC and LLVM. The parent should decide whether that scope is sufficient for
`done`; the harness and result format are complete and can grow without
rewriting.

## Files changed

| File | Change |
|---|---|
| `.agents/skills/ui/SKILL.md` | Rewritten as a comprehensive agent guide: task routing, component/API rules, layout/style/tokens, semantics/a11y, hosts, debug CLI/protocol, `ui_test`, eval harness, failure modes, do/don't, canonical links. No longer generated (a guide, not a component dump). |
| `lang/docs/ui/CONTRIBUTING.md` | New concise internal rules: no backend AST, safe API, keys/state, semantics/a11y, tests/budgets, debug protocol, definition of done. |
| `scripts/ui_catalog.py` | Generates per-component pages `lang/docs/ui/components/*.md`; richer `llms.txt` (props, defaults, a11y, keyboard, examples, do/don't, docs/test refs); `catalog.generated.md` with a11y/do-don't; `--check` detects stale/missing/extra generated pages. The hand-written skill is excluded from generation. |
| `lang/docs/ui/components/README.md` + 73 pages | Generated per-component docs: props/types/values, minimal usage, semantics/a11y, keyboard, do/don't, test filter + real golden fixture. |
| `lang/docs/ui/llms.txt`, `catalog.generated.md` | Regenerated from `catalog.json`; 73 components. |
| `lang/docs/ui/AGENT-TOOLS.md` | Exact `ui_cli`, `ui_test`, protocol, screenshot, capture, audit commands and exit codes; "results stay real" rules. |
| `lang/docs/ui/CHARTS-PATTERNS.md` | `ui_charts` (`Chart`/`chart_view`) and `ui_patterns` v1 API, do/don't, real fixtures. |
| `lang/docs/ui/CATALOG.md` | Discoverability text updated: hand-written skill/AGENTS vs generated llms/pages; drift gate. |
| `lang/docs/ui/README.md` | Links the new agent tools and generated component pages. |
| `lang/tests/ui/src/eval.ch` | New `eval` filter: 12 prompt scenes built with `ui_kit`, validated via the real view/layout/display/semantics/raster pipeline (headless; no `make_harness` dependency). |
| `lang/tests/ui/src/main.ch`, `scripts/ui-test.sh` | Wire `--filter eval` / `ui eval PASS`. |
| `scripts/ui-eval.sh` | Real runner over the existing `ui-test` suite; writes `results.json`, `run.log`, PNGs. Exit 0/1/2. |
| `lang/tests/ui_eval/prompts.json` | 12 representative prompts with components + rubric. |
| `lang/tests/ui_eval/README.md` | Harness scope, checks, baseline reproduction. |
| `lang/tests/ui_eval/results/` | Real `results.json`, `run.log`, 12 PNGs from the TCC run. |
| `lang/docs/ui/evidence/P5.8/` | This report + logs + both backend result JSONs. |
| `lang/docs/ui/packets/P5.8.json`, `STATUS.md`/`STATUS.json` | Packet manifest and status entry (`review`). |

## Component coverage

- `catalog.json` / `components()`: **73 components**.
- `llms.txt`: **73/73** entries, each with props, defaults, a11y, keyboard,
  usage examples, do/don't, docs path, and test/golden reference.
- `lang/docs/ui/components/`: **73/73** generated pages + index.
- Key kit gaps filled with specific guidance: Button, TextInput/TextField,
  Table, VirtualList, Dialog, Toast, Tabs, Menu, Calendar/DatePicker/TimePicker,
  ColorPicker. Others use group guidance derived from real tags/semantics.
- Four example apps (`lang/examples/ui_settings|dashboard|chat|media`) remain
  the canonical full-app references and are linked from the skill.

## Eval harness

Runner: `scripts/ui-eval.sh` → `scripts/ui-test.sh --filter eval` (existing
module, no second harness). Each scene checks:

1. module compiles / scene runs;
2. view builder has no diagnostics/errors;
3. layout has no warnings;
4. required roles + `test_id` exist;
5. `semantics_audit` reports zero errors (contrast disabled for the scene gate;
   contrast is covered by the design/theme suites; structural errors remain:
   duplicate keys, secure-value leaks, minimum targets, heading order, overflow);
6. a real PNG is written and its FNV-1a hash recorded.

### Baseline (real, TCC + LLVM)

| Prompt | Status | Nodes | Commands | FNV hash | Audit warnings |
|---|---|---|---|---|---|
| 01-profile-form | pass | 26 | 68 | 10634677651396716267 | 5 |
| 02-dashboard-kpis | pass | 30 | 82 | 676081850452227130 | 0 |
| 03-data-table | pass | 94 | 248 | 16388975098131961002 | 4 |
| 04-empty-recovery | pass | 16 | 45 | 15920951210947742655 | 1 |
| 05-login-form | pass | 26 | 69 | 3275509047152726139 | 5 |
| 06-notifications | pass | 32 | 86 | 9555596565889908307 | 2 |
| 07-profile-card | pass | 14 | 42 | 11715193923998559132 | 1 |
| 08-command-palette | pass | 25 | 60 | 15377412629404625510 | 11 |
| 09-tabs-navigation | pass | 17 | 48 | 10095305572200822091 | 3 |
| 10-date-picker | pass | 115 | 296 | 16780272823546128176 | 46 |
| 11-pricing-grid | pass | 15 | 47 | 18343598460262279352 | 2 |
| 12-error-retry | pass | 15 | 45 | 3625818897976266494 | 1 |

- **TCC: 12/12 passed. LLVM: 12/12 passed.**
- Screenshot hashes are identical between TCC and LLVM for all 12 scenes
  (verified from `eval-results.json` vs `eval-results-llvm.json`).
- Prompts, fixtures and results live under `lang/tests/ui_eval/`.
- No score or screenshot is hand-written; `results.json` is produced by the
  runner from the suite's `eval PASS` lines.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-catalog.sh --check` | OK, 73 components, 78 files | `catalog-check.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings (39/39 panic guards whitelisted) | `lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 486 declarations | `api-index.log` |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `scripts/ui-test.sh --tcc --filter kit` | PASS | `kit-tcc.log` |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS | `semantics-tcc.log` |
| `scripts/ui-test.sh --tcc --filter eval` | PASS, 12/12 | `eval-tcc.log` |
| `scripts/ui-eval.sh --backend llvm` | PASS, 12/12 | `eval-llvm.log` |
| `scripts/ui-verify.sh --packet P5.8` | PASS | `verify.log` |
| `scripts/ui-verify.sh --self-test` | PASS (99 manifests) | `verify-self-test.log` |

## Honest limitations

- Eval scenes are representative **single screens**, not the four full example
  apps; the full apps remain the end-to-end references.
- The eval audit disables only contrast (`audit_contrast=false`); contrast is
  gated by the design/theme golden suites, not by these scenes. Structural
  audit errors are enforced.
- The headless scene renderer is deterministic 1x light; dark/compact/2x and
  input interaction are covered by the existing kit/uitest suites, not per
  eval prompt.
- Debug server remains native GTK3/Linux, one TCP client, no WebSocket/WASM
  relay/MCP/diff/state restore (typed `Unsupported`).
- Per-component docs are generated from catalog metadata; the do/don't text is
  curated advice, and the golden reference points to the real shared fixture for
  the component group where no per-component PNG exists.
