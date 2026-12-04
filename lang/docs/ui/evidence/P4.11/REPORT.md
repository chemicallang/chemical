# P4.11 — Page patterns, guidelines, templates

**Status:** implementation complete, awaiting parent review (no commit made).
**Branch:** `feature/ui-linux-completion`
**Evidence:** this directory (`lang/docs/ui/evidence/P4.11/`).

## 1. What changed

### New package: `lang/libs/ui_patterns`

Reusable composition helpers over `ui_kit`; no application state, no demo data,
no catalog component entries.

Public API:

- `PageState { Ready, Loading, Empty, Error }`
- `PageHeaderProps / PageHeaderHandle / page_header`
- `StatePanelProps / state_panel`, `ready_state()`
- `StatePageProps / StatePageHandle / state_page`
- `DashboardShellProps / DashboardShellHandle / dashboard_shell`
- `SettingsPageProps / SettingsPageHandle / settings_page`
- `AuthPageProps / AuthPageHandle / auth_page`
- `ChatPageProps / ChatPageHandle / chat_page`
- `MasterDetailPageProps / MasterDetailPageHandle / master_detail_page`
- `DataTablePageProps / DataTablePageHandle / data_table_page`

Patterns return slot `NodeId`s (content, form body, messages, composer, list,
detail, table, etc.) and otherwise use commands from `ui_kit`. `data_table_page`
exposes a table slot instead of taking a generic `TableSource`, so the app keeps
its own monomorphised `table_view` call and chooses scaled `TableProps`.

### Shared-component fixes required by 200 % text/goldens

- `ui_kit::split_pane` used `Dim.Percent(r * 100.0f)` while `Dim.Percent`
  expects a fraction (`0.5` = 50 %). Changed to `Dim.Percent(r)` for both axes.
  This makes master-detail behave correctly; existing kit/nav goldens did not
  include split panes and remain unchanged.
- `ui_kit::sidebar` section headers now use `24 * text_scale` above 1.5× so
  section titles are not clipped at 200 % text. 1× geometry is unchanged.

### Tests, docs and fixtures

- `lang/tests/ui/src/patterns.ch` — headless builder/semantics/command checks,
  layout bounds/no-overlap across 1×/2×/compact, and 28 deterministic goldens
  (7 patterns × light/dark/compact/200 % text).
- `lang/tests/ui/src/main.ch`, `lang/tests/ui/chemical.mod`,
  `scripts/ui-test.sh` — `patterns` filter, import and PASS line.
- `lang/docs/ui/GUIDELINES.md` — spacing/type/colour/hierarchy/density/responsive/
  motion/a11y/do-don't rules plus copyable snippets for every pattern.
- `lang/docs/ui/patterns/` — the 28 gallery PNGs used by GUIDELINES.
- `lang/tests/ui/fixtures/patterns/` — golden corpus, compressed losslessly
  (zlib re-encode, pixel content and headless FNV hashes unchanged).
- No catalog entries added: patterns are composition helpers, not components.
- API index unchanged (`scripts/ui-api-index.sh --check` passes).

## 2. Commands and exact results

| Command | Result |
|---|---|
| `./scripts/ui-test.sh --tcc --filter patterns` | PASS |
| `./scripts/ui-test.sh --llvm --filter patterns` | PASS |
| `./scripts/ui-test.sh --llvm --filter patterns --sanitize=address,undefined` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter settings` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter settings` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter forms` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter forms` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter table` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter table` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter chat` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter chat` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter dashboard` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter dashboard` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter navigation` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter kit` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter feedback` | PASS |
| `./scripts/ui-test.sh --tcc --filter '*'` | PASS (rerun; see note) |
| `./scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `./scripts/ui-catalog.sh --check` | PASS |
| `./scripts/ui-lint.sh` | PASS (0 findings) |
| `./scripts/ui-lint.sh --fixtures` | PASS |
| `./scripts/ui-api-index.sh --check` | PASS (476 declarations) |
| `./scripts/ui-gen-design.sh --check` | PASS |
| `./scripts/ui-gen-theme.sh --check` | PASS |
| `./scripts/ui-verify.sh --packet P4.11` | PASS |
| `./scripts/ui-verify.sh --self-test` | PASS (83 manifests valid) |

**Honest performance note:** the first full TCC run hit `dashboard FAIL
chart-budget` with `p99=4108us` against a 4000us gate (an existing dashboard
benchmark, not P4.11 code). The immediate rerun passed with `p99=3322us`; the
full TCC log in this directory is the passing rerun. No budget or test was
changed.

Logs: `logs/*.log`. Golden hashes: `gallery-hashes.txt` (FNV-1a, same values
asserted by the test) and `gallery-sha256-all.txt` (file integrity).

## 3. Golden mode choice

Rather than four very tall "all patterns" sheets, each pattern is rendered in
four modes (`light_1x`, `dark_1x`, `light_compact_1x`, `light_text200_1x`).
This keeps every pattern visibly present and individually inspectable while
covering the required light/dark/compact/200 % matrix. It is a gallery of 28
deterministic scenes, not four combined sheets.

All PNGs use the same headless raster/text pipeline as the rest of the UI suite
(1× scale; text scale 2× for the 200 % renders). Compact uses
`Density.Compact` through a real theme, not a smaller viewport.

## 4. Screenshots inspected

I opened and visually inspected the light 1× and 200 % renders for all seven
patterns, plus dark and compact spot checks:

- dashboard light/dark/compact/200 %
- settings light/compact/200 %
- auth light/200 %
- chat light/dark/200 %
- master-detail light/200 %
- data-table light/200 %
- states light/200 %

Defects found and fixed during inspection:

1. page-header H1/description overlap → explicit line boxes; at 200 % the
   header stacks title and actions and reserves wrapped description lines.
2. 200 % stat cards clipped their delta and collided horizontally → gallery
   stacks them and reserves the stat line box; cards fill the row at 1×.
3. 200 % table rows/header/columns were fixed at 1× → gallery scales row height,
   header height, viewport and column widths by `text_scale`.
4. 200 % master-detail list rows overlapped and titles clipped → scaled virtual
   rows, explicit title line boxes, taller description box.
5. 200 % chat message cards clipped the second body line → reserved two-line
   body box; composer uses a placeholder instead of a squeezed label.
6. 200 % sidebar section titles clipped → conditional taller section header.
7. 200 % master-detail split used a ratio 100× too large → fixed `split_pane`
   percentage conversion.
8. 200 % state loading body clipped by skeletons → explicit body line box.

Final images show no intentional clipping/overflow; page headers may reserve a
little extra vertical space at 200 % to guarantee reflow.

## 5. Known limitations

- Patterns are composition helpers, not catalog components and not frozen
  `API.md` declarations.
- `data_table_page` returns a table slot; the app builds `table_view` so generic
  `TableSource` monomorphisation stays at the app boundary.
- Settings/auth patterns compose text fields; other controls are added directly
  to the returned form-body slots.
- Native GTK command routing remains pending (same as P4.9/P4.10).
- The page header reserves wrapped line boxes at 200 %; an exceptionally long
  title beyond the reserved lines would need app-specific sizing.
- Tour screenshots for the four example apps are not regenerated by this packet.

## 6. Self-review

- No stubs, no skipped tests, no disabled assertions.
- No panic/unreachable/unchecked indexing added; lint is clean.
- No catalog/API baseline changes were required.
- No existing golden was updated; only new P4.11 fixtures were added.
- The two shared-component changes are minimal and motivated by the pattern
  visuals/goldens (split ratio correctness, sidebar 200 % section header).
- Public snippets in GUIDELINES were written against the actual API and the
  gallery source builds them.

## 7. Parent review fix (2026-12-04)

The first auth golden rendered the fixture password in plaintext because the
gallery helper accepted a `secure` flag but did not copy it into
`TextInputProps.secure`. The helper was corrected and all four auth goldens were
regenerated (`auth_light_1x`, `auth_dark_1x`, `auth_light_compact_1x`,
`auth_light_text200_1x`); the password is now masked. FNV/SHA-256 evidence was
refreshed. Re-ran `patterns` on TCC and LLVM after the fix: both PASS.
