# Rivals — Goose suite (probe-only, unavailable)

`probe.py` checks for the pinned **Goose v2026.6** binary (`which goose`,
`GOOSE_BIN`, local exploratory candidate paths including
`/tmp/opencode/goose/goose-v2026.6-linux-x64/goose`, and the pinned cache path)
and records `available` only when the binary SHA-256 matches
`cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade`
(archive SHA-256 `76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b`,
from `bench/competitive/pins.toml`).

When missing, the rival is recorded as `unavailable` with probe output and
minimum install commands and **no** timing, RSS or binary-size values. The
Python oracle and host `rustc`/`g++` paths are recorded only as
`reference-oracles-not-rivals`; no Rust/C++ rival timing driver is built here
and no rival number is fabricated.

Run:

```bash
python3 bench/competitive/suites/goose/rivals/probe.py --json
```
