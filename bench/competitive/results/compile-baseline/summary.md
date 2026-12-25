# Compile-scale baseline (P0.8, exploratory)

Generated: 2026-12-25T11:47:45Z

**Tier: `exploratory` — not a market claim.** Blood v0.0.17 and Go 1.27.4
are unavailable on this host; clang-23 is unavailable (compile-scale is
compiler-driven, no C reference arm); host cargo/rustc is 1.96.0, not the
research reference 1.100.1. Runs were not CPU-pinned (compiler/Cargo default
parallelism on all allowed vCPUs), and host load sometimes exceeded 0.5.
Target bars from `bench/competitive/targets.json` are goals, not results.
No target is claimed as met for a release; ratios are shown only as gap
diagnostics.

## Host and toolchains

- Host fingerprint: `4f8f17997b3dd203458568fa7ea138e00c5ac58f17809c08c567357630c08468`
- CPU: AMD Ryzen 5 7430U with Radeon Graphics — 12 vCPUs; allowed CPUs [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
- OS/kernel: Ubuntu 26.04.1 LTS / 7.0.0-48-generic
- Load (1m): start 2.22705078125, recorded max in receipts varies (see receipts)
- Chemical LLVM compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-debug/Compiler` — Chemical v0.6.10 — sha256 `6cd2375770e28c44463c47482da537745fd979da4195067d95a3eed2c984427d`
- Chemical TCC compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-debug/TCCCompiler` — Chemical v0.6.10 — sha256 `d906c7c1b05f6a118b4a2d59d548764131a9d7ce7a122baf7589487868c17036`
- Rust/Cargo: rustc 1.96.0 (ac68faa20 2026-05-25); cargo 1.96.0 (30a34c682 2026-05-25) (host fallback; reference pin 1.100.1)
- Blood: **unavailable** (blood not found on PATH)
- Go: **unavailable** (go not found on PATH) — Go generator/runner not run or faked
- clang: Ubuntu clang version 21.1.8 (6ubuntu1) (host fallback; pinned clang-23 unavailable)

## Generator verification (deterministic, committed config only)

Generator: `bench/competitive/suites/compile-scale/generator.py` —
sha256 `3244207c00cc4cea484ca495843e08b688373652b9d09668178709d35ac9638b`.
50 packages in a linear chain (`pkg_00` .. `pkg_49`); each package has
`chemical.mod` + `src/entry.ch` + split function files (Chemical) or
`Cargo.toml` + `src/lib.rs` + split function files (Rust). Strictly
monomorphic `u64` functions; no generics, traits, macros or async. Salt:
`compile-baseline-v1`.
Large source trees are regenerated in `/var/tmp` scratch and not committed.

| Scale | Language | Packages | Functions | Files/pkg | Funcs/pkg | Non-blank LOC | Total lines | Extra stmt lines | Source tree SHA-256 | Expected stdout SHA-256 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| small | chemical | 50 | 400 | 2 | 8 | 21,000 | 21,300 | 546 | `2e4efca4bcee08ce33e4fd81958038737ecdb2f7d44bcde7637f3c96e2070eb1` | `7d1be386ac5665b954b0346c6f7f8ae40cf2c40ffbff8d29456cf26a4b7bd2ab` |
| small | rust | 50 | 400 | 2 | 8 | 21,000 | 21,300 | 397 | `b0e8a7c87113b4edc1396e550094bd7f98a60efb54805585500448c3553c1c41` | `d40e6c79df80d884cdd8e545f91f416c384914f01184cd987e4f1b1a9376937f` |
| medium | chemical | 50 | 4000 | 10 | 80 | 210,000 | 213,500 | 9,146 | `525642ccadbf690508fa5ba13381b0b09937790cbec311ce2efaa8afb8e8acde` | `f2d1a9673373ffb45a81eb5217075de1de7573a5d08f5dd406b2d98448ef91a7` |
| medium | rust | 50 | 4000 | 10 | 80 | 210,000 | 213,500 | 8,597 | `0c56b184d9e822b151038abbeac277018be2dba88c29a35179760f5dd4085ab3` | `84236a02a3cef9ce2ed71871739d0c308d8f2f68d82cf04e21f1b76cd630bb0a` |
| large | chemical | 50 | 20000 | 25 | 400 | 1,045,000 | 1,063,750 | 43,396 | `95b1a2da7bb8633ab7a24773d36bc3a337b757f6aaaf37b3e83c985d3dcc961a` | `ba6cfa3539896969310400c426dfeed2742ba71203a521f43c408e7a28c703ab` |
| large | rust | 50 | 20000 | 25 | 400 | 1,045,000 | 1,063,750 | 42,097 | `b7d4811a11822b8d9acd6c0c674ce43ed1c3afa5859624d778eb5f7855519d50` | `d05a1c2ea09e47d5c608e91eadbb14646701fba5b7285294bf4bb61515fe1aa0` |

Counts are asserted by the generator at generation time (non-blank lines in
`**/*.ch` for Chemical and `**/*.rs` for Rust; `.mod`/`Cargo.toml` excluded).
Large = 1,045,000 non-blank LOC in both languages. Exact per-file hashes,
edit targets and expected output live in `manifests/<scale>-<language>.json`.

## Results by scale

All measured receipts are retained under `receipts/`, raw per-run samples
(wall, user/sys CPU, wait4 peak RSS, load before/after, hashes, edit/restore
metadata) under `raw/`, and full compile logs under `logs/`. Every command
is in each receipt's `artifacts.commands` and raw run `command`.
Target bars in `targets.json` are defined for the **large** scale; ratios
shown for small/medium are scale-normalized diagnostics only, not target
comparisons. Large ran n=1 (exploratory); small/medium ran n=3.
The large Chemical-arms invocation hit its 1800 s deadline before Cargo;
Cargo large was then run in a separate 720 s invocation (logs/config files
`config-large-chemical-arms.json`, `config-large-cargo.json`).

### small

#### `small` / `chemical-llvm`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 3 | 1,413.80 | 1,403.50–1,432.42 | 94.61 | 14000 | 0.10 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 3 | 938.63 | 918.26–947.75 | 88.69 | 20 | 46.93 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 3 | 938.38 | 936.98–958.89 | 88.97 | 60 | 15.64 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 3 | 939.29 | 916.99–1,008.47 | 88.60 | 60 | 15.65 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 3 | 938.51 | 927.46–968.70 | 87.89 | 35 | 26.81 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 3 | 645.93 | 634.55–676.20 | 82.26 | 300 | 2.15 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 3 | 5,451.44 | 5,451.29–5,641.57 | 121.75 | 30000 | 0.18 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 3 | 412.44 | 402.41–422.94 | 99.61 | 600 | 0.69 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 3 | 1,887.04 | 1,886.86–1,957.57 | 101.67 | 2200 | 0.86 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 3 | 89.85 | 87.43–93.60 | 56.09 | — | — | — | ok |
| `cold-release-build` | ok | 3 | 7,611.98 | 7,387.03–7,653.97 | 129.73 | 40000 | 0.19 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 3 | 908.65 | 907.16–977.34 | 88.07 | 35 | 25.96 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 3 | 1,413.02 | 1,411.91–1,443.00 | 95.03 | 11000 | 0.13 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

#### `small` / `chemical-tcc`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 3 | 1,322.34 | 1,280.13–1,336.24 | 34.42 | 14000 | 0.09 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 3 | 805.84 | 796.02–806.58 | 27.60 | 20 | 40.29 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 3 | 805.70 | 797.24–857.94 | 27.20 | 60 | 13.43 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 3 | 825.93 | 806.01–826.69 | 27.46 | 60 | 13.77 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 3 | 816.56 | 806.19–817.73 | 27.79 | 35 | 23.33 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 3 | 563.41 | 555.08–583.99 | 25.09 | 300 | 1.88 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 3 | 2,028.84 | 2,027.91–2,038.94 | 62.52 | 30000 | 0.07 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 3 | 463.55 | 454.11–482.73 | 47.26 | 600 | 0.77 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 3 | 907.58 | 858.14–916.99 | 51.12 | 2200 | 0.41 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 3 | 54.43 | 52.63–54.47 | 18.46 | — | — | — | ok |
| `cold-release-build` | ok | 3 | 1,835.61 | 1,785.98–1,866.87 | 49.53 | 40000 | 0.05 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 3 | 837.15 | 827.86–837.23 | 27.57 | 35 | 23.92 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 3 | 1,292.48 | 1,282.39–1,312.13 | 34.91 | 11000 | 0.12 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

#### `small` / `cargo`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 3 | 2,474.90 | 2,473.70–2,474.98 | 75.73 | 14000 | 0.18 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 3 | 56.95 | 55.35–61.19 | 25.14 | 20 | 2.85 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 3 | 123.31 | 121.07–125.17 | 77.00 | 60 | 2.06 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 3 | 929.17 | 928.99–1,009.99 | 76.32 | 60 | 15.49 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 3 | 123.22 | 122.99–129.50 | 61.05 | 35 | 3.52 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 3 | 119.07 | 116.97–121.18 | 75.77 | 300 | 0.40 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 3 | 2,444.17 | 2,405.61–2,475.98 | 97.85 | 30000 | 0.08 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 3 | 192.33 | 189.05–199.81 | 84.05 | 600 | 0.32 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 3 | 969.98 | 878.90–1,010.58 | 83.58 | 2200 | 0.44 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 3 | 71.59 | 71.23–104.67 | 25.14 | — | — | — | ok |
| `cold-release-build` | ok | 3 | 2,365.27 | 2,304.35–2,394.85 | 83.46 | 40000 | 0.06 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 3 | 71.51 | 67.43–76.17 | 25.57 | 35 | 2.04 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 3 | 2,534.62 | 2,515.13–2,536.16 | 75.66 | 11000 | 0.23 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

### medium

#### `medium` / `chemical-llvm`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 3 | 5,994.11 | 5,972.33–6,007.28 | 211.12 | 14000 | 0.43 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 3 | 5,816.15 | 5,715.67–5,906.75 | 205.58 | 20 | 290.81 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 3 | 5,810.70 | 5,799.28–5,844.52 | 206.40 | 60 | 96.84 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 3 | 5,894.66 | 5,829.75–6,005.95 | 205.82 | 60 | 98.24 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 3 | 5,469.55 | 5,443.15–5,553.26 | 206.24 | 35 | 156.27 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 3 | 2,967.87 | 2,946.73–3,007.28 | 147.51 | 300 | 9.89 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 3 | 29,619.13 | 29,159.96–30,036.23 | 261.94 | 30000 | 0.99 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 3 | 2,389.91 | 2,357.41–2,417.05 | 224.16 | 600 | 3.98 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 3 | 15,675.86 | 15,666.26–15,962.20 | 238.50 | 2200 | 7.13 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 3 | 120.47 | 118.96–122.84 | 56.44 | — | — | — | ok |
| `cold-release-build` | ok | 3 | 40,721.17 | 40,487.30–41,924.43 | 256.66 | 40000 | 1.02 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 3 | 5,261.30 | 5,098.80–5,280.53 | 206.61 | 35 | 150.32 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 3 | 5,854.42 | 5,703.15–5,899.74 | 210.97 | 11000 | 0.53 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

#### `medium` / `chemical-tcc`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 3 | 5,698.13 | 5,633.73–5,793.68 | 84.05 | 14000 | 0.41 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 3 | 5,305.19 | 5,266.34–5,356.66 | 80.44 | 20 | 265.26 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 3 | 5,311.67 | 5,202.13–5,352.03 | 80.03 | 60 | 88.53 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 3 | 5,303.53 | 5,275.39–5,443.02 | 80.40 | 60 | 88.39 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 3 | 5,398.76 | 5,326.58–5,404.27 | 80.16 | 35 | 154.25 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 3 | 2,950.14 | 2,916.29–2,968.73 | 54.63 | 300 | 9.83 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 3 | 11,116.03 | 11,035.15–11,524.52 | 274.07 | 30000 | 0.37 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 3 | 2,900.44 | 2,851.02–3,417.31 | 221.52 | 600 | 4.83 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 3 | 6,499.71 | 6,498.69–6,500.04 | 249.18 | 2200 | 2.95 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 3 | 97.69 | 96.54–99.69 | 51.44 | — | — | — | ok |
| `cold-release-build` | ok | 3 | 9,370.28 | 9,335.41–9,454.11 | 203.34 | 40000 | 0.23 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 3 | 5,103.58 | 4,982.47–5,464.37 | 79.72 | 35 | 145.82 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 3 | 5,623.70 | 5,468.54–5,674.08 | 83.97 | 11000 | 0.51 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

#### `medium` / `cargo`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 3 | 8,359.97 | 8,225.15–8,418.20 | 90.87 | 14000 | 0.60 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 3 | 65.52 | 63.06–71.71 | 25.29 | 20 | 3.28 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 3 | 164.61 | 160.24–166.31 | 83.87 | 60 | 2.74 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 3 | 1,737.60 | 1,727.01–1,828.56 | 82.90 | 60 | 28.96 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 3 | 164.68 | 162.50–168.57 | 67.81 | 35 | 4.71 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 3 | 172.73 | 170.71–189.37 | 82.44 | 300 | 0.58 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 3 | 8,664.08 | 8,571.72–8,869.38 | 102.61 | 30000 | 0.29 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 3 | 232.12 | 231.60–242.15 | 92.37 | 600 | 0.39 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 3 | 1,676.53 | 1,615.99–1,717.61 | 91.58 | 2200 | 0.76 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 3 | 115.20 | 96.42–121.14 | 25.36 | — | — | — | ok |
| `cold-release-build` | ok | 3 | 7,643.49 | 7,563.02–7,938.51 | 96.66 | 40000 | 0.19 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 3 | 83.99 | 75.71–88.21 | 25.98 | 35 | 2.40 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 3 | 8,721.93 | 8,612.91–8,928.39 | 90.68 | 11000 | 0.79 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

### large

#### `large` / `chemical-llvm`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 1 | 26,202.63 | 26,202.63–26,202.63 | 807.73 | 14000 | 1.87 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 1 | 26,241.28 | 26,241.28–26,241.28 | 802.80 | 20 | 1,312.06 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 1 | 25,707.11 | 25,707.11–25,707.11 | 802.77 | 60 | 428.45 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 1 | 25,678.95 | 25,678.95–25,678.95 | 788.73 | 60 | 427.98 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 1 | 25,679.70 | 25,679.70–25,679.70 | 803.47 | 35 | 733.71 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 1 | 13,646.90 | 13,646.90–13,646.90 | 446.00 | 300 | 45.49 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 1 | 137,865.21 | 137,865.21–137,865.21 | 980.63 | 30000 | 4.60 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 1 | 10,495.06 | 10,495.06–10,495.06 | 837.95 | 600 | 17.49 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 1 | 71,449.22 | 71,449.22–71,449.22 | 907.33 | 2200 | 32.48 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 1 | 221.78 | 221.78–221.78 | 55.27 | — | — | — | ok |
| `cold-release-build` | ok | 1 | 190,503.76 | 190,503.76–190,503.76 | 943.93 | 40000 | 4.76 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 1 | 24,677.45 | 24,677.45–24,677.45 | 808.48 | 35 | 705.07 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 1 | 25,462.80 | 25,462.80–25,462.80 | 808.08 | 11000 | 2.31 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

#### `large` / `chemical-tcc`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 1 | 25,118.12 | 25,118.12–25,118.12 | 381.20 | 14000 | 1.79 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 1 | 24,882.78 | 24,882.78–24,882.78 | 379.50 | 20 | 1,244.14 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 1 | 24,690.25 | 24,690.25–24,690.25 | 379.21 | 60 | 411.50 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 1 | 24,774.41 | 24,774.41–24,774.41 | 378.38 | 60 | 412.91 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 1 | 24,632.66 | 24,632.66–24,632.66 | 378.95 | 35 | 703.79 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 1 | 13,088.79 | 13,088.79–13,088.79 | 184.99 | 300 | 43.63 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 1 | 51,528.06 | 51,528.06–51,528.06 | 1,258.42 | 30000 | 1.72 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 1 | 14,043.71 | 14,043.71–14,043.71 | 998.32 | 600 | 23.41 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 1 | 38,305.10 | 38,305.10–38,305.10 | 1,140.02 | 2200 | 17.41 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 1 | 292.21 | 292.21–292.21 | 177.64 | — | — | — | ok |
| `cold-release-build` | ok | 1 | 43,246.46 | 43,246.46–43,246.46 | 914.86 | 40000 | 1.08 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 1 | 24,526.22 | 24,526.22–24,526.22 | 378.87 | 35 | 700.75 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 1 | 24,915.99 | 24,915.99–24,915.99 | 382.14 | 11000 | 2.27 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

#### `large` / `cargo`

| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |
|---|---|---:|---:|---:|---:|---:|---:|---|---|
| `cold-check` | ok | 1 | 36,253.63 | 36,253.63–36,253.63 | 155.32 | 14000 | 2.59 | blood_ms=18460, cargo_ms=39039 | ok |
| `warm-noop-check` | ok | 1 | 94.26 | 94.26–94.26 | 25.27 | 20 | 4.71 | blood_ms=28.1, cargo_ms=179.2 | ok |
| `leaf-body-edit-check` | ok | 1 | 383.22 | 383.22–383.22 | 119.70 | 60 | 6.39 | blood_ms=77.84, cargo_ms=541.2 | ok |
| `mid-body-edit-check` | ok | 1 | 6,431.37 | 6,431.37–6,431.37 | 117.19 | 60 | 107.19 | blood_ms=80.53, cargo_ms=7568 | ok |
| `comment-edit-check` | ok | 1 | 363.01 | 363.01–363.01 | 114.33 | 35 | 10.37 | blood_ms=50.4, cargo_ms=7931 | ok |
| `signature-break-check` | ok | 1 | 766.36 | 766.36–766.36 | 118.09 | 300 | 2.55 | blood_ms=455.8, cargo_ms=573.7 | ok |
| `cold-dev-build` | ok | 1 | 37,041.66 | 37,041.66–37,041.66 | 161.57 | 30000 | 1.23 | blood_ms=37713, cargo_ms=48205, go_ms=34195 | ok |
| `leaf-dev-build` | ok | 1 | 453.71 | 453.71–453.71 | 130.25 | 600 | 0.76 | blood_ms=9480, loss=True, cargo_ms=742.9, go_ms=1458 | ok |
| `mid-body-edit-dev-build` | ok | 1 | 5,988.83 | 5,988.83–5,988.83 | 128.22 | 2200 | 2.72 | blood_ms=11258, cargo_ms=7374, go_ms=2431 | ok |
| `warm-noop-dev-build` | ok | 1 | 133.32 | 133.32–133.32 | 25.78 | — | — | — | ok |
| `cold-release-build` | ok | 1 | 31,605.05 | 31,605.05–31,605.05 | 158.27 | 40000 | 0.79 | blood_ms=62462, cargo_ms=41805 | ok |
| `warm-noop-test` | ok | 1 | 108.95 | 108.95–108.95 | 26.18 | 35 | 3.11 | blood_ms=46.7, cargo_ms=14182, go_ms=427.4 | ok |
| `cold-load` | ok | 1 | 36,838.68 | 36,838.68–36,838.68 | 155.67 | 11000 | 3.35 | blood_ms=14027 | ok |
| `leaf-single-test` | unavailable | 0 | — | —–— | — | — | — | — | — |

## Unavailable, partial, timeout, and error items

- `large/cargo/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `large/chemical-llvm/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `large/chemical-tcc/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `medium/cargo/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `medium/chemical-llvm/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `medium/chemical-tcc/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `small/cargo/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `small/chemical-llvm/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).
- `small/chemical-tcc/leaf-single-test` — **unavailable**: leaf-single-test not feasible in the generated synthetic chain: no test harness/tests are emitted by generator.py; warm-noop-test covers test-mode check (Chemical) / cargo test --no-run (Cargo).

- `blood` (v0.0.17) and `go` (1.27.4): **unavailable on host**; no Blood/Go
  timings or comparisons were produced. `clang-23` is unavailable; no C arm.
- `leaf-single-test`: **unavailable** by generator design (no test harness
  emitted); `warm-noop-test` measures Chemical `--check --test` (test-mode
  check) and Cargo `cargo test --workspace --no-run --offline`.
- Self-build real-world corpus (`self-build-body-edit-check`,
  `self-build-cold-load`): **not run in P0.8** (placeholder for later
  Chemical self-build/std corpus work; synthetic-only is not enough for a
  claim).

## Checks, cache isolation, and parity

- Every workflow used a fresh per-workflow workspace (hardlink copy of the
  pristine generated tree) and isolated `HOME`/`TMPDIR`/`XDG_*` (and
  `CARGO_HOME`/`CARGO_TARGET_DIR` for Cargo). Cold samples additionally
  removed Chemical `app/build` or Cargo `target` and recreated fresh env
  dirs per sample. Warm samples ran one unmeasured setup pass, then measured
  on the retained workflow-local cache.
- Edits were applied by atomic replacement with forwarded mtimes, restored
  from the pristine tree after every sample, and the restored SHA-256 was
  checked against baseline. Body edits swap a commutative `u64` add
  (`x = x + y` → `x = y + x`; Rust `wrapping_add`); comment edits change the
  file header comment only; signature-break adds an unused parameter to
  `pkg_25_entry` without updating `pkg_26` and expects a non-zero diagnostic.
- Build workflows execute the produced binary and compare stdout SHA-256 to
  the manifest expected digest; all successful build samples matched.
  `--check` workflows emit no binary, so their parity is compile success +
  manifest expected digest; runtime checksum for body edits is verified by
  the matching `leaf-dev-build` / `mid-body-edit-dev-build` workflows.
- Signature-break checks succeeded as negative tests (non-zero exit with a
  type/arity diagnostic) and are marked `parity.mode=expected_compile_failure`.
- All receipts label `tier=exploratory`, `not-a-claim`, `claimed=false`,
  `targets_met=false`, and `target_evaluation.met=false` (the raw
  comparison is kept only in `bar_met_diagnostic`). No target bar is claimed met.

## Key findings / honest gap vs research targets

These are exploratory observations from the receipts above; see the tables
for exact numbers and ratios.

1. **Chemical `--check` has no persistent cache in this checkout.**
   `LabBuildCompiler` sets `job_caching = !job->attrs.check_only` and the
   per-module cache check only reuses a module when `has_changed == false`, so
   `--check` re-parses/checks every module. Consequently `warm-noop-check`,
   `leaf-body-edit-check`, `mid-body-edit-check`, `comment-edit-check` and
   `warm-noop-test` are all roughly the full `cold-check` cost — far above the
   20–60 ms research targets. This is the largest compile-scale gap.
2. **Chemical dev-build cache works, and incremental edit builds are much
   faster than checks on this synthetic chain.** Large `warm-noop-dev-build`
   is ~222 ms (LLVM) / ~292 ms (TCC); leaf body-edit dev build is ~10.5 s
   (LLVM) / ~14.0 s (TCC) vs the 600 ms target, and mid body-edit dev build
   is ~71.4 s (LLVM) / ~38.3 s (TCC) vs the 2200 ms target. Cold builds are
   dominated by parse/typecheck/codegen: large cold dev build ~137.9 s (LLVM)
   / ~51.5 s (TCC) vs 30 s target; large cold release ~190.5 s (LLVM) /
   ~43.2 s (TCC) vs 40 s target.
3. **TCC vs LLVM backend tradeoff:** TCC checks are slightly faster and use
   much less RSS (large check ~379 MiB TCC vs ~803 MiB LLVM); TCC cold builds
   are several times faster than the LLVM debug compiler, while LLVM release
   binaries are much smaller and codegen costs more. Both were measured; LLVM
   `Compiler` is the primary arm.
4. **Cargo has a real warm cache** (large warm-noop check ~94 ms, leaf edit
   check ~383 ms, comment edit ~363 ms, mid edit recompiles the dependent half
   of the chain ~6.43 s, warm test ~109 ms). Large Cargo cold dev build ~37.0 s
   (1.23x target) and cold release ~31.6 s (0.79x target), but the host is
   cargo/rustc 1.96.0, not the 1.100.1 reference, and this is exploratory
   same-host baseline only — no claim.
5. **No same-host Blood/Go comparison exists yet.** Missing toolchains are
   recorded `unavailable`; no numbers were copied or extrapolated from the
   research table. The research `recorded` column is reference-only.
6. **Real-world corpus missing:** only the synthetic 50-package chain was
   run. The plan requires a Chemical self-build/std/libs corpus before any
   claim; that remains a placeholder.
7. **No CPU pinning / load gate noise:** compiler and Cargo ran with default
   parallelism on all 12 vCPUs; some samples exceeded the 0.5 load gate
   (`config.load_ok=false` is preserved in receipts). This is exploratory
   evidence, not claim-grade.

## Validation / harness gaps

- These receipts use the suite-local schema `chemical-compile-scale-baseline.v1`
  (schema-like with all plan §3.3 fields: exploratory tier, versions, host
  fingerprint, commands, samples/median/CI95/MAD, RSS, parity/checksum,
  cache isolation, target evaluation, unavailable/partial flags).
- `scripts/bench-prove.sh validate` only recognizes `schema=chemical-bench.v1`
  and is single-workload/ABBA/rival-shaped; it does not model compile-scale
  edit/cache workflows. The validation attempt and result are recorded in
  `validate.txt`; compile-scale needs harness integration for claim-grade
  validation (not done here; harness files were not modified).
- `targets.json` has no `leaf-single-test` bar; its receipt is unavailable
  with no measurements.
- Generated trees are not committed; `/var/tmp` scratch paths in receipts are
  ephemeral and regenerable from `generator.py` + manifest salt/hashes.
