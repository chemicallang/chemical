# P5.3 — Screenshot, overlay, capture and replay

**Packet:** P5.3 · **State:** done · **Date:** 2026-12-08
**Branch:** `main` · **Commit:** `5e8fcf46d` · tag `ui-P5.3` · **Scope:** native GTK3/Linux
host, real TCP/NDJSON, real `ColorBuffer` pixels.

## Files changed

| File | Change |
|---|---|
| `lang/libs/ui_debug/src/debug.ch` | Real frame grab (`grab_request/grab_done` + bounded pixel copy), `screenshot`, `overlay.set/get`, `capture.start/stop`, `capture.replay`, Base64/PNG helpers, FNV-1a frame hash, immutable published layout/damage/surface metadata, typed `NotReady`/`Busy`, capture-root confinement. |
| `lang/libs/ui_debug/chemical.mod` | Direct `image` import for in-memory PNG encoding. |
| `lang/libs/ui/src/layout.ch` | Read-only `layout_baseline_at`/`layout_has_baseline_at` for real text baselines in the overlay. |
| `lang/libs/ui_native/src/gtk.ch` | Publishes surface size, real damage rects, real layout rects/baselines; services pixel grabs on present and on the 50 ms debug timer (idle screenshot); records real input (`press/release/move/key/text/command/action`) while a capture is active; captures only on real published frames. |
| `scripts/ui_debug_probe.py` | Real assertions for screenshot decode/region/scale/hash, overlay on/off pixel changes + layout invariance, capture files/manifest/PNGs/inputs, root traversal rejection, and exact replay equality. Existing P5.1/P5.2/P5.6 assertions retained. |
| `lang/docs/ui/PROTOCOL.md`, `API.md`, `HOST.md`, `contracts/protocol.json` | Exact P5.3 method schemas/errors/limits, host threading/capture-root rules, frozen method names. |
| `lang/docs/ui/ui_api_index.json` | Regenerated baseline (API.md line-number shift only; 486 declarations, no new/removed symbols). |

## What is real

- **Screenshot** copies the host's last published `ColorBuffer` (RGBA8, device pixels)
  after a real present; it never re-renders or runs layout. It waits for a stable
  surface (two consecutive snapshots) and for a published frame; otherwise returns
  `-32006 NotReady`. The probe decodes the returned PNG with `zlib`, recomputes
  FNV-1a over the RGBA rows, and requires it to equal `hash`. Region clipping and
  integer scale (`1..4`) produce the expected PNG dimensions and a different hash.
  Two idle screenshots return the same hash and a real frame number.
- **Overlay** is drawn by the server on the screenshot copy from published data:
  semantic boxes, real layout rects, real layout baselines/metrics, focus ring +
  focusable/tab marks, real damage rects, achieved-fps bar, and semantics ids.
  The probe enables `boxes`, verifies the hash/pixels change from the real frame,
  verifies `tree.snapshot` bounds/ids are unchanged, enables `all`, disables every
  layer, and requires the original full-frame hash to return. No GTK widget is
  added and no input is intercepted.
- **Capture** writes only real published frames. `capture.start` is confined to
  `CHEMICAL_UI_CAPTURE_ROOT`: `..` and absolute paths outside the root return
  `PermissionDenied`; one capture at a time returns `Busy`. The probe reads
  `manifest.json`, decodes every written PNG, and recomputes each frame hash;
  `inputs.jsonl` contains the real `action` records with `test_id`, node id and the
  `result_frame`/`result_hash` of the first new frame after the input. Frame count,
  PNG count and input count agree with `capture.stop`.
- **Replay** re-invokes captured `action`/`press` inputs through the normal
  `action.invoke` path, waits for the next real published frame, hashes its actual
  pixels, and compares exactly with the captured result hash. The probe requires
  `exact == replayed`, `mismatched == 0`, `skipped == 0`, `review == false` for the
  deterministic action subset. There is no fabricated equality: non-replayable
  inputs are counted as skipped and mark `review:true`.

## Verification

| Command | Result | Log |
|---|---|---|
| `scripts/ui-test.sh --tcc --filter debug` | PASS (real TCP) | `debug-tcc.log` |
| `scripts/ui-test.sh --llvm --filter debug` | PASS (real TCP) | `debug-llvm.log` |
| LLVM ASAN debug app + probe (`detect_leaks=0`) | PASS (real TCP, no ASAN report) | `debug-asan-llvm.log` |
| `scripts/ui-test.sh --tcc --filter gtk` | PASS | `gtk-tcc.log` |
| `scripts/ui-test.sh --llvm --filter gtk` | PASS | `gtk-llvm.log` |
| `scripts/ui-test.sh --tcc --filter headless` | PASS | `headless-tcc.log` |
| `scripts/ui-test.sh --llvm --filter headless` | PASS | `headless-llvm.log` |
| `scripts/ui-test.sh --tcc --filter uitest` | PASS | `uitest-tcc.log` |
| `scripts/ui-test.sh --llvm --filter uitest` | PASS | `uitest-llvm.log` |
| `scripts/ui-test.sh --tcc --filter a11y` | PASS (real AT-SPI) | `a11y-tcc.log` |
| `scripts/ui-test.sh --tcc --filter semantics` | PASS | `semantics-tcc.log` |
| `scripts/ui-test.sh --tcc --filter contract` | PASS | `contract-tcc.log` |
| `scripts/ui-lint.sh` | PASS, 0 findings | `lint.log` |
| `scripts/ui-api-index.sh --check` | PASS, 486 declarations | `api-index.log` |
| `scripts/ui-catalog.sh --check` | PASS | `catalog-check.log` |
| `scripts/ui-verify.sh --packet P5.3` | PASS | `verify.log` |

Final probe lines:

```
debug PASS ... screenshots=5 overlay_changes=1 capture_frames=2 inputs=2 replay_exact=2 replay_review=False
debug PASS ... screenshots=5 overlay_changes=1 capture_frames=2 inputs=2 replay_exact=2 replay_review=False
```

(First TCC, second LLVM. Capture frame count varies with real frame pacing; the
probe asserts ≥1 real frame, PNG/hash equality, and exact replay.)

Real artifacts in `sample/`: `screenshot-region.png` (200×120, frame 2, hash
`0c8216f25c9f71af`), `screenshot.json`, `manifest.json`/`inputs.jsonl` from a real
two-action capture, and `replay.json` (`exact=2, mismatched=0, skipped=0,
review=false`, `include_screenshots:false`).

## Honest limitations

- **`at_time` is current-time only.** There is no historical frame ring or clock
  rewind in P5.2 yet; a non-current `at_time` returns typed `Unsupported` rather
  than a fabricated past image.
- **Screenshots are inline, not chunked.** Responses are bounded at 16 MiB of
  Base64; larger surfaces return `ResourceExhausted`. `png.chunk` remains future
  work. The 640×900@2x probe app returns real 1469×795 device frames inline.
- **Replay is the deterministic action subset.** `action`/`press` inputs with a
  live `test_id` and a captured result hash replay exactly. Pointer/key/text
  records are captured but reported as `skipped` (review) because a stable node
  target is not recorded for them yet.
- **Capture root confinement is lexical** (`..` rejected, normalized prefix
  containment), not an `O_NOFOLLOW` dirfd walk; symlink race hardening remains.
- **Capture memory is bounded at 128 MiB / 4096 inputs.** High-resolution captures
  may stop early with `dropped`/`input_dropped` counts rather than growing.
- **One client / native TCP only**, same as P5.1/P5.2/P5.6. No WebSocket/WASM relay.
- **GTK ASAN leak detection remains blocked** by GTK/Pango/fontconfig (P3.2a);
  P5.3 exercises the same host path as the existing debug suites. Headless/uitest
  TCC+LLVM are green.
