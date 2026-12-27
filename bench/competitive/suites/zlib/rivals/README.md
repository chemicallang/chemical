# zlib suite rival probes

Pinned rivals for `targets.json` suite `zlib` are **unavailable on this host**
and are never recorded as zero:

- **Blood v0.0.17** (`safe-tuned`): not installed (`blood --version` probe fails).
- **libdeflate x86-64-v3** (`native-library`): pinned release/headers/pkg-config
  unavailable. Host has an unpinned `libdeflate.so.0` runtime only; it is not
  used for rival measurements.

Run `python3 probe.py --json` for the machine-readable probe. Minimum install
commands are recorded in the probe output and in
`results/a1.20-compression/zlib/rival_probes.json`. No rival timing, RSS or
binary-size value is fabricated. A C/reference rival driver is intentionally
not claimed or substituted; Python `gzip` is used only as a format oracle.
