# P9.8a — Chemical-only UI source audit gate

**State:** done · **Date:** 2026-12-16 · **Base:** `a1f161451` ·
**Commit:** uncommitted (parent review) · **Tag:** none.

## What changed

Added `scripts/ui-chemical-only.sh`, an executable audit gate for the
Chemical-only rule in `AGENTS.md` / `CHEMICAL_ONLY.md`:

- Scans every `lang/libs/ui*` package, `lang/tests/ui`, and `lang/examples`
  (excluding generated `build/` and `.git/` directories) for non-Chemical
  implementation source: `.c`, `.cc`, `.cpp`, `.cxx`, `.h`, `.hh`, `.hpp`,
  `.hxx`, `.m`, `.mm`, `.rs`, `.go`, `.java`, `.kt`, `.swift`, `.cs`, `.rb`,
  `.py`, `.js`, `.mjs`, `.cjs`, `.ts`, `.tsx`, `.jsx`, `.lua`, `.zig`, `.nim`,
  `.d`.
- Scans every `chemical.mod` in those trees for a `link c` entry.
- Excludes only `lang/tests/ui_probe` research probes (throwaway compiler
  capability experiments such as the `linkc` compiler-feature test and the
  LD_PRELOAD allocator shim); this exclusion is printed explicitly.
- `--self-test` creates a temporary clean tree and proves: clean passes, a
  `.c` file fails, a `link c` entry fails, and a `.js` file fails.
- `scripts/ui-verify.sh --self-test` now runs the gate before reporting PASS;
  the CI `contracts` job runs it explicitly after the verify self-test.
- `scripts/ui-docs-check.sh --full` also invokes `ui-verify --self-test`, so the
  gate is exercised by the local full-docs check and CI contracts.

No golden, test, budget, or compiler behavior was changed.

## Current scan result

```text
ui-chemical-only: PASS (18 UI source tree(s), 0 forbidden source files, 0 link c entries; research probes lang/tests/ui_probe excluded)
```

Verified separately that all migrated UI C files are absent and that
`lang/libs/ui*/chemical.mod` has no `link c` lines. The GPU package is
Chemical-only with zero C shims and zero C header dependencies; `ui` is
Chemical-only with only the system math link (`link "m"` for `floorf`).

## Tests

| Command | Result | Log |
|---|---|---|
| `scripts/ui-chemical-only.sh` | PASS | `logs/gate.log` |
| `scripts/ui-chemical-only.sh --self-test` | PASS (clean accepted, `.c` rejected, `link c` rejected, `.js` rejected) | `logs/gate-selftest.log` |
| `scripts/ui-verify.sh --self-test` | PASS (includes Chemical-only gate; 144 manifests valid) | `logs/verify.log` |
| `scripts/ui-ci-check.sh --check` | PASS (workflows, script paths/flags, action pins) | `logs/ci.log` |
| `scripts/ui-lint.sh`, `ui-api-index.sh --check`, `ui-catalog.sh --check`, `ui-docs-check.sh --full` | PASS | parent run / `logs/ci.log` |

## Remaining scope

`ui_probe` research fixtures remain deliberately outside the library audit;
they are not linked into UI libraries/tests. The next packet (P9.8b) moves the
remaining GLSL shader source under `lang/libs/ui_gpu/shaders/` into a Chemical
SPIR-V source/generator and extends the gate to forbid shader-language source
as well. After P9.8b the C/shader source audit is complete; the broader UI
feature work (P3.11 remaining primitives/parity/device loss/benchmarks, P5.1,
P5.7, P6.2, P7.5, P8.1) continues afterward.
