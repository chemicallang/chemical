# Chemical UI — component catalog, API index, and test harness

**Status:** normative, v1 · **Date:** 2026-11-27
**Companions:** [`API.md`](API.md) §11/§12, [`CONTRACTS.md`](CONTRACTS.md) §11,
[`DESIGN.md`](DESIGN.md), [`EXECUTION.md`](EXECUTION.md) P4.1/P5.8/P6.1.

Agents must be able to discover the library without grepping source. P4.1 ships
the catalog schema, `ui_api_index.json`, the state matrix generator, and the
minimal lint. P5.8/P6.1 expand docs/tests; they are not the first delivery.

---

## 1. ComponentMeta schema (JSON)

Every `ui_kit` component exports a descriptor; `chemical ui catalog --json`
generates a stable array. Required fields:

```json
{
  "name": "Button",
  "module": "ui_kit",
  "summary": "Primary/secondary/ghost/destructive action.",
  "props_schema": { "$schema": "https://json-schema.org/draft/2020-12/schema", "type": "object", "properties": {}, "required": [], "additionalProperties": false },
  "slots": [{"name":"leading","required":false},{"name":"label","required":true}],
  "variants": {"variant":["primary","secondary","ghost","danger"],"size":["sm","md","lg"]},
  "defaults": {"variant":"secondary","size":"md","disabled":false,"loading":false},
  "required_a11y": ["name"],
  "keyboard": ["Space/Enter activates","Tab focuses","Escape cancels loading"],
  "states": ["default","hover","focus","pressed","disabled","loading","error","dark","compact","rtl","text200"],
  "examples": [{"title":"Primary","code":"..."},{"title":"Danger","code":"..."}],
  "a11y_contract": {"role":"Button","states":["disabled","busy"],"relations":[]},
  "tags": ["action","form"]
}
```

Rules:

- `props_schema` is generated from the `Props` struct; a component packet fails
  if it cannot generate. Token enums appear as string enums; defaults are
  explicit; `@optional`/defaulted fields are not `required`.
- `slots` are the only supported content injection; a component with free-form
  children says `"children": true` instead.
- `states` is the mandatory test matrix. P4.1 generates the state/golden
  checklist; the parent checks every cell.
- `a11y_contract` names the role, states, relations, and announcements. It is
  asserted by `ui_test`.
- Two examples minimum, compile-checked in `lang/tests/ui/catalog_snippets/`.

`ui_api_index.json` (generated, committed) contains every public symbol,
signature, default, enum member, `Props` field, slot, and protocol method. CI
fails on a removed/renamed symbol or changed signature/default without an
amendment. This is the API-freeze gate.

---

## 2. Discoverability

- `chemical ui catalog [--json] [--search Q] [--tag T]`; aliases
  (`dropdown`→Select, `modal`→Dialog) are part of the catalog.
- `ui_icons::find(name) : Option<IconId>` and `ui_icons::list()`; no magic ids.
- `chemical ui tokens [--json]`; every token has a swatch/preview.
- `.agents/skills/ui/SKILL.md` is the hand-written agent guide; `lang/docs/ui/CONTRIBUTING.md`
  is the hand-written internal rule sheet. `llms.txt`, `catalog.generated.md`, and
  `lang/docs/ui/components/*.md` are generated from `catalog.json` by
  `scripts/ui_catalog.py` and drift-checked with `scripts/ui-catalog.sh --check`
  (P5.8). Do not hand-edit generated pages.
- Each generated component doc has: props/types/defaults/values, minimal usage,
  semantics/a11y, keyboard, do/don't, and a real test filter/golden reference.

---

## 3. Data views (freeze before P4.8)

All data views use `ItemSource`/`Key`/virtualization (CONTRACTS §2) and must not
allocate per offscreen row.

```chemical
@direct_init
public struct ListProps {
    var item_count : size_t
    var estimated_extent : float
    var overscan : u16
    var axis : Axis
    var selection : SelectionMode       // None | Single | Multiple
    var test_id : string_view
}

@direct_init
public struct TableProps {
    var columns : &[TableColumn]
    var source : &TableSource          // virtualized cell source
    var selection : SelectionMode
    var sort : Option<SortSpec>
    var filter : Option<string_view>
    var test_id : string_view
}

public interface ItemSource {
    func count(&self) : size_t
    func key(&self, index : size_t) : Key
    func item(&self, b : &mut ViewBuilder, index : size_t) : NodeId
    func extent(&self, index : size_t) : float
}
```

`Table`/`Tree`/`VirtualList` require a `Key` per row; a column resize invalidates
only the text break cache, not the whole row tree. `Table` selection/sort/filter
events are typed payloads. A non-virtualised list >200 items is `UI-LIST-001`.

```chemical
public enum SelectionMode { None, Single, Multiple }
@direct_init public struct TableColumn {
    var id : string_view; var title : string_view; var width : Dim
    var align : TextAlign; var sortable : bool
}
public variant SortSpec { Ascending(column : string_view) Descending(column : string_view) }
public interface TableSource {
    func count(&self) : size_t
    func row_key(&self, index : size_t) : Key
    func row_extent(&self, index : size_t) : float
    func cell(&self, b : &mut ViewBuilder, row : size_t, column : string_view) : NodeId
    func sort(&mut self, spec : SortSpec)
    func filter(&mut self, query : string_view)
}
```

`TableProps` carries `source : &TableSource` (monomorphized/generic), columns,
selection, sort/filter; the runtime virtualizes rows and calls `cell` only for
visible cells. `TreeSource` adds `expanded(key)`/`set_expanded(key,bool)`/
`children(key)`. Sort/filter are app-implemented on the source; the table emits
typed events and does not rebuild all rows.

---

## 4. Test harness (v1)

`UiHarness` is declared canonically in [`API.md`](API.md) §11. This
document defines only the additional test helpers and expectations:

- `find_all(Query)`, `within(parent, Query)`, `focused`, `scroll_offset`,
  `wait_until`, `app()/app_mut()`, `set_scale`, IME/drag/touch.
- `settle() : Result<u32, UiError>` with a documented frame bound;
  `screenshot : Result<Screenshot, UiError>`; `assert_golden` with
  `GoldenOptions { max_diff_pixels=0, yiq=0 }` by default.
- All mutators return `Result` for stale/forged ids.


`GoldenOptions { max_diff_pixels : u32 = 0, yiq : float = 0.0, masks : &[Rect] }`;
the default is bit-exact. `masks` are device-space rectangles: a pixel whose
centre falls inside a mask is excluded from the diff. `yiq` is accepted but
currently ignored. `screenshot` returns `{path, width, height, hash}`.
`assert_golden` writes `*.diff.png`/`*.new.png` on failure. `settle` has a
documented bound (e.g. 120 frames) and returns `UiError.Timeout` if unstable.

Every component packet checks: semantics, geometry, all state goldens,
keyboard/focus, a11y relations, overflow, 200% text, light/dark/compact.

---

## 5. Goldens and independent specs

- The first golden must be accompanied by a `ComponentSpec` (roles, names,
  required states, slot contents, token spacing) generated from
  `ComponentMeta`; a golden alone cannot certify completeness.
- Page-pattern goldens have a `PageSpec` (required elements, hierarchy,
  responsive states).
- Agents may not "fix" a golden to match a broken layout unless the semantic
  spec also changes and the parent approves.
- `--update-goldens` writes old/new/diff and requires parent review.
- Pinned font makes headless goldens bit-exact; system-font/GPU/WASM goldens are
  per-platform tolerance and non-gating for cross-machine equality.

---

## 6. Minimal lint at P4.1

Ship these before the kit grows; P5.9 only adds rules:

| Rule | Severity | Scope |
|------|----------|-------|
| `UI-KEY-001` unkeyed list item / duplicate key | error | lib + app |
| `UI-LIST-001` non-virtualised list >200 items | error (audit) | app |
| `UI-RAW-001` raw color/px in kit props | error | kit |
| `UI-A11Y-001` missing name/role | error | kit + app |
| `UI-A11Y-002` missing relation (label/error/controls) | error | kit |
| `UI-PANIC-001` `unwrap`/`expect`/`panic`/`unreachable` | error | lib + app |
| `UI-PANIC-002` `PANIC:` without justification | error | lib |
| `UI-ALLOC-001` infallible growth in hot path | warning | lib |
| `UI-THEME-001` theme branch/raw color in component | error | kit |

`--ui-lint=off` is allowed only for migration and is visible in the audit; CI
uses it nowhere. Rules may be disabled only with a documented parent approval.

---

## 6a. P5.9 lint hardening

`scripts/ui-lint.sh` now implements the full P5.9 rule set. These are
**source-level heuristics**, not compiler-CBI diagnostics: there is no CBI lint
plugin and no claim of AST/dataflow precision. The scanner masks comments and
string bodies, tracks function bodies by brace matching, and reports every rule
with a fix. New rules are:

| Rule | Severity | Scope | Fixture |
|------|----------|-------|---------|
| `UI-IO-001` blocking `fs`/`net`/`http`/`sleep` in `view`/`paint` | error | app + kit | `fixtures/lint/bad_io` |
| `UI-DUP-KEY-001` duplicate literal key in one brace block | error | app + kit | `fixtures/lint/bad_dup_key` |
| `UI-ICON-001` icon-only node without a nearby name | error | app + kit | `fixtures/lint/bad_icon` |
| `UI-TOKEN-001` raw hex/`Color{}`/`Color.new` in view/paint | error | app + kit | `fixtures/lint/bad_token` |
| `UI-PANIC-003` trap in `ui*` plus `font`/`image`/`window` | error | lib + app | `fixtures/lint/bad_panic3` |
| `UI-SAFE-001` `unsafe` in app `view`/`paint` without a host boundary | error | app + kit | `fixtures/lint/bad_safe` |

Details and honest limits:

- **`UI-IO-001`** only inspects bodies whose function name is exactly `view` or
  `paint` (methods included). Setup, `update`, controller and worker functions
  are deliberately out of scope. Detection is textual over masked code, so
  comments and string literals cannot trip it.
- **`UI-DUP-KEY-001`** is intentionally narrow. It compares a key literal when
  the call is inside the *same function and the same innermost brace block*.
  `key_of`/`key_pair` are only compared when every suffix argument is a numeric
  literal; a dynamic suffix (for example `(key.id() << 8) | i`) is not analysed.
  A bare `key("row")` in a loop body is flagged because every iteration would
  reuse it. The rule does **not** flag identical literals in sibling `if`/`else`
  branches or in different functions, and it does not perform dataflow to prove
  two dynamic expressions produce the same value. This avoids flagging
  intentional reuse; full precision needs an AST/dataflow pass.
- **`UI-ICON-001`** looks at raw `b.icon(...)`/`Icon(...)` calls. It accepts a
  nearby `semantics`, `label`, `test_id`, or `aria` in masked code (comments do
  not count). Kit wrappers that carry `IconProps.label` are not flagged; the
  gallery/language tests are outside the scan paths.
- **`UI-TOKEN-001`** complements `UI-THEME-001`: it flags raw `#RRGGBB` string
  literals and `Color { ... }`/`Color.new`/`Color.rgba`/`Color.from_u32` inside
  app/kit `view` or `paint` bodies. Theme setup, parsing helpers and theme
  construction remain allowed. Use a semantic `ColorToken`.
- **`UI-PANIC-003`** scans `lang/libs/ui*`, `lang/libs/font`,
  `lang/libs/image`, `lang/libs/window`, and `lang/compiled/ui_*` for
  `unreachable`, `panic(`, `trap(` and `abort(`. Every hit must be replaced or
  listed in [`PANIC_WHITELIST.md`](PANIC_WHITELIST.md) with a `path:line`, a
  mechanical proof, and a test/guard. The parser rejects missing proofs and
  stale rows (a row whose line no longer contains a trap), so a moved site fails
  rather than being silently suppressed. Current reviewed tree: 39 guards (38
  in `font`/`image`/`window`, 1 in `ui_probe`), all with same-function proofs.
- **`UI-SAFE-001`** only inspects `view`/`paint` bodies in UI apps. It ignores
  `unsafe func` bodies and accepts an explicit `host boundary` /
  `UI-SAFE-001: allow` proof comment. Language tests, kit internals/host
  adapters (not named `view`/`paint`) are outside the scan paths.
- **`UI-PANIC-001`/`UI-PANIC-002`** now also scan `lang/tests/ui` and the UI app
  sources. Intentional language/compiler-negative tests (`lang/tests` outside
  `lang/tests/ui`), the contract probe, and lint fixtures stay excluded. P5.9
  removed the last unchecked access in `lang/tests/ui/src/semantics.ch` rather
  than exempting it.

Migration escape: `scripts/ui-lint.sh --ui-lint=off` (or `--off`) prints a typed
`skipped` status with `"reason":"opt-out"` and exits 0. It is explicit by design;
CI never passes it. `scripts/ui-test.sh --tcc --filter lint` runs the clean scan,
all fixtures, the seeded multi-rule app, and the `--json` counts. The seeded
`bad_multi` fixture must trip at least three independent rules; the clean
fixture must stay clean.
