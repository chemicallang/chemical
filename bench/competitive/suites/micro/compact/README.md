# A1.8 CompactVec / VarString micro (exploratory)

Safe-tier Chemical workload (no `unsafe`/FFI/raw/asm tokens in the benchmark
source) comparing the additive compact library types with their std
counterparts on TCC release (`--mode release_fast`):

- `CompactVec<u64>` (`sizeof` 16 B) vs `vector<u64>` (`sizeof` 24 B)
- `VarString` (`sizeof` 16 B) vs `std::string` (`sizeof` 32 B)

Phases (all checksummed; compact and std arms run identically):

- `vec_grow`: 200,000 pushes from empty (`cv_grow_ns` / `sv_grow_ns`).
- `vec_read`: 10 passes over 200,000 elements via indexed `at()` (2,000,000 reads).
- `vec_write`: 10 passes over 200,000 elements via indexed `set()` (2,000,000 writes).
- `vec_clear`: 2,000 cycles of 64 pushes followed by `clear()`.
- `str_append`: 50,000 JSON-like 24-byte records (`1,200,000` bytes) appended via
  `VarString::append/push_char` vs `string::append_view/append`.
- `str_read`: 3 passes over the 1,200,000 bytes via indexed `at()` (3,600,000 reads).
- `str_clear`: 2,000 cycles of appending a 64-byte chunk then `clear()`.
- UTF-8 parity probe (`héllo 水 😀`, 15 bytes, byte sum 2124) and layout bytes.

Run with:

```bash
python3 bench/competitive/suites/micro/compact/run_micro.py
```

The script writes an exploratory `receipt.json` and `summary.md` under
`bench/competitive/results/compact-micro/`. It is **not** a claim-grade receipt
and makes no performance claim; host load is recorded honestly and
`claim=false`. `VarString` validates UTF-8 on every append while `std::string`
does not, so append is expected to be directionally slower. Header-byte results
are measured in the same binary and verified by tests.
