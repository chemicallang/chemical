# Release A claim results directory policy (v0.6.11)

This directory is reserved for **fresh, claim-grade** `chemical-bench.v1`
receipts for the Release A pinned-host scope (C/clang-23, Rust 1.100.1, self).
It intentionally contains no receipts yet and is **NOT** claim evidence.

Rules:

1. **Never copy or promote historical exploratory receipts** from
   `results/local-baseline-run`, `results/a1.20-*`, `results/harness-smoke`,
   `results/compile-baseline`, or any other prior directory. They remain
   exploratory / dirty / load-failed and can never be claim-grade.
2. Claim runs must target this isolated per-release root
   (`bench/competitive/results/v0.6.11/`) with `--out-root` / per-suite
   subdirectories (`clbg-kernels/`, `micro/`, `self-build/`), and gates must use
   `--results bench/competitive/results/v0.6.11` (or a per-suite subdir).
   Never gate with the default `bench/competitive/results` root.
3. The directory must be empty except for this `README.md` before a claim run.
   `scripts/bench-pinned-run.sh --execute` and the self-build runner refuse an
   otherwise populated output root.
4. Run outputs remain uncommitted until owner review; do not edit receipts by
   hand. A missed target bar is retained and published as a loss.
5. Planned tag `v0.6.11` is an OD-01 release-cut path name only; the current
   release binaries report `v0.6.10` and the final release rebuild/version
   bump/tag is still pending owner action.
