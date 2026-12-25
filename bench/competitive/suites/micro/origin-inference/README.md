# A1.5 origin-inference compile-latency micro (exploratory)

Generates two equivalent Chemical modules with 5000 functions each (direct
reference returns, slice `&[int]` returns, and `Option<&int>` aggregate returns,
plus callers) and compares compile latency:

- `chemical-explicit`: explicit lifetime binders and `where` bounds, with shared
  parameter lifetimes matching inferred-union behavior (and distinct lifetimes
  for the three narrow-origin cases).
- `chemical-inferred`: omitted lifetime binders/default inferred unions plus
  three `@from(x)` cases. Trailing comment padding keeps ASCII byte size equal.

Both variants perform the same runtime operations and print the same checksum.
The runner measures `TCCCompiler --check --no-cache` and full compile latency
with balanced ABBA runs on a pinned CPU, recording host load, median/MAD,
binary/stripped size, peak compile RSS and parity.

```bash
python3 bench/competitive/suites/micro/origin-inference/generate.py --count 5000
python3 bench/competitive/suites/micro/origin-inference/run_micro.py
```

The script writes `receipt.json` and `summary.md` under
`bench/competitive/results/origin-inference/`. It is exploratory and makes no
claim unless load/pin conditions are claim-grade; target ratio for inferred vs
explicit check latency is ≤0.85 (≥15% reduction).
