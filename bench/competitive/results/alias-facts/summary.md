# A1.10 Alias-Facts Micro Receipt (Exploratory)

> Exploratory receipt (`claim=false`); not claim-grade. See `receipt.json` for raw samples.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-debug/Compiler`
- Load 1m start/max: `9.25` / `9.25` (`load_ok=false`)
- CPU pin: `0` (`pinned=true`)
- Parity checksum: `624000000` (enabled rc=0, disabled rc=0, ok=True)
- LLVM verifier (debug_quick both arms): `True`
- IR attribute checks: `{'sum64_readonly_nonnull_deref': True, 'add64_noalias_nonnull_deref': True, 'dot64_two_readonly': True, 'disabled_none': True}`
- C emitter restrict checks: `{'add64_restrict': True, 'sum64_no_restrict': True, 'disabled_no_restrict': True, 'tcc_parity': True}`
- Language positive/negative IR cases: ok=`True`
- ASAN/UBSAN parity: `{'enabled': {'compile_rc': 0, 'run_rc': 0, 'checksum': 624000000, 'sanitizer_stderr': ''}, 'disabled': {'compile_rc': 0, 'run_rc': 0, 'checksum': 624000000, 'sanitizer_stderr': ''}, 'ok': True}`

## Pre-optimization LLVM attribute proof (debug_quick)
```
# enabled
define void @alias_facts_micro_add64(ptr noalias noundef nonnull align 8 dereferenceable(512) %0, i64 noundef %1, i32 noundef %2) #0 {
define i64 @alias_facts_micro_dot64(ptr noundef nonnull readonly align 8 dereferenceable(512) %0, ptr noundef nonnull readonly align 8 dereferenceable(512) %1, i32 noundef %2) #0 {
define i64 @alias_facts_micro_sum64(ptr noundef nonnull readonly align 8 dereferenceable(512) %0, i32 noundef %1) #0 {
# disabled
define void @alias_facts_micro_add64(ptr %0, i64 %1, i32 %2) #0 {
define i64 @alias_facts_micro_dot64(ptr %0, ptr %1, i32 %2) #0 {
define i64 @alias_facts_micro_sum64(ptr %0, i32 %1) #0 {
```

## Timing (ABBA, exploratory)

| Arm | Runs | Median ms | Delta vs disabled |
|---|---:|---:|---:|
| facts enabled | 8 | 127.608 | -0.38% |
| disabled (`CHEM_DISABLE_ALIAS_FACTS=1`) | 8 | 128.095 | - |

- Compile time median: enabled `5334.18` ms vs disabled `5238.51` ms
- Binary bytes: enabled `236048` (stripped 154136) vs disabled `236048` (stripped 154136)
- Max RSS kB: enabled `1400` vs disabled `1412`

## Language IR cases

- positive attrs: `{'read_int': True, 'bump_int': True, 'ret42_range': True, 'sum_arr': True, 'add_arr': True}`
- disabled no attrs: `True`
- negative (UnsafeCell/RefCell/Cell/@repr C/@packed/Option/raw/extern): `True`

## CLBG existing suites (env on/off, exploratory)

- `nbody`: parity_ok=`True` `{'enabled': {'compile_rc': 0, 'compile_ms': 6740.621919001569, 'run_rc': 0, 'run_samples_ms': [1557.2272760000487, 1559.8313410009723, 1573.121559998981], 'run_ms': 1559.8313410009723, 'sha256': '9e6262e9c055ce334b0a857555496545c90e536b87df2c7b30bc3732e06650fa', 'error': ''}, 'disabled': {'compile_rc': 0, 'compile_ms': 6723.9597650004725, 'run_rc': 0, 'run_samples_ms': [1564.6011019998696, 1558.6795109993545, 1559.2446259979624], 'run_ms': 1559.2446259979624, 'sha256': '9e6262e9c055ce334b0a857555496545c90e536b87df2c7b30bc3732e06650fa', 'error': ''}}`
- `spectral-norm`: parity_ok=`True` `{'enabled': {'compile_rc': 0, 'compile_ms': 7017.934804000106, 'run_rc': 0, 'run_samples_ms': [1343.449760999647, 1332.2427849998348, 1348.9222220014199], 'run_ms': 1343.449760999647, 'sha256': 'f9d5b5e3eb7657cf1bbba4cc856651864df9cd9fd9a6be9b9bc5fcbb67150deb', 'error': ''}, 'disabled': {'compile_rc': 0, 'compile_ms': 7041.2372589998995, 'run_rc': 0, 'run_samples_ms': [1348.1128950006678, 1347.800997999002, 1340.1194119978754], 'run_ms': 1347.800997999002, 'sha256': 'f9d5b5e3eb7657cf1bbba4cc856651864df9cd9fd9a6be9b9bc5fcbb67150deb', 'error': ''}}`
- `fannkuch-redux`: parity_ok=`True` `{'enabled': {'compile_rc': 0, 'compile_ms': 6778.3764519990655, 'run_rc': 0, 'run_samples_ms': [255.34955699913553, 255.20409800083144, 255.94473799719708], 'run_ms': 255.34955699913553, 'sha256': '26f4debed9b9f8db7609e17f35756a3f72c1d85d40977a4377a1ef34ffc4d4c8', 'error': ''}, 'disabled': {'compile_rc': 0, 'compile_ms': 6688.247248999687, 'run_rc': 0, 'run_samples_ms': [254.93516999995336, 254.82663000002503, 251.49223299740697], 'run_ms': 254.82663000002503, 'sha256': '26f4debed9b9f8db7609e17f35756a3f72c1d85d40977a4377a1ef34ffc4d4c8', 'error': ''}}`
- `mandelbrot`: parity_ok=`True` `{'enabled': {'compile_rc': 0, 'compile_ms': 6852.030155001557, 'run_rc': 0, 'run_samples_ms': [112.94316400017124, 113.52095300026122, 110.80231500091031], 'run_ms': 112.94316400017124, 'sha256': '9011a2debe0723e886a9d3b67ac56f3fc26f23325b815648477c852b86ae8656', 'error': ''}, 'disabled': {'compile_rc': 0, 'compile_ms': 6660.995270001877, 'run_rc': 0, 'run_samples_ms': [111.45039300026838, 110.74222299794201, 116.44965899904491], 'run_ms': 111.45039300026838, 'sha256': '9011a2debe0723e886a9d3b67ac56f3fc26f23325b815648477c852b86ae8656', 'error': ''}}`
- `binary-trees`: parity_ok=`True` `{'enabled': {'compile_rc': 0, 'compile_ms': 6796.2586030007515, 'run_rc': 0, 'run_samples_ms': [15.12470099987695, 13.805021000734996, 13.991726002132054], 'run_ms': 13.991726002132054, 'sha256': '9b06eb15889e01a565b4e672cbfb7eaeb22896be70aa7acdb21195b9f755dd95', 'error': ''}, 'disabled': {'compile_rc': 0, 'compile_ms': 6738.35148100261, 'run_rc': 0, 'run_samples_ms': [15.358963999460684, 15.355056999396766, 14.268388000346022], 'run_ms': 15.355056999396766, 'sha256': '9b06eb15889e01a565b4e672cbfb7eaeb22896be70aa7acdb21195b9f755dd95', 'error': ''}}`
