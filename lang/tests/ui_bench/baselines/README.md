# UI bench baselines

P6.4 commits one deterministic counter baseline per profile:

- `debug_quick-tcc-linux-x86_64.json`
- `debug_quick-llvm-linux-x86_64.json`
- `release_fast-tcc-linux-x86_64.json`
- `release_fast-llvm-linux-x86_64.json`

`reference-linux-x86_64.json` is the legacy P0.3b artifact path and is kept as
an alias of the debug/TCC baseline.

Baselines contain the scene hash, the first-post-warmup `FrameStats` counters,
and the documented tolerance (`2%` plus per-counter absolute floors). They do
**not** contain frame-time numbers, so wall-clock noise never rewrites a
baseline.

`--compare` fails on a counter beyond `max(baseline * 1.02, baseline + floor)`,
a changed `scene_hash`, or a missing counter; it refuses without a baseline.
`--update-baseline` is a parent-approved data change and requires
`CHEMICAL_UI_UPDATE_BASELINE=1`.

The runtime `frames` field is recorded but not gated, so a longer nightly
wall-clock sample pass can use the same counters.
