# Universal Runtime Professionalization Plan

**Status:** Proposed architecture and implementation roadmap

**Progress:** Phase 1 foundational runtime contracts implemented (see §8).

**Scope:** `lang/libs/page`, `lang/libs/universal`, `lang/libs/universal_cbi`,
`lang/libs/universal_parser`, `lang/libs/js_cbi`, `lang/libs/js_parser`, and the
universal component test suites.

This plan is intentionally broader than a bug list. The current problems are
coupled: server rendering, client code generation, hydration, and the JavaScript
front end each have their own partial model of the same component. The goal is a
single, testable contract with a production-quality output model and a small,
specialized runtime. The runtime must retain the complete supported Universal
feature set; reduction means removing unreachable implementation, duplication,
legacy paths, and accidental API surface, not removing features.

The existing `lang/docs/universal-cbi-improvements.md` contains useful detailed
findings and individual fixes. This document is the architectural sequencing
plan for the three concerns that need to be solved together:

1. HTML currently being copied into the JavaScript bundle.
2. Bugs caused by duplicated and implicit behavior, especially in `page` and
   `universal_cbi`.
3. Two JavaScript parser implementations that have already diverged.

---

## 1. Assessment

### 1.1 What is good

The current system has the foundations of a viable SSR framework:

- `HtmlPage` separates head, HTML, CSS, and JavaScript output.
- Universal components have server functions and client component functions.
- Hydration can adopt existing DOM nodes instead of always replacing them.
- Signals, computed signals, effects, portals, refs, error boundaries, and
  hydration mismatch warnings exist in the runtime.
- `universal_parser` is already used by the runtime `universal` package, so the
  parser is not limited to compiler-time use.
- There are compiler-plugin regression tests and a browser E2E direction.

This is a promising prototype-to-framework transition point. It is not yet a
professional framework boundary because the contracts are implicit and several
correctness decisions are made by string manipulation.

### 1.2 Main architectural weaknesses

#### HTML is transported through JavaScript

`universal_cbi/src/converter/converter_jsx.ch` renders a component on the server,
captures the resulting HTML with `capture_html_delta_to_js`, and emits a template
literal passed to `$_uc_h(html, name, props)`. The runtime then assigns that HTML
to a temporary container with `innerHTML` before dispatching hydration.

This causes:

- duplicated bytes: the same markup exists in the HTML response and JS;
- duplicated parsing: the browser parses the markup once as HTML and again as a
  JavaScript string/template;
- difficult escaping rules for backticks, `${`, backslashes, control bytes,
  quotes, and `</script>`;
- a transport-level dependency between `page`, `html_cbi`, and `universal_cbi`;
- an awkward distinction between root hydration and child hydration;
- poor CSP and caching characteristics when page-specific markup is embedded in
  executable code.

The current escaping in `capture_html_delta_to_js` is defensive but is treating
the symptom. The professional design should not send SSR HTML through JS at all.

#### Runtime behavior is an untestable embedded string

`HtmlPage::defaultUniversalSetup()` appends a large JavaScript program directly
from a Chemical string literal. This makes normal JavaScript tooling, linting,
coverage, unit testing, source maps, and browser debugging difficult. Runtime
state, hydration, effects, event handling, portals, and serialization are all
coupled to one page method.

The current size is also partly self-inflicted. `page.ch` contains public-looking
globals, compatibility helpers, error helpers, portal helpers, inner-HTML
handling, context handling, hook shims, and DOM operations in one monolithic
bundle. The important question is not whether a function exists in `page.ch`;
it is whether generated code can reach it. Today that reachability is not
declared or checked.

#### SSR and hydration do not share one render model

The CBI converter emits server calls, client source, reactive wrappers, and
hydration boundaries in separate paths. SSR expression handling and client
expression handling have different supported subsets. An expression can
therefore produce valid client output while producing empty or incorrect SSR
output. This is the root class behind empty initial content, `null` attributes,
and hydration mismatch bugs.

#### The runtime has hidden global and positional assumptions

The runtime uses global names such as `$__uni_dispatch`, `$_ur`, and
`$__uni_current_instance`. Hydration is largely positional. Component discovery
and JS ordering are repaired with `pageJs` string range movement. These choices
make nested components, reordered lists, multiple pages, and failures during
hydration harder to reason about.

#### The parser split has already become semantic drift

`js_parser` and `universal_parser` both define `JsTokenType`, lexer behavior,
parser logic, and related AST concepts. The universal version adds JSX/state and
new operators, while the JS version has a different enum ordering and feature
set. `universal` also has a separate source re-emitter in
`lang/libs/universal/src/converter.ch`.

This is not merely duplicated code. It creates incompatible AST/token contracts
and means a syntax fix can work in `#universal` but fail in `#js`, or vice versa.

### 1.3 Professionalism verdict

The system is a capable experimental SSR/hydration implementation, not yet a
professional production framework. The most important gaps are correctness
contracts, output duplication, safe serialization, parser ownership, and tests
that execute the generated result. Adding more components before resolving those
gaps will increase the bug surface faster than it increases capability.

---

## 2. Target architecture

### 2.1 Server HTML remains the source of truth

The target output is:

```text
HTML response:        SSR markup + compact hydration metadata
External JS assets:   shared runtime + component definitions
Inline page JS:       instance mount records only, if required
```

No SSR HTML should be embedded in JavaScript. A component instance should be
represented by a stable hydration boundary in the HTML, for example:

```html
<!--$uni:component=components_Button;id=42-->
<button data-uni-id="42">Save</button>
<!--/$uni:component=42-->
```

The exact marker format is an implementation choice, but it must be:

- valid in element, text, table, and fragment contexts;
- deterministic within a page;
- safe to emit without user data;
- removable or inert after hydration;
- sufficient to identify the component and its serialized props;
- compatible with CSP and external JavaScript.

Prefer a single compact `data-uni`/comment protocol over large inline JSON
attributes. Props should be serialized into a page manifest or inert JSON script
block, not executable JavaScript. The runtime finds the existing boundary and
hydrates it in place.

### 2.2 Separate runtime, component definitions, and instance data

`HtmlPage` should collect typed output sections rather than treating all JS as a
single mutable string:

- `head`: metadata and explicitly requested head assets;
- `html`: server markup;
- `css`: deduplicated styles;
- `runtimeAssets`: shared universal runtime reference;
- `componentAssets`: deduplicated client component definitions;
- `hydrationManifest`: component IDs, names, and serialized props;
- `inlineBootstrap`: a small bootstrap that loads/starts hydration.

The first migration may serialize these sections back into the current API, but
the internal representation must stop requiring `move_js_range` and HTML-to-JS
capture.

### 2.3 One component intermediate representation

`universal_cbi` should produce a component IR with explicit artifacts:

- server render operations;
- client component function/closure;
- reactive bindings and dependency reads;
- event/property bindings;
- hydration boundary metadata;
- source locations and diagnostics.

SSR output, client output, and hydration metadata should be generated from this
IR. This does not require building a full JavaScript compiler immediately. It
does require that all three outputs come from the same resolved node model and
that unsupported constructs produce diagnostics instead of being silently
dropped.

### 2.4 One parser family with JSX as a mode

Create one owned package, preferably `js_parser` renamed or promoted to a shared
JavaScript syntax package. It should provide:

- one token enum and lexer;
- one AST hierarchy;
- one expression/statement parser;
- one source-location and diagnostic model;
- one printer/emitter interface;
- feature flags or parser modes for JSX, Chemical interpolation, and the
  restricted `#js` surface.

Recommended modes:

- `JavaScript`: ordinary `#js` source;
- `JavaScriptWithJsx`: universal component source;
- `JavaScriptWithJsxAndChemicalEscapes`: compiler macro input where `${...}`
  escapes into Chemical expressions;
- `JavaScriptFragment`: runtime parsing of a fragment or expression.

JSX should be an extension in the lexer/parser state machine, not a second
parser. `universal_parser` should become a compatibility facade during
migration, then be deleted or reduced to mode configuration. `universal` should
use the shared AST printer/emitter rather than maintaining a third handwritten
re-emitter.

The enum must have one authoritative definition. Do not copy token enums into
bindings. If a CBI-facing enum remains, add an automated synchronization check.

### 2.5 Runtime ABI and size policy

The generated client program is the only supported caller of the Universal
runtime. Component authors may use the documented component API, but they must
not call runtime globals directly. `universal_cbi` therefore owns a small,
versioned runtime ABI.

The ABI must be generated from the converter, not maintained by manually reading
`page.ch`:

1. Every CBI emission site registers the runtime symbol it emits, including
   symbols emitted indirectly by JSX, hooks, portals, refs, context, and
   hydration.
2. The CBI produces a `RuntimeRequirements` manifest for each compiled page.
3. The page linker selects the runtime modules required by that manifest and
   rejects an undeclared runtime symbol.
4. A production build fails if a runtime module is unreachable, duplicated, or
   emitted more than once.

This preserves all supported features while allowing the implementation to be
split into small internal modules:

- `core`: value unwrapping, lifecycle context, error reporting;
- `signals`: state and computed subscriptions;
- `render`: vnode creation, fragments, text, and DOM creation;
- `hydrate`: boundary lookup and DOM adoption;
- `props`: property, attribute, event, class, style, and ref application;
- `effects`: effect registration, dependency comparison, cleanup;
- `portal`: portal creation, movement, floating placement, and inert modal
  behavior;
- `context`: named context/provider behavior;
- `reconcile`: keyed and unkeyed child updates;
- `bootstrap`: manifest loading and mount scheduling.

The final bundle may still include all modules for a page using all features,
but the code should have one implementation per behavior and no unused public
aliases. The runtime ABI should expose only the symbols generated by
`universal_cbi`; internal functions should be lexical/module-local where the
bundling format permits it.

#### Runtime reduction rules

- Delete dormant hydration designs and code paths that are not selected by the
  current compiler. Do not keep a second template hydration engine “for later”.
- Do not ship compatibility aliases after the migration window. Compatibility
  belongs in a separately opt-in legacy asset.
- Do not emit both a generic and specialized implementation for the same DOM
  operation. Centralize property/event/style semantics in `props`.
- Do not expose helpers that are only called by hand-written component code.
  Replace raw runtime calls with CBI-generated operations or a typed component
  API.
- Use one error path, one value-unwrapping path, one subscription path, and one
  mount scheduler.
- Keep development diagnostics in a development runtime or compile-time output;
  do not include verbose warnings, protocol assertions, and source metadata in
  the production runtime unless explicitly enabled.
- Minify only after structural validation. Minification is not a substitute for
  eliminating dead code or duplicate behavior.

#### Size and performance gates

The plan must establish measured budgets before implementation. The exact values
should be chosen from a baseline build, but the CI gates must include:

- production runtime bytes, minified and compressed;
- per-component definition bytes;
- per-instance hydration metadata bytes;
- number of DOM nodes visited during hydration;
- first hydration duration for small, medium, and large fixtures;
- state update duration and number of DOM writes;
- mount queue latency and memory retained after unmount.

Budgets are regression gates, not aspirational documentation. A feature that
increases the runtime must identify the required ABI symbols and include a
measured justification.

### 2.6 Professional generated JavaScript

The output should look like a deliberate compiler product, not a trace of the
converter's internal string operations. The target shape is:

```js
// shared asset
const { mount, state, ... } = UniversalRuntime;

// generated component asset
const Component = (props, ctx) => { /* generated body */ };
export { Component };

// page bootstrap/manifest
UniversalRuntime.hydrate(manifest, { Component });
```

The exact module format depends on the deployment target, but generated output
must have these properties:

- deterministic component and instance ordering;
- stable source-oriented names in development and compact names only in a
  validated production build;
- no repeated `window.` lookup for every operation;
- no repeated runtime implementation per component;
- no SSR HTML template literals;
- no debug comments, diagnostics, or source metadata in production unless
  requested;
- no generated code that relies on accidental global declaration order;
- one bootstrap call and one manifest registration per page;
- component definitions emitted once per page or shared asset;
- valid syntax before minification and after minification;
- source locations preserved through a source-map or generated-location table.

The compiler should emit direct operations for statically known elements and
properties where possible, while retaining the generic runtime path for dynamic
elements, spreads, portals, refs, and keyed lists. This is the same principle
used by mature UI compilers: preserve the expressive feature surface, but avoid
paying the fully generic runtime cost for every static node.

Do not optimize by changing semantics. For every specialized operation, compare
its result with the generic reference implementation in the compiler-plugin
tests before enabling it by default.

---

## 3. Implementation phases

### Phase 0: Freeze the contract and establish baselines

**Deliverables**

- Document the current generated-output contract and supported hook/syntax
  surface.
- Add golden fixtures containing SSR HTML, hydration metadata, client output,
  and final DOM output.
- Record current failures from `lang/compiled/universal_failures.md` and the
  universal compiler-plugin tests as named regression IDs.
- Add a generated-output validator that parses every emitted JS artifact before
  it is accepted.
- Add a diagnostic for every AST node that the converter cannot emit. No
  `default => {}` path may silently discard executable statements.

**Exit criteria**

- The baseline suite reports known failures explicitly.
- Invalid or partially emitted JavaScript is a compile failure, not a browser
  failure.
- Every later phase can compare SSR, generated client code, and hydrated DOM.

### Phase 1: Define, extract, and reduce the runtime

**Deliverables**

- Inventory every runtime symbol currently emitted by `universal_cbi`, including
  symbols emitted by `converter_core`, `converter_jsx`, hook conversion, portal
  conversion, and hydration bootstrap.
- Mark dormant paths such as the unused template-builder hydration design and
  remove them or explicitly move them to a separate experimental target.
- Move the runtime from `page.ch` into a real modular `.js` source asset.
- Introduce the generated `RuntimeRequirements` manifest and fail on undeclared
  or unresolved runtime symbols.
- Keep every currently supported feature, but implement each behavior once and
  eliminate aliases, duplicate prop paths, duplicate mount paths, and debug-only
  code from the production asset.
- Replace the single current-instance global with an explicit mount context or a
  stack-safe context API. Preserve hook/effect semantics while removing hidden
  mutable ownership.
- Define and enforce the supported hook surface. Implement every emitted hook or
  reject it at CBI compile time; never emit a call to an optional function that
  may not exist.
- Add runtime versioning and development-only protocol assertions.
- Emit an external, cacheable runtime/component asset in production, with an
  inline mode retained only for development or explicitly requested deployment
  targets.

**Exit criteria**

- Every runtime symbol is either reachable from generated CBI output or absent
  from the production bundle.
- Runtime source can be linted, parsed, profiled, and debugged as JavaScript.
- The full supported feature matrix passes the `lang/tests` compiler-plugin
  suite.
- A component error cannot abort unrelated queued mounts.
- The production runtime meets the agreed byte, hydration, update, and memory
  budgets.

### Phase 2: Remove HTML from the JavaScript bundle

Implement this before optimizing the component library.

**Deliverables**

- Replace `capture_html_delta_to_js()` and `$_uc_h(html, ...)` as the normal
  hydration path.
- Emit stable component boundary markers and an instance manifest during SSR.
- Make the client locate and hydrate existing DOM ranges.
- Define behavior for fragments, text roots, nested components, portals, tables,
  and components whose SSR output is empty.
- Keep a temporary compatibility mode for old generated pages, guarded by an
  explicit version marker. Remove it after all compiled examples migrate.
- Use inert JSON or a safe data channel for props; centralize HTML and JS
  escaping in serializers with hostile-input tests.
- Emit one page bootstrap and a manifest instead of one dispatch snippet per
  server-rendered component instance where batching is possible.

**Important design rule**

If a value cannot be safely and deterministically represented in SSR metadata,
do not emit a partial value such as `null` or an unescaped string. Emit a
diagnostic or defer the binding with an explicit marker.

**Exit criteria**

- No generated `pageJs` contains SSR component HTML.
- Browser network/output inspection shows markup is present once, in HTML.
- Hydration does not assign `innerHTML` merely to reconstruct SSR output.
- CSP-compatible external runtime/component assets work.

### Phase 3: Unify SSR and client conversion around the component IR

**Deliverables**

- Introduce one SSR evaluator for attributes, text, children, and conditions.
- Introduce one attribute renderer parameterized by output target and escaping
  policy.
- Introduce explicit conversion contexts instead of mutable flags such as
  attribute mode and reactive-dereference mode.
- Generate reactive bindings from dependency analysis, not ad-hoc checks of
  expression text.
- Make spreads, event handlers, style, boolean properties, and children obey
  documented SSR/client rules.
- Add keyed list support and define reconciliation semantics before adding more
  data-heavy components.
- Replace fixed-size attribute scratch arrays with bounds-checked growable
  storage.
- Make the IR the source of the `RuntimeRequirements` manifest so runtime calls
  cannot be introduced by one converter path without being accounted for.
- Add a static/dynamic lowering decision: static nodes use compact direct
  creation/patch operations; dynamic nodes use the shared runtime primitives.
- Make generated code deterministic so byte diffs identify semantic changes,
  not hash-map or traversal-order noise.

**Exit criteria**

- The same fixture has equivalent initial SSR and post-hydration DOM.
- State-derived text and attributes either SSR correctly or are intentionally
  marked as client-only.
- Reordering a keyed list preserves node identity, focus, and input values.

### Phase 4: Consolidate the JavaScript parser

**Deliverables**

- Select `js_parser` as the migration base, or rename it to a neutral shared
  package such as `js_syntax`.
- Port JSX, `state`, Chemical escape handling, and universal-specific syntax as
  parser modes/features.
- Make `js_cbi`, `universal_cbi`, `universal`, and both IDE integrations consume
  the same token and AST packages.
- Replace `universal/src/converter.ch` with the shared printer/emitter.
- Add differential tests that parse the same source in each permitted mode and
  compare AST shape and diagnostics.
- Keep one token enum and add a CI check preventing a second `JsTokenType`.

**Migration order**

1. Make shared AST/token APIs source-compatible with both current users.
2. Port the universal parser tests to the shared parser.
3. Switch `js_cbi` to the shared implementation.
4. Switch `universal_cbi` and runtime `universal` to parser modes.
5. Switch IDE features to the shared AST.
6. Delete duplicate parser/lexer/emitter files and remove compatibility aliases.

**Exit criteria**

- A grammar fix is made in one implementation.
- `#js`, `#universal`, runtime `universal`, and IDE parsing agree on tokens,
  precedence, locations, and errors.
- JSX support remains available without retaining a second JavaScript parser.

### Phase 5: Production output and operational quality

**Deliverables**

- External shared runtime asset with content hashing and cache headers.
- Deduplicated component definitions shared across pages.
- Optional compression/minification performed after structural validation.
- Production code splitting for shared runtime, component definitions, and page
  manifests.
- A readable development output mode and a minified production output mode that
  are generated from the same validated IR.
- Source maps or stable generated-source locations for component errors.
- Development diagnostics for SSR/hydration mismatch, duplicate IDs, missing
  component definitions, unsupported props, and protocol version mismatch.
- Production diagnostics that are observable without exposing user data.
- Release-size and runtime-performance reports attached to the compiler-plugin
  test run.

**Exit criteria**

- Multi-page applications do not duplicate the runtime per page.
- Generated output is valid under CSP and can be inspected with normal browser
  tooling.
- A production hydration failure identifies the component and source location.

---

## 4. Testing strategy

The test strategy is centered in `lang/tests`, especially
`lang/tests/compiler_plugins/universal`. Tests must exercise the complete
artifact, not only converter strings. The runtime is not a separately supported
application API, so its behavior is tested through generated Universal output
and through focused compiler-plugin fixtures that compile and execute the
generated page.

### Parser and AST tests

- Token and AST conformance for common JavaScript syntax.
- JSX elements, fragments, spreads, namespaced/member tags, and nested braces.
- Chemical interpolation and template literals, including ambiguous backticks.
- Error locations and recovery behavior.
- Same-input differential tests across parser modes.
- Token/AST enum synchronization and a test that rejects a second authoritative
  JavaScript token definition.

### CBI compile tests

- Every supported statement and expression emits valid JavaScript.
- Unsupported syntax produces a diagnostic.
- SSR/client expression parity.
- Props, spreads, escaping, event handlers, style, children, refs, and keys.
- Component boundary and manifest generation without HTML in JS.
- Runtime requirement manifest: every generated symbol resolves, and unused
  runtime modules are not emitted.

### Runtime behavior tests in `lang/tests`

Add focused fixtures under
`lang/tests/compiler_plugins/universal/src/` for each runtime capability. The
fixtures should compile the component, execute the generated page, and assert
the resulting DOM/state. If a helper is difficult to reach, that is evidence it
should be made an internal runtime helper rather than a public ABI symbol. Cover:

- mount queue ordering and missing definitions;
- state subscriber mutation during notification;
- nested mounts and effect ownership;
- component, event, and effect error isolation;
- hydration adoption, mismatch recovery, and empty roots;
- keyed insert/delete/move;
- portal movement and modal inertness;
- property semantics for `checked`, `value`, `selected`, `class`, and `style`;
- hostile strings and safe prop transport.

Organize the fixtures by contract rather than by implementation file:

- `runtime_signals.ch`: state, computed values, dependency tracking, disposal;
- `runtime_mounting.ch`: nested components, queue ordering, empty roots;
- `runtime_props.ch`: boolean/value/property/style/class/event semantics;
- `runtime_hydration.ch`: SSR adoption, mismatch recovery, fragments, tables;
- `runtime_lists.ch`: keyed insert/delete/move and focus preservation;
- `runtime_portals.ch`: portal movement, floating placement, modal inertness;
- `runtime_errors.ch`: render/effect/event failures and recovery;
- `runtime_output.ch`: no HTML in JS, valid JS, manifest and size budgets;
- `runtime_leaks.ch`: unmount cleanup, listener disposal, subscriber disposal.

Each regression test should state the layer that failed: parser, CBI conversion,
SSR, manifest, runtime, or component source. This prevents “fixes” in component
code from masking a runtime or converter defect.

### Browser E2E tests

Use the existing components E2E direction for real SSR-to-hydration behavior.
Every interactive component should have at least:

- an SSR assertion before JavaScript runs;
- a hydration assertion after JavaScript runs;
- a one-interaction assertion;
- a repeated interaction assertion;
- a reorder/unmount assertion where applicable;
- a console-error and uncaught-rejection assertion.

### Output budgets and invariants

CI should fail when:

- SSR HTML is present inside generated component JS;
- the same universal runtime is emitted more than once in a production bundle;
- generated JavaScript cannot be parsed;
- hydration changes static SSR unnecessarily;
- unsafe raw dynamic HTML or attribute values bypass the approved serializer;
- a generated component contains an unhandled AST construct.
- a generated runtime symbol is not present in the requirements manifest;
- the production runtime exceeds its byte budget without an approved baseline
  update;
- hydration performs more DOM writes or visits more nodes than the fixture
  budget permits;
- unmount leaves event listeners, subscriptions, effects, or portal containers
  reachable.

### Required test matrix

Every supported feature should be tested across these dimensions where
applicable:

| Dimension | Required cases |
|---|---|
| Rendering | static SSR, dynamic SSR, client-only value, empty output |
| Structure | element, fragment, text root, nested component, portal |
| State | initial value, one update, repeated updates, disposal |
| Props | literal, state-derived, spread, missing, invalid, hostile string |
| Events | one handler, replacement, removal, throwing handler |
| Lists | append, delete, insert, reorder, duplicate/missing key |
| Failures | parser diagnostic, CBI diagnostic, SSR mismatch, runtime exception |
| Output | readable development output, minified production output, CSP mode |

The compiler-plugin test suite should run this matrix against both the TCC and
LLVM paths when the generated page can be built by both. Browser-only behavior
should additionally run through the existing browser E2E setup, but the
authoritative regression fixtures remain in `lang/tests`.

---

## 5. Ownership boundaries after the migration

| Concern | Owner | Must not own |
|---|---|---|
| HTML document assembly, assets, manifest | `page` | JSX parsing or component semantics |
| Signals, hydration, DOM operations | external/shared page runtime | SSR conversion or Chemical AST resolution |
| JS/JSX syntax and AST | shared JS syntax package | page-specific output policy |
| Chemical-to-component conversion | `universal_cbi` | a private parser or private runtime |
| Runtime source parsing/printer API | `universal` | a second AST/printer implementation |
| Generic HTML macro | `html_cbi` | universal hydration internals |
| Component APIs | `components` | workarounds that inject raw page JS |

Raw `page.pageJs.append_*` calls from components should be treated as a design
smell. New behavior should use a runtime capability or a typed component
binding, so the page runtime remains the only owner of the browser protocol.

---

## 6. Priorities and sequencing

The recommended order is:

1. Baseline validation and hard diagnostics.
2. Extract/test the runtime.
3. Remove SSR HTML from JS and introduce the manifest/boundary protocol.
4. Unify SSR/client conversion through a component IR.
5. Consolidate the parser and delete duplicate implementations.
6. Add keyed reconciliation, shared assets, performance work, and component
   library expansion.

Do not begin with a large rewrite of every component. First migrate one small,
one nested, one stateful, one portal, and one list component through the new
protocol. Keep old and new protocols selectable during that period and compare
their SSR HTML, hydrated DOM, events, and console output. Then migrate the
remaining component library mechanically.

## 7. Definition of professional readiness

Universal is ready for serious application use when all of the following are
true:

- SSR markup is sent once as HTML and is hydrated in place.
- The runtime is a normal, tested JavaScript asset rather than an opaque string.
- `page`, `universal_cbi`, and the runtime share a versioned protocol.
- SSR and client output are produced from one component model.
- Unsupported syntax and props fail during compilation with source locations.
- There is exactly one JavaScript/JSX parser implementation.
- Reordered lists, portals, nested components, and errors have defined behavior.
- Generated JavaScript is parsed and structurally validated in CI.
- Browser tests cover SSR, hydration, interaction, cleanup, and console errors.
- Production output supports CSP, caching, source diagnostics, and measurable
  bundle budgets.

Until these invariants hold, adding more hooks or visual components should be
considered feature work on top of an unstable platform, not framework maturity.

---

## 8. Progress log

### Phase 1 (partial) — runtime correctness and ownership

Implemented in `lang/libs/page/src/page.ch`:

- **Correct effect dependency comparison.** `$__uni_run_effects` now resolves
  the deps array through `$__uni_value` before comparing against `lastDeps`
  (previously it compared raw signal objects against resolved primitives, so
  `changed` was always true and every effect re-ran on every instance flush).
- **Ownership-driven resource tracking.** State signals (`$_us`) and computeds
  (`$_ucs`) created during a component render register with the owning instance
  via `$__uni_register_resource`. Each exposes `$_dispose`, and
  `$__uni_dispose` releases `inst._resources` so a long-lived signal can no
  longer retain computeds/effects from removed components.
- **Ownership-driven remount.** `$__uni_mount` disposes a previous instance
  tracked on the same host before mounting a replacement.
- **Portal move no longer looks like an unmount.** Hydration-time portal moves
  are recorded in `window.$__uni_moving_nodes` so the cleanup MutationObserver
  does not dispose the freshly-hydrated owner (this bug silently disabled every
  effect in a component, including focus traps and inert backgrounds).
- **Dev diagnostics toggle.** `window.$__uni_dev` (default on, disable with
  `window.$__uni_prod`) bounds hydration warnings and exposes
  `$__uni_dev_assert`.
- **Keyed hydration adoption.** `$__uni_hydrate_node` now adopts the
  SSR-rendered list range in place (recording `__uni_vnode_key` on adopted
  element nodes) instead of discarding and re-rendering it. Both the hydration
  and fresh-render paths share one keyed reconciler, `$__uni_reconcile_list`.
  Regression test: `runtime.spec.ts::keyed list: hydration adopts SSR nodes
  without removing them` (asserts zero SSR list-node removals during hydration).
- **Reconciler-driven disposal.** The reconciler now disposes component
  instances in a removed subtree via `$__uni_dispose_subtree` /
  `$__uni_clear_range` before removing DOM, so teardown is triggered by the
  operation that removes nodes; the MutationObserver remains only as a safety
  net. Contract test: `runtime_contracts.ch::universal_reconciler_driven_disposal`.

- **Runtime unit-test layer.** Added `lang/compiled/components-e2e/tests/runtime-unit.spec.ts`
  (10 tests) exercising runtime primitives directly against a real DOM,
  independent of components: `$_us` subscribe/dedupe/unsubscribe, `$_ucs`
  dependency tracking and `$_dispose`, `$__uni_run_effects` resolved-value dep
  comparison and cleanup ordering, `$__uni_reconcile_list` keyed reorder
  identity/removal, `$__uni_dispose` cleanup ordering, `$__uni_register_resource`
  attribution, and `$__uni_shallow_equal`. This is the plan's Phase 1 "runtime
  can be tested" exit criterion in pragmatic form (the source is still embedded
  in `page.ch`; full extraction remains open).

- **Reactive reads inside callbacks (derived arrays).** `expr_references_reactive_var`
  and `jsx_expr_needs_reactive_wrapper` now descend into arrow-function bodies
  (`universal_cbi/src/converter/converter_utils.ch`), so
  `var filtered = items.filter(it => it.includes(query))` becomes a `$_ucs`
  computed and `{filtered.map(...)}` stays live. Bare function expressions are
  explicitly excluded from JSX-expression wrapping in `convert_jsx_runtime_expr`
  so event handlers/callbacks are emitted as functions, not signals. This
  unlocks filtering/sorting/data-table/search UIs. E2E:
  `runtime.spec.ts::derived list: filtered array recomputes reactively`,
  `::derived list: SSR renders the unfiltered initial value`.
- **SSR renders object-element `.map()` lists.** `emit_ssr_map_children`
  previously skipped object-literal elements (`ssr_js_eval_from_text` cannot
  represent objects), so any keyed list of objects rendered **empty** in the
  server HTML and only appeared after hydration. The unroller now parses object
  elements (`parse_js_object_properties`) and binds the element text, and
  `convert_jsx_ssr_expression` resolves `item.<prop>` reads against it.
  Verified: keyed list SSR is now `<li>Alpha</li><li>Beta</li><li>Gamma</li>`
  before JavaScript runs.
- **SSR assertion suite.** Added
  `lang/compiled/components-e2e/tests/ssr.spec.ts`, which loads the app with
  `javaScriptEnabled: false` and asserts server-rendered content directly. This
  is the plan's "SSR assertion before JavaScript runs" layer; it caught that
  the E2E suite was only ever exercising post-hydration DOM.

- **Props-derived reactive values (with reassignment safety).**
  `expr_references_reactive_var` treats prop reads as reactive for top-level
  locals, so `var visible = props.items.filter(...)` becomes a computed that
  tracks parent updates. Two guards keep this safe: `collect_assigned_names`
  (a block pre-scan) prevents wrapping any local that is reassigned (Stack's
  `out = out + ...` accumulator), and `is_hook_function_name` prevents wrapping
  hook-returning locals (`createContext`, `useRef`, ...). The context-assign
  path only skips reactive deref for value RHS, not function RHS
  (`ctx.write = (v) => { if(disabled) ... }`). E2E:
  `runtime.spec.ts::derived list from props: parent state updates propagate`.
- **SSR resolves computed aliases of SSR locals.** `emit_ssr_map_children`
  now falls back to `find_ssr_local` for a reactive/computed identifier with no
  static state init, so `var items = props.items; {items.map(...)}` renders at
  SSR via the runtime for-loop instead of rendering nothing. Plugin test:
  `to_string.ch::universal_ssr_map_local_var`.

### Phase 2 (first slice) — nested component SSR HTML removed from the JS bundle

Implemented across `lang/libs/universal_cbi/src/converter/converter_jsx.ch` and
`lang/libs/page/src/page.ch`:

- **Nested components emit a function-reference vnode, not an HTML snapshot.**
  When a component body renders another universal component (`<Button .../>`),
  the client function previously emitted
  `(() => { const html = \`<SSR markup>\`; return $_uc_h(html, "Name", props) })()`.
  The same markup already appears in the page HTML, so it was duplicated in the
  response and reparsed via `innerHTML` during hydration. It now emits
  `$_uc_c(ComponentFn, props)` — a `__uni_uc` vnode carrying the component
  function directly. The client locates the server-rendered element and hydrates
  it in place.
- **Runtime adoption.** `$_urn`, `$__uni_hydrate_node`, and the SSR'd-state path
  now handle a `__uni_uc` vnode whose `p.comp` is a function by calling
  `$__uni_mount(dom, comp, props, "root")` (adopt existing DOM) or
  `$__uni_mount(container, comp, props)` (fresh client render) instead of
  dispatching through a name lookup + `innerHTML`. The legacy `$_uc_h` html path
  is retained for backward compatibility.
- **Client-only components still get their client function.** The child's server
  function is still invoked during the client-JS pass because its
  `if(require_component(hash))` guard is what emits the child's client JS; its
  SSR output is now discarded with `truncate_html` rather than captured into JS.
  Without this, a component that only renders inside a runtime conditional
  (e.g. a lazy error-boundary child) would be undefined at hydration.

Measured on the components E2E app: `index.js` shrank from 283,437 to 197,918
bytes (**-30.2%**), `index.html` is byte-identical, and `capture_html_delta`
references in the page JS dropped to zero. `$_uc_h(html, ...)` uses dropped from
341 to zero (remaining occurrences are the runtime definition only).

Tests:

- `to_string.ch::universal_component_child` updated to assert the
  `$_uc_c(ComponentFn, {})` emission.
- `to_string.ch::universal_component_child_does_not_embed_ssr_html` added: asserts
  the page JS contains no `const html =` / `$_uc_h(html`, references the child by
  function, and that the SSR markup is still present in the HTML response.
- Full E2E: 353/353 pass. Compiler-plugin suite: 1093/1095 (the 2 failures are the
  pre-existing, unrelated `css_cbi` and `json_cbi` tests).

Still open in Phase 2: stable component boundary markers + instance manifest
(replacing positional adoption) and external/hashed runtime assets.

### Phase 2 (second slice) — multi-node nested component roots hydrate correctly

The runtime previously assumed every nested universal component rendered a single
root element: `$__uni_mount(dom, ..., "root")` hydrated the component and returned
`dom.nextSibling`. That is wrong for a component whose root is a **fragment**
(`<>{a}{b}</>`) or otherwise multi-node — the parent's sibling hydration then
shifted and patched the wrong nodes (observed as duplicate/consumed siblings).

Implemented in `lang/libs/page/src/page.ch`:

- **`$__uni_mount` returns the node after the component's entire SSR range.**
  In `"root"` mode it returns the value from `$__uni_hydrate_node` (the node after
  the hydrated range) instead of the caller assuming one element.
- **Hydration no longer requires the component's first SSR node to be an
  element.** `$__uni_hydrate_node`'s `__uni_uc` branch now calls
  `$__uni_mount(dom, comp, props, "root")` for any non-null `dom` (text nodes
  included) and returns the computed end node, falling back to `dom.nextSibling`.
- **Instance tracking for text-leading roots.** When the component's range starts
  with a text node, `$__uni_mount` tracks the first element inside the range
  (falling back to the parent) instead of attempting to track a text node.

This also **removed a pre-existing hydration duplication** of reactive state
elements (the controlled dialog `<p>` previously appeared twice after hydration;
it is now adopted in place). The stale test workaround
(`components.spec.ts::dialog controlled` used `nth(1)`) was updated to assert the
single, correct node.

Tests: `lang/compiled/components-e2e/tests/root-shapes.spec.ts` (3 tests) —
SSR-before-JS, hydration adoption with sibling alignment, and fresh client mount
after a toggle, all against a fragment-root nested component.

Full E2E: 356/356 pass. Compiler-plugin suite: 1093/1095 (same 2 unrelated
failures).

### Phase 2 (third slice) — dead SSR-HTML-capture path and dormant design removed

The pre-marker hydration protocol (`capture_html_delta_to_js` -> `$_uc_h(html,
name, props)`) had no remaining production callers after the first slice, so it
was removed end to end:

- `HtmlPage.capture_html_delta_to_js` removed from `lang/libs/page/src/page.ch`.
- `move_html_to_js_with_lambda_start` removed from `lang/libs/page/src/ssr.ch`
  (zero callers; it also carried the unescaped-`</script>` gap).
- The `capture_html_delta_to_js` requirement/binding removed from
  `universal_cbi/src/sym_res/support_fix.ch` and the field removed from
  `universal_parser/src/sym_res/SymResSupport.ch`.
- The dormant second hydration design (`react/template_builder.ch`,
  `react/render.ch`, and the four `Universal*Binding` structs only they used)
  was deleted; `UniversalStateDecl` was kept because `jsx_props.ch` still uses it.
- The six compiler-plugin tests that exercised the removed capture function were
  removed with it.

Compiler-plugin suite: 1087/1089 (same 2 unrelated failures; test count dropped
1095 -> 1089 with the removed tests). Full E2E: 356/356 pass.

### Performance slice — redundant nested-component SSR eliminated

Each universal component's generated server function has two passes: a client-JS
pass (which calls each child component's server function to emit that child's
client JS) and an HTML pass. The child call in the client-JS pass used to run the
child's **full** SSR and then discard it with `truncate_html`, so every component
subtree was server-rendered once per pass. SSR work therefore grew with
component-tree depth rather than linearly (a chain of depth N cost O(N^2)
component renders).

Implemented:

- `HtmlPage` gained `render_js_only : bool = false`.
- The generated component server function wraps its HTML emission in
  `if(!page.render_js_only) { ... }`, so a call made only to emit client JS skips
  the whole SSR subtree (the `require_component` block and JS hoisting still run).
- `converter_jsx.ch` sets `page.render_js_only = true` around the child
  server-function call and restores the previous value (save/restore keeps the
  flag correct while nested components emit their client JS), replacing the
  `get_html_size` / `truncate_html` pair.
- `SymResSupport.renderJsOnlyNode` and its `page.child("render_js_only")` binding
  were added.

Verified: the emitted `index.html` and `index.js` are **byte-identical** to before
(86,837 / 199,443 bytes) — the change removes work, not output — and all 356 E2E
and 1087/1089 compiler-plugin tests pass unchanged. In a synthetic 150-deep
component chain, disabling the guard (so the old double render ran, without the
now-removed truncation) produced 2.84 MB of intermediate HTML for a 23.8 KB page
(~120x redundant markup generation); with the guard it is 23.8 KB.

Also removed the last unreachable runtime symbol: `$_uc_h` and its
`innerHTML`-reconstruction branch in `$_urn` are gone. `$_urn`/`$__uni_hydrate_node`
still accept a name-only `__uni_uc` vnode defensively, but nothing emits one.

### Runtime extraction (intentionally deferred)

The plan's Phase 1 lists moving the runtime out of `page.ch` into a real `.js`
asset. This is **deliberately deferred**: keeping the runtime inline lets a site
be built entirely offline with no external script fetch, and the runtime is still
changing. Once the feature set is frozen (components working, no new features, no
major issues), the runtime will be extracted and published as a content-hashed
CDN asset, with the inline form retained for offline/self-contained builds.

### Architecture (first step) — static top-level children emitted as client vnodes

The remaining HTML-through-JS transport was the `children` prop of a top-level
component in a `#html` block: `emit_universal_queue` (`html_cbi`) serialized the
child markup into the dispatch props as
`"children":window.$__uni_html("<html>")`, duplicating it in both the HTML
response and the JS bundle.

Implemented (`html_cbi/src/converter/language/main.ch`):

- `children_are_static` recognizes children consisting only of text/comments and
  non-component elements whose attributes are all literal (Text/Number) and whose
  descendants are equally static.
- For those, `append_static_child_vnodes` emits real client vnodes
  (`$_ur.createElement("tag", {attrs}, ...)`) into the dispatch props instead of
  an HTML string; `append_js_string_literal` centralizes JS-string escaping
  (including `</` -> `\u003C`).
- Dynamic children (Chemical values/statements, `@if` blocks, nested universal
  components) still fall back to the legacy `$__uni_html` blob.

This removes the HTML transport for the common static-children case and fixes the
latent `collect_child_html` placeholder bug (it emitted `${}` for dynamic
children) for the covered cases.

Tests: `lang/compiled/components-e2e/tests/static-children.spec.ts` (SSR before
JS, hydration adopts without duplication); `components.ch` child-HTML tests
updated to assert vnode emission and absence of raw markup. E2E: 358/358.
Compiler-plugin: 1087/1089 (same 2 unrelated failures).

Still open for this architecture thread: dynamic children (needs the sentinel +
boundary-marker protocol so the runtime captures the SSR range into a template),
the instance manifest, and replacing per-instance dispatch snippets with one
bootstrap.

### Architecture (second step) — dynamic children emitted as client vnodes

The `$__uni_html` fallback is now limited to children the vnode emitter cannot
represent. `children_are_static` / `append_static_child_vnodes` in
`html_cbi/src/converter/language/main.ch` accept:

- **Nested universal components** (only `MountStrategy.Universal`; SSR-only
  components have no client vnode form) and emit `$_uc_c(<Component>, {...})`,
  recursively including their children.
- **`{expr}` Chemical values** whose JS serialization is a primitive (integer,
  float, double, bool, string/char pointer) or a compile-time array literal;
  strings are quoted, bools are forced to real JS booleans, and everything else
  is emitted as a raw vnode expression.
- **`@if` blocks** whose branches are themselves representable: each block is
  emitted as one array-valued element (`[branch vnodes]`) so comma placement
  stays valid whichever branch matches.
- **Chemical attribute values** on those elements, through the same JS
  serialization (literal Text/Number attributes stay inline).

When a parent's children take this path, `build_ssr_children` sets
`suppress_child_dispatch`, so nested components emit neither their own
`$__uni_c` dispatch nor their hydration marker `<span data-chx-i>`; the parent
hydrates their SSR output in place through the `$_uc_c` vnode. The marker
suppression is in `html_cbi/src/converter/language/component.ch`.

Remaining fallback (still the legacy `$__uni_html` blob, silent on a fresh
render): Chemical *statement* children (`HtmlChildKind.ChemicalNode`), raw
`{!expr}` / `@(expr)` values (markup, which `$_urn` would escape), and value
types without a JS spelling (state wrappers, structs, expressive strings). The
precise next step is to extend the value emitter with a raw-expression path for
state/signal values (they are already accepted by `$_urn`) and to wrap
`ChemicalNode` bodies in an IIFE that appends to the children array. Until then
these cases still hydrate correctly by node count but a fresh render of them
remains broken.


### Debugging the components docs page (`lang/compiled/components`)

Three root causes accounted for most "component does nothing / console errors" reports
on the shipped components docs page:

1. **A single failed dispatch aborted all later hydration (universal runtime,
   `page.ch`).** `$__uni_dispatch` threw via `$__uni_error` when
   `document.getElementById(id)` returned null. Dispatches are emitted as
   sequential statements, so one missing boundary stopped every subsequent
   component from hydrating — breaking Accordion, Tabs, Collapsible, Pagination,
   Toast, Tooltip, Popover, etc. after it. `$__uni_dispatch` now logs and returns.
   Unit test: `runtime-unit.spec.ts::dispatch: a missing target does not throw`.
2. **`var children = props.children` rendered nothing at SSR (universal_cbi).**
   The alias was not registered as an SSR local, so components like `AvatarGroup`
   (`var children = props.children; ... {children}`) server-rendered empty
   elements; their nested component dispatches then had no target. Body locals
   whose initializer is `props.children` now record the children SsrText and
   `{alias}` renders it. Test:
   `to_string.ch::universal_ssr_children_alias_renders`.
3. **Non-ASCII prop text was double-escaped (html_cbi).** `build_ssr_attrs`
   pre-escaped attribute text (`→` → `&#8594;`), then rendering escaped again
   (`&amp;#8594;`). Attribute values are now stored raw and escaped once at render
   time, matching universal_cbi (Breadcrumb separator renders `→`).

Verified on the docs page: no load errors; Accordion toggles, Tabs switch panels,
Collapsible expands, Toast opens, and `$__uni_dispatch` missing-target count went
3 → 0.

Identified, not yet fixed:
- **ToggleGroup context collision** (`components/ToggleGroup.ch`): context is a
  global registry keyed by `"tg-" + (name||"default")`, so all unnamed groups
  share one entry. Threading the group name to items relies on
  `props.children.map(...)`, which cannot reach children passed as an opaque
  `$__uni_html` blob (top-level components). The durable fix is emitting nested
  component children as vnodes (`$_uc_c`) from html_cbi.
- Snackbar icon, BottomBar badge, Container size demo (docs-box constrains
  width) — component/CSS review pending.

- **Tooltip (and any top-level component with component children) loses its
  trigger after hydration.** SSR contains `<span><button>Hover me</button><span
  role=tooltip>…</span></span>`, but after hydration the button is gone (0 buttons
  in the section), so hovering does nothing. Cause: a top-level component's
  component children are passed to the client as an opaque
  `window.$__uni_html("…")` blob, and `$__uni_hydrate_node`'s `__uni_html` branch
  returns the DOM cursor unchanged; the following sibling vnode (the tooltip
  content) then mis-adopts the trigger's DOM. Same root cause as the ToggleGroup
  context collision — the durable fix is to emit nested component children as
  `$_uc_c` vnodes from html_cbi so they hydrate in place under the parent.
- Hydration warning flood (`text node differs from SSR`, e.g. `"\n        "` vs
  `"\n        \n        "`) is a separate, self-correcting dev-only whitespace
  mismatch (capped at 25).

Fixed after the above diagnosis:
- **`$__uni_html` hydration cursor** (`lang/libs/page/src/page.ch`,
  `html_cbi/src/converter/language/main.ch`). A top-level component's component
  children are passed to the client as an opaque `$__uni_html` blob; hydration
  returned the cursor unchanged, so the next sibling vnode (e.g. Tooltip's
  tooltip-content span) mis-adopted the children's DOM and the trigger button was
  destroyed. `$__uni_html(html, count)` now carries the number of top-level server
  nodes (`count_child_nodes`), and `$__uni_hydrate_node` advances past exactly
  those nodes. Fixes Tooltip (hover shows the tip) and the last 2 AvatarGroup
  warnings; docs-page hydration warnings are now **0**. Test:
  `runtime-unit.spec.ts::$__uni_html hydration consumes its server node count`.
- **Hydration text-node misalignment** (`lang/libs/page/src/page.ch`). Adjacent
  server text nodes are merged by the HTML parser, but the client vnode tree keeps
  them separate; `$__uni_hydrate_node` used to overwrite the merged node with the
  first vnode's text and misalign everything after it (hundreds of
  "text node differs" warnings plus a bogus "element tag differs (div vs p)").
  The text branch now **splits** a longer server text node (consuming only this
  vnode's prefix and leaving the remainder) or **absorbs** following text siblings
  when the vnode spans more, so the cursor stays aligned. Docs page warnings went
  from hundreds to 2 (the 2 remaining are the `__uni_html` cursor bug below).
  Test: `runtime-unit.spec.ts::hydrate_node splits a merged SSR text node`.
- **Card layout** (`components/Card.ch`,
  `lang/compiled/components/src/pages/components.ch`): `CardBody` is now a
  vertical flex with `gap: 1rem` (form fields no longer touch), `CardFooter`
  right-aligns actions, `CardHeader` uses symmetric padding (header-only cards no
  longer clip the title) and `align-items: flex-start` (badges no longer stretch
  full width), and the Basic Card demo nests its description in the header so it
  gets padding.
- **Dialog double close buttons and non-working close** (`components/Surface.ch`,
  `lang/compiled/components/src/demo_wrappers.ch`). `Dialog` already renders the
  overlay, backdrop, and a `DialogContent`; the demos also passed
  `DialogBackdrop`/`DialogContent`, producing two (or three) close buttons. The
  demos now pass inner content directly, and the built-in close button dismisses
  the active dialog via `window.$__uni_dialog_close` (set by `Dialog` while open)
  instead of an `onClose` prop it never received. Verified: one close button, it
  closes the dialog, no console errors.

### Vnode-children attempt (reverted)

Tried emitting nested component children as `$_uc_c(ComponentFn, props)` vnodes
from `html_cbi` (with a `suppress_child_dispatch` flag so the child's own
dispatch is skipped), which would make `props.children.map` context threading work
and remove the `$__uni_html` blob entirely. It compiled and the generated output
looked right (`"children":[$_uc_c(components_Button, {…})]`), but on the docs page
it produced 24 element-tag hydration mismatches and broke ToggleGroup item
rendering — i.e. not every child path correctly suppressed its dispatch /
reconciled, so double-mounting remained. Reverted to the green state (component
children stay on the `$__uni_html` path). The scaffolding (`count_child_nodes`,
the component branch in `append_static_child_vnodes`, `suppress_child_dispatch`)
is left in place, dormant, for the next attempt.

### Known remaining SSR parity gap — runtime-prop `.filter()` now closed

A computed local whose source is a **`.filter()` over runtime props**
(`var visible = props.items.filter(it => it.text.includes(props.query))`) was
reactive on the client but rendered **empty at SSR**. This is now handled:

- **State arrays passed as props serialize.** A reactive state array in an
  attribute position (`items={items}`) is converted to a `Multiple`
  (`build_ssr_attributes`), with object elements serialized as `Spread` attribute
  lists (`build_ssr_element_value_from_text`). Previously the whole prop was
  dropped, so the child's `props.items` was empty.
- **Runtime object property reads.** `item.text` over a runtime array element
  resolves through the new `ssrAttrValueProp` runtime helper
  (`lang/libs/page/src/ssr.ch`), used by both child rendering and attribute
  expressions.
- **Runtime predicate codegen.** `convert_ssr_predicate_expr` converts a
  `.filter()` predicate to an SSR bool expression supporting property reads,
  props reads, `includes`/`startsWith`/`endsWith` (new `ssrTextIncludes` /
  `ssrTextStartsWith` / `ssrTextEndsWith` runtime helpers), `==`/`!=`, `!`,
  `&&`/`||`, and delegation to the shared bool evaluator. Both the derived-local
  form (`var visible = ...filter(...)` then `{visible.map(...)}`) and the inline
  chained form (`props.items.filter(pred).map(cb)`) emit a filter+map loop
  (`emit_ssr_filter_map_loop`). Derived filtered locals are registered in
  `JsFilteredLocal` by `emit_ssr_local_decl`.

Tests: `ssr_expr_eval.ch` — `universal_ssr_prop_scalar_array_renders`,
`universal_ssr_prop_object_array_renders`,
`universal_ssr_props_filter_runtime_predicate`,
`universal_ssr_props_filter_inline_chain`. E2E `ssr.spec.ts` —
`SSR: props-derived .filter() list renders before JS`. Plugin 1096/1098,
E2E 369/369.

Also completed in this slice:

- **`.length` over a runtime-filtered local** (`{visible.length}`) — a runtime
  counter loop (`emit_ssr_filter_count`).
- **`toLowerCase()` predicates** — case-insensitive runtime predicates
  (`ssrTextIncludesFold` / `ssrTextStartsWithFold` / `ssrTextEndsWithFold`);
  `.toLowerCase()` on either side of `includes`/`startsWith`/`endsWith` selects
  the fold variant.
- **Inline object-array prop literals inside a `#universal` body**
  (`<Child items={[{id, text}, ...]} />`) — `build_ssr_multiple_from_array_node`
  serializes object elements as `Spread` lists.

Tests: `universal_ssr_props_filter_length`,
`universal_ssr_props_filter_tolowercase`,
`universal_ssr_inline_object_array_prop`. Plugin 1100/1102, E2E 372/372.

Still open: object/array reads outside filter/map contexts, and the larger
single component IR / parser consolidation (Phase 3/4).

### Original static-only note (for traceability)
A computed local whose source is a **`.filter()` over runtime props**
(e.g. `var visible = props.items.filter(it => ...)`) is reactive on the client
but renders **empty at SSR**, because the generated server function cannot
evaluate a JavaScript predicate. A **static** source is now handled: see
"Static `.filter()` SSR" below. Closing the runtime-prop case requires
predicate codegen / evaluator unification (plan Phase 3).

- **Static `.filter()` SSR.** `emit_ssr_map_children` and `emit_ssr_array_count`
  resolve a derived local's initializer (`resolve_static_array_elements`) and,
  for `var filtered = items.filter(pred)` over a static state/array-literal
  source, statically evaluate the predicate per element with a conservative
  evaluator (`ssr_filter_predicate`: `includes`/`startsWith`/`endsWith`,
  `==`/`!=`, `!`, case-folding via `toLowerCase`). `append_js_node_text` now
  emits arrow functions so the initializer text is available. E2E:
  `ssr.spec.ts::SSR: derived .filter() list renders before JS`.
  Runtime-prop sources remain client-only (the predicate needs a JS evaluator).

Tests:

- `lang/tests/compiler_plugins/universal/src/runtime_contracts.ch` — the
  formerly bug-pinning tests now assert correct behavior; added
  `universal_effect_deps_compared_by_value`, `universal_layout_effects_are_ever_run`,
  `universal_unmount_cleanup_exists`, `universal_keyed_reconciliation_exists`,
  `universal_reconciler_driven_disposal`.
- `lang/compiled/components-e2e/tests/runtime.spec.ts` — added
  `effect deps: unrelated state change does not re-run effect`,
  `keyed list: hydration adopts SSR nodes without removing them`, and the
  derived-list tests (349 E2E tests pass).

### Reconciliation increment (list identity preservation)

The list reconciler in `page.ch` was rewritten without touching the runtime
extraction boundary:

- **O(n) keyed lookup.** `$__uni_reconcile_list` now builds the key -> element
  map in a single pass over the live DOM (`keyEls`), replacing the previous
  per-old-vnode sibling rescan (`oldMap`) which was O(n²).
- **Correct keyed detection.** A list is treated as keyed if *any* new vnode has
  a `key`, not only when the first one does. Previously a list whose first item
  was unkeyed took the full-rebuild path and dropped keys entirely.
- **In-place patching.** New `$__uni_patch_node` / `$__uni_patch_children` patch
  matched keyed elements and equal-length unkeyed lists in place (props + child
  reconciliation) instead of disposing and re-rendering the whole subtree. This
  preserves DOM node identity, input focus/value, and scroll position across
  list updates and reorders. Unpatchable shapes (fragments, component vnodes,
  state markers, differing tags) still fall back to a full rebuild, so child
  component instances inside keyed items are not yet preserved by structural
  diffing.

Tests added: `runtime-unit.spec.ts` — keyed matching with an unkeyed first item,
unkeyed equal-length in-place patch, and keyed update preserving a child input's
identity and typed value. `runtime_contracts.ch::universal_keyed_reconciliation_exists`
updated to assert the new contract (`$__uni_patch_node`) rather than the removed
internal `oldMap` variable.

#### Generalization: unkeyed insert/remove without rebuild

Both unkeyed reconciliation paths previously fell back to a full clear+re-render
whenever the item count changed, so appending or removing one item to an unkeyed
list destroyed every DOM node (losing focus, scroll, and input values). They now
reconcile positionally whenever the previous render mapped each vnode to exactly
one DOM node (`oldVnodes.length === live node count`): patch the common prefix in
place, append the new tail, and dispose+remove the stale tail.

- `$__uni_patch_children` (element children) and `$__uni_reconcile_list` (state
  marker ranges) share the same strategy. Multi-node shapes (fragments, state
  marker ranges) fail the 1:1 check and still fall back to a rebuild.
- Tests: `runtime-unit.spec.ts` — `unkeyed insertion preserves existing node
  identity`, `unkeyed removal drops only the removed node`. Full E2E: 368/368.

#### Keyed ranges: fragments and component vnodes move, not rebuild

Keyed items are now tracked as DOM *ranges* rather than a single keyed element,
so multi-node items keep their identity across reorders:

- **Range map.** `$__uni_key_ranges(owner)` stores `key -> {first,last}` on the
  state `start` comment (list) or the parent element (children). `$__uni_vnode_key`
  reads a vnode's key from `p.key` (elements/fragments) *or* `p.props.key`
  (component vnodes emitted by `$_uc_c`, whose JSX props nest one level deeper).
- **Move, don't rebuild.** `$__uni_update_keyed_range` patches single-element and
  text items in place, and for a matched **component vnode** with the same factory
  and equal scalar props (`$__uni_uc_props_equal`, ignoring `children`/`key`/`ref`)
  or a matched **fragment**, keeps the existing range. `$__uni_range_move` moves
  every node in the range, so component instances, focus, and input values survive
  reorders. Changed props still rebuild that item (the runtime re-renders whole
  components), so content updates remain correct.
- **Hydration seeds ranges.** The array-state hydration branch records each
  adopted item's range while advancing the cursor, so the first client update
  after hydration can move items by key instead of re-rendering the list.

Remaining: keyed **hydration** is still positional, and there is no way to match
server-rendered nodes to client keys without a server-side key marker. SSR
unrolls lists from the same source/order as the client, so the initial order
matches in practice; making it order-independent requires emitting a key marker
per SSR item (a marker/manifest protocol) and is tracked as future work. Also
note SSR of **component** elements inside a `.map()` does not resolve their props
yet (rows render with empty prop values), which is a separate SSR gap.


### Scoped context (nearest-provider resolution)

Context was a single flat, name-keyed global registry (`window.$__uni_ctx`), so two provider
instances that derived the same key collided (the ToggleGroup incident, previously worked around
by requiring unique `name` props). Now:

- `createContext(name, default)` creates a provider entry owned by the calling component
  instance (`inst._contexts[name]`) via `$__uni_ctx_entry`; the process-wide
  `window.$__uni_ctx[name]` entry is retained only as the no-provider default.
- `useContext(name)` walks the render-instance parent chain to the nearest provider.
- Parent linking was the enabler: when a component is dispatched as an independent top-level
  boundary (no mount-stack parent), `$__uni_mount` derives the parent from DOM ancestry
  (`$__uni_find_parent_instance`). Additionally, `$__uni_mount` in `"root"` mode now keeps
  `$__uni_current_instance` set to the mounting instance while hydrating the component's output
  (it previously restored to the parent before hydration, so nested `__uni_uc` children were
  parented to the grandparent and could not resolve their provider).

Tests added: `runtime-unit.spec.ts::context: providers are scoped per instance and resolve up the
tree`, and E2E `components.spec.ts::toggle group scoping: two unnamed groups keep independent
selection` (fixture `ToggleGroupScopedFixture` with two unnamed groups).

### Diagnostics: component-usage errors

`sym_res_components` (`universal_cbi/src/sym_res/sym_res_root.ch`) now reports named,
located diagnostics instead of generic strings and aborts less eagerly:

- Unknown component: `<Foo> is not a known component: no symbol named 'Foo' is in scope`.
- Non-component symbol: `'Foo' is not a valid component: expected an #universal
  component declaration` / `'Foo' is not a component: add the #universal annotation to
  declare it`.
- Missing required props are collected and reported **all at once** with the component
  name: `missing required prop 'title' on <Good>` /
  `missing required props 'title', 'size' on <Good>`. A spread still satisfies the check.

Supporting harness fix: `lang/tests/negative/src/main.ch::run_compiler_capture` kept only
the first `buf_size-1` bytes of compiler output, but compiling a module that imports
`std`/`page` emits ~90 KB of warnings *before* the diagnostic, so the error was truncated
away. It now keeps the **last** `buf_size-1` bytes (ring buffer, linearized at the end),
so trailing diagnostics survive.

Tests: `neg_universal_missing_prop_names_the_component` and
`neg_universal_unknown_component_names_the_symbol` in `lang/tests/negative/src/main.ch`
(new `NEG_MOD_UNIVERSAL`).

Replacement-time diagnostics no longer write error strings into the bundle. The macro
replacement hooks now receive the live `ASTDiagnoser` (the codegen object) as a second
argument, so the converter reports unsupported values through it instead of emitting a
runtime string. Implementation:

- `EmbeddedNodeReplacementFunc` / `EmbeddedValueReplacementFunc` gained an
  `ASTDiagnoser*` parameter (`compiler/cbi/model/Model.h`); `LLVM.cpp` passes `&gen`
  (Codegen is an ASTDiagnoser) and `2cASTVisitor.cpp` passes its visitor.
- All 14 replacement hooks (`html`, `universal`, `css`, `styled`, `js`, `md`, `json`)
  accept and forward the diagnoser. `ASTConverter` / `JsConverter` carry it (plus the
  enclosing macro location as a fallback for values that carry no location).
- `html_cbi` `put_by_node` (HTML) and `put_by_node_js` (JS) now call
  `diagnoser.error(...)` when a struct/union/variant lacks `writeToPageHtml` /
  `writeToPageJs`, with the macro location, instead of writing
  `"Unsupported value cant be written ..."` into the page/bundle.

Note: the 2c (C translation) phase prints diagnostics and resets them without failing
the build (`ASTProcessor::translate_to_c`), so on the TCC backend the diagnostic is
emitted but non-fatal; the negative test asserts the printed message
(`expect_compile_output_contains`). The LLVM backend checks `gen.has_errors()` and fails.

### Still open

Everything else in Phases 0–5: runtime extraction to a real `.js` asset,
`RuntimeRequirements` manifest, removal of SSR HTML from the JS bundle,
single SSR evaluator/IR, parser consolidation, emitted-JS semantic validation,
external/hashed runtime assets, streaming SSR, and the component platform work
(forms, virtualization, dynamic context, i18n, animation, devtools).

### Phase 3 (first slice) — one SSR evaluator

The three divergent SSR evaluators were collapsed toward a single model:

- **Duplicate boolean evaluator removed.** `convert_js_expr_to_ssr_bool_value`
  (conditions/body `if`) was a ~110-line near-copy of `convert_ssr_attr_bool_expr`
  (attribute booleans). It is now a thin wrapper that delegates to the latter with
  a fresh `AttrValueConverter`, so the two can no longer diverge.
- **Canonical evaluator is the shared front door.** `convert_ssr_attr_bool_expr`
  and `convert_ssr_attr_value_expr` both now first call `eval_ssr_js_expr` (the
  evaluator JSX children and conditions already used) and convert its result.
  Anything the canonical evaluator can reduce — literals, static state/computed
  values, arithmetic, comparisons, ternaries — is answered identically in every
  context. This also fixes static arithmetic in attributes and conditions, which
  previously fell through the `+` concatenation path and produced `"12"` for
  `{1 + 2}` / compared `"11"` against `"2"`.
- `converter_utils.ch` only (`convert_js_expr_to_ssr_bool_value`,
  `convert_ssr_attr_bool_expr`, `convert_ssr_attr_value_expr`).

Regression tests (`ssr_expr_eval.ch`):
`universal_ssr_static_arithmetic_attr` (renders `3`), 
`universal_ssr_static_condition_attr` (renders `yes`), 
`universal_ssr_static_computed_local` (`var m = n + 1` renders `6`),
`universal_ssr_static_if_condition` (body `if` evaluates). Plugin suite
1092/1094 (2 pre-existing). E2E 368/368.

**Supporting fix (2c backend).** The newly-unified evaluator folds more body
locals into SSR, which exposed synthesized Chemical identifiers named after JS
variables (e.g. `var double = count * 2`) being emitted raw into C. `is_c_keyword`
in `preprocess/2c/2cASTVisitor.cpp` now covers the full C keyword set, so the
declaration and every reference are escaped consistently (`__chx__double`).

**Not yet unified (item 2 remainder).** The runtime-prop `.filter()`
predicate case still needs a server-side JS predicate evaluator, and the parser
split / one component IR (plan Phase 3/4) remains open.

### Render context stack (item 3)

The runtime kept `$__uni_current_instance`, `$__uni_current_boundary`,
`$__uni_render_instance`, `$__uni_current_tracker`, and `$__uni_child_tracker`
in flat globals, saved and restored by hand at each entry point. Any entry that
forgot one, or a nested/re-entrant render, could leave a stale context.

- New `$__uni_render_stack` with `$__uni_push_ctx(overrides)` /
  `$__uni_pop_ctx()` (and `$__uni_peek_ctx()`). Each frame captures all five
  values and restores exactly what it replaced, so nested mounts, dispatches,
  and effect runs cannot clobber each other.
- `$__uni_mount` now pushes one frame for the component body (instance +
  boundary + render owner), then drops owner/boundary via `peek` while keeping
  `current_instance` set through hydration, and pops after hydration.
- `$_ucs` dependency tracking uses `push_ctx({tracker, childTracker})`.
- `$__uni_run_effects` runs effects inside the owning instance's context, so
  signals/hooks created inside an effect are attributed to (and disposed with)
  that instance instead of leaking.

Tests: runtime-unit `$__uni_push_ctx/$__uni_pop_ctx: nested contexts restore
exactly`, `$__uni_mount: component body runs under its instance and restores
after`, `$__uni_run_effects: effects run inside the owning instance context`
(22/22). Contract `runtime_contracts.ch::universal_render_context_is_stack_based`.
Plugin 1097/1099, E2E 372/372. The full recommendation from the audit
(threading instance explicitly into `$_us`/hooks rather than a current-context
global) remains open; the stack removes the clobbering/leak class first.

### Phase 4 (first slice) — shared `js_syntax` package

The two JavaScript front ends (`js_parser`, used by `js`/`js_ide`/`js_cbi`; and
`universal_parser`, used by `universal`/`universal_ide`/`universal_cbi`) each
defined their own `JsTokenType`, `JsNodeKind`, and AST structs. The token enums
had already diverged in the middle (`JSXText`/`State` inserted; `Regex` vs
`NullishCoalescing`/`QuestionDot`/`Exponent`) — the exact positional drift
AGENTS.md flags as a crash source.

New neutral package `lang/libs/js_syntax/` now owns the shared contracts:

- `src/TokenType.ch` — one authoritative `JsTokenType` (union of both enums) and
  `isIdOrKw`.
- `src/NodeKind.ch` — one `JsNodeKind` (the two differed only at the tail:
  `RegexLiteral` vs `Paren`; both are now present).
- `src/Ast.ch` — the 40 byte-identical AST structs (`JsNode`, `JsParam`,
  `JsTerm`, ... node structs). `JsArrowFunction` uses the union (adds
  `contains_jsx`); the 5 `js_parser` constructions set it to `false`.

Both parsers import `js_syntax`; `js_cbi`/`universal_cbi` build.lab files add it
as a module dependency; `js`/`universal`/`js_ide`/`universal_ide` import it.
Package-specific nodes remain where they belong: `JsRoot`/`JsRegexLiteral`
(js_parser) and `JsComponentDecl`/JSX*/`JsParen` (universal_parser).

Verification: plugin suite 1100/1102 (the CBI plugin compilation exercises both
parsers), E2E 372/372, and the runtime `js` + `universal` packages compile via a
standalone module.

#### Shared runtime tokenizer

`js/src/tokenizer.ch` and `universal/src/tokenizer.ch` were two ~400/490-line
copies differing only by the JSX branch and a few operators. They are now one
implementation, `js_syntax/src/Tokenizer.ch` (`JsSyntaxTokenizer`), with a
`jsx_enabled` mode:

- `jsx_enabled = false` (runtime `js`): `<` is always a comparison/shift
  operator and `state` is a plain identifier.
- `jsx_enabled = true` (runtime `universal`): the JSX state machine runs.
- Plain JS inherited the universal tokenizer's extra operator coverage (`%`,
  `??`, `?.`, `**`), which is a superset, so no plain-JS behavior is lost.

The old per-package tokenizer files are deleted. `js_runtime` /
`universal_runtime` plugin tests pass (1100/1102 overall).

#### Shared compiler-side lexer

`js_cbi/src/main.ch` and `universal_cbi/src/main.ch` each had a ~340-line
`getNextToken` differing mainly by the JSX branch and a few operators. Both are
now thin wrappers over one implementation in the new `lang/libs/js_cbi_lexer/`
package (`CompilerLexer.ch::nextJsToken(js, lexer, jsx_enabled)` plus the shared
`JsLexer` state in `Lexer.ch`):

- `jsx_enabled = false` (`js_cbi`): no JSX state machine; `<` is
  comparison/shift; `state` is an identifier; `??`/`?.`/`**` are not produced.
- `jsx_enabled = true` (`universal_cbi`): the JSX state machine runs.
- Embedded Chemical `${...}` handling is shared by both modes.

This package is CBI-only (it references the CBI binding `Lexer::getEmbeddedToken`),
so it is a dependency of `js_cbi`/`universal_cbi` but not of the runtime packages
(which would fail to link that symbol).

#### Single parser implementation

`js_parser`'s 1,505-line monolithic `parser.ch` was deleted. `js_parser` now
delegates to the canonical parser in `universal_parser`:

- `js_parser/src/parser/facade.ch::parseJsRoot` loops
  `JsParser.parseStatement` (made public) to build a `JsRoot`, with
  `jsx_enabled = false`.
- `JsParser` gained a `jsx_enabled` mode field. In plain-JS mode, parenthesized
  expressions are unwrapped (matching the old parser and the `#js` emitter's
  output); in JSX mode they produce `JsParen` nodes as before. This keeps `#js`
  output byte-identical for the existing test suite.
- `SymResSupport` was unified into `js_syntax` (union of the SSR and plain-JS
  `appendJs*` fields), removing the last duplicate struct between the two
  packages.
- `js_parser` keeps only plain-JS-specific pieces: `JsRoot`, `JsRegexLiteral`,
  and the `#js` node emitter (`converter/*`).

#### Single printer and emitter

The runtime `universal` re-emitter was folded into the shared printer:

- `universal/src/converter.ch` was deleted. Its JSX/`Paren` cases now live in
  `js_parser/src/converter/convert.ch`, which gained a
  `universal_mode : bool = false` parameter (all recursive calls threaded).
  Mode-gated divergences are explicit: string-literal escaping (plain JS) vs raw
  round-trip text (universal), Ternary-operand parenthesisation (plain JS only,
  since universal keeps `JsParen` nodes), `return $c_root` (plain-JS compiler
  mode only), and the trailing `;` on default exports (plain-JS only).
- `js_parser/src/converter/convert_universal.ch` is now thin wrappers
  (`convert_universal_node` / `convert_universal_root` → `convert_js_node(...,
  true)`).
- The runtime `universal` package uses `JsRuntimeConverter` (the same
  `impl JsNodeEmitter` defined in the runtime `js` package) and imports
  `js_parser` + `js`. So there is exactly one parser, one printer, and one
  runtime emitter implementation shared by the runtime `js` and `universal`
  front ends.
- `@static interface JsNodeEmitter` was kept static (removing `@static` breaks
  CBI relocation — unresolved `js_parser_JsNodeEmitter*` symbols). The
  single-impl constraint is satisfied because the compiler impl lives only in the
  `js_cbi` plugin and the runtime impl only in the `js` runtime package.

Regression coverage for the merged parser:
`lang/tests/compiler_plugins/js/src/to_string.ch::test_operator_precedence_emission`
(precedence-climbing emission for `+`/`*`, `||`/`&&`, and left assoc `-`).

Remaining Phase 4 work: retire `js_parser`'s lingering plain-JS specifics
(`JsRoot`, `JsRegexLiteral`, `parseJsRoot` facade, `escape_js_text`) into the
shared model / rename the canonical package, and (Phase 3) collapse SSR/client
conversion onto one component IR.
Plugin 1101/1103 (2 pre-existing).

### Phase 3 (second slice) — one attribute renderer and growable storage

The runtime attribute model (`lang/libs/page/src/ssr.ch`) had two near-identical
accumulators (`renderHtmlAttrsInternal` / `renderJsAttrsInternal`) and two
near-identical value writers (`writePrimitiveAttrValue` /
`writeJsPrimitiveAttrValue`), plus fixed scratch arrays that silently dropped
attributes (`classes[32]`, `styles[32]`, `others[64]`).

- **One accumulator**: `accumulateAttrs(list, special)` merges `class`/`style`
  and deduplicates the rest (last-wins); both renderers call it.
- **One value writer**: `writeAttrValue(page, output, attrVal, target)` with
  `AttrValueTarget { Html, Js }` selects HTML-unescaped vs JS-quoted-and-escaped
  output. `writePrimitiveAttrValue` / `writeJsPrimitiveAttrValue` are now thin
  wrappers, preserving existing callers (`renderHtmlAttrValue`,
  `renderJsAttrValue`, `renderCssAttrValue`).
- **Growable storage**: `SpecialAttrs` uses `std::vector` — no fixed limits, no
  silent truncation.

Tests: `feature_special_attrs_64_others_overflow` (all 70 attrs rendered) and
`feature_special_attrs_32_classes_overflow` (all 40 classes rendered) were
flipped from asserting truncation to asserting full preservation (and their
helpers fixed to use stable name storage). Plugin 1101/1103, E2E 372/372.

Next Phase 3 deliverables: explicit conversion contexts replacing mutable flags
(`in_jsx_attribute`, `skip_reactive_deref`, `render_js_only`); dependency-driven
reactive bindings; diagnostics for unsupported constructs; IR-sourced
`RuntimeRequirements`; static/dynamic lowering; deterministic generated code.

### Phase 3 (third slice) — diagnostics for unrepresentable attribute values

Attribute values whose type has no `SsrAttributeValue` representation were
silently wrapped as `UInteger` (a pointer-sized number in the DOM/JS — audit
#32). `AttrValueConverter` now carries the live `diagnoser` (set from
`JsConverter.diagnoser` in `make_attr_value_converter` and `build_ssr_attributes`)
and reports both fallback paths with the value's own location:

- non-`char` pointer: *"cannot serialize a pointer attribute value: only char
  pointers have an SSR representation (it would be emitted as a number)"*
- unknown type default: *"cannot serialize this value to an attribute: its type
  has no SSR representation"*

Tests: `lang/tests/negative/src/main.ch::neg_universal_unsupported_attribute_value_is_diagnosed`
(new `NEG_MOD_UNIVERSAL_HTML` module variant; uses `expect_compile_output_contains`
because 2c diagnostics are printed non-fatally). Plugin 1101/1103, E2E 372/372,
docs page clean.

### Phase 3 (fourth slice) — one reactive dependency analysis

There were two near-duplicate recursive AST analyses deciding whether an
expression needs a `$_ucs` reactive wrapper: `expr_references_reactive_var`
(used for computed `var` declarations) and `jsx_expr_needs_reactive_wrapper`
(used for JSX attribute/child expressions). They differed only in whether a
component-prop read counts as reactive.

They are now one function,
`expr_reads_reactive(node, props_reactive)`; the two former names are thin
delegates (`props_reactive = true` for computed locals, `converter.in_jsx_attribute`
for JSX expressions). This is the single dependency analysis the Phase 3 plan
asks for instead of ad-hoc per-caller checks. Plugin 1101/1103, E2E 372/372.

### Phase 3 (fifth slice) — explicit conversion context

`JsConverter` had two mutable mode flags (`in_jsx_attribute`,
`skip_reactive_deref`) set and reset ad hoc by callers — nested conversions could
clobber an enclosing one (e.g. the hook last-arg `skip_reactive_deref` reset
unconditionally to `false`).

Added `ConversionContext { in_jsx_attribute, skip_reactive_deref }` and a
save/restore stack (`JsConverter.ctx_stack`) with `push_context()` /
`pop_context()` that capture and restore **both** flags atomically. All five
former set/reset sites now push/pop: JSX attribute expression conversion
(`converter_jsx.ch`, `jsx_props.ch`), context-publish assignment
(`ctx.value = <signal>`), and the hook last-arg (deps array) skip. Plugin
1101/1103, E2E 372/372.

### Phase 3 (sixth slice) — one server-function context accessor

Three places reached directly into the generated server function's parameter
list (`current_func.get_params().get(1)`) to build the `attrs` reference for
props reads and `{...props}` spreads, each re-deriving the dereference. They now
go through one helper:

- `make_ssr_props_ref(location)` returns a dereferenced `*attrs` value (the
  component's props as `SsrAttributeList`), or null when the converter is not
  emitting a generated server function. This is the single place that assumes
  the signature `(page, attrs, children)`.

Used by `make_ssr_prop_v_call`, the props-attribute path in
`build_ssr_attributes`, and the `{...props}` spread path. Plugin 1101/1103,
E2E 372/372.

### Phase 3 (seventh slice) — deterministic generated code

Building the components app twice produced byte-different output. Root cause:
`#styled`/`#css` class names came from `generate_random_32bit()`
(`rand()` at compile time) for non-hashable CSSOMs (those with dynamic values,
media queries, nested rules, or keyframes). Even the source-location fallback
(`getEncodedLocation()`) proved build-unstable, so a location seed is not enough.

`css/cbi` now derives the class seed from the **CSS content** when the block has
no dynamic (`ChemicalValue`) values: the serialized declarations plus a stable
structural serialization of nested-rule selectors, media declarations, and
keyframe names (`cssom_seed_append_nested` / `cssom_seed_append_media`), hashed
with `fnv1a_hash_32`. Blocks with dynamic values keep the location seed (their
values interleave with the emitter, so pre-serializing them is unsafe), so they
remain per-build for now.

Verified: `lang/compiled/components-e2e` built twice with `BUILD_NO_CACHE=1`
yields **byte-identical** `index.html`, `index.js`, and `index.css`
(`diff -rq` clean). Plugin 1101/1103, E2E 372/372, docs page clean.

### Phase 3 (eighth slice) — collapsed SSR/client conversion onto one component IR

The SSR and client emitters each classified and iterated JSX attributes
independently (five separate loops across component/native and SSR/client
paths). They now share one resolved model:

- `struct ResolvedAttr { kind, name, original, spreadArgument }` with
  `enum JsxAttrKind { Event, Style, Class, ClientOnly, Value }`;
  `name` is normalized (`className` → `class`).
- `resolve_attributes(element)` produces the resolved list once per conversion.
- **SSR** consumes it: `build_ssr_attributes` iterates `ResolvedAttr` (skips
  event/client-only by `kind`, uses the normalized `name` and the original value
  node).
- **Client** consumes it: one shared emitter
  `emit_js_props_from_resolved(attrs)` drives the component boundary
  (`$_uc_c`), the component `createElement` fallback, and (via derived
  named/spread lists) the native `$_ur.createElement` / `$_um` paths; class
  grouping in `emit_js_attr_object` uses `kind == Class`.

So classification/normalization has a single source of truth; only *value
emission* remains target-specific (`SsrAttributeValue` construction for SSR vs
JS text for client), which is inherent to the two output targets. Plugin
1101/1103, E2E 372/372, output still byte-identical across builds.

### Program: fundamental gaps 2–6

Tracking the five architectural gaps called out by the production audit.

- **Item 6 (reconciliation) — landed.** Unkeyed insert/remove patch in place (see
  "Generalization: unkeyed insert/remove without rebuild"), and keyed items are
  now tracked as DOM ranges so keyed **fragments** and **component vnodes** are
  moved (identity/state preserved) instead of rebuilt, with properties that
  change still rebuilding that item (see "Keyed ranges: fragments and component
  vnodes move, not rebuild"). Tests: runtime-unit `keyed fragment items move as
  a unit`, `keyed component items move without re-mount`, `$__uni_range_move`
  (25 runtime-unit tests), full E2E 379/379. Residual: order-independent
  hydration needs a server-side key marker (SSR lists already share the client
  order, so this is a rare edge).**

### SSR: component props inside `.map()`

Components rendered inside a statically-unrolled `.map()` over an object array
lost their props at SSR (`<li data-testid="row-">` with empty values) because
`convert_ssr_attr_value_expr` resolved `props.*`, context vars, and runtime
SSR-local elements but not the **static `.map()` bound object**. It now resolves
`item.<prop>` against the bound object literal (`ssr_bound_object_text`) and
emits the value (`ssrMakeTextValue`/`ssrMakeBoolValue`). The runtime-props path
(`props.items.map(...)`) already resolved through SSR locals. Plugin test:
`ssr_expr_eval.ch::universal_ssr_component_props_in_map`; E2E:
`ssr.spec.ts::SSR: keyed component list rows render with resolved props` +
`runtime.spec.ts::keyed component list: reorder preserves item state and order`.

### SSR: state-object property reads

`{obj.prop}` and `attr={obj.prop}` where `obj` is a `state obj = {..}` object
literal rendered **empty** at SSR (`<span class="n"></span>`), because the JSX
children and attribute evaluators only resolved `X.value`, `.length`/`.size`,
context vars, and SSR locals. They now parse the static object initializer
(`find_state_init_text` + `parse_js_object_properties`) and emit the property
value (`append_ssr_eval` for children; `ssrMakeTextValue`/`ssrMakeBoolValue` for
attributes). Plugin test:
`ssr_expr_eval.ch::universal_ssr_state_object_property_reads`.

- **Item 5 (SSR error boundaries) — blocked on a language feature.** There is no
  usable exception mechanism to build on:
  - `ThrowStatement::code_gen` in `compiler/backend/LLVM.cpp` is
    `CHEM_THROW_RUNTIME("[UNIMPLEMENTED]")`.
  - `ToCAstVisitor::VisitTryStmt` (`preprocess/2c/2cASTVisitor.cpp`) emits
    `[TryCatch_UNIMPLEMENTED]`.
  - `TryCatch` is call-based, not block-based (`ast/structures/TryCatch.h`:
    `FunctionCall* tryCall`), so it cannot wrap a generated server function body
    even in principle.
  SSR error boundaries therefore require implementing `throw` + block-level
  `try/catch` (with unwinding/landing pads) across both backends first. This is a
  foundational compiler project, not a runtime change.
- **Item 3 (global render state) — addressed (stack).** Render context is now a
  stack (`$__uni_push_ctx`/`pop_ctx`) capturing instance/boundary/render-owner
  and both trackers; effects run inside their owning instance. Remaining: thread
  the instance explicitly into `$_us`/hooks (removes the last current-context
  global read) — not required until concurrent rendering.
- **Item 2 (SSR/client shared model) — in progress.** Slices landed: (1) the
  duplicate boolean evaluator was removed and both attribute evaluators route
  through the canonical `eval_ssr_js_expr`; (2) all named SSR parity gaps closed
  (runtime-prop `.filter()`/`.length`, `toLowerCase` predicates, state-array
  props, inline object-array props); (3) the shared JS/JSX front-end contracts
  (`JsTokenType`, `JsNodeKind`, 40 AST structs) now live once in `js_syntax`,
  with one runtime tokenizer (`js_syntax/src/Tokenizer.ch`, mode flag) and one
  compiler-side lexer (`js_cbi_lexer/src/CompilerLexer.ch`, mode flag) replacing
  the per-package copies; (4) the two parsers are now one implementation
  (`js_parser` delegates to `universal_parser`, mode-gated); (5) the runtime
  re-emitters are one printer (`convert_js_node(..., universal_mode)`) and one
  `JsNodeEmitter` impl, with `universal/src/converter.ch` deleted; (6) Phase 3
  in progress: one runtime attribute renderer (`writeAttrValue` +
  `accumulateAttrs`) with growable storage, diagnostics for unrepresentable
  attribute values, one reactive dependency analysis (`expr_reads_reactive`),
  and an explicit conversion context (`ConversionContext` + push/pop) plus one
  server-function props accessor (`make_ssr_props_ref`); (7) deterministic
  generated code for styled/CSS classes (content-hashed seed; app builds are now
  byte-identical); (8) SSR/client conversion collapsed onto one component IR:
  `ResolvedAttr` + `resolve_attributes` are consumed by both the SSR builder
  (`build_ssr_attributes`) and the client emitters
  (`emit_js_props_from_resolved` / `emit_js_attr_object`), so attribute
  classification and name normalization are single-sourced. Remainder: retire
  `js_parser`'s lingering plain-JS specifics / rename the canonical package, and
  the remaining Phase 3 refinements — IR-sourced `RuntimeRequirements`,
  static/dynamic lowering, dynamic-value class-name determinism.
### Item 4 (async/data) — Suspense boundary landed

- **Reactivity fix (enabling):** props reads in JSX **children** were never
  wrapped in a reactive computed (`jsx_expr_needs_reactive_wrapper` gated props
  on `in_jsx_attribute`), so `{props.loading ? a : b}` froze. Props are now
  treated as reactive in both attributes and children
  (`expr_reads_reactive(node, true)`), matching the documented conditional-UI
  rule. Four golden JS-output tests were updated accordingly.
- **`Suspense` component** (`lang/libs/components/src/Suspense.ch`): renders
  `fallback` (text) while `loading` is truthy, otherwise `children`. Pair it with
  `state loading` + `useEffect` async load. On SSR the initial loading state
  renders the fallback; the client swaps to the content when the loading signal
  flips.
- **Tests:** `lang/compiled/components-e2e` `SuspenseFixture` (40 ms async load):
  `ssr.spec.ts` asserts the `.chx-suspense-fallback` renders with JS disabled;
  `runtime.spec.ts` asserts the content replaces it after the load. E2E
  374/374, plugin 1101/1103, deterministic.

**Streaming SSR is not implemented and is not feasible in this architecture**:
SSR is a compile-time-generated function that appends to an in-memory
`pageHtml` and the build writes static files — there is no request/response
server to stream chunks over. Streaming would require a server runtime plus
suspending/resumable rendering; tracked as future work. A JSX `fallback` prop is
also client-only (JSX-as-prop is not SSR-serialized), hence the text fallback.



