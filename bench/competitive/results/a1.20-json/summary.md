# JSON suite A1.20 exploratory smoke results

> **EXPLORATORY — NOT A CLAIM.** Rivals Blood v0.0.17 / yyjson / simdjson are **unavailable** on this host; the C arm is an independent `reference-c-not-rival` parity driver, not a competitor. Host clang is **21.1.8**, not pinned clang-23. Fixtures are deterministic synthetic representative shapes (24–25 KiB), **not** the upstream gsoc/canada/citm/twitter corpora. Host load exceeded 0.5 during every run (`load_ok=false`). All receipts are `tier=exploratory`, `claim.claimed=false`, `claim.targets_met=null`.

- Receipts validated: `python3 bench/competitive/harness/run.py validate --receipts bench/competitive/results/a1.20-json --host-policy current` → PASSED (11 receipts; only `head_dirty=true` warnings). Log: `validate.txt`.
- `gate --suite json --allow-exploratory` → PASS-EXPLORATORY, NO CLAIM AWARDED (`gate-exploratory.txt`); claim gate without `--allow-exploratory` → FAILED closed (exploratory/dirty/load, `gate-claim.txt`).
- Source audit: unsafe=0, ffi=0, raw=0, asm=0 across all benchmark Chemical sources (0/0/0/0).
- Runtime audit: 11/11 binaries clean with explicit `--allow-pthread` disclosure (unused std pthread symbols); zero forbidden runtime symbols/libs/strings.
- Parity: all 11 workloads have exact stdout SHA-256 equality Chemical == C reference == bench.toml expected == independent Python oracle.

## Measured rows (exploratory, shared noisy host; 15 runs + 3 warmup, ABBA, CPU pinned)

| Workload | Fixture B | Chem median ms [CI95] | Ref-C median ms | Ratio Chem/RefC (not rival) | A/A ok | Chem peak RSS MiB | Chem stripped B (KiB) | Compile ms | Parity sha256 | Load max |
|---|---:|---:|---:|---:|---|---:|---:|---:|---|---:|
| `stream-gsoc` | 24632 | 5.277 [4.868, 5.999] | 1.897 | 2.781 | true | 1.867 | 641608 (626.6) | 1829.9 | `d041c3bcbbd25825…` | 3.50 |
| `stream-canada` | 24632 | 10.317 [10.275, 11.425] | 4.690 | 2.200 | true | 1.820 | 641640 (626.6) | 1961.0 | `e65e6c6e82c6a24e…` | 3.54 |
| `stream-citm` | 24649 | 4.715 [4.682, 5.250] | 1.863 | 2.531 | true | 1.805 | 641640 (626.6) | 2427.9 | `0183ff0403372c13…` | 5.18 |
| `stream-twitter` | 24748 | 9.025 [7.947, 10.437] | 4.059 | 2.223 | true | 1.988 | 641752 (626.7) | 2236.3 | `935f03db2dc586ab…` | 5.81 |
| `dom-twitter` | 24748 | 9.642 [9.050, 10.207] | 4.598 | 2.097 | true | 2.180 | 625736 (611.1) | 1694.2 | `aa119068ad2c8fc5…` | 5.81 |
| `dom-canada` | 24632 | 3.444 [3.442, 3.451] | 1.768 | 1.948 | true | 2.180 | 625624 (611.0) | 1318.3 | `77a58ddd6f02e55e…` | 5.01 |
| `dom-citm` | 24649 | 7.592 [7.076, 8.293] | 3.142 | 2.416 | true | 2.223 | 625656 (611.0) | 2403.8 | `3c65571d1fcfb169…` | 5.94 |
| `dom-gsoc` | 24632 | 3.451 [3.443, 3.462] | 1.216 | 2.839 | true | 2.160 | 625624 (611.0) | 1292.9 | `b11692baa9dd27b4…` | 5.44 |
| `typed-canada` | 24632 | 5.494 [4.628, 6.375] | 2.394 | 2.295 | true | 2.309 | 646312 (631.2) | 1457.7 | `ac73ba04e73918ba…` | 6.15 |
| `typed-citm` | 24649 | 2.915 [2.890, 2.949] | 1.225 | 2.379 | true | 2.184 | 646296 (631.1) | 1422.5 | `33fc5e2f8b351b24…` | 5.44 |
| `typed-twitter` | 24748 | 4.087 [4.074, 4.650] | 1.835 | 2.227 | true | 2.184 | 646408 (631.3) | 1735.4 | `d87802b1aa0d76f2…` | 6.61 |

Notes:
- **Ratio column is Chemical / independent simple C reference, NOT vs Blood/yyjson/simdjson and NOT a claim.** It is included only to show runnable parity/smoke timing.
- **`target_evaluation.met` caveat:** the harness mechanically compares each local fixture median against the `targets.json` per-workload ms bar and records `target_evaluation.met=true` on these far smaller representative fixtures. That is **not** a target-met result: upstream corpora sizes/content differ, suite-level RSS/size gates are not per-workload target fields, `claim.targets_met=null`, `claim.claimed=false`, load gate failed, and rivals are unavailable. Do not cite it as meeting any bar.
- **Host load** (`load_1m_observed_max` 3.5–6.6) exceeded the 0.5 gate in every row; timings are noisy exploratory only.
- **Perf counters:** `perf stat` permission/error → instructions/cycles null in all receipts.
- **Compile/binary notes:** Chemical is TCCCompiler v0.6.10 debug (isolated copy sha256 `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`), mode `release_fast`; C reference uses host clang 21.1.8 `-O3 -march=x86-64-v3`.

## Files
- `json-<workload>.json` — 11 harness receipts (`chemical-bench.v1`, exploratory).
- `raw/json-<workload>.runs.json` — retained raw samples/config/parity per workload.
- `validate.txt`, `summary.json`, `summary.md`, `safe-audit.json`, `rivals-unavailable.json`.
- Parity digests in full are in `summary.json` and each receipt's `parity` object.
