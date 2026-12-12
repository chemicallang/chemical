# P6.1b — Generic static constructors, `UiHarness.new`, real clock, masks

**Packet:** P6.1b · **State:** done · **Date:** 2026-12-12
**Branch:** `main` · **Base:** `b818ba93e` · **Commit:** `f02168c1a` · **Tag:** `ui-P6.1b`

**Scope:** fix the P6.1 blocker at the compiler root; implement the frozen
`UiHarness.new`; add an opt-in real monotonic clock; close the frozen
`GoldenOptions.masks` gap; keep the deterministic harness defaults.

## 1. Compiler bug and root fix

### Repro

`lang/docs/ui/evidence/P6.1b/repro.ch` (also `lang/compiled/generic_static_symbol.ch`):

```chemical
public struct Box<T> {
    var value : T
    public func pick(v : T) : int { return 7 }
}
public func main() : int {
    return Box.pick(3)
}
```

Before the fix (compiler built from `b818ba93e`, same source tree):

```text
[lab] resolving symbols in the module main
...
<string>:120: warning: implicit declaration of function 'main_Boxpick'
[lab] linking objects 'object_tcc.o' into ...
tcc: error: unresolved reference to 'main_Boxpick' in ...
```

Full log: `repro-before-symbol.log`. The TCC translation contained
`main_Boxpick(3)` but no definition: the call stayed linked to the generic
struct's **master** method, which is never emitted (only concrete
instantiations are). With a `T`-returning static method the same program also
failed type verification (`value with type 'T' does not satisfy type 'int'`,
`repro-before-implicit.log`). The explicit spelling `Box<int>.pick(3)` did not
parse at all (`repro-before.log`, parser error at `.pick`).

After the fix: the same source links, runs, and returns `7`
(`repro-after-symbol.log`, exit 7). The emitted symbol is the concrete
instantiation (`repro-after-c.log`):

```c
struct main_Box__cgs__<content-hash>;
int main_Box__cgs__<content-hash>pick(int);
...
int __chx_v1 = main_Box__cgs__<content-hash>pick(3);
```

A stronger local probe also covers construction, explicit arguments, and a
generic return type:

```chemical
var implicit_holder = Holder.new(3)        // infers T = int
var explicit_holder = Holder<int>.new(4)   // explicit container args
var implicit_value  = Holder.make(5)       // returns T, now int
var explicit_value  = Holder<int>.make(6)
return ...                                 // 18
```

`repro-after.log` records exit 18. `repro-after-implicit.log` records the simple
`Box.new(41)` case returning 41.

### What changed

- `parser/statements/AccessChain.cpp` — after parsing explicit generic
  arguments on an identifier, continue the access chain instead of returning
  `nullptr`. `Type<Args>.member(...)` / `Type<Args>::member` now parse; this was
  a second, independent half of the same frozen-spelling gap.
- `compiler/symres/SymResLinkBody.cpp` —
  - `specialize_generic_container_identifier` instantiates a `Type<Args>`
    receiver (explicit arguments) before the following member lookup.
  - `specialize_static_generic_container_call` runs for an unqualified static
    call through a generic container (`Type.method(...)`): it infers the
    container's type parameters from the call arguments against the master
    method signature, registers the instantiation, and relinks both the
    receiver and the callee to the concrete method. It deliberately does
    nothing inside a generic body (the generic instantiator owns that case) or
    for a bare unqualified call with no container receiver.
  - Members of a generic struct keep the `GenericStructDecl` as their parent
    until instantiation; the specialization accepts both that shape and a
    master `StructDecl` with `generic_parent`.
- `ast/values/FunctionCall.cpp` / `GenericStructDecl` were not changed: the
  existing constructor/registration machinery is reused.

The fix is in symbol resolution, not in `@make`/`@constructor` generation:
the failing function was an ordinary static member function called through a
generic container, so fixing `@make` alone would not have addressed it.

## 2. Frozen `UiHarness.new`

`API.md` §11 shape is implemented in `lang/libs/ui_test/src/harness.ch`:

```chemical
@retained
public struct UiHarness<'a, A : Application> {
    @retained
    public func new(app_ : &'a mut A, options_ : Options) : Result<UiHarness<'a, A>, UiError> {
        return make_harness(app_, options_)
    }
    // ...
}
```

`make_harness` remains supported as the free factory (same construction path,
same error behaviour). `lang/tests/ui/src/uitest.ch::constructor_checks` builds
a harness with `UiHarness.new`, runs frames, queries and closes it, then checks
the `make_harness` alias separately.

## 3. Real monotonic clock (additive)

The switch is the existing public `Options.fixed_time`; no new public API was
added.

- `fixed_time == true` (every deterministic UI test sets this): `now_ms` starts
  at 0 and only `advance(ms)` changes it. Nothing sleeps and no clock is read.
- `fixed_time == false`: the harness records `std::chrono::Instant.now()` at
  construction. Before every `frame()`, `now_ms` becomes milliseconds elapsed
  since construction. `advance(ms)` sleeps (using
  `std::concurrent.sleep_ms`) only until at least `ms` has elapsed since the
  current virtual time, then runs one frame; time never moves backwards.
- `settle`/`wait_until`/`wait_for*`/`wait_idle` stay **frame-bounded**: they do
  not sleep, whether the clock is fixed or real.

Exact test (`uitest.ch::real_clock_checks`): construct with `fixed_time=false`,
record the app-observed event timestamp, `advance(10.0)`, require the next
timestamp to be monotonic and at least 9 ms later (1 ms slack), then run a
bounded `wait_until` and confirm the timestamp did not go backwards.

## 4. Golden masks and typed deviations

`GoldenOptions` now has the frozen shape from `API.md`/`CATALOG.md`:

```chemical
@direct_init
public struct GoldenOptions {
    var max_diff_pixels : u32
    var yiq : float
    var masks : &[Rect]
    @make public func make() : GoldenOptions { return zeroed<GoldenOptions>() }
}
```

- `max_diff_pixels` bounds the differing-pixel count.
- `masks` are device-space rectangles; a pixel whose centre lies inside a mask
  is excluded from both the count and the `.diff.png` highlight.
- `yiq` is accepted for contract compatibility but **still has no effect**: the
  frozen contract does not define a colour-distance threshold semantic beyond
  the default `0`, and no caller requests one.
- `uitest.ch::golden_mask_checks` screenshots the scene, changes one pixel in a
  copy of the golden, requires a mismatch without a mask, then requires a pass
  with a mask covering that pixel.

The harness also had a latent correctness bug: `screenshot` never marked the
raster buffer ready, and `assert_golden` materialised the buffer by *writing* to
the golden path. It now rasterizes through a private `rasterize()` helper;
`assert_golden` never writes the golden path, and each frame invalidates the
buffer.

**Remaining typed deviations** (documented, not silently changed):

| API.md | Implementation | Why |
|---|---|---|
| `find_all`/`within` : `&[NodeId]` | owned `vector<NodeId>` | a `&self` query cannot return a slice over a temporary without interior-mutability caching; owned vectors are safe and unambiguous |
| `semantics` : `Option<&Semantics>` | `Option<Semantics>` | `ui_internal::semantics_node_at` returns by value; returning a reference would need a new UI-library accessor |
| `text_of` : `Option<&str>` | `Option<string_view>` | the snapshot stores `string_view`; `str` is a validating view type with different construction/lifetime rules |
| `screenshot`/`assert_golden` : `&self` | `&mut self` | they rasterize into the harness-owned pixel buffer; the mutation is real |
| `GoldenResult` paths : `string_view` | owned `string` | the diff/new paths are formed locally; a view would dangle |

No public API was expanded beyond `API.md`.

## 5. Tests and results (this tree)

| Command | Result |
|---|---|
| `scripts/build.sh --tcc -j 16` | PASS |
| `scripts/build.sh --llvm -j 16` | PASS |
| compiler main suite TCC (`tests-tcc.exe`) | PASS 2499/2499 |
| compiler main suite LLVM (`tests.exe`) | PASS 2497/2497 |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS |
| `scripts/ui-test.sh --llvm --filter uitest` | PASS |
| `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter uitest` | PASS |
| `--tcc/--llvm --filter harness` | PASS |
| `--llvm --sanitize=address,undefined --filter harness` | PASS |
| `--tcc/--llvm --filter headless` | PASS |
| `--tcc/--llvm --filter golden` | PASS |
| `--tcc/--llvm --filter kit` | PASS |
| `scripts/ui-test.sh --tcc --filter lint` | PASS (0 findings) |
| `scripts/ui-api-index.sh --check` | PASS |
| `scripts/ui-catalog.sh --check` | PASS |
| `scripts/ui-docs-check.sh` | PASS |
| `scripts/ui-verify.sh --self-test` | PASS |
| `scripts/ui-verify.sh --packet P6.1b` | PASS |

The three new compiler tests are in `lang/tests/src/generic/basic.ch`
(`test_native_generic_static_fn`, reached from
`lang/tests/src/tests.ch`); they cover inference, explicit container args, and
generic return-type substitution. Both backend runs show the `P6.1b` names as
succeeded.

## 6. Limitations / remaining gaps

1. `yiq` is accepted but ignored (no defined tolerance semantic in the frozen
   contract; no caller).
2. `ComponentSpec` is still the concrete P6.1 spec, not generated from
   `ComponentMeta`.
3. Typed deviations listed in §4 remain; fixing them would require UI-library
   accessor changes or interior-mutability caches.
4. Real-clock waits are frame-bounded; only `advance(ms)` sleeps. A real
   wall-clock wait helper is not part of the frozen API.
5. The before/after compiler repro was captured by temporarily building the two
   changed compiler files from base `b818ba93e`; the tree was restored and both
   compilers rebuilt before the final test runs.
6. No commit, tag, merge, or push was made.

## Files

```
parser/statements/AccessChain.cpp
compiler/symres/SymResLinkBody.cpp
lang/libs/ui_test/src/harness.ch
lang/libs/ui_test/src/model.ch
lang/tests/src/generic/basic.ch
lang/tests/src/tests.ch
lang/tests/ui/src/uitest.ch
lang/docs/ui/API.md
lang/docs/ui/CATALOG.md
lang/docs/ui/STATUS.md
lang/docs/ui/STATUS.json
lang/docs/ui/packets/P6.1.json
lang/docs/ui/packets/P6.1b.json
lang/docs/ui/evidence/P6.1b/
```
