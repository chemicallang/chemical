# P4.1 — component framework, catalog and docs generator

**State:** done · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P3.6a committed

## Framework

Added `lang/libs/ui_kit/src/component.ch`:

- `ComponentMeta` / `ComponentSpec` runtime metadata:
  - name/module/summary, props, slots/children, variants, defaults,
    required a11y, keyboard, state matrix, examples, a11y contract, tags;
  - `PropMeta`, `SlotMeta`, `ExampleMeta`, `A11yContract`.
- Component builder pattern: `badge`, `divider`, `card` take
  `ViewBuilder`, a stable `Key`, and props, returning `NodeId`; no hidden global
  state.
- `Badge`: Neutral/Primary/Success/Danger/Warning, Sm/Md, test id, Status
  semantics.
- `Divider`: Horizontal/Vertical, inset, test id, Separator semantics.
- `Card`: label, padding, elevation, test id, free children, Group semantics.
- All visual values use tokens; no raw colors or OS types.
- Generated metadata lives in `lang/libs/ui_kit/src/generated_catalog.ch`
  (`components()`).

## Catalog / docs generator

`scripts/ui-catalog.sh` / `scripts/ui_catalog.py` emit:

- `lang/docs/ui/catalog.json` — props schema, slots/children, variants, defaults,
  a11y, states, examples, tags.
- `lang/docs/ui/llms.txt`
- `.agents/skills/ui/SKILL.md`
- `lang/docs/ui/catalog.generated.md`
- `lang/libs/ui_kit/src/generated_catalog.ch`

`--check` passes with no drift. Three components × two examples are in the
catalog; compile-checked equivalents live in
`lang/tests/ui/src/catalog_snippets.ch` and are exercised by the kit test.

## Lint

Extended `scripts/ui-lint.sh` with fixtures:

- `UI-KEY-001`, `UI-LIST-001`, `UI-RAW-001`
- `UI-A11Y-001`, `UI-A11Y-002`
- `UI-PANIC-001`, `UI-PANIC-002`
- `UI-ALLOC-001` (warning in the rule table; fixture failure in the lint fixture
  harness), `UI-THEME-001`

`ui-lint` passes with **0 findings** on the repository; all bad fixtures fail
the intended rule and the clean fixture passes.

## Gallery

`lang/tests/ui/fixtures/kit/`:

| file | sha256 |
|---|---|
| `gallery_light_1x.png` | `f397b0c16683b87c5f8b983292b3990d041b867a1a6aead74df744a85d37303d` |
| `gallery_light_2x.png` | `87e85b621955d7423de0ca7621f5caeb2ef1c369f9fbbc70f4333f3c158e790b` |
| `gallery_dark_1x.png` | `5462c729cd1d577044fca36364972d63a37a02577555c8a4591062e4de81ac35` |
| `gallery_dark_2x.png` | `ef1960710d8a04608bfb7c6f2c6305c57a727f36b730f0534b6012ecba73590b` |

Review: light/dark at 1×/2× show the component title, Primary/Success/Warning/
Danger badges, a token-styled Card with body text and keyed-list badge; no
clipping at 2× after the card/body Fill fix.

## Verification

| command | result |
|---|---|
| `ui-catalog.sh --check` | PASS |
| `ui-test --tcc --filter kit` | PASS |
| `ui-test --llvm --filter kit` | PASS |
| `ui-test --llvm --filter kit --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter catalog` | PASS |
| `ui-test --llvm --filter catalog` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 470 declarations |
| `ui-gen-theme.sh --check` / `ui-gen-design.sh --check` | PASS |

## Limitations

1. Only Badge, Divider and Card are implemented; full kit is P4.2+.
2. Catalog props schema is generated from the Python metadata definitions, not
   reflected directly from Chemical structs; the generated `components()` and
   docs are drift-checked together.
3. No charts, Stage 4 components, new tokens, OS types, or P4.2 work.
4. `UI-ALLOC-001` is reported as a warning by the rule table; the fixture harness
   treats a finding as a fixture failure for regression detection.
