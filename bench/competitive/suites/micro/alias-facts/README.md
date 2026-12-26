# A1.10 Alias/Access Facts Micro Suite

Exploratory suite proving the A1.10 publication/emission path:

- `chemical/` — safe-tier fixed-array `&[64]i64` / `&mut [64]i64` workload
  compiled with alias facts **enabled** vs `CHEM_DISABLE_ALIAS_FACTS=1`.
- `run_micro.py` — ABBA-ish timing/parity receipt, IR before/after attribute
  capture (`--mode debug_quick --out-ll-all`), C `restrict` proof, LLVM IR
  verifier gate (`CHEM_MIR_LLVM_VERIFY=1`), ASAN/UBSAN parity (optional), and
  positive/negative language cases under `tests/`.
- Results land in `bench/competitive/results/alias-facts/` as `receipt.json`
  and `summary.md`. Receipts are exploratory (`claim=false`) and make no
  performance claim unless all harness gates pass.

## Run

```bash
python3 bench/competitive/suites/micro/alias-facts/run_micro.py \
  --out-dir bench/competitive/results/alias-facts --clbg

# Optional explicit binaries (defaults prefer cmake-build-release/Compiler if
# present, otherwise cmake-build-debug/Compiler; TCC similarly):
#   --compiler cmake-build-debug/Compiler --tcc cmake-build-release/TCCCompiler
```
