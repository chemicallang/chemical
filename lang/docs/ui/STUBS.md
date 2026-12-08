# Chemical UI — declared stubs

No runtime stub ships without a row here. A row names the packet that removes it.

| Stub | Location | Behaviour | Removed by | Status |
|------|----------|-----------|------------|--------|
| Scaffold markers | `lang/libs/ui*/src/*.ch` | `__ui_scaffold*()` returns the API version; no UI API. | P0.2 (contracts), then P1.1–P1.14 | declared |
| `ui_test_core` | `lang/tests/ui/src/core.ch` | P0.3b test-only tree/settle/golden core, retained for the `core` and `golden` filters; the reusable P6.1 harness now lives in `lang/libs/ui_test` (`make_harness`, `UiHarness`, `Snapshot`). | P6.1 | retained |
| Bench scaffold counters | `lang/tests/ui_bench/src/main.ch` | `renderer:"none"`, deterministic counters, no frame timing. | P6.4 | removed (real CPU scenes, timing, schemas, gate, report) |
| Golden fixture | `lang/tests/ui/fixtures/pixels/` | 128×128 checker proves image encode/decode; not a renderer golden. | P1.9/P1.10 (first real goldens) | declared |
| Minimal lint | `scripts/ui-lint.sh` | P5.9 source-level rules (`UI-KEY/LIST/RAW/A11Y/PANIC/ALLOC/THEME/IO/DUP-KEY/ICON/TOKEN/SAFE`); no CBI lint plugin is claimed. | P5.9 | done |
| API-index identical duplicate | `scripts/ui-api-index.sh` | Exact duplicate declarations are recorded; conflicting duplicates are fatal. | P0.2 fixed the API duplicate; keep the detector | declared |
| Theme token table | `lang/libs/ui/src/theme.ch` | P0.4 exact `Theme` accessors; style resolution, paint use, and theme switching land here. | P1.5 | declared |
| Static reference screens | `lang/docs/ui/design/*.html` | P0.4 composition specs (no renderer); first renderer goldens are later. | P1.9/P1.10 | declared |

`theme.ch` is generated from `tokens.json`; it is not hand-edited. The static
reference PNGs prove token composition, not rasterizer quality.
`ui_lint` is a normal library; P5.9 delivers the linter as source-level
heuristics in `scripts/ui-lint.sh`, not a CBI diagnostic plugin.
`ui-bench --update-baseline` requires `CHEMICAL_UI_UPDATE_BASELINE=1` and is a
parent-approved data change, not a normal test action.
