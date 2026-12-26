# A1.8 CompactVec / VarString Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Safe-tier Chemical benchmark source unsafe token count: `0`.
> `compact.ch` whitespace tokens `3622`,
> `unsafe` token occurrences `77`,
> `public unsafe func` count `0`.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler` (sha256 `653fc098d0734089…`)
- Commit: `febb37f0ff68f88fb9e8bafa540886ece2026adf` (dirty=True)
- Compile time: `224.5` ms
- Load 1m start/max: `3.93` / `3.93` (load_ok=False)
- CPU pin: `0` pinned=True
- Layout bytes `[CompactVec<u64>, vector<u64>, VarString, std::string]`: `[16, 24, 16, 32]` (ok=True)
- Checksums: all 18 parity checksums match (ok=True)
- Peak RSS: `10388 KiB`; binary `364140` B, stripped `365784` B
- Runtime audit strict rc: `1`, with `--allow-pthread` rc: `0`
- Wall time median: `142.65` ms over 6 runs

| Phase | Compact median ns | std median ns | Compact/std | ns/op (compact / std) | Operation |
|---|---:|---:|---:|---:|---|
| vec_grow | 3014030 | 2685242 | 1.122x | 15.07 / 13.43 | push from empty |
| vec_read | 12099269 | 12139959 | 0.997x | 6.05 / 6.07 | indexed at() read |
| vec_write | 12212304 | 12331358 | 0.990x | 6.11 / 6.17 | indexed set() write |
| vec_clear | 1447542 | 1329890 | 1.088x | 11.31 / 10.39 | push+clear element |
| str_append | 10632400 | 6799266 | 1.564x | 212.65 / 135.99 | 24-byte record append |
| str_read | 20119874 | 30211794 | 0.666x | 5.59 / 8.39 | indexed at() byte read |
| str_clear | 552542 | 110750 | 4.989x | 276.27 / 55.38 | 64-byte append+clear cycle |

Directional observations only (no claim; host load recorded above):
- CompactVec header `16 B` vs `vector` `24 B`; VarString `16 B` vs `string` `32 B`.
- Directional compact wins: `vec_read, vec_write, str_read`.
- Directional compact losses: `vec_grow, vec_clear, str_append, str_clear`.
- VarString append validates UTF-8 per call whereas `std::string::append_view` does not;
  it is expected to lose on append unless input validation dominates differently.
- Internal timings are single-process phase timings; external wall/RSS and binary sizes are
  recorded above. No target is claimed met.
