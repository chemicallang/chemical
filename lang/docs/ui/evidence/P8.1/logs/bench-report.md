# Chemical UI benchmark report (P6.4)

**Generated:** 2026-12-09T08:04:31Z  
**Commit:** `ff38973ec0f1eaf8d9f450cf41039a27d2543c98` (dirty)  
**Machine:** AMD Ryzen 5 7430U with Radeon Graphics · Linux 7.0.0-44-generic x86_64 (fingerprint `1fc9ed4bdd651955`)  
**Profiles:** debug_quick-llvm-linux-x86_64, debug_quick-tcc-linux-x86_64, release_fast-llvm-linux-x86_64, release_fast-tcc-linux-x86_64

## Scenarios

| Scenario | Profile | Backend | Build | Frames | p50 µs | p95 µs | p99 µs | Max µs | Nodes | Commands | Glyphs | Binary B | Font B | WASM B | Hash |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| chart-10k | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 20 | 5700 | 6152 | 7103 | 7103 | 24 | 75 | 94 | 3362128 | 410820 | n/a | `a29f1c1572e4` |
| chat-10k | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 20 | 18755 | 19363 | 19534 | 19534 | 93 | 178 | 959 | 3362128 | 410820 | n/a | `5ec621cbc3b3` |
| components-1k | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 10 | 203718 | 204178 | 204178 | 204178 | 2668 | 1662 | 2626 | 3362128 | 410820 | n/a | `93e98ba1d3dd` |
| empty | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 1 | 517 | 517 | 517 | 517 | 1 | 3 | 0 | 3362136 | 410820 | n/a | `6b89a2801707` |
| list-100k | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 20 | 23120 | 23922 | 23999 | 23999 | 403 | 895 | 1137 | 3362128 | 410820 | n/a | `154baea4887f` |
| media-grid | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 20 | 153170 | 153992 | 154107 | 154107 | 242 | 756 | 1529 | 3362128 | 410820 | n/a | `2e62fd46aeb3` |
| static-1k | debug_quick-llvm-linux-x86_64 | llvm | debug_quick | 20 | 102751 | 103474 | 104991 | 104991 | 1002 | 4006 | 0 | 3362136 | 410820 | n/a | `a2982046c8ed` |
| chart-10k | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 20 | 18807 | 19114 | 19210 | 19210 | 24 | 75 | 94 | 10415568 | 410820 | n/a | `a29f1c1572e4` |
| chat-10k | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 20 | 63092 | 64379 | 64763 | 64763 | 93 | 178 | 959 | 10415568 | 410820 | n/a | `5ec621cbc3b3` |
| components-1k | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 10 | 502346 | 507235 | 507235 | 507235 | 2668 | 1662 | 2626 | 10415568 | 410820 | n/a | `93e98ba1d3dd` |
| empty | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 1 | 3537 | 3537 | 3537 | 3537 | 1 | 3 | 0 | 10415488 | 410820 | n/a | `6b89a2801707` |
| list-100k | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 20 | 56550 | 57548 | 57600 | 57600 | 403 | 895 | 1137 | 10415568 | 410820 | n/a | `154baea4887f` |
| media-grid | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 20 | 433317 | 438876 | 444103 | 444103 | 242 | 756 | 1529 | 10415568 | 410820 | n/a | `2e62fd46aeb3` |
| static-1k | debug_quick-tcc-linux-x86_64 | tcc | debug_quick | 20 | 202069 | 203070 | 203545 | 203545 | 1002 | 4006 | 0 | 10416344 | 410820 | n/a | `a2982046c8ed` |
| chart-10k | release_fast-llvm-linux-x86_64 | llvm | release_fast | 20 | 4188 | 4445 | 4877 | 4877 | 24 | 75 | 94 | 2293096 | 410820 | n/a | `a29f1c1572e4` |
| chat-10k | release_fast-llvm-linux-x86_64 | llvm | release_fast | 20 | 15840 | 17885 | 18509 | 18509 | 93 | 178 | 959 | 2293096 | 410820 | n/a | `5ec621cbc3b3` |
| components-1k | release_fast-llvm-linux-x86_64 | llvm | release_fast | 10 | 122183 | 128944 | 128944 | 128944 | 2668 | 1662 | 2626 | 2293096 | 410820 | n/a | `93e98ba1d3dd` |
| empty | release_fast-llvm-linux-x86_64 | llvm | release_fast | 1 | 272 | 272 | 272 | 272 | 1 | 3 | 0 | 2293096 | 410820 | n/a | `6b89a2801707` |
| list-100k | release_fast-llvm-linux-x86_64 | llvm | release_fast | 20 | 13023 | 14326 | 14334 | 14334 | 403 | 895 | 1137 | 2293096 | 410820 | n/a | `154baea4887f` |
| media-grid | release_fast-llvm-linux-x86_64 | llvm | release_fast | 20 | 60942 | 66394 | 67203 | 67203 | 242 | 756 | 1529 | 2293096 | 410820 | n/a | `2e62fd46aeb3` |
| static-1k | release_fast-llvm-linux-x86_64 | llvm | release_fast | 20 | 31530 | 33414 | 33651 | 33651 | 1002 | 4006 | 0 | 2293096 | 410820 | n/a | `a2982046c8ed` |
| chart-10k | release_fast-tcc-linux-x86_64 | tcc | release_fast | 20 | 37218 | 38613 | 39169 | 39169 | 24 | 75 | 94 | 3756252 | 410820 | n/a | `a29f1c1572e4` |
| chat-10k | release_fast-tcc-linux-x86_64 | tcc | release_fast | 20 | 117591 | 124043 | 124853 | 124853 | 93 | 178 | 959 | 3756252 | 410820 | n/a | `5ec621cbc3b3` |
| components-1k | release_fast-tcc-linux-x86_64 | tcc | release_fast | 10 | 912940 | 947054 | 947054 | 947054 | 2668 | 1662 | 2626 | 3756252 | 410820 | n/a | `93e98ba1d3dd` |
| empty | release_fast-tcc-linux-x86_64 | tcc | release_fast | 1 | 3111 | 3111 | 3111 | 3111 | 1 | 3 | 0 | 3756252 | 410820 | n/a | `6b89a2801707` |
| list-100k | release_fast-tcc-linux-x86_64 | tcc | release_fast | 20 | 102329 | 111955 | 112010 | 112010 | 403 | 895 | 1137 | 3756252 | 410820 | n/a | `154baea4887f` |
| media-grid | release_fast-tcc-linux-x86_64 | tcc | release_fast | 20 | 700201 | 729477 | 737776 | 737776 | 242 | 756 | 1529 | 3756252 | 410820 | n/a | `2e62fd46aeb3` |
| static-1k | release_fast-tcc-linux-x86_64 | tcc | release_fast | 20 | 396773 | 405591 | 409926 | 409926 | 1002 | 4006 | 0 | 3756252 | 410820 | n/a | `a2982046c8ed` |

p99.9 is reported only for ≥2000 samples; otherwise the JSON has `p999: null` and the table omits it.

## Counter deltas

| Profile | Scenario | Counter | Baseline | Candidate | Δ% | Allowed | Status |
|---|---|---|---:|---:|---:|---:|---|
| debug_quick-llvm-linux-x86_64 | chart-10k | commands | 75 | 75 | +0.000% | 77.0 | ok |
| debug_quick-llvm-linux-x86_64 | chart-10k | glyphs | 94 | 94 | +0.000% | 98.0 | ok |
| debug_quick-llvm-linux-x86_64 | chart-10k | layout_nodes | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-llvm-linux-x86_64 | chart-10k | nodes | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-llvm-linux-x86_64 | chart-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-llvm-linux-x86_64 | chart-10k | relaid_out | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-llvm-linux-x86_64 | chart-10k | visited | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | commands | 178 | 178 | +0.000% | 181.56 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | glyphs | 959 | 959 | +0.000% | 978.18 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | layout_nodes | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | nodes | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | relaid_out | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-llvm-linux-x86_64 | chat-10k | visited | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | commands | 1662 | 1662 | +0.000% | 1695.24 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | glyphs | 2626 | 2626 | +0.000% | 2678.52 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | layout_nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | relaid_out | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-llvm-linux-x86_64 | components-1k | visited | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-llvm-linux-x86_64 | empty | commands | 3 | 3 | +0.000% | 5.0 | ok |
| debug_quick-llvm-linux-x86_64 | empty | glyphs | 0 | 0 | n/a | 4.0 | ok |
| debug_quick-llvm-linux-x86_64 | empty | layout_nodes | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-llvm-linux-x86_64 | empty | nodes | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-llvm-linux-x86_64 | empty | paint_bytes | 2457600 | 2457600 | +0.000% | 2506752.0 | ok |
| debug_quick-llvm-linux-x86_64 | empty | relaid_out | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-llvm-linux-x86_64 | empty | visited | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | commands | 895 | 895 | +0.000% | 912.9 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | glyphs | 1137 | 1137 | +0.000% | 1159.74 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | layout_nodes | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | nodes | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | relaid_out | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-llvm-linux-x86_64 | list-100k | visited | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | commands | 756 | 756 | +0.000% | 771.12 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | glyphs | 1529 | 1529 | +0.000% | 1559.58 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | layout_nodes | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | nodes | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | relaid_out | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-llvm-linux-x86_64 | media-grid | visited | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | commands | 4006 | 4006 | +0.000% | 4086.12 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | glyphs | 0 | 0 | n/a | 4.0 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | layout_nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | relaid_out | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-llvm-linux-x86_64 | static-1k | visited | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | commands | 75 | 75 | +0.000% | 77.0 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | glyphs | 94 | 94 | +0.000% | 98.0 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | layout_nodes | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | nodes | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | relaid_out | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-tcc-linux-x86_64 | chart-10k | visited | 24 | 24 | +0.000% | 25.0 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | commands | 178 | 178 | +0.000% | 181.56 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | glyphs | 959 | 959 | +0.000% | 978.18 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | layout_nodes | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | nodes | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | relaid_out | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-tcc-linux-x86_64 | chat-10k | visited | 93 | 93 | +0.000% | 94.86 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | commands | 1662 | 1662 | +0.000% | 1695.24 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | glyphs | 2626 | 2626 | +0.000% | 2678.52 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | layout_nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | relaid_out | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-tcc-linux-x86_64 | components-1k | visited | 2668 | 2668 | +0.000% | 2721.36 | ok |
| debug_quick-tcc-linux-x86_64 | empty | commands | 3 | 3 | +0.000% | 5.0 | ok |
| debug_quick-tcc-linux-x86_64 | empty | glyphs | 0 | 0 | n/a | 4.0 | ok |
| debug_quick-tcc-linux-x86_64 | empty | layout_nodes | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-tcc-linux-x86_64 | empty | nodes | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-tcc-linux-x86_64 | empty | paint_bytes | 2457600 | 2457600 | +0.000% | 2506752.0 | ok |
| debug_quick-tcc-linux-x86_64 | empty | relaid_out | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-tcc-linux-x86_64 | empty | visited | 1 | 1 | +0.000% | 2.0 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | commands | 895 | 895 | +0.000% | 912.9 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | glyphs | 1137 | 1137 | +0.000% | 1159.74 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | layout_nodes | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | nodes | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | relaid_out | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-tcc-linux-x86_64 | list-100k | visited | 403 | 403 | +0.000% | 411.06 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | commands | 756 | 756 | +0.000% | 771.12 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | glyphs | 1529 | 1529 | +0.000% | 1559.58 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | layout_nodes | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | nodes | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | relaid_out | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-tcc-linux-x86_64 | media-grid | visited | 242 | 242 | +0.000% | 246.84 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | commands | 4006 | 4006 | +0.000% | 4086.12 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | glyphs | 0 | 0 | n/a | 4.0 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | layout_nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | relaid_out | 1002 | 1002 | +0.000% | 1022.04 | ok |
| debug_quick-tcc-linux-x86_64 | static-1k | visited | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | commands | 75 | 75 | +0.000% | 77.0 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | glyphs | 94 | 94 | +0.000% | 98.0 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | layout_nodes | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | nodes | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | relaid_out | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-llvm-linux-x86_64 | chart-10k | visited | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | commands | 178 | 178 | +0.000% | 181.56 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | glyphs | 959 | 959 | +0.000% | 978.18 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | layout_nodes | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | nodes | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | relaid_out | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-llvm-linux-x86_64 | chat-10k | visited | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | commands | 1662 | 1662 | +0.000% | 1695.24 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | glyphs | 2626 | 2626 | +0.000% | 2678.52 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | layout_nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | relaid_out | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-llvm-linux-x86_64 | components-1k | visited | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-llvm-linux-x86_64 | empty | commands | 3 | 3 | +0.000% | 5.0 | ok |
| release_fast-llvm-linux-x86_64 | empty | glyphs | 0 | 0 | n/a | 4.0 | ok |
| release_fast-llvm-linux-x86_64 | empty | layout_nodes | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-llvm-linux-x86_64 | empty | nodes | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-llvm-linux-x86_64 | empty | paint_bytes | 2457600 | 2457600 | +0.000% | 2506752.0 | ok |
| release_fast-llvm-linux-x86_64 | empty | relaid_out | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-llvm-linux-x86_64 | empty | visited | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | commands | 895 | 895 | +0.000% | 912.9 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | glyphs | 1137 | 1137 | +0.000% | 1159.74 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | layout_nodes | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | nodes | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | relaid_out | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-llvm-linux-x86_64 | list-100k | visited | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | commands | 756 | 756 | +0.000% | 771.12 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | glyphs | 1529 | 1529 | +0.000% | 1559.58 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | layout_nodes | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | nodes | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | relaid_out | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-llvm-linux-x86_64 | media-grid | visited | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | commands | 4006 | 4006 | +0.000% | 4086.12 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | glyphs | 0 | 0 | n/a | 4.0 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | layout_nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | relaid_out | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-llvm-linux-x86_64 | static-1k | visited | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | commands | 75 | 75 | +0.000% | 77.0 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | glyphs | 94 | 94 | +0.000% | 98.0 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | layout_nodes | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | nodes | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | relaid_out | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-tcc-linux-x86_64 | chart-10k | visited | 24 | 24 | +0.000% | 25.0 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | commands | 178 | 178 | +0.000% | 181.56 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | glyphs | 959 | 959 | +0.000% | 978.18 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | layout_nodes | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | nodes | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | relaid_out | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-tcc-linux-x86_64 | chat-10k | visited | 93 | 93 | +0.000% | 94.86 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | commands | 1662 | 1662 | +0.000% | 1695.24 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | glyphs | 2626 | 2626 | +0.000% | 2678.52 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | layout_nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | nodes | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | relaid_out | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-tcc-linux-x86_64 | components-1k | visited | 2668 | 2668 | +0.000% | 2721.36 | ok |
| release_fast-tcc-linux-x86_64 | empty | commands | 3 | 3 | +0.000% | 5.0 | ok |
| release_fast-tcc-linux-x86_64 | empty | glyphs | 0 | 0 | n/a | 4.0 | ok |
| release_fast-tcc-linux-x86_64 | empty | layout_nodes | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-tcc-linux-x86_64 | empty | nodes | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-tcc-linux-x86_64 | empty | paint_bytes | 2457600 | 2457600 | +0.000% | 2506752.0 | ok |
| release_fast-tcc-linux-x86_64 | empty | relaid_out | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-tcc-linux-x86_64 | empty | visited | 1 | 1 | +0.000% | 2.0 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | commands | 895 | 895 | +0.000% | 912.9 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | glyphs | 1137 | 1137 | +0.000% | 1159.74 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | layout_nodes | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | nodes | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | relaid_out | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-tcc-linux-x86_64 | list-100k | visited | 403 | 403 | +0.000% | 411.06 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | commands | 756 | 756 | +0.000% | 771.12 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | glyphs | 1529 | 1529 | +0.000% | 1559.58 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | layout_nodes | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | nodes | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | relaid_out | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-tcc-linux-x86_64 | media-grid | visited | 242 | 242 | +0.000% | 246.84 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | commands | 4006 | 4006 | +0.000% | 4086.12 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | glyphs | 0 | 0 | n/a | 4.0 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | layout_nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | nodes | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | paint_bytes | 8294400 | 8294400 | +0.000% | 8460288.0 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | relaid_out | 1002 | 1002 | +0.000% | 1022.04 | ok |
| release_fast-tcc-linux-x86_64 | static-1k | visited | 1002 | 1002 | +0.000% | 1022.04 | ok |

## Limits and honesty

- CPU headless rasterizer only; no GPU claim.
- No WASM backend or WASM bundle was measured.
- font_bytes is the pinned test font asset used for deterministic text, not an embedded app font.
- Wall-clock timings are machine-specific and are not the CI counter gate.

TCC/LLVM frame times above are full `run_headless` frames: view → reconcile → layout → display → paint → raster. 
They include the CPU rasterizer and the scene's canvas paint. They are wall-clock samples, not synthetic counters.
