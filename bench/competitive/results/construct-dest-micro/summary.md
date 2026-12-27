# A1.11 construct-in-destination micro — exploratory receipt

- **claim:** `false` (exploratory; load_ok=False, max_load=10.20)
- **date:** 2026-12-27T13:47:21.594843+00:00
- **host:** AMD Ryzen 5 7430U with Radeon Graphics (pinned cpu=0)
- **source:** `bench/competitive/suites/micro/construct-dest/chemical/src/main.ch` unsafe_tokens=0
- **compiler:** `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler` (4349824 B, sha256 `81a097850810339d…`)

## Parity / exact counters

| Arm | checksum | drops | drop_sum |
|---|---:|---:|---:|
| opt | 50402590000 | 720000 | 30201440000 |
| baseline | 50402590000 | 720000 | 30201440000 |

Expected drops=720000, drop_sum=30201440000; oracle_ok=True, parity=True.

## Structural copy evidence (MIR dump)

| Metric | Baseline | Opt | Eliminated |
|---|---:|---:|---:|
| module move_init | 28 | 0 | 28 |
| module aggregate param spills | 3 | 0 | 3 |
| module sret/whole stores | 4 | 1 | 3 |
| all MIR move_init | - | - | 28 |
| all MIR aggregate param spills | - | - | 3 |
| vector push-family move_init | 29 | 29 | 0 |
| vector push-family aggregate param spills | 53 | 29 | 24 |

## Emitted-C copy audit (whole translation unit)

- opt: bytes=2007864, memcpy=114, memset=106, whole-place assigns=351
- baseline: bytes=2046123, memcpy=114, memset=64, whole-place assigns=524

## Timings (median; exploratory)

| Metric | Opt | Baseline | Opt/Baseline |
|---|---:|---:|---:|
| wall ms | 22.5 | 24.4 | 0.922x |
| struct phase ns | 6701273.5 | 10343488.5 | 0.648x |
| vector phase ns | 9442432.5 | 9848788.5 | 0.959x |
| box phase ns | 735550.0 | 951745.0 | 0.773x |
| RSS KB | 7676.0 | 7674.0 | - |
| compile ms | 394.7 | 388.1 | - |

Binary sizes: opt 494860 B / baseline 511036 B (stripped 496504 / 512680 B).

