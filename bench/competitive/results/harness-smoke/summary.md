# Chemical competitive benchmark report

Generated: 2026-12-25T07:52:10Z  

> **Evidence policy:** rows are rendered only from validated receipts. Exploratory/self-test rows are diagnostic only and are **not** market claims. Losses and unavailable rivals are included; unavailable is never zero. Bend is excluded from runtime/RSS/binary-size comparisons (zero-runtime rule).

| Suite | Workload | Tier | Status | Chemical median | Rival median | Ratio (verdict) | Peak RSS C/R | Stripped bytes C/R | Gates | Targets | Losses / unavailable reason | Receipt |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| harness-smoke | aa-smoke | exploratory | ok | 32.104909 ms (CI [31.807047, 32.374778]) | 31.823253 ms (CI [31.777824, 32.373406]) | 1.008851 (inconclusive) | RSS 1.668 / 1.668 MiB | bin 14464 / 14464 B | parity=ok; AA=ok; unsafe=0; runtime=ok | target met | exploratory tier: never a market claim,self-test artifact: not a market claim | /home/wakaztahir/work/Chemical/chemical/bench/competitive/results/harness-smoke/harness-smoke-aa-smoke.json |

**What this does and does not claim.** Rows validate to the recorded host/commit/source/flags/scope only. Exploratory/self-test/unavailable/error rows award no claim; losses are published, not hidden. No universal language-wide speed claim is made. Re-pin and re-measure same-host for any release claim.
