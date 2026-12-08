# UI agent eval harness (P5.8)

Twelve representative prompts that a coding agent may receive when building a
screen with the Chemical UI library. Each prompt maps to a real scene in
`lang/tests/ui/src/eval.ch` (the `eval` filter), rendered through the production
`ui_kit`/layout/display/semantics pipeline.

## Run

```bash
scripts/ui-eval.sh              # build + run (TCC)
scripts/ui-eval.sh --backend llvm
scripts/ui-eval.sh --no-build   # reuse the built ui_tests executable
```

The runner is the existing suite: `scripts/ui-test.sh --tcc --filter eval`.
There is no second harness and no mock renderer.

## What is checked per prompt

1. The UI test module compiles with the selected backend.
2. The scene builds without view-builder diagnostics/errors.
3. Layout runs without warnings.
4. Required semantics exist (role and `test_id` per prompt).
5. `semantics_audit` reports **zero errors** with `audit_contrast=false`
   (contrast is covered by the dedicated theme/design suites; structural
   errors — duplicate keys, secure-value leaks, minimum targets, heading order,
   overflow — are still enforced).
6. A real PNG is rendered and its FNV-1a hash is recorded.

PNG files and `results.json` are written to `results/`. A prompt passes only if
all six checks pass in that run. Do not hand-edit `results.json`.

## Baseline

The committed baseline is the result of a real run. Regenerate it with:

```bash
scripts/ui-eval.sh --backend tcc
```

See `results/results.json` for the current prompt count, pass/fail, node/command
counts, dimensions, and screenshot hashes. `results/run.log` is the captured
suite output.
