# P4.4 — text input family

**State:** done · **Date:** 2026-12-01
**Branch:** `feature/ui-v1` · **Base:** P4.3 `da59fbab0`

## Input matrix

Added to `lang/libs/ui_kit/src/component.ch` (29 catalog components total):

| component | props / variants | a11y / semantics | keyboard |
|---|---|---|---|
| TextInput | label, hint, error, placeholder, prefix/suffix, value, max length, count, clear, read-only, disabled, secure, required, invalid, submit/change/clear commands | TextField; label, description, error, required, invalid, disabled, readonly, secure, set_value/focus | Tab focus, Enter submit, Space types |
| TextArea | TextInput props + rows; multiline value/newlines | MultilineTextField; same states | Tab focus, Ctrl+Enter submit, newlines accepted |
| SearchField | TextInput props; clear enabled; optional prefix | SearchBox; clear command | Tab focus, Enter submit, clear |
| PasswordField | TextInput props; secure forced | TextField; secure redaction, required/invalid | Tab focus, Enter submit |
| NumberField | input props + min/max/step/invalid | Spinbutton; invalid/required/readonly | Tab focus, Enter submit |

`TextInputProps.make(label, value, submit_command, change_command,
clear_command, ...)` is controlled by `value`. The P2.4 edit model is seeded
through `text_input_begin(ctx, key, props)` / `UiCtx.begin_edit`; the editable
text node key is `text_input_edit_key(key)`. The field row owns focus, command,
disabled and a11y semantics; the value node owns caret/selection overlay.

## Interaction matrix

| input | behavior |
|---|---|
| Click field row | focuses the field and seeds the edit model from `value` |
| Type | `TextInput`/IME edits the P2.4 model; app reads `ctx.text_state(edit_key)` |
| Select/backspace/delete/undo/redo | P2.4 cluster-safe edit core; controlled app value updated |
| IME preedit/commit/cancel | P2.4 IME state; committed text reaches the app state |
| Enter (single-line) | emits the submit command once |
| Ctrl+Enter (TextArea) | emits the submit command; plain Enter does not |
| Space | inserts text in fields; does not submit |
| Clear | clear button command; app clears value and edit model |
| Password | value rendered as `*`; semantics `secure`; no plaintext in view/a11y |
| Number | `number_parse`, `number_clamp` and min/max/step metadata; invalid semantics |
| Disabled/read-only | focus/command/edit skip; disabled has no hit target |

## Gallery

8 optimized goldens under `lang/tests/ui/fixtures/kit/` now include a
`Form inputs` section after `Controls`:

- empty TextInput with placeholder and `0/32` count
- focused filled TextInput with `15/64` count and clear button
- error TextInput with invalid red border and error text
- disabled and read-only fields
- secure PasswordField (`*******`, no plaintext)
- SearchField with clear button
- invalid NumberField
- multiline TextArea with two real lines

All light/dark, comfortable/compact, 1×/2× modes were inspected. The existing
P4.3 gallery bounds invariant now also checks the form section; no child
overflow, sibling text overlap or control overlap was accepted. Style-store
resets at gallery/icon suite boundaries isolate the intentional 512-entry
style-overflow test from later goldens.

| file | raw FNV | sha256 |
|---|---|---|
| `gallery_light_1x.png` | `0x8f0ede330dcadb4e` | `cac8f637d38afe45abeb1988dc0f62addb649ee37492a0149a4fe263a6f28beb` |
| `gallery_light_2x.png` | `0x7b1b01c0bdd2077c` | `f6793244e765b32d2fe15a44d30ff326de7f739de48259835a6078cb522faed6` |
| `gallery_light_compact_1x.png` | `0xee862dcb1d64e93a` | `9f73d45578b6787a296b9373254cea8cef9c83e466ea2c9e3f54de06a9e47360` |
| `gallery_light_compact_2x.png` | `0x181eda8048b488b4` | `6727e3d68e548ff392af39e233cdd126bdbc15b2a2d993ebc4a03bb6c913f288` |
| `gallery_dark_1x.png` | `0xd9b22041241d9e0e` | `5f0bbecb53f78b70f1104d6cbff1e391da258cc4f45f6fc972f2c8f633419d19` |
| `gallery_dark_2x.png` | `0xe9fac6fa98a313ac` | `8c300cf9a2067e2b60fbc7e3574b0c67fc1156d160de76b00be5cc0dc8078f56` |
| `gallery_dark_compact_1x.png` | `0xfaed344703c521c7` | `bfd34aa6ada1e0627024e554c162dc7149f2f84ac0dd5fce328bad410619702b` |
| `gallery_dark_compact_2x.png` | `0x948f37d441d3c637` | `b1b423a96dc72969ecfc43f6359359032dd8e7bfdd9cb2de42282c130df5b3a6` |

## Verification

| command | result |
|---|---|
| `ui-test --tcc --filter inputs` | PASS |
| `ui-test --llvm --filter inputs` | PASS |
| `ui-test --llvm --filter inputs --sanitize=address,undefined` | PASS |
| `ui-test --tcc --filter controls` | PASS |
| `ui-test --llvm --filter controls` | PASS |
| `ui-test --tcc --filter design` | PASS |
| `ui-test --tcc --filter '*'` | PASS |
| `ui-test --llvm --filter '*'` | PASS |
| `ui-test --llvm --filter '*' --sanitize=address,undefined` | PASS |
| `ui-catalog.sh --check` | PASS |
| `ui-lint` | PASS, 0 findings |
| `ui-lint --fixtures` | PASS |
| `ui-api-index --check` | PASS, 474 declarations |
| `ui-gen-theme.sh --check` | PASS |
| `ui-gen-design.sh --check` | PASS |

Tests cover focus/click, typing, selection replacement, backspace, undo, IME
commit, clear (text and search), submit (Enter and Ctrl+Enter), max length,
count, password redaction, number clamp/step/invalid, TextArea newline,
disabled/read-only, command counts, and a11y roles/states.

## Blockers / limitations

- Native GTK text command routing remains pending; headless input is wired and
  green. This is inherited host integration, not faked.
- TextArea renders newline-separated line boxes; the single edit overlay anchors
  to the first line. Full multiline caret/selection rendering is a follow-up.
- NumberField exposes validation metadata and helpers; the app owns numeric
  parse/clamp/step policy.
- No date/time/color pickers (P4.4b), menus, dialogs, charts, or P4.5 work.
- No new tokens were added. `UiCtx.begin_edit` and `set_edit_options` are the
  only public API additions (API index 474).
- TCC `--emit-c --cc-sanitize` remains blocked by pre-existing generated-C
  const-qualified font-cache assignments; LLVM ASAN is the sanitizer evidence.
