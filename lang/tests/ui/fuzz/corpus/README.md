# P6.3 fuzz corpora

Fixed, human-readable seed inputs used by `scripts/ui-fuzz.sh` and
`lang/tests/ui/src/fuzz.ch`. They are **not** coverage-guided libFuzzer/AFL
corpora; the campaign mutates them with fixed seeds and records the exact
iterations in `lang/docs/ui/evidence/P6.3/logs/summary.json`.

| File | Consumer | Meaning |
|---|---|---|
| `keys.txt` | `fuzz_keys_arena` | key labels (durability/collision cases) |
| `text_ime.txt` | `fuzz_text_ime` | UTF-8/short edit snippets, including combining and emoji clusters |
| `protocol.txt` | `ui_debug_probe.py` | one raw NDJSON request per line; `{TOKEN}`/`{ID}`/`{ROOT}` are substituted |
| `state.jsonl` | `ui_debug_probe.py` | one JSON value per line, sent as `state.restore` params |
| `paths.txt` | `ui_debug_probe.py` | one capture path per line; `{ROOT}` is replaced with the live capture root |

Comments (`#`) and blank lines are ignored. Corpus files are bounded and may be
extended; every addition must keep the fixed-seed/iteration summary honest.
