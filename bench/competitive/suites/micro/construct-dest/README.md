# construct-dest micro (A1.11, exploratory)

Safe-tier Chemical workload (`0 unsafe` tokens) exercising destination-aware
lowering for returned aggregate literals/calls, nested aggregate construction,
variants, `if`-value results, vector `push` of constructed records, and
`Box.new` records. Compares the default A1.11 path with the exact pre-A1.11
lowering selected by `CHEM_DISABLE_CONSTRUCT_IN_DEST=1`.

The workload prints `checksum`, exact `drops`, `drop_sum`, and three phase
timings. `run_micro.py` checks parity, counts structural copy operations in the
emitted MIR/C (`move_init`, aggregate temp copies, and emitted per-module
copies), runs an ABBA timing schedule on a pinned CPU, records load honestly,
and emits an exploratory receipt with `claim=false`.
