# A1.6 arena / gen_arena micro (exploratory)

Safe-tier Chemical workload (no `unsafe`/FFI/raw/asm tokens) timing the new
`std::GenArena<T>` / `std::Handle<T>` and `std::Arena<T>` / `std::ArenaIndex`
APIs with TCC release (`--mode release_fast`).

Phases (all checksummed):

- `gen_ns`: 1,000,000 cycles of `insert -> get_mut -> remove` (3,000,000
  elementary operations).
- `arena_ns`: 1,000,000 cycles of `alloc -> get_mut -> remove` (3,000,000
  elementary operations, append-only index slots).
- `clear_ns`: 2,000 cycles of 64 `insert`s followed by `clear` (drops live
  values and advances all slot generations).
- `reset_ns`: 10,000 cycles of 16 `alloc`s followed by `reset` (drops live
  values, clears slot storage, advances the reset epoch).
- `empty_reset_ns`: 1,000,000 resets of an empty arena, measuring the epoch-bump
  overhead alone.

Run with:

```bash
python3 bench/competitive/suites/micro/arena/run_micro.py
```

The script writes an exploratory `receipt.json` and `summary.md` under
`bench/competitive/results/arena-micro/`. It is **not** a claim-grade receipt
and makes no performance claim; load is recorded honestly. The current
`Arena::reset`/`GenArena::clear` paths drop elements explicitly (normal drop
semantics; std has no `TriviallyDrop` marker yet), so reset/clear costs scale
with element count rather than a no-drop O(1) target.
