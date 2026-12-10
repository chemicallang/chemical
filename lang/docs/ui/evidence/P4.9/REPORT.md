# P4.9 — Forms, validation, labels, errors

**Status:** implemented, verification green. Parent owns the commit/tag.
**Branch:** `feature/ui-linux-completion`
**Evidence:** `lang/docs/ui/evidence/P4.9/`

## Scope delivered

- Generic form composition in `ui_kit`:
  - `Form` / `FormHandle` — `Role.Form` container with title, description, body slot,
    surface/disabled/read-only state, and `test_id`.
  - `FormSection` — titled `Role.Group` section for related fields.
  - `FormField` / `FormFieldHandle` — composition over the existing `TextInput`
    /`TextArea` (no duplicated control), with required/optional label markers,
    hint/error text, invalid state, disabled/read-only state, autofocus intent
    (`focus_key`), and label/description a11y relations.
  - `FormActions` — cancel/submit `Button` row with command dispatch, variants,
    alignment, disabled state, and `Role.Toolbar` semantics.
  - `FormErrorSummary` / `FormError` — validation summary built on the existing
    `Alert` component plus one focusable error row per field, with optional
    per-error focus command and `Role.Group` summary semantics.
- `text_field` now publishes `labelled_by` (the label node) and `described_by`
  (hint/error node) on the input row. Only relations the `Semantics` API already
  expresses are used; nothing is faked.
- `form_field` keeps the label readable at 200% text scale by giving the label
  node a 24px × text-scale line box. The underlying `TextInput` component and its
  other call sites are unchanged.
- `feedback_panel` padding now scales with text scale so `Alert` content does not
  collide with its border at 200% text. At 1× text this is a no-op; existing
  feedback goldens are unchanged.
- Settings profile now uses the new form primitives for its fields, error
  summary, and actions (Save/Discard), while keeping the existing shell,
  commands, and profile test IDs.
- Catalog metadata added for all five components and regenerated
  (`catalog.json`, `catalog.generated.md`, `llms.txt`, `ui` skill, generated catalog code).
  Component count is now 68 (was 63).

## Public API

```chemical
public struct FormProps {
    var title : string_view
    var description : string_view
    var surface : bool
    var disabled : bool
    var read_only : bool
    var test_id : string_view
    @make func make(title : string_view, description : string_view = "", surface : bool = true, disabled : bool = false, read_only : bool = false, test_id : string_view = "") : FormProps
}
public struct FormHandle { var root : NodeId; var body : NodeId }
public func form(b : &mut ViewBuilder, key : Key, props : FormProps) : FormHandle

public struct FormSectionProps { var title : string_view; var description : string_view; var test_id : string_view }
public func form_section(b : &mut ViewBuilder, key : Key, props : FormSectionProps) : NodeId

public struct FormFieldProps {
    var input : TextInputProps
    var optional : bool
    var autofocus : bool
    var multiline : bool
    var rows : u32
    var test_id : string_view
}
public struct FormFieldHandle { var root : NodeId; var input_key : Key; var focus_key : Option<Key> }
public func form_field(b : &mut ViewBuilder, key : Key, props : FormFieldProps) : FormFieldHandle

public struct FormActionsProps { /* submit/cancel commands, labels, variants, alignment */ }
public func form_actions(b : &mut ViewBuilder, key : Key, props : FormActionsProps) : NodeId

public struct FormError { var field_label : string_view; var message : string_view; var command : CommandId }
public struct FormErrorSummaryProps { var errors : &[FormError]; var title : string_view; var body : string_view; var close_command : CommandId; var test_id : string_view }
public func form_error_summary(b : &mut ViewBuilder, key : Key, props : FormErrorSummaryProps) : NodeId
```

Autofocus is represented as intent, not hidden state: `FormFieldHandle.focus_key`
is `Some(key)` when `autofocus` is set, and the app calls `ctx.focus(key)` in
`on_start`/`update`. Nothing in the builder mutates global focus.

## Tests

New `lang/tests/ui/src/forms.ch` covers:

- form/section titles and `Role.Form`/`Role.Group` semantics;
- required (` *`) and optional (` (optional)`) visible label text;
- `labelled_by` pointing at the label node and `described_by` pointing at the
  hint or error node;
- invalid/error state and error text, disabled state, read-only state;
- autofocus intent exposed by `FormFieldHandle.focus_key`;
- error summary role (`Alert`, live=2), one row per error, per-error focus
  command, empty-summary no-op;
- submit/cancel commands and `Role.Toolbar` actions;
- builder key uniqueness/diagnostics;
- layout bounds and no-overlap at 1×/2× text scale, comfort/compact density,
  including fields, labels, hints, errors, summary, and actions;
- deterministic goldens for light/dark, comfort/compact, 1×/2× raster, and
  light/dark 200% text scale.

Filter wiring: `forms` in `main.ch` and `scripts/ui-test.sh`, included in `*`.

## Commands and results

| Command | Result | Log |
|---|---|---|
| `./scripts/ui-test.sh --tcc --filter forms` | PASS | `forms-tcc.log` |
| `./scripts/ui-test.sh --llvm --filter forms` | PASS | `forms-llvm.log` |
| `./scripts/ui-test.sh --llvm --filter forms --sanitize=address,undefined` | PASS | `forms-asan.log` |
| `./scripts/ui-test.sh --tcc --no-build --filter settings` | PASS | `settings-tcc.log` |
| `./scripts/ui-test.sh --llvm --no-build --filter settings` | PASS | `settings-llvm.log` |
| `./scripts/ui-test.sh --tcc --no-build --filter inputs` | PASS | `inputs-tcc.log` |
| `./scripts/ui-test.sh --llvm --no-build --filter inputs` | PASS | `inputs-llvm.log` |
| `./scripts/ui-test.sh --tcc --no-build --filter kit` | PASS | `kit-tcc.log` |
| `./scripts/ui-test.sh --llvm --no-build --filter kit` | PASS | `kit-llvm.log` |
| `./scripts/ui-test.sh --tcc --no-build --filter design` | PASS | `design-tcc.log` |
| `./scripts/ui-test.sh --tcc --no-build --filter settings_tour` | PASS | `settings-tour.log` |
| `./scripts/ui-test.sh --tcc --no-build --filter '*'` | PASS | `full-tcc.log` |
| `./scripts/ui-test.sh --llvm --no-build --filter '*'` | PASS | `full-llvm.log` |
| `./scripts/ui-catalog.sh --check` | OK | `catalog-check.log` |
| `./scripts/ui-lint.sh` | pass (0 findings) | `ui-lint.log` |
| `./scripts/ui-lint.sh --fixtures` | PASS | `ui-lint-fixtures.log` |
| `./scripts/ui-api-index.sh --check` | OK (476 declarations) | `api-index.log` |

An additional `--tcc --emit-c --cc-sanitize` attempt was made. The C emission
succeeded, but the system `cc` compile failed in pre-existing `ui_fonts` C
translation (`assignment of member ... in read-only object` at the font-cache
mutations), unrelated to forms. The required sanitizer path is covered by the
LLVM ASAN/UBSAN run above.

## Visual evidence

Goldens are in `goldens/` and are deterministic (the test compares the rendered
image hash, not the file bytes):

- `forms_light_1x.png`, `forms_light_2x.png`
- `forms_dark_1x.png`, `forms_dark_2x.png`
- `forms_light_compact_1x.png`, `forms_light_compact_2x.png`
- `forms_dark_compact_1x.png`, `forms_dark_compact_2x.png`
- `forms_light_text200_1x.png`, `forms_dark_text200_1x.png`

What was inspected:

- Light 1×: titled card, Identity/Preferences sections, required and optional
  markers, invalid Email with red border and inline error, help text, disabled
  read-only Workspace field, multiline Notes, Alert-based validation summary,
  error rows, and right-aligned Discard/Save actions. No overlap or clipped text.
- Dark compact 2×: same structure with compact density and dark tokens; contrast
  and spacing remain readable, no overlaps.
- Dark 200% text: labels, hints, error text, summary title, and actions all fit;
  the summary no longer collides with the Alert border after the padding fix.
- Settings profile screenshots (`settings/profile_light.png`,
  `settings/profile_dark.png`, `settings/profile_compact_200.png`) show the real
  Settings profile form using FormField/FormErrorSummary/FormActions with
  required/optional markers and no visual regressions. Settings semantics audit
  reports 0 errors in TCC and LLVM.

`forms-goldens.sha256` records the evidence image hashes.

## Known limitations

- Autofocus is intent only (`FormFieldHandle.focus_key`); the builder never
  mutates global focus. Hosts/apps may opt in by focusing that key.
- `FormErrorSummary` returns an invalid `NodeId` when `errors` is empty; callers
  add it conditionally (`if(summary.is_valid())`). This mirrors other optional
  components (menu/tooltip/toast host).
- The summary body is optional; it is not synthesized. This avoids a 200%
  text-scale Alert padding collision while keeping the Alert title and rows.
- `FormField` composes the existing single-line/multiline text input only. Other
  controls (select, checkbox, radio) can be placed in a `FormSection` directly
  when their own semantics already satisfy the form.
- `FormErrorSummary` is announced as a `Role.Group` wrapper containing an
  `Alert`; this avoids publishing two competing alert live regions.
- No `unsafe`, `panic`, `unwrap`, `expect`, `unreachable`, or raw pointer was
  added to the shipped UI path. The only `unsafe` calls in the new test code are
  the existing test-style formatting helpers already used across the suite.

## Self-review

- [x] Additive API only; existing component signatures unchanged.
- [x] Uses existing TextInput/TextArea/Button/Alert instead of duplicating them.
- [x] Token colors/spacing only; no hidden state or global focus mutation.
- [x] Required/optional, hint/error, disabled/read-only, autofocus intent,
      actions, and a11y relations are covered by behavior assertions.
- [x] Catalog regenerated and count/metadata tests updated.
- [x] Settings profile is a real acceptance case, not a gallery-only path.
- [x] Goldens generated with `--update-goldens`, inspected, and losslessly
      re-compressed after generation.
