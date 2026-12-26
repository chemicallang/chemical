# A1.9 local non-escaping closure stack optimization micro (exploratory)

Safe-tier Chemical workload (zero `unsafe`/FFI/raw/asm tokens) that creates a
capturing closure and calls it directly inside a loop:

- `direct`: 200,000 iterations of `var f = |seed|() => ...; total += f()`
- `multi`: 100,000 iterations of `var g = |a, b|() => ...; total += g() + g() + g()`

The same source is compiled twice with the release TCC compiler:

- **opt**: default compiler (A1.9 stack capture environment enabled)
- **baseline**: `CHEM_DISABLE_CLOSURE_STACK=1` (existing `make2` heap path)

The suite-local runner checks deterministic parity checksums, collects internal
phase timings plus external wall/RSS/binary/compile measurements, audits the
emitted C translation for `make2`/`malloc` calls in the workload module, and
optionally counts runtime `malloc`/`free` calls through a small LD_PRELOAD
wrapper (`alloc_count.c`). It writes an exploratory JSON/Markdown receipt under
`bench/competitive/results/closures-micro/`.

This is **not** a claim-grade receipt and makes no performance claim. Load is
recorded honestly (`load_ok` may be false on a busy host).

Run with:

```bash
python3 bench/competitive/suites/micro/closures/run_micro.py
```
