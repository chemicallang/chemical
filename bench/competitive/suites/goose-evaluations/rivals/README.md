# Rivals — Goose-evaluations suite (probe-only, unavailable)

`probe.py` checks for the pinned **Goose v2026.6** binary and the recorded
expert rivals for the four evaluations (`n2`, `rapidyaml`, `jaq`, `yyjson`).
Missing tools are recorded as `unavailable` with probe output and minimum
install commands and **no** timing, RSS or size values. The Python oracle is
recorded only as `reference-oracles-not-rivals`; it is a correctness reference,
not a marker of speed or memory.

Run:

```bash
python3 bench/competitive/suites/goose-evaluations/rivals/probe.py --json
```
