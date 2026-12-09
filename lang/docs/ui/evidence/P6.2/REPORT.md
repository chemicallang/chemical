# P6.2 — Golden corpus expansion and review workflow

**Packet:** P6.2 · **State:** review · **Date:** 2026-12-09
**Branch:** `main` · **Commit:** `d86931fc6` · tag `ui-P6.2` · **Scope:** headless CPU golden corpus. No GPU/WASM/OS-host goldens.

## What is real

- `scripts/ui-goldens.sh` + `scripts/ui_goldens.py` provide the reproducible
  corpus workflow: `--check` (corpus + hash/pixel + every golden filter + report
  + gallery), `--update` (approval-gated), `--optimize` (lossless re-encode),
  `--report`, `--thumbnails`, `--json`.
- `lang/tests/ui_goldens/corpus.json` indexes **271 real scenes** with SHA-256
  file hash, decoded RGBA pixel hash, dimensions, scene kind, owner, component
  names, theme/density/DPI/text-scale, backend, and test filter.
- `lang/tests/ui_goldens/coverage.json` + `corpus_report.md` are measured from
  committed PNGs. Current coverage: **73 components**, 58 dark scenes, 30
  high-contrast scenes, 63 2x/DPI-or-scale scenes, 14 text200 scenes; **0/73**
  components are state-complete under the conservative definition.
- `lang/docs/ui/goldens/index.html` is a real reference gallery with **271**
  bounded JPEG thumbnails generated from the PNGs (no hand-drawn images).
- New high-contrast goldens were added for Settings profile, Dashboard overview,
  Chat conversation, plus kit gallery HC 1x/2x/compact. Existing generated PNGs
  were losslessly re-encoded; decoded pixels and hashes were re-verified by the
  corpus check (file compression changed, pixels did not).
- Independent `PageSpec`/`ComponentSpec` assertions were added to the harness
  and key gallery/app checks, so goldens are not the only gate.
- Opt-in `CHEMICAL_UI_UPDATE_GOLDENS=1` drives the tests to rewrite goldens;
  `CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1` is required for the script. `--check`
  never writes a golden and leaves `.actual.png` for review on drift.

## Real verification

```text
./scripts/ui-goldens.sh --check --tcc
ui-goldens: report OK (271 scenes, 0/73 state-complete components)
ui-goldens: gallery OK (271 thumbnails -> lang/docs/ui/goldens/index.html)
ui-goldens: PASS (corpus, tcc golden filters, report, gallery)
```

The check ran every golden-bearing filter: golden design kit patterns pickers
forms table effects icons images shaping edit animation complex_text
text_pipeline glyph headless input display settings_tour dashboard_tour
chat_tour media_tour. Logs: `ui-goldens-check-tcc.log`,
`lang/tests/ui_goldens/logs/`.

## Honest limits (why **review**)

- **0/73 state-complete components.** Many hover/focus/pressed/disabled/error/
  loading states are covered by interaction/semantic tests but not committed
  visual goldens; `coverage.json` names each missing state.
- High contrast is visualised for 30 scenes, not the full kit.
- Text200 is visualised for 14 scenes; forms/pickers cover text200, many kit
  components do not.
- Goldens are headless CPU raster only; no GPU/WASM/GTK-host pixel goldens.
- No CI artifact-upload job was added in this slice; the corpus/report/gallery
  and reproducibility script are complete and can be wired into CI.
- A future full state matrix would be large; this packet does not claim it.
