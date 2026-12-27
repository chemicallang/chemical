# Pre-A compatibility corpus (Release A / A1.21b preparation)

This directory is a small, deterministic, **exploratory** source/behavior
compatibility corpus for the pre-A baseline (`6d2e95dd6` / v0.6.x valid source)
vs the current Release A compiler. It is **not** a claim-grade benchmark and
produces no performance claim. The runner only compiles and runs the selected
programs, records return codes and stdout/stderr SHA-256 digests, and compares
baseline vs current observable behavior.

## Layout

| Path | Purpose |
|---|---|
| `programs/<name>/chemical.mod`, `programs/<name>/src/main.ch` | Self-contained standalone Chemical programs (stdlib/compression only; no repo-internal imports). |
| `run.py` | Python 3 stdlib-only runner/comparator. |
| `results/current-main-6d344d80f.json` | Exploratory current-compiler result recorded for this preparation pass (not a claim receipt). |

## Usage

```bash
# Run the corpus with one compiler (current result only)
python3 bench/competitive/compat-corpus/run.py \
  --compiler /path/to/TCCCompiler \
  --work-dir /var/tmp/chem-work-compat \
  --out /tmp/compat/current.json

# Run baseline and current sequentially and compare observable behavior
python3 bench/competitive/compat-corpus/run.py \
  --compiler /path/to/current/TCCCompiler \
  --baseline-compiler /path/to/baseline/TCCCompiler \
  --work-dir /var/tmp/chem-work-compat \
  --out /tmp/compat/baseline-vs-current.json

# Compare a fresh current run against a saved baseline result
python3 bench/competitive/compat-corpus/run.py \
  --compiler /path/to/current/TCCCompiler \
  --compare-baseline /tmp/compat/baseline.json \
  --out /tmp/compat/compare.json

# Compare two already-saved result JSON files (no compiler run)
python3 bench/competitive/compat-corpus/run.py \
  --compare-results /tmp/compat/baseline.json /tmp/compat/current.json \
  --out /tmp/compat/comparison.json
```

Useful options: `--mode debug_quick` (default), `--res <dir>` (optional `--res`
passed to the compiler), `--program <name>` (repeatable subset), `--work-dir`
(default `/var/tmp/chem-work-compat`), `--compile-timeout` (default 120 s),
`--run-timeout` (default 30 s), `--keep-work` (debug only; default cleans up).

Exit status is `0` when every selected program compiles/runs cleanly (and, for
comparison modes, every program matches with no exceptions); otherwise `1`.
The runner prints a one-line summary to stderr and writes JSON to `--out` (or
stdout if `--out` is omitted).

## Isolation and determinism

- For each compiler and each program, the runner copies the program directory
  into a fresh isolated work tree under `--work-dir`, compiles there with
  `--mode <mode> --no-cache`, and writes the binary inside that work tree.
  Nothing is written into `programs/` (no `build/` directories left behind).
- Compilation and execution run sequentially, one program at a time.
- Inherited `CHEM_*` environment variables are removed for compiler and program
  runs; `LC_ALL=C`, `LANG=C`, `TZ=UTC`, `HOME` and `TMPDIR` are set inside the
  work tree, preventing opt-in env toggles or locale/time differences from
  changing default behavior.
- Captured per compile and per run: return code, timeout flag, stdout/stderr
  byte counts and SHA-256 digests. The built binary is not retained in the JSON.
- Comparison parity fields per program: `source_sha256`,
  `compile.returncode`, `compile.timed_out`, `run.returncode`,
  `run.timed_out`, `run.stdout_sha256`, `run.stderr_sha256`. Compiler
  stdout/stderr digests are recorded for traceability only and are **not**
  parity-gated because diagnostics/warnings may contain host paths.
- A comparison records every mismatch and every operational exception
  (compile failure/timeout, run failure/timeout, missing program) separately;
  known issues are not silently ignored.

## Corpus programs (14)

| Program | Coverage |
|---|---|
| `01_arithmetic_control` | integer widths/constants, arithmetic, switch statements, while/for/do-while, if/else, `break`/`continue`, formatted output. |
| `02_functions_structs` | recursion, struct literals/nesting, methods (`&self`, `&mut self`), struct copies, function calls. |
| `03_variants_patterns` | variant payloads/methods, `switch` patterns, `is` checks, arrays of variants, `default`. |
| `04_generics_interfaces` | generic funcs/structs/variants, interfaces/impls, generic impl with `where` bound, pattern destructuring. |
| `05_closures_functions` | non-capturing/capturing lambdas, `std::function`, callbacks/function pointers, closure in loop, returning closure. |
| `06_explicit_lifetimes` | explicit `<'a>`/`<'a, 'b>`, `where 'a : 'b`, `&'a`/`&'a str`/`&'a [int]`, lifetime struct, `for<'b>` function type. |
| `07_origin_inference_default` | omitted lifetime binders on reference-returning functions/methods/slice views (union default inference). |
| `08_compression_api` | `compression::gz_build_lengths` / `gz_assign_codes` called as pre-A void statements **and** bound to exact void function-pointer types; deterministic lengths/codes checksum. |
| `09_layout_abi` | `sizeof`/`alignof`/`offsetof` snapshots for `Option<&int>`, `std::string`, `std::function<() => int>`, enum, `@repr("C")` struct, `vector<int>`, `Option<std::string>`; asserts expected layout constants. |
| `10_std_option_result_vector` | `Option` (Some/None, switch, `is_some`/`is_none`, `take` via `pop`), `Result` (Ok/Err, switch, `is_ok`/`is_err`), `vector` push/set/at/pop/remove, `std::swap`. |
| `11_drops_moves` | `@delete` destructor counter/sum, scoped values, returned temporaries, loop scopes, `Option<Token>` move/drop path. |
| `12_strings_vectors` | `std::string` append/append_view/append_expr/equals, `string_view`, `vector<int>`, `for-in`, `as_span`/`at`/`subview`. |
| `13_slices_borrows` | `&[int]`/`&mut [int]`, array/vector views, `fill_mut`, `subview`, mutable refs, indexing and mutation. |
| `14_formatting_checksums` | expressive format specifiers (`x/X/#x/b/o/d`, width/alignment/padding, float precision/exponent/g), FNV-1a style byte-array checksum. |

New Release A opt-in syntax/flags (`@from`, `@checkfree`, `@overflow`,
`--checked-release`, `--check-report`, `--bce-report`) are intentionally not
required by any corpus program; default behavior must stay unchanged.

## Current result (exploratory, copied debug TCCCompiler)

Command (run from `chemical/`; compiler copied first so a concurrent agent
building in the main worktree cannot replace it mid-run):

```bash
mkdir -p /var/tmp/chem-bin-compat
cp cmake-build-debug/TCCCompiler /var/tmp/chem-bin-compat/TCCCompiler
python3 bench/competitive/compat-corpus/run.py \
  --compiler /var/tmp/chem-bin-compat/TCCCompiler \
  --work-dir /var/tmp/chem-work-compat \
  --out bench/competitive/compat-corpus/results/current-main-6d344d80f.json
```

Result: **14/14 programs compile (`--mode debug_quick --no-cache`) and run with
exit 0**; program stderr empty for all; current compiler SHA-256
`10739445c2510a18119a33ace499021b91a7c589c1f1dba16ef9da38a19d08fa`
(109,528,288 bytes). A second run compared against the first with
`--compare-results` matched 14/14 with 0 mismatches and 0 exceptions.

Layout constants asserted and emitted by `09_layout_abi`:
`Option<&int>` 16/8, `std::string` 32/8, `std::function<() => int>` 80/16,
enum 4/4, `@repr("C")` `{char,int,char}` 12/4 with offsets 0/4/8,
`vector<int>` 24/8, `Option<std::string>` 40 bytes.

## Known exceptions / limitations

- **Baseline comparison is pending.** No baseline `6d2e95dd6` compiler binary
  is available in this preparation task. The final A1.21b audit must build/copy
  a baseline compiler and run the `--baseline-compiler` or `--compare-baseline`
  flow. Current result alone does not prove baseline/current parity.
- **No current per-program exceptions.** All 14 selected programs compile and
  run cleanly with the current compiler. No program was dropped to hide a
  failure; two corpus authoring fixes only aligned tests with supported
  pre-A/current source forms (`slice_sum(arr)`/`shorten(arr)`/`checksum(bytes)`
  pass fixed arrays directly like existing slice tests; drop counters use
  `@thread_local` globals to remain safe under `SAFE-GLOBAL-001`).
- **`universal_cbi::body_check` old 7-arg probe is skipped** in this user-level
  corpus: normal user modules cannot reference `universal_cbi::body_check`
  (CBI plugin body check is not a user-importable symbol). The restored
  7-argument public wrapper is covered by the in-module compile guard in
  `lang/libs/universal_cbi/src/sym_res/body_check.ch` and existing
  compile/negative plugin tests, not callable from a standalone user program.
- **`std::clamp` probe is not included** because no `std::clamp` API exists in
  the pre-A baseline or current std sources; `std` coverage instead uses
  `Option`/`Result`/`vector`/`string`/`string_view`/`span`/`swap`.
- **Compiler stderr is not compared** (it contains large TCC warnings and host
  paths); its digest/byte count is still recorded in each result for
  traceability. Program stdout/stderr/exit are the observable parity surface.
- The corpus intentionally avoids known differing bug-fix behavior (for example
  compression inputs that trigger the Release A Huffman length-limit repair).
  It probes added compatibility wrappers and ordinary finite tables; any
  baseline/current difference discovered by the final audit must be recorded as
  a documented bug-fix exception, not hidden.
