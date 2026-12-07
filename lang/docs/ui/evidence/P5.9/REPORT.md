# P5.9 — `ui_lint` hardening

**Packet:** P5.9 · **State:** review (source-level core) · **Date:** 2026-12-08
**Branch:** `main` · **Commit:** `bc74a1b94` · tag `ui-P5.9a`
**Scope:** source-level UI lint rules, fixtures, panic whitelist, and CI filter.

## State note

This packet is marked **review**, not done. The 15 source-level rules,
fixtures, whitelist parser and CI filter are real and green; P5.9 also names
compiler-CBI diagnostics, which are **not** implemented. The committed core is
tagged `ui-P5.9a`.

## What changed

`scripts/ui-lint.sh` now runs 15 rules. The P5.9 additions are real static
checks over masked Chemical source (comments/strings removed, function bodies
tracked by brace matching). They are **source-level heuristics, not compiler-CBI
diagnostics**; no CBI lint hook is implemented or claimed.

| Rule | Check | Fixture |
|---|---|---|
| `UI-IO-001` | `fs::`/`net::`/`http::`, synchronous file calls, `sleep`/`sleep_ms` in a `view`/`paint` body | `bad_io` |
| `UI-DUP-KEY-001` | duplicate literal keys in one function + innermost brace block; numeric `key_of` suffix only; bare key in a loop body | `bad_dup_key` |
| `UI-ICON-001` | raw `b.icon`/`Icon` without nearby `semantics`/`label`/`test_id`/`aria` (comments excluded) | `bad_icon` |
| `UI-TOKEN-001` | raw `#RRGGBB`, `Color{...}`, `Color.new/rgba/from_u32` in app/kit `view`/`paint` | `bad_token` |
| `UI-PANIC-003` | `unreachable`/`panic(`/`trap(`/`abort(` in `ui*` plus `font`/`image`/`window`; whitelist required | `bad_panic3` |
| `UI-SAFE-001` | `unsafe` in app `view`/`paint`, unless inside `unsafe func` or a host-boundary proof | `bad_safe` |

Also hardened:

- `UI-PANIC-001`/`UI-PANIC-002` scan `lang/tests/ui` and UI app sources. The
  contract probe and non-UI language/compiler-negative tests stay excluded.
- `UI-KEY-001` now recognises the app-local `mk(...)` key helper and ignores
  comments/strings while scanning a loop body.
- `--ui-lint=off` / `--off` prints a typed `skipped` result with
  `"reason":"opt-out"`; CI never passes it.
- `scripts/ui-test.sh --tcc --filter lint` runs the clean scan, every fixture,
  the seeded multi-rule app, and the JSON count report.
- `PANIC_WHITELIST.md` is parsed by the linter. A row needs `path:line`, a
  mechanical proof, and a test/guard. Stale rows and missing proofs fail.

## Rule coverage / findings

Clean tree scan:

```
ui-lint: pass (0 findings; UI-PANIC-003 39 hits, 39 whitelisted)
```

Fixture scan:

```
ui-lint fixtures: clean=pass bad_key=fail ... bad_io=fail bad_dup_key=fail
bad_icon=fail bad_token=fail bad_panic3=fail bad_safe=fail
ui-lint fixtures: multi caught=5 rules=UI-DUP-KEY-001,UI-ICON-001,UI-SAFE-001,UI-THEME-001,UI-TOKEN-001
ui-lint: PASS
```

Real findings fixed rather than suppressed:

- `lang/tests/ui/src/semantics.ch`: replaced
  `var ch = oc.take_unchecked()` with a checked `var Some(chv) = oc else
  return`; the test no longer performs an unchecked access (`UI-PANIC-001`).
- `UI-PANIC-003`: 39 existing `else unsafe { unreachable }` guards are safe
  destructures immediately after a same-function `is Err`/`is Ok`/`is None`
  guard. They are listed individually with proofs in
  `lang/docs/ui/PANIC_WHITELIST.md` (38 in `font`/`image`/`window`, 1 in
  `ui_probe`). No `ui_lint` hit was silently ignored: removing a proof or
  moving a line makes the lint fail (manually verified with a stale row and a
  missing-proof row).

No false positive remains in the gallery/apps: `UI-DUP-KEY-001` does not flag
sibling `if`/`else` keys, `.id()`-derived keys, or dynamic suffix expressions;
`UI-KEY-001` accepts `mk(...)`; `UI-ICON-001` accepts the kit `icon()` wrapper
and its nearby semantics.

## Verification

| Command | Result |
|---|---|
| `scripts/ui-lint.sh` | PASS, 0 findings, 39/39 whitelisted |
| `scripts/ui-lint.sh --fixtures` | PASS, clean clean, 16 bad fixtures red, multi 5 rules |
| `scripts/ui-lint.sh --json` | PASS, per-rule counts, `mode:"source-heuristics"` |
| `scripts/ui-lint.sh --ui-lint=off --json` | typed `skipped` opt-out |
| `scripts/ui-test.sh --tcc --filter lint` | PASS |
| `scripts/ui-test.sh --tcc --filter lint --json` | PASS, 0 findings |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS after the `take_unchecked` fix |
| `scripts/ui-verify.sh --self-test` | PASS, 92 manifests valid |
| `scripts/ui-api-index.sh --check` | PASS, 486 declarations |
| `scripts/ui-catalog.sh --check` | PASS |

Logs and JSON are in this directory.

## Honest limits

- **No CBI diagnostics.** This packet implements source-level rules only. Full
  AST/dataflow precision (interprocedural key uniqueness, dynamic key suffix
  comparison, cross-branch list analysis) is not implemented.
- **`UI-DUP-KEY-001` is narrow.** It compares identical key literals within one
  innermost brace block; `key_of`/`key_pair` are compared only for numeric
  literal suffixes. It deliberately does not flag sibling branches or dynamic
  suffix expressions to avoid false positives. Documented in `CATALOG.md` §6a.
- **`UI-ICON-001`** uses a nearby-code window (4 lines before, 6 after), not a
  semantic tree. A label far from the icon in a very large function can be a
  false positive; comments do not satisfy the check.
- **`UI-PANIC-003` whitelist is line-precise.** Moving a whitelisted trap
  requires updating its row; that is intentional so suppression cannot drift.
- **`UI-IO-001`/`UI-SAFE-001`** inspect only functions named exactly `view` or
  `paint`; setup/update/controller/host code is out of scope by design.
- No commit/tag/merge/push was made; parent review owns the integration.
