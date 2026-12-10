# P4.2 — text/icon/surface primitives

**State:** done · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P4.1 `41f643346`

## Component matrix

Added to `lang/libs/ui_kit/src/component.ch`:

| component | variants / props | children / slots | a11y |
|---|---|---|---|
| Text | role, tone, align, wrap, test id | none | Text |
| Heading | level 1–4, test id | none | Heading |
| Label | tone, test id | none | Label |
| Icon | icon id, label, size, tone, test id | none | Image label |
| Image | source, alt, fit, width, height, radius, test id | none | Image alt |
| Avatar | source, label, size, test id | none | Image label |
| Divider | horizontal/vertical, inset, test id | none | Separator |
| Spacer | horizontal/vertical, token size, test id | none | none |
| Badge | tone, size, label, test id | none | Status |
| Card | label, padding, elevation, test id | free children | Group |
| Surface | tone, padding, radius, test id | free children | Group |
| Skeleton | width, height, radius, test id | none | ProgressBar |
| Link | text, href, test id | none | Link |
| Code | text, test id | none | Text |

All values are tokens; no raw colors, OS types, controls, charts, or hidden
global state. Component builders take `ViewBuilder`, a stable `Key`, and props.

## Catalog

`scripts/ui-catalog.sh --check` passes. Generated files now cover all 14
components:

- `lang/docs/ui/catalog.json`
- `lang/docs/ui/catalog.generated.md`
- `lang/docs/ui/llms.txt`
- `.agents/skills/ui/SKILL.md`
- `lang/libs/ui_kit/src/generated_catalog.ch`

`lang/tests/ui/src/catalog_snippets.ch` contains compile-checked equivalents for
the examples and is exercised by the kit test.

## Gallery

8 goldens under `lang/tests/ui/fixtures/kit/` (optimized; tests pin raw-buffer
FNV hashes):

| file | sha256 |
|---|---|
| `gallery_light_1x.png` | `881e108fa2c1989f33d34583fe51587c4faea1135822110058c0e4a8279df529` |
| `gallery_light_2x.png` | `9014133d56409ea1e98d9c65af646838ae3f08bd818f3eafe12e9f7e41a22c71` |
| `gallery_light_compact_1x.png` | `5c87bca0337e8c3479003f4c71dd1b85af37f09dee952a0b88c3d0f9cb61adbf` |
| `gallery_light_compact_2x.png` | `06e35aa217fb5434aa62e870db4ac58b8928be63cb26a192a2c112205b2bd7ca` |
| `gallery_dark_1x.png` | `2d6709f825e500eb54a4333f1ffda1a25f3b62d735820a0e2232f5412cd61fad` |
| `gallery_dark_2x.png` | `c6c791dbf3dc623758ccc84535cf7aa1867c74a3faa1faa0712261658eb335b8` |
| `gallery_dark_compact_1x.png` | `f21c7be65999415f8ef9c947049ccdc3c41be015ee1d97d483766c577616136d` |
| `gallery_dark_compact_2x.png` | `9231e4b7f29a40fa2ff4b22b788476ef83b0737eae054a8ddef07bfe8807936d` |

Review: light/dark comfortable/compact at 1×/2× show heading/text/label,
icon, image, avatar, all badge tones, card, surface, skeleton, link and code.
Image/avatar use real fixture pixels (Nearest filtering for cross-backend
determinism); no placeholder-only regions. Link and code have enough vertical
line box at 2× after the final height fix.

## Verification

| command | result |
|---|---|
| `ui-catalog.sh --check` | PASS |
| `ui-test --tcc --filter kit` | PASS |
| `ui-test --llvm --filter kit` | PASS |
| `ui-test --llvm --filter kit --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter primitives` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 470 declarations |
| `ui-gen-theme.sh --check` / `ui-gen-design.sh --check` | PASS |

## Limitations

1. No buttons, inputs, charts, or Stage 4 components.
2. Image/avatar use the existing image fixture and Nearest filtering for
   deterministic TCC/LLVM goldens; missing images report a typed diagnostic and
   render a safe placeholder.
3. Spacer has no semantics; it is purely layout.
4. Catalog props schema is generated from Python metadata and drift-checked with
   generated Chemical metadata.
5. `UI-ALLOC-001` is warning-severity in the rule table; fixture harness treats
   findings as failures for regression detection.
