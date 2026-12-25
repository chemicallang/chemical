# A1.5 Origin-Inference Compile-Latency Micro (Exploratory)

> Exploratory receipt; not a claim-grade benchmark unless the load/pin and
> repetition gates are met. See `receipt.json` for all raw samples and hashes.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler`
- Sources: explicit `733736` B vs inferred `733733` B (5000 functions each)
- CPU: `AMD Ryzen 5 7430U with Radeon Graphics`; pin CPU `0` (`pinned=true`)
- Load 1m start/max: `1.51` / `3.51` (`load_ok=false`)
- Parity: `True` (`checksum 13000`, sha `993ca8b5f3cd7508…`)
- Binary bytes (first compile): explicit `5707688`, inferred `5527544`
- Stripped bytes: explicit `5073392`, inferred `4983248`
- Check peak RSS (KB): explicit `90640`, inferred `84280`

| Mode | Explicit median ms (MAD) | Inferred median ms (MAD) | Ratio I/E | Delta | Target ≤0.85 |
|---|---:|---:|---:|---:|---|
| `--check` | 940.289 (11.476) | 1153.641 (6.618) | 1.2269 | +22.69% | FAIL |
| full compile | 1119.848 (5.659) | 1371.069 (12.467) | 1.2243 | +22.43% | FAIL |

Raw check samples (ms):

- explicit: 939.811, 919.842, 962.315, 940.768, 942.793, 918.457
- inferred: 1141.701, 1194.392, 1200.746, 1152.345, 1152.912, 1154.370

Raw full-compile samples (ms):

- explicit: 1103.105, 1103.559, 1121.875, 1117.822, 1122.814, 1128.201
- inferred: 1360.510, 1342.013, 1385.444, 1368.960, 1373.177, 1397.159

