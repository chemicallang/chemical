# P7.7 — docs framework, book, and getting started

**Packet:** P7.7 · **State:** done · **Date:** 2026-12-08 · **Commit:** `eef5a022c` · tag `ui-P7.7`
**Branch:** `main` · **Base:** `10dbb038c` (`docs(ui): record P8.2a Linux bundles`)

## Scope

P7.7 adds the task-oriented docs set around the frozen v1 CPU/headless/
Linux-GTK3 UI surface:

- `lang/docs/ui/book/` — Markdown book with index/TOC and 8 chapters:
  getting started, architecture, component gallery index, cookbook, debugging,
  agent guide, migration/versioning, release checklist stub.
- `lang/docs/ui/book/examples/hello/` — a real runnable hello-world UI app used
  by the getting-started chapter; compiled/run on TCC and LLVM in the docs
  check.
- `scripts/ui-docs-check.sh` — reproducible checks for relative links, heading
  anchors, chapter/TOC presence, all 73 catalog component pages linked from the
  gallery, referenced command/script paths, and root README numbers matching
  the committed per-app `bench.json`; `--full` adds catalog/API/lint/verify and
  `--hello` builds/runs the hello app.
- Root `README.md` UI overview: four examples, verified headline numbers, a real
  screenshot, build/run quick start, and links to the book/contracts/catalog/
  agent skill.
- `lang/docs/ui/README.md` now points at the book; example/root README benchmark
  numbers were reconciled with the committed `bench.json` values.
- `.gitignore` covers the book example's in-place build directory.

Canonical API/HOST/PROTOCOL/TEXT/CONTRACTS docs are linked, not rewritten.

## Files

See `tree.txt` for the exact book tree. Main new files:

```text
lang/docs/ui/book/README.md
lang/docs/ui/book/01-getting-started.md
lang/docs/ui/book/02-architecture.md
lang/docs/ui/book/03-component-gallery.md      # all 73 component pages
lang/docs/ui/book/04-cookbook.md               # 12 recipes
lang/docs/ui/book/05-debugging.md
lang/docs/ui/book/06-agent-guide.md
lang/docs/ui/book/07-migration-versioning.md
lang/docs/ui/book/08-release-checklist.md      # stub for P8.1/P8.2b
lang/docs/ui/book/examples/hello/{README.md,chemical.mod,src/main.ch}
scripts/ui-docs-check.sh
lang/docs/ui/packets/P7.7.json
```

Modified: `README.md`, `lang/docs/ui/README.md`, `lang/examples/README.md`,
`lang/examples/ui_settings/README.md`, `lang/examples/ui_dashboard/README.md`,
`lang/examples/ui_media/README.md`, `.gitignore`.

## Checks run (real)

All commands ran from the repository root. Logs are in this directory.

| Command | Result | Log |
|---|---|---|
| `scripts/ui-docs-check.sh --run-commands` | PASS (13 files, 327 links, 20 command paths) | `docs-check.log` |
| `scripts/ui-docs-check.sh --hello` | PASS; hello TCC+LLVM build/run OK | `docs-hello.log` |
| `scripts/ui-docs-check.sh --full` | PASS (docs + catalog/API/lint/verify) | `docs-full.log` |
| `scripts/ui-catalog.sh --check` | PASS (73 components, 78 files) | `catalog-check.log` |
| `scripts/ui-api-index.sh --check` | PASS (486 declarations, 0 identical duplicates) | `api-index.log` |
| `scripts/ui-lint.sh` | PASS (0 findings; 39/39 panic guards whitelisted) | `ui-lint.log` |
| `scripts/ui-lint.sh --fixtures` | PASS (multi caught 5 rules) | `ui-lint-fixtures.log` |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `scripts/ui-test.sh --tcc --filter cli` | PASS (75 checks, 45 calls) | `cli-tcc.log` |
| `scripts/ui-test.sh --tcc --filter mcp` | PASS (105 checks, 23 tools) | `mcp-tcc.log` |
| `scripts/ui-verify.sh --self-test` | PASS | `ui-verify.log` |

### Hello-world build/run

`scripts/ui-docs-check.sh --hello` compiled and ran
`lang/docs/ui/book/examples/hello` with both compilers using `/tmp` build dirs:

```text
== hello TCC ==
== hello LLVM ==
ui-docs-check: hello TCC+LLVM build/run OK (/tmp/ui-docs-hello)
ui-docs-check: PASS
```

`--ui-headless` returned 0 for both binaries.

### README numbers

`readme-numbers.log` prints the committed `bench.json` headline values and the
matching root README lines. The docs check enforces that the root README contains
each app's binary/startup/RSS claim. No benchmark was re-run or invented for
P7.7.

| App | Binary | Startup | RSS |
|---|---:|---:|---:|
| Settings | 2,927,248 B | 70 ms | 40,048 KB |
| Dashboard | 2,989,064 B | 80 ms | 41,004 KB |
| Chat | 2,936,064 B | 60 ms | 40,464 KB |
| Media | 2,933,744 B | 70 ms | 40,672 KB |

## Book contents

- **Getting started** — TCC/LLVM build, four real apps, runnable hello-world,
  Linux `.deb`/`.tar.gz` packaging, narrow tests, `ui_cli`/MCP.
- **Architecture** — view → reconcile → layout → display → raster, semantics/
  audit, hosts/GTK, MIR/no-AST backend rule, async/IME/a11y/debug protocol,
  canonical links.
- **Component gallery index** — all 73 generated pages in 9 categories plus real
  app screenshots, pattern goldens, and component fixture goldens; explicitly no
  per-component fake screenshots.
- **Cookbook** — 12 real recipes with app/source links and test filters.
- **Debugging** — host triage, keys/semantics/audit, `ui_test`, `ui_cli`/MCP,
  screenshot/capture/replay/diff, GTK/AT-SPI/IME, common failures and exact
  responses, evidence rules.
- **Agent guide** — read order, task routing, exact filters, catalog/eval usage,
  no-fake rules, component-change checklist.
- **Migration/versioning** — `API_VERSION = 1`, additive vs breaking, amendment
  process, deprecation, docs versioning, release checklist stub.
- **Release checklist** — honest P8.1/P8.2b stub with the gate command list and
  current P8.2a-only packaging status.

## Limits (not claimed)

- No static site or rendered docs-site screenshots. The Markdown book plus
  `scripts/ui-docs-check.sh` is the reproducible structure permitted by P7.7.
- P7.9 remains responsible for the final published README/docs-number check
  after the examples repo is published.
- Runtime 200% text reflow, system IME, Windows/macOS/WASM hosts, GPU rendering,
  AppImage, and updates/crash reporting remain documented limits, not claims.
- No commit, tag, merge, or push was performed. The parent reviews this packet.
