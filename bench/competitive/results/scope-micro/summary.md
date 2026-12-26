# A1.14 Scoped Structured Concurrency Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Safe-tier Chemical benchmark source unsafe token count: `0`.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler` (sha256 `d2d6fa64bd30ff14…`)
- Commit: `44946e7b2a52fb13b42ed2cb2ae951f5fc3cede3` (dirty=True)
- Source: `bench/competitive/suites/micro/scope/chemical/src/main.ch`
- Load 1m start/max: `4.24` / `4.24` (load_ok=False)
- Compile time: `567.1` ms; binary: `470228` B
- Checksums: `scope=1000 baseline=1000` across 5 runs (parity ok=True)
- Median phase timing: new scope `32062206` ns vs existing `scoped_run_closure` `48020630` ns (500 two-worker scopes each)
- Runtime symbols: only libc/pthread (`pthread_create`, `pthread_join`, attr helpers); no scheduler/refcount/runtime symbols. Pthread symbols: `pthread_attr_destroy, pthread_attr_init, pthread_attr_setstacksize, pthread_cond_broadcast, pthread_cond_destroy, pthread_cond_init` (27 total); forbidden scheduler symbols: `[]`.

Directional observation only (no claim): both paths use the same pthread
primitive; the new API adds a heap control block/registry per task and the
existing API already allocates per-worker closure/thread state, so overhead is
comparable. Host load recorded above.
