# A1.6 Arena / GenArena Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Source safe-tier unsafe token count: `0`.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler` (sha256 `ce1fab656a3c2a33…`)
- Commit: `4582b50c51c4d866d61bff0d777f409fd65d8358` (dirty=True)
- Compile time: `249.3` ms
- Load 1m start/max: `5.42` / `5.42` (load_ok=False)
- CPU pin: `0` pinned=True
- Checksums: `{'gen': 500001500000, 'arena': 500001500000, 'clear': 4032000, 'reset': 1200000}` (expected `{'gen': 500001500000, 'arena': 500001500000, 'clear': 4032000, 'reset': 1200000}`, ok=True)
- Peak RSS: `17596 KiB`; binary `337652` B, stripped `339296` B
- Runtime audit strict rc: `1`, with `--allow-pthread` rc: `0` (see receipt for details)
- Wall time median: `335.27` ms over 6 runs

| Phase | Median ns | Derived |
|---|---:|---:|
| GenArena insert/get_mut/remove (1e6 cycles) | 141294340 | 141.29 ns/cycle, 47.10 ns/op |
| Arena alloc/get_mut/remove (1e6 cycles) | 147086188 | 147.09 ns/cycle, 49.03 ns/op |
| GenArena 64 insert + clear (2000 cycles) | 26349273 | 13174.64 ns/cycle, 205.85 ns/element |
| Arena 16 alloc + reset (10000 cycles) | 7402678 | 740.27 ns/cycle, 46.27 ns/element |
| Arena empty reset (1e6 resets) | 5821338 | 5.82 ns/reset |

Directional research context only: ~65 ns alloc / ~41 ns reset (research §4.5,
no-drop O(1) reset design). This phase uses normal per-element drop semantics
(no `TriviallyDrop` marker exists in std), so reset/clear timings include drop
scans and are not direct equivalents; no claim is made.
