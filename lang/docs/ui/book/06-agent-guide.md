# 6. Agent guide

This is the shortest reliable path for an AI agent working on this UI stack.
The full internal rule sheet is [`lang/docs/ui/CONTRIBUTING.md`](../CONTRIBUTING.md);
the loaded skill is [`.agents/skills/ui/SKILL.md`](../../../../.agents/skills/ui/SKILL.md).
Read both before changing public surface.

## 6.1 Read order

1. This book's [Getting started](01-getting-started.md) (build/run reality).
2. [`../API.md`](../API.md) §0–§13 (frozen contracts).
3. [`../CATALOG.md`](../CATALOG.md) and the relevant generated component page.
4. [`../DESIGN.md`](../DESIGN.md) / [`../GUIDELINES.md`](../GUIDELINES.md) for tokens/patterns.
5. [`../HOST.md`](../HOST.md) / [`../PROTOCOL.md`](../PROTOCOL.md) for host/debug behavior.
6. [`../BENCHMARKS.md`](../BENCHMARKS.md) before claiming performance.

## 6.2 Task routing

| Task | Do this |
|---|---|
| Build a screen | Use `ui_kit`; copy a pattern from [`lang/examples/`](../../../examples/) and [Cookbook](04-cookbook.md) |
| Add/change a component | `lang/docs/ui/CONTRIBUTING.md` + `CATALOG.md` + `API.md` §11; update `scripts/ui_catalog.py`, catalog metadata, tests, catalog regeneration |
| Style/layout/responsive | `DESIGN.md`/`GUIDELINES.md`; tokens only; breakpoints 640/1024/1440 |
| Semantics/a11y/focus | `semantics.ch`, `A11Y-CHECKLIST.md`, `assert_semantics`, `audit` |
| Linux GTK3 / Windows Win32 host/input/IME | `HOST.md` §3, `lang/libs/ui_native`; never branch into a host toolkit (GTK3/Win32) from `ui`/`ui_kit`; Windows gaps/build in `WINDOWS_HANDOFF.md` |
| Live debug | [Debugging guide](05-debugging.md), `AGENT-TOOLS.md`, `scripts/ui-cli.sh` (Windows: `scripts/ui-cli-windows.ps1`) |
| Test | `lang/libs/ui_test`, `scripts/ui-test.sh`, [`testing` skill](../../../../.agents/skills/testing/SKILL.md) |
| Performance | `BENCHMARKS.md`; measure before/after; never invent a number |
| Agent eval | `scripts/ui-eval.sh`; `lang/tests/ui_eval/` |
| Memory safety | [`safety` skill](../../../../.agents/skills/safety/SKILL.md); no `unsafe` in safe surface |
| Codegen/IR | [`mir` skill](../../../../.agents/skills/mir/SKILL.md); no backend may read the AST |

Dependency direction is one-way: `ui` never imports a host/widget/debug server;
`ui_kit` never imports a host; hosts contain no widget logic.

## 6.3 Exact test filters

Run the narrow filter first, then `kit`, `semantics`, `uitest` if you changed a
shared path.

| Area | Command |
|---|---|
| Harness/CLI/contracts | `scripts/ui-test.sh --tcc --filter uitest` |
| Kit/catalog visual | `scripts/ui-test.sh --tcc --filter kit` |
| Forms | `scripts/ui-test.sh --tcc --filter forms` |
| Table/virtual/tree | `scripts/ui-test.sh --tcc --filter table` (also `virtual`, `tree`) |
| Charts | `scripts/ui-test.sh --tcc --filter charts` |
| Settings app | `scripts/ui-test.sh --tcc --filter settings` |
| Dashboard app | `scripts/ui-test.sh --tcc --filter dashboard` |
| Chat app | `scripts/ui-test.sh --tcc --filter chat` |
| Media app | `scripts/ui-test.sh --tcc --filter media` |
| A11y | `scripts/ui-test.sh --tcc --filter a11y` |
| Semantics/audit | `scripts/ui-test.sh --tcc --filter semantics` |
| Debug protocol | `scripts/ui-test.sh --tcc --filter debug` |
| CLI | `scripts/ui-test.sh --tcc --filter cli` |
| MCP | `scripts/ui-test.sh --tcc --filter mcp` |
| Lint | `scripts/ui-test.sh --tcc --filter lint` |
| Contract freeze | `scripts/ui-test.sh --tcc --filter contract` |
| Tours (writes screenshots) | `... --filter settings_tour` / `dashboard_tour` / `chat_tour` / `media_tour` |
| Full suite | `scripts/ui-test.sh --tcc --filter '*'` |

LLVM equivalents: replace `--tcc` with `--llvm`. Sanitizers are LLVM-only:
`--llvm --filter media --sanitize=address,undefined`.

Other gates:

```bash
scripts/ui-catalog.sh --check
scripts/ui-api-index.sh --check
scripts/ui-lint.sh
scripts/ui-lint.sh --fixtures
scripts/ui-verify.sh --self-test
scripts/ui-docs-check.sh --full
```

## 6.4 Catalog and eval

The catalog is the discovery source; do not grep for props when it can answer:

```bash
# Regenerate catalog.json, llms.txt, catalog.generated.md, components/*.md
scripts/ui-catalog.sh

# Drift-check committed generated files
scripts/ui-catalog.sh --check

# Machine-readable props/examples/a11y
python3 - <<'PY'
import json
d=json.load(open('lang/docs/ui/catalog.json'))
for c in d:
    if c['name'] in ('Button','Table','Dialog'):
        print(c['name'], c['module'], c['summary'])
        print(c['examples'][0]['code'])
PY
```

Agent eval (12 single-screen scenes + 12 multi-screen app scenarios, real
PNG/hashes):

```bash
scripts/ui-eval.sh              # both suites
scripts/ui-eval.sh --scenes     # single-screen scenes only
scripts/ui-eval.sh --apps       # multi-screen app scenarios only
scripts/ui-eval.sh --backend llvm
scripts/ui-eval.sh --no-build
cat lang/tests/ui_eval/results/results.json
cat lang/tests/ui_eval_apps/results/results.json
```

A prompt passes only if it compiles, builds the scene, lays out without
warnings, has required semantics, audits with zero errors (contrast disabled for
this harness), and renders a real PNG whose hash is recorded. Do not hand-edit
`results.json` or the PNGs.

## 6.5 No-fake rules

1. **No fake screenshot, hash, audit finding, benchmark, or version.** Use the
   real tool and record the real output.
2. **A skipped suite is not a pass.** Log the exact command; if you did not run
   it, say so.
3. **Do not edit generated docs.** `catalog.json`, `llms.txt`, `catalog.generated.md`, and
   `components/*.md` come from `scripts/ui_catalog.py`.
4. **Do not lower a gate** or change a budget to make a result pass. Document a
   measured miss and link the evidence.
5. **Do not claim runtime behavior that the host does not expose.** Examples:
   runtime 200% reflow, GTK ASAN leak cleanliness, live system IME, macOS/WASM
   hosts, native Windows UIA (MSAA exists), Windows touch, clipboard images/drop
   files, full GPU rendering, AppImage/MSI/MSIX, TCC-native Windows UI binaries.
6. **Use tokens, not raw chrome.** No raw hex/pixel/font sizes/durations in app
   code; `ui_lint` will reject them.
7. **No `unwrap`/`panic`/`unsafe` in the safe surface.** Expected failures are
   typed `Result`/`Option`; panic needs a reviewed whitelist entry.
8. **Record evidence under `lang/docs/ui/evidence/<packet>/`** and update
   `STATUS.md`/`STATUS.json` only with real results.

## 6.6 Component/doc change checklist

1. Read the generated component page and `CATALOG.md`.
2. Update the `Props`/component and `scripts/ui_catalog.py` metadata.
3. Regenerate (`scripts/ui-catalog.sh`) and inspect `git diff` for unintended
   catalog/docs churn.
4. Add a real test in `lang/tests/ui/src/`; wire the filter in `main.ch` and
   `scripts/ui-test.sh` if new.
5. Run the narrow filter, then `kit`, `semantics`, `uitest`.
6. Run `ui-lint.sh`, `ui-api-index.sh --check`, `ui-catalog.sh --check`,
   `ui-docs-check.sh`, and the packet verifier.
7. Visual changes need a reviewed golden set (light/dark/compact; 1x/2x where
   relevant) and no unexplained golden churn.
8. Update `.agents/skills/ui/SKILL.md`, `llms.txt` via generation, and this book
   if the task routing or commands changed.

## 6.7 Useful links

- Component pages: [`../components/README.md`](../components/README.md)
- API index: [`../ui_api_index.json`](../ui_api_index.json)
- Chart/pattern guidance: [`../CHARTS-PATTERNS.md`](../CHARTS-PATTERNS.md)
- Benchmarks: [`../BENCHMARKS.md`](../BENCHMARKS.md)
- Bundle/asset rules: [`../BUNDLES.md`](../BUNDLES.md)
- Status/evidence: [`../STATUS.md`](../STATUS.md), [`../evidence/`](../evidence/)
- Universal/web docs: [`../../../../.agents/skills/universal/SKILL.md`](../../../../.agents/skills/universal/SKILL.md)
