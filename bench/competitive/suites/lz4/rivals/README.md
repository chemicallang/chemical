# lz4 suite rival probes

Pinned rivals for `targets.json` suite `lz4` are **unavailable on this host**
and are never recorded as zero:

- **Blood v0.0.17** (`safe-tuned`): not installed (`blood --version` probe fails).
- **liblz4 1.10.0** (`native-library`): dev headers (`lz4.h`/`lz4frame.h`),
  `liblz4.so` link artifact and pkg-config package are absent. Host runtime
  `liblz4.so.1` reports 1.10.0 but is used only as a format decode oracle in
  `runner.py`, never as rival timing.

Run `python3 probe.py --json` for the machine-readable probe. Minimum install
commands are recorded in the probe output and in
`results/a1.20-compression/lz4/rival_probes.json`. No rival timing, RSS or
binary-size value is fabricated. A C/reference rival driver is intentionally
not claimed or substituted.
