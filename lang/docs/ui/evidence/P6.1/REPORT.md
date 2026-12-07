# P6.1 — `ui_test` harness hardening

**Packet:** P6.1 · **State:** review · **Date:** 2026-12-08
**Branch:** `main` · **Commit:** `b0d91a728` · tag `ui-P6.1a`
**Scope:** reusable `lang/libs/ui_test` harness, real self-tests, `--filter uitest`.

## State note

Marked **review**, not `done`, because the frozen `UiHarness.new` spelling is
not implemented: calling a generic-struct static constructor currently emits a
malformed symbol (`...UiHarnessnew`). Construction is via the supported free
factory `ui_test::make_harness(&mut app, options)`. The harness itself, every
P6.1 helper, and the self-tests are real and green on TCC, LLVM, and
ASAN/UBSAN; the full UI suite is green on both backends. A small set of typed
return-type deviations from `API.md` is listed below.

## What changed

- `lang/libs/ui_test/src/model.ch` — typed `TestError`, `Query`,
  `NodeSnapshot`/`Snapshot`, scoped/stale/forged queries, `ComponentSpec`
  assertions, overflow detection, `GoldenOptions`/`GoldenResult`.
- `lang/libs/ui_test/src/harness.ch` — real headless `UiHarness<'a, A>`:
  production view → reconcile → layout → display → semantics, bounded
  settle/wait, query methods, assertions, input routing through
  `headless_dispatch_event`, IME via the real `UiCtx` edit model, screenshot /
  golden compare.
- `lang/libs/ui_test/chemical.mod` — imports `cstd`, `core`, `std`, `ui`,
  `image`, `fs`, `path`.
- `lang/tests/ui/src/uitest.ch` — harness self-tests (below).
- `lang/tests/ui/src/main.ch`, `scripts/ui-test.sh` — `uitest` / `harness`
  filters and PASS marker.
- `lang/docs/ui/API.md` §11, `.agents/skills/testing/SKILL.md`,
  `lang/docs/ui/STUBS.md`, `lang/docs/ui/STATUS.md`/`.json`.

## Public harness surface (exact)

Construction:

```chemical
public func make_harness<'a, A>(app : &'a mut A, options : Options) : Result<UiHarness<'a, A>, UiError> where A : Application
```

`UiHarness<'a, A>` methods implemented:

- lifecycle/state: `app`, `app_mut`, `size`, `frame_count`, `pending_events`,
  `dirty`, `idle`, `stats`, `snapshot`, `semantics_tree`, `set_theme`,
  `set_reduced_motion`, `set_scale`, `set_size`, `frame`, `advance`, `settle`,
  `settle_bounded`, `close`.
- waiting (deterministic 16 ms virtual frames; no sleeps): `wait_until(pred :
  (x : &A) => bool, timeout_ms)`, `wait_for(pred : (s : &Snapshot) => bool,
  timeout_ms)`, `wait_for_query`, `wait_idle`. Timeouts are typed
  (`UiError.Timeout` / `TestError.Timeout`).
- queries: `find_one`, `find_all`, `within` (descendants only), `find_role`,
  `find_name`, `find_test_id`, `by_key`, `focused`, `resolve`, `scroll_offset`,
  `semantics`, `bounds`, `text_of`, `tree_summary`.
- assertions: `assert_semantics(&ComponentSpec)`, `assert_no_overflow`,
  `overflow_findings`.
- input: `pointer`, `click`, `double_click`, `hover`, `press`, `release`,
  `drag`, `touch`, `scroll`, `key`, `tab`, `type_text`, `ime`, `ime_preedit`,
  `ime_commit`, `ime_cancel`.
- output: `screenshot`, `assert_golden`, `geometry_snapshot`,
  `semantics_snapshot`, `audit`.

Typed errors: `TestError { Timeout, NotFound, Ambiguous, Stale, Forged,
Assertion, InvalidArgument, Io, UiFailure }`. Every assertion failure carries
the current compact tree summary.

## Behaviour verified by self-tests

`lang/tests/ui/src/uitest.ch` drives a real `Application` (button, text field,
wide unclipped node, scroll container):

- **Settle bounds:** `dirty_ticks` app settles within `settle_bounded(20)`;
  `settle_bounded(5)` on a frame-requesting app returns `UiError.Timeout`.
- **Wait:** `wait_until` app-state predicate, `wait_for_query`,
  `wait_for` snapshot predicate, and a typed 48 ms timeout.
- **Queries:** role/name/test-id/key lookups; `within` excludes the subtree
  root; forged `zeroed<NodeId>()` → `Forged`; removing the button then
  resolving the old id → `Stale`; stale `bounds`/`text_of` → `None`.
- **Semantics:** button role/name/parent/actions pass; header child relation
  passes; wrong value returns `SEM-MISMATCH`; missing node returns
  `SEM-NOT-FOUND`; both include a non-empty tree summary.
- **Overflow:** clean scene passes; a 500 px unclipped node in a 320 px
  viewport is reported with key/bounds; a 300×300 item inside a 100×80
  `ScrollView` is not reported (`in_scroll` exclusion).
- **Input routing:** click (Click), double-click (DoubleClick), hover
  (PointerMove), press/release, drag (pressed PointerMove sequence), touch
  (pointer_kind=2), Tab focus movement — all app-observed through the real
  `UiEvent` dispatch path.
- **Text/IME:** click-focus begins edit; `type_text` updates the app value;
  `ime_preedit("にほ")` followed by `ime_commit("日本")` commits; `ime_cancel`
  succeeds.
- **Snapshots/counters:** geometry/semantics JSON, audit report consistency,
  node stats, zero pending events.

## Commands and results (all run on this tree)

| Command | Result |
|---|---|
| `./scripts/ui-test.sh --tcc --filter uitest` | PASS |
| `./scripts/ui-test.sh --llvm --filter uitest` | PASS |
| `./scripts/ui-test.sh --llvm --sanitize=address,undefined --filter uitest` | PASS |
| `./scripts/ui-test.sh --tcc --filter headless` | PASS |
| `./scripts/ui-test.sh --llvm --filter headless` | PASS |
| `./scripts/ui-test.sh --llvm --sanitize=address,undefined --filter headless` | PASS |
| `./scripts/ui-test.sh --tcc --filter semantics` | PASS |
| `./scripts/ui-test.sh --llvm --filter semantics` | PASS |
| `./scripts/ui-test.sh --tcc --filter debug` | PASS |
| `./scripts/ui-test.sh --llvm --filter debug` | PASS |
| `./scripts/ui-test.sh --tcc --filter a11y` | PASS |
| `./scripts/ui-test.sh --tcc --filter gtk` | PASS |
| `./scripts/ui-test.sh --tcc --filter '*'` | PASS (full suite) |
| `./scripts/ui-test.sh --llvm --filter '*'` | PASS (full suite) |
| `./scripts/ui-test.sh --tcc --filter lint` | PASS (0 findings) |
| `./scripts/ui-api-index.sh --check` | PASS |
| `./scripts/ui-catalog.sh --check` | PASS |
| `./scripts/ui-verify.sh --self-test` | PASS |
| `./scripts/ui-verify.sh --packet P6.1` | PASS |

Raw logs are in this directory (`uitest-*.log`, `headless-*.log`, `*-tcc.log`,
`full-*.log`, `lint.log`, `api-index.log`, `catalog-check.log`,
`verify-*.log`).

## Limitations / deviations (honest)

1. **`UiHarness.new` missing.** Generic-struct static constructor codegen
   produces `ui_test_UiHarnessnew` (implicit declaration). Use
   `ui_test::make_harness`; the `UiHarness` value is otherwise identical.
2. **Return-type deviations:** `find_all`/`within` return owned
   `vector<NodeId>` (not `&[NodeId]`); `text_of` returns
   `Option<string_view>` (not `Option<&str>`); `snapshot` returns `&Snapshot`;
   `screenshot`/`assert_golden` take `&mut self` because they rasterize.
3. **`ComponentSpec` is the concrete P6.1 spec** (selector + role/name/value/
   states/actions/relations/focus/level); it is not yet generated from
   `ComponentMeta` (`ComponentMeta` is P4 catalog scope).
4. **Golden options:** `max_diff_pixels` is honoured; `yiq`/`masks` are not
   implemented (no current caller; the pixel buffer is compared exactly up to
   `max_diff_pixels`). Diff and `.new.png` artifacts are written on mismatch.
5. **Clock:** `advance(ms)` advances a deterministic virtual `now_ms`; it is not
   wall-clock integration. This is intentional for reproducible tests.
6. **`within`** matches descendants only, not the scope root.
7. **Node ids can change across reconcile frames.** The harness reports
   stale/forged ids; tests re-query by key after a settle (shown in
   `input_checks`). This is real UI behavior, not hidden.

## Files

```
lang/libs/ui_test/chemical.mod
lang/libs/ui_test/src/model.ch
lang/libs/ui_test/src/harness.ch
lang/libs/ui_test/src/scaffold.ch          (unchanged API-version marker)
lang/tests/ui/src/uitest.ch
lang/tests/ui/src/main.ch
scripts/ui-test.sh
lang/docs/ui/API.md
lang/docs/ui/STUBS.md
lang/docs/ui/STATUS.md
lang/docs/ui/STATUS.json
lang/docs/ui/packets/P6.1.json
lang/docs/ui/evidence/P6.1/
.agents/skills/testing/SKILL.md
```
