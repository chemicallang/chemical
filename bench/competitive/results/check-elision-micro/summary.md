# A1.4 Check-Elision Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark. See `receipt.json` for raw samples and gates.

- Compiler: `/home/wakaztahir/work/Chemical/chemical/cmake-build-release/TCCCompiler`
- Load 1m start/max: `2.04` / `2.04` (load_ok=false)
- CPU pin: `0` pinned=true
- Parity: `True` (both exit 0, stdout sha `e3b0c44298fc1c14…`, 0 B)
- Elided check report: `check-report summary total=8 eliminated=8 kept=0`
- MIR `cond_br` count in `accumulate`: baseline `10` -> elided `2`
- Emitted C (`--emit-c` `Translated.c`, `accumulate` body): baseline `__chc_bounds_fail` calls `8`, `if` branches `10`; elided calls `0`, `if` branches `2` (loop conditions only)

| Arm | Runs | Median ms | Raw ms |
|---|---:|---:|---|
| baseline (no @checkfree) | 6 | 1355.099 | 1351.255, 1344.386, 1355.430, 1354.769, 1356.855, 1361.476 |
| elided (@checkfree) | 6 | 1343.581 | 1344.402, 1341.361, 1343.974, 1343.189, 1342.980, 1352.350 |

Elided/baseline ratio: **0.9915** (-0.85%).

Proof lines:
```
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=59 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:9:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=74 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:10:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=89 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:11:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=104 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:12:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=119 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:13:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=134 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:14:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=149 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:15:13
check-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds abstract_fact=index=[0,7],len=[8,8] inst=164 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:16:13
bce-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds evidence=index=[0,7],len=[8,8] inst=59 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:9:13
bce-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds evidence=index=[0,7],len=[8,8] inst=74 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:10:13
bce-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds evidence=index=[0,7],len=[8,8] inst=89 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:11:13
bce-report function=checkelision_accumulate kind=bounds status=eliminated reason=proven-bounds evidence=index=[0,7],len=[8,8] inst=104 loc=/home/wakaztahir/work/Chemical/chemical/bench/competitive/suites/micro/check-elision/chemical/src/main.ch:12:13
```

