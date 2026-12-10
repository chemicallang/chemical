# P7.6 — Bounded safety-hardening campaign (UI)

**State:** `review` (bounded campaign green; the 24h P6.3/P7.6 campaign was **not**
run, so this is not `done`)
**Commit:** `151d0b8cb` · tag `ui-P7.6` · **Branch:** `main` · **HEAD during run:** `2bfbf0e51` + this
uncommitted working tree
**Date:** 2026-12-10/11 · **Host:** Linux x86_64, `DISPLAY=:0`,
`WAYLAND_DISPLAY=wayland-0`, 12 hardware threads
**Reproduce:** `./scripts/ui-safety.sh` (logs under `evidence/P7.6/logs/`)

> **Cosmetic log note.** The first campaign run used a version of
> `scripts/ui-safety.sh` whose summary printed the two millisecond timestamps
> in reverse order (`t1..t0`); the duration column and PASS rows are unchanged.
> The script was fixed afterwards. No result was edited.
>
> **Duration.** The full `scripts/ui-safety.sh` run took **1013 s (16m53s)**,
> including the TCC/LLVM/ASAN builds. The fuzz loops themselves are much
> shorter: **1,440 deterministic iterations per backend** plus a **1,000-frame
> long run**, and **108 protocol + 21 state** cases against the real debug
> server. This is not fabricated 24h coverage.

No commit, tag, merge, or push was made. The parent reviews this tree.

---

## 0. Verdict

| Area | Result | Real limitation |
|---|---|---|
| Panic whitelist audit | **pass** — 39 entries reviewed line by line; 8 avoidable traps removed; 31 remain, all re-verified | Line-precise source heuristic, not a compiler proof |
| `ui-lint` (UI-PANIC-001/002/003, all 15 rules) | **pass** — 0 findings, 31/31 whitelisted | Source-level heuristics |
| Safety fuzz TCC + LLVM | **pass** — layout 256, theme 512, hit 512, events 32, font 64, image 64, long run 1,000 frames | Bounded, fixed seeds; not coverage-guided |
| LLVM ASAN+UBSAN | **pass** — core, kit, host, settings, dashboard, chat, media, state, errors, raster, layout, safety | `detect_leaks=0` (GTK/Pango/fontconfig and intentional global caches); leak growth checked by RSS instead |
| Debug protocol/state/capture | **pass** — real GTK TCP server; 108 protocol + 21 state cases; capture/replay still exact | Single client, native TCP only; fuzz is bounded |
| TSAN compiler/thread smoke | **pass** — no ThreadSanitizer report | One smoke module, not the whole compiler |
| Image/font library suites | **pass** — TCC 978/978, LLVM 978/978 | No new backend-specific code |
| 24h fuzz campaign | **not run** | P6.3 remains `todo` |

No panic, use-after-free, overflow, data race, or invariant failure was found by
the executed checks. The eight whitelist removals are hardening, not responses
to an observed crash.

---

## 1. Panic-whitelist audit (`UI-PANIC-003`)

`scripts/ui-lint.sh` reported `UI-PANIC-003 31 hits, 31 whitelisted`, 0
findings. The audit started from the P5.9 table (39 rows) and re-read every
callsite against its current source and proof:

* **Removed 8 avoidable traps** by replacing
  `if(check is Err) { var Err(e) = check else unsafe { unreachable }; ... }`
  with an exhaustive `switch(check) { Err(e) => return ...; Ok(_) => {} }`:
  * `lang/libs/font/src/ttf.ch`: `glyph`, `glyph_metrics`, `glyph_outline`
  * `lang/libs/image/src/safe.ch`: `encode_png_bytes`, `encode_bmp_bytes`,
    `encode_ppm_bytes`
  * `lang/libs/image/src/types.ch`: `pixel`, `crop`
* **Kept 31 guards** that are structurally the only way to destructure a
  variant after an explicit discriminant check (or inside the matching branch).
  Every row's callsite, invariant, proof line references, and test/guard column
  was re-checked; none was stale. Proof line numbers were corrected where
  earlier edits shifted them.
* **Added a regression test** for the changed font proof:
  `font_api_rejects_unloaded_font` now also asserts `glyph_metrics(0)` and
  `glyph_outline(0)` return typed `Err` on an unloaded face. The image analogue
  cannot construct an invalid `Image` through the safe API (fields are internal
  and `validate()` is the gate), so those paths are covered by the exhaustive
  switch plus the trap-free lint rather than a fabricated invalid object.
* `lang/tests/libs/font` and `image` suites were rerun: **978/978 pass on TCC
  and 978/978 on LLVM** (`logs/libs-tcc.log`, `logs/libs-llvm.log`).

The remaining whitelist is in `lang/docs/ui/PANIC_WHITELIST.md`; its header now
records that P7.6 removed the eight avoidable traps.

---

## 2. Sanitizers (LLVM, ASAN+UBSAN)

Command shape:

```bash
ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 \
UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
scripts/ui-test.sh --llvm --sanitize=address,undefined --filter <f>
```

`detect_leaks=0` is intentional: this suite links GTK/Pango/fontconfig and the
UI intentionally keeps process-lifetime font/atlas/style caches. GTK leak
detection is a known blocked item (P3.2/P3.5/P3.6). Leak **growth** is checked
separately by the long-run RSS test (§3).

| Filter | Log | Result |
|---|---|---|
| core | `logs/asan-core.log` | PASS |
| kit | `logs/asan-kit.log` | PASS |
| host | `logs/asan-host.log` | PASS |
| settings | `logs/asan-settings.log` | PASS |
| dashboard | `logs/asan-dashboard.log` | PASS |
| chat | `logs/asan-chat.log` | PASS |
| media | `logs/asan-media.log` | PASS |
| state | `logs/asan-state.log` | PASS |
| errors/fault | `logs/asan-errors.log` | PASS |
| raster | `logs/asan-raster.log` | PASS |
| layout | `logs/asan-layout.log` | PASS |
| safety | `logs/asan-safety.log` | PASS (RSS +5.5 MB under ASAN quarantine) |

The ASAN core build itself took ~318 s; kit ~137 s (font/atlas cold work);
the remaining filters are seconds each. No ASAN/UBSAN report was emitted.

TCC has no sanitizer instrumentation; its functional core/kit/host/app/state
runs are in `logs/tcc/` (all PASS).

---

## 3. Fuzzing (bounded, deterministic)

`lang/tests/ui/src/safety.ch` (new `--filter safety`) uses fixed xorshift seeds
and prints the seed on every run:

```text
safety PASS seed_layout=0x1e3779b97f4a7c15 iters layout=256 theme=512 hit=512
            events=32 font=64 image=64 long_run=1000
```

| Harness | Iterations | Seed | What it does |
|---|---:|---|---|
| layout + style | 256 | `0x1e3779b97f4a7c15` | random Fill/Px/Percent/Auto styles, grow/shrink/gap/padding/background, 1–24 nodes; asserts pass count, finite non-negative rects, every node has a rect |
| theme/style tokens | 512 | `0x51b54a32d192ed03` | Light/Dark/HC, every ColorToken index, Space and Radius; asserts finite non-negative resolved values |
| hit testing | 512 | `0x14d049bb133111eb` | random scene + random points outside/inside; asserts finite hit/focusable bounds |
| headless events | 32 | `0x2545f4914f6cdd1d` | 1–6 random move/press/release/wheel/Tab/Enter events per run through `run_headless` |
| font decode | 64 | `0x0a5cd789635d2dff` | mutates/truncates the real Liberation Sans fixture, `Font.load`; on success calls glyph/metrics/measure/validate |
| image decode | 64 | `0x42b2ae3d27d4eb4f` | mutates/truncates a real encoded PNG, `Image.from_png`; on success validates and re-encodes |
| long run | 200 warmup + 1,000 frames | — | frame loop, update count and RSS growth |

Results:

* TCC `logs/safety-tcc.log`: RSS **47,940 → 47,940 KB** (0 growth).
* LLVM `logs/safety-llvm.log`: RSS **47,688 → 47,688 KB** (0 growth).
* LLVM ASAN `logs/asan-safety.log`: RSS **204,044 → 209,564 KB**
  (+5,520 KB, inside the 32 MiB headroom; ASAN quarantines freed memory).
* Every mutated font/image input returned a typed `Result`; no abort, no
  out-of-bounds under ASAN.

This is **not** coverage-guided fuzzing and not a 24h run. The 24h requirement
in P6.3/P7.6 remains open.

---

## 4. Fault injection / long-run

`scripts/ui_debug_probe.py` was extended with two fixed-seed fuzzers against
the **real** GTK TCP/NDJSON server (no mock):

* **Protocol fuzz — 108 cases** (`seed 0x5eed`): malformed JSON, wrong types,
  unknown/notification shapes, 80-deep nesting, random byte mutations of a
  valid request, plus one **1 MiB+64 oversized line** that must return
  `ResourceExhausted` (-32005) and leave the socket usable. Every case returned
  a JSON-RPC result or error; no close/hang.
* **State fuzz — 21 cases** (`seed 0xf00d`): non-object/missing-field states,
  wrong theme/density/scale/reduced-motion types, out-of-range scale, malformed
  scroll/text/window entries, oversized app JSON, structurally broken
  `state.restore` lines. All rejected with a typed error; the server answered
  `hello` afterwards and the captured state was restored.
* The same probe still exercises **capture start/stop/replay** (2 frames, 2
  inputs, exact replay), screenshots (5), highlight apply/clear/expiry, state
  round-trip, and the 10k snapshot benchmark.

`logs/debug-probe-asan.log` is the ASAN build of the real debug app and probe:
**PASS**, `fuzz_protocol=108 fuzz_state=21`, `state_pixel_ratio=0.001062`.

TSAN: `logs/thread-tsan.log` builds and runs the M6 module; a direct rerun of
`/tmp/chemical-thread-tsan` exited 0 with **no ThreadSanitizer report**
(`logs/tsan-direct.log` is empty because TSAN prints nothing when clean;
`logs/tsan-direct.txt` records the exit code and report count).

Long-run: the 1,000-frame loop above is the bounded leak/OOM check. No OOM, no
RSS growth outside ASAN quarantine.

Remaining fault-injection gaps: the GTK **leak detector** is still blocked by
GTK/Pango/fontconfig; the probe is single-client/native-TCP; no Windows/macOS
host, WASM relay, or compositor-level capture ran.

---

## 5. No-panic policy

* `scripts/ui-lint.sh` (all 15 rules): **0 findings**.
* `scripts/ui-lint.sh --fixtures`: clean and every bad fixture still fails.
* `scripts/ui-lint.sh --json`: counts only UI-PANIC-003 (31 hits, 31 whitelisted).
* `lang/libs/ui*` still has no `unreachable`/`panic` sites.
* The remaining 31 guards are only in `font`, `image`, `window`, and one
  `ui_probe` entry; each has a same-function proof and a cited test/guard.
* No reachable panic from a safe API was found in the executed paths.

The no-panic policy is still **source-heuristic**, not a compiler effect; this
gap is unchanged from P5.9.

---

## 6. Commands and artifacts

All commands are reproducible via:

```bash
./scripts/ui-safety.sh              # TCC+LLVM safety, ASAN filters, debug probe, TSAN, static
./scripts/ui-test.sh --tcc --filter safety
./scripts/ui-test.sh --llvm --filter safety
./scripts/ui-test.sh --llvm --sanitize=address,undefined --filter core
./scripts/test.sh --llvm --thread-tsan --no-build
./scripts/test.sh --tcc --libs --no-build
```

Evidence:

* `evidence/P7.6/logs/summary.txt` — exact durations and PASS/BLOCKED rows.
* `evidence/P7.6/logs/seeds.txt` — every fixed seed and iteration count.
* `evidence/P7.6/logs/safety-{tcc,llvm}.log`, `asan-*.log`, `debug-probe-asan.log`,
  `thread-tsan.log`, `tcc/*.log`.
* `evidence/P7.6/logs/{lint,lint-fixtures,lint-json,api-index,catalog,verify}.log`.

---

## 7. Remaining P6.3/P7.6 gaps (explicit)

1. **No 24h campaign.** The bounded run is ~17 min wall clock including builds;
   fuzz time is minutes, not hours. P6.3 is still `todo`.
2. **Not coverage-guided.** Fixed-seed structured mutation; no libFuzzer/AFL
   corpus, no automatic crash triage, no regression corpus on disk.
3. **Protocol/state fuzz is 108 + 21 bounded cases**, not a long campaign; no
   transport fuzz, no concurrent/multi-client fuzz, no WASM relay.
4. **Window/host surface** has no headless fuzz harness; GTK host, compositor
   capture, and native menus/dialogs depend on a live display and remain
   probe-only.
5. **GTK leak detection remains blocked** (`detect_leaks=0`); RSS growth is a
   coarse substitute.
6. **TSAN is the M6 smoke module only**, not the full compiler/thread suite.
7. **UI-PANIC is still source-level**; no compiler-enforced no-panic effect.
8. **TCC has no sanitizer instrumentation**; TCC coverage is functional only.
9. **8 removed traps reduce the whitelist to 31**, but 31 typed-destructure
   guards remain; the structural pattern is not zero.
10. No Windows/macOS/JVM/WASM host fuzzing.

The packet stays `review`: all executed bounded checks pass, but the 24h
requirement and the gaps above are not complete.
