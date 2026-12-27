# Optional module capabilities (`caps`)

A1.13 introduces an **opt-in** capability policy in `chemical.mod`. It is a
compile-time, front-end contract only: no runtime guards, metadata, or codegen
cost are emitted.

- **No `caps` statement = today's behaviour.** Existing modules and
  dependencies remain unrestricted, including downloaded ones. B7's
  downloaded-dependency default-deny is intentionally **not** implemented in A.
- **Declared `caps` = enforced.** Presence of the statement turns on checking
  for functions/globals *defined in that module*. `caps {}` / `caps { }` is
  valid and declares an **empty grant set**: every restricted surface below is
  rejected.
- **Per defining module.** Code in an uncapped dependency is checked under that
  dependency's manifest (none), not the caller's caps. Calling an uncapped
  wrapper that internally uses a restricted surface is therefore allowed in A.
  Transitive capability summaries and dependency default-deny are deferred to
  B7.
- **Rollback.** Removing the `caps` statement restores the old behaviour with
  no runtime change. Keep first-party manifest migration separate: an older
  compiler cannot parse a manifest that contains `caps`.

## Manifest syntax

Top level, order-independent with `source` / `link` / `import` / `option` /
`index_with`:

```
module fs

caps { fs, net, env, process, unsafe, ffi }
source "src"
```

Grammar:

```
caps_stmt := "caps" newline* "{" caps_body "}" [ ";" ]
caps_body := (cap_ident | "," | newline)*
cap_ident := "fs" | "net" | "env" | "process" | "unsafe" | "ffi"
```

- Names are case-sensitive lowercase only; no quotes and no `option` prefix.
- Spaces, tabs, newlines and commas are separators. Commas are optional; a
  trailing comma is accepted. Empty `{}` / `{ }` is accepted.
- The statement is **not repeatable** (single source of truth).
- Unknown names, duplicates in the same block, a second block and malformed
  syntax (missing `{`/`}`, string values, leading/double/stray commas, other
  tokens) are rejected with stable parser diagnostics at the offending token.
- `caps` is **not** added to `ModuleOptionRegistry`: `option caps = ...` stays
  an unknown option.
- `link c "..."` / C source files are an FFI surface: a module that declares
  `caps` without `ffi` and has C files is rejected at manifest validation.

Manifest diagnostics:

| Code | Condition | Message shape |
|---|---|---|
| `SAFE-CAP-010` | unknown capability | `unknown capability 'foo' in caps; expected fs, net, env, process, unsafe, ffi` |
| `SAFE-CAP-011` | duplicate in same block | `duplicate capability 'fs' in caps` |
| `SAFE-CAP-012` | second `caps` block | `duplicate caps declaration; a module may declare caps at most once` |
| `SAFE-CAP-013` | malformed syntax | `expected capability identifier or '}' in caps` / `expected '{' after 'caps'` |

## Grants

Independent, composable bits. No capability implies another.

| Name | Grants direct use in this module of |
|---|---|
| `fs` | filesystem service surface (`fs` module, including `fs::raw`); compile-time `intrinsics::embed_file` is conservatively classified here |
| `net` | networking service surface (`net` module, including `net::raw`) |
| `env` | environment reads/writes (`environment` module and `std::get_env`) |
| `process` | process spawning/control (`process` module) |
| `unsafe` | `unsafe` blocks/expressions/functions, raw pointer syntax/casts (`*T`, `*mut T`), `&raw`, inline asm, `unreachable`/traps, `throw`, explicit `delete`/`dealloc` |
| `ffi` | `@extern`/`@dllimport`/`@stdcall` declarations and calls/references, C source files in the manifest |

Examples of composition:

- Calling `@extern unsafe func f(p : *char)` requires `ffi` **and** `unsafe`:
  `ffi` for the extern declaration/call, `unsafe` for the `unsafe func` and the
  raw-pointer type. Calling it from safe code still requires the existing
  language `unsafe` boundary.
- `caps { fs }` does not permit an unsafe block or raw pointer; `caps { unsafe }`
  does not permit `fs::read`.
- `process` grants the process library's documented API; directly calling
  `environment` / `std::get_env` still needs `env`.

## Static enforcement (M2)

The checker runs in the AST/type-verify stage per source file after normal type
verification (`compiler/typeverify/CapabilityCheck.cpp`, hooked in
`ASTProcessor::type_verify_file_task`). It is skipped for a file whose type
verification already reported errors, to avoid cascades. For uncapped modules
it is a pointer walk over top-level declarations; expressions are not
traversed. Diagnostics are errors with source locations.

| Surface | Detection | Required bit | Code |
|---|---|---|---|
| `fs` calls | direct call linked to a `FunctionDeclaration` defined in built-in module `fs` (scope empty), including `raw`; `intrinsics::embed_file` | `fs` | `SAFE-CAP-001` |
| `net` calls | direct call linked to built-in module `net` (scope empty), including `raw` | `net` | `SAFE-CAP-002` |
| `env` calls | direct call linked to built-in module `environment` (scope empty), or `std::get_env` | `env` | `SAFE-CAP-003` |
| `process` calls | direct call linked to built-in module `process` (scope empty) | `process` | `SAFE-CAP-004` |
| Unsafe constructs / raw pointers | `unsafe` block/value, `unsafe func` declaration/call, inline asm, `unreachable`, `throw`, explicit `delete`/`dealloc`; raw pointer in params/returns/fields/aliases/locals/casts/enum underlying/`sizeof`/`alignof`/`offsetof`/`zeroed`/`new T` type, `&raw`, pointer cast | `unsafe` | `SAFE-CAP-005` |
| FFI | `@extern`/`@dllimport`/`@stdcall` function declarations and calls/references, `@extern` var/struct/interface declarations, `@stdcall` typealias, extern var references, manifest `c_files` without `ffi` | `ffi` | `SAFE-CAP-006` |
| Indirect/dynamic calls | call with no direct linked `FunctionDeclaration` (function pointer/closure/unresolved callable), `dyn<T>(...)`, call linked to an interface method; also a MIR lowering guard rejects `CallIndirect`/`DynamicCall` in capped modules | fail closed unless **all six** bits are granted | `SAFE-CAP-007` |

The committed built-in service table is in `CapabilityCheck.cpp` (`fs`, `net`,
`environment`, `process` with empty package scope, plus `std::get_env`). A local
unscoped package named `fs`/`net`/`environment`/`process` is conservatively
treated as that service; this can only reject in an opt-in capped module.

Generics: the checker scans generic master bodies in the defining module and
concrete copies, using `get_mod_scope()` ancestry. A capped module's generic
containing `fs`/unsafe is rejected even when instantiated elsewhere; an uncapped
standard-library generic instantiated in a capped module keeps its no-policy
behaviour. Macro/plugin-generated AST reachable from a capped module is
inspected via the same ancestry (with the file's module as fallback if an
inserted node has no scope chain); build-time plugin C++/build.lab code is
trusted tooling and not subject to `caps`.

### Diagnostics

All enforcement diagnostics use `ASTDiagnoser::error(node).with_code(...)` and
include the module name, the offending construct/call, the required capability
and a fix hint naming `chemical.mod`. Codes: `SAFE-CAP-001` (fs), `002` (net),
`003` (env), `004` (process), `005` (unsafe/raw), `006` (ffi), `007` (unproven
indirect/dynamic). Multiple violations are reported individually at their
source locations.

## Limits (honest A boundary)

- **No transitive dependency analysis.** An uncapped local/std dependency may
  internally use `fs`, `unsafe`, or FFI; calling it from a capped module is
  allowed because its own definitions are checked against its own (absent)
  policy. Do not claim transitive capability enforcement until B7/dependency
  summaries.
- **Service classification is module-name based** (empty scope) for the
  committed service modules. Aliases/imports resolve to the linked declaration,
  so ordinary `using`/qualified calls are covered; a wrapper defined outside
  those modules is not classified as the underlying service.
- **Indirect/dynamic calls fail closed** unless all six capabilities are
  granted. This may reject otherwise safe callbacks/interface calls in a capped
  module; per-function capability annotations are deferred. The AST check
  covers function-pointer/closure calls, unresolved callables, `dyn<T>`
  construction and interface-method calls; the MIR guard additionally covers
  indirect/dynamic shapes in lowered bodies that AST analysis cannot prove.
- **Raw pointer detection is syntactic/resolved-type based.** It checks
  declared pointer types, casts to pointer types, `&raw`, and type aliases in
  type positions; it does not infer that an opaque handle returned by an
  uncapped API is a raw pointer. Compiler-generated implicit destructor
  signatures are not treated as user raw-pointer declarations. Allocator/time/
  thread controls and allocator APIs are not specified capabilities in A.
- **`intrinsics::embed_file`** is conservatively placed under `fs`; its final
  policy (e.g. a separate compile-time read capability) is deferred.
- **Validation is opt-in and compile-time only.** There are no runtime checks,
  no cgroup/OS sandbox, and no default-deny for downloaded dependencies (B7).
- **Type/parse errors dominate.** Capability checking is skipped when normal
  type verification has errors, so an existing rule's diagnostic may appear
  instead of a capability diagnostic on otherwise-invalid code.

## Programmatic / build.lab API

The policy is stored as side-channel fields on the internal `LabModule`
(`capabilities`, `capabilities_declared`), not in `LabModuleOptions` /
`lab.ch::ModuleOptions`; the CBI struct ABI is unchanged. Both manifest paths
propagate it:

- `build_module_from_mod_file` copies the parsed mask/declared bit directly
  into the module record (direct `chemical.mod` / dependency path).
- `ModToLabConverter` emits `mod.setCapabilities("<canonical,names>")` when
  `caps` was declared (empty string for `caps {}`), covering root `.mod` build
  and `translate_mod_file_to_lab`.

`lang/libs/lab/src/lab.ch` appends
`func setCapabilities(&self, caps : &std::string_view)` to `interface Module`
(additive, at the end). `LabCBIAddons`/`CBI.cpp` implement
`ModulesetCapabilities`: it parses a copied comma/whitespace separated list,
sets the mask and always sets `declared = true`; unknown tokens are ignored
(fail-closed: never grant a capability). The argument is copied, not retained.
Existing build.lab scripts and `ModuleOptions` users retain their layout and
behaviour.
