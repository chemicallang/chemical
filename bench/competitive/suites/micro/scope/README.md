# A1.14 scoped structured-concurrency micro (exploratory)

Safe-tier Chemical workload (zero `unsafe`/FFI/raw/asm tokens) that measures
the same two-worker borrow-and-increment scope loop through:

- `scope`: new A1.14 `std::concurrency.scope` + `Scope.spawn` API
- `baseline`: existing `std::thread.scoped_run_closure` +
  `scoped_spawn_closure_in` API

Both pathways use the same underlying `std::concurrent` OS thread primitive
(`pthread_create`/`pthread_join`). The runner records parity checksums,
wall/phase timings, host load, binary size, and runtime symbol audit under
`bench/competitive/results/scope-micro/`.

This is **not** a claim-grade receipt and makes no performance claim.

Run with:

```bash
python3 bench/competitive/suites/micro/scope/run_micro.py
```
