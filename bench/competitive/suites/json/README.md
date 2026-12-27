# JSON suite (A1.20) — exploratory safe-tier ports + parity smoke

> **STATUS: exploratory only — NOT a claim.** Rivals Blood v0.0.17, yyjson and
> simdjson are **unavailable** on this host. The C arm is an independent
> `reference-c-not-rival` parity/smoke driver, not a competitor. Host clang is
> 21.1.8, not the pinned claim-grade clang-23. The fixtures are deterministic
> synthetic **representative** shapes (§2), because the upstream Blood
> gsoc/canada/citm/twitter corpora are absent from this repository. Host load
> exceeded the ≤0.5 load gate in every receipt. `claim.claimed=false` and
> `claim.targets_met=null` in all 11 receipts. Do not cite any number or
> `target_evaluation.met` value as a benchmark or target claim.

## 1. Files and workload coverage

```
bench/competitive/suites/json/
  README.md
  bench.toml                 # suite-level manifest (purpose, caveats, commands, safety policy)
  fixtures/                  # deterministic representative fixtures (4 corpora)
  templates/chemical/        # canonical safe-tier Chemical sources (stream/dom/typed)
  templates/c/               # independent C reference driver sources
  scripts/generate_suite.py  # deterministic fixture + workload scaffolding generator
  scripts/oracle.py          # independent CPython-stdlib parity oracle
  scripts/summarize_results.py
  scripts/run_suite.sh
  <11 workload dirs>/
    bench.toml
    chemical/chemical.mod, chemical/src/main.ch, chemical/src/fixture.json
    c/main.c, c/fixture.h, c/json_ref.h
bench/competitive/results/a1.20-json/
  json-<workload>.json       # 11 harness receipts (chemical-bench.v1, exploratory)
  raw/json-<workload>.runs.json
  validate.txt, summary.md, summary.json, safe-audit.json, rivals-unavailable.json
```

All 11 workloads from `bench/competitive/targets.json` (`suites.json.workloads`):

| Workload | Mode | Fixture corpus | Target ms (copied from targets.json, goal only) |
|---|---|---|---:|
| `stream-gsoc` | stream | gsoc representative | 16.5 |
| `stream-canada` | stream | canada representative | 59 |
| `stream-citm` | stream | citm representative | 28 |
| `stream-twitter` | stream | twitter representative | 27.5 |
| `dom-twitter` | dom | twitter representative | 28.5 |
| `dom-canada` | dom | canada representative | 47 |
| `dom-citm` | dom | citm representative | 28 |
| `dom-gsoc` | dom | gsoc representative | 22 |
| `typed-canada` | typed | canada representative | 34 |
| `typed-citm` | typed | citm representative | 20.5 |
| `typed-twitter` | typed | twitter representative | 33.5 |

Each workload's `bench.toml` copies that workload's `targets.json` entry
verbatim (including recorded Blood/rival context and the typed-twitter "turn
Blood loss into win" note) as **goals, not measurements**. `targets.json` itself
is authoritative; the per-workload table is also mirrored under
`results/a1.20-json/summary.json`.

## 2. Fixtures and corpus caveat

The upstream Blood JSON corpora (`gsoc`, `canada`, `citm`, `twitter`) are not
present in this repository (verified by name/content search), so we did **not**
claim upstream-corpus parity or reuse any recorded rival numbers. Instead
`scripts/generate_suite.py` deterministically generates four ~24–25 KiB
representative fixtures with corpus-inspired shapes:

- `gsoc.json`: `{kind, year, batch, organizations:[{id, login, name, active,
  mentor{id,name,github}, tags[], summary|null, stars, score, metrics[]}]}`
- `canada.json`: GeoJSON-like `FeatureCollection` with `kind`, numeric `id`,
  `properties{name, region, note|null, rank}`, `geometry` typed `Polygon` /
  `MultiPolygon` and nested coordinate arrays in 0.25-degree steps.
- `citm.json`: `{kind, events:{id->{id,name,description,subTopicIds,subjectCode,
  logo}}, venues:{id->{id,name,capacity,address{city,country},seats}},
  performances:[{id,eventId,venueId,start,end,prices[]}]}`
- `twitter.json`: `{kind, search_metadata, statuses:[{created_at,id,text,
  truncated,retweet_count,favorite_count,lang,in_reply_to_status_id,user{
  id,screen_name,name,followers_count,verified,description},entities{...}}]}`

Fixtures include strings with escapes (`\"`, `\\`, `\n`, `\t`), literal UTF-8
(CJK/Latin-1), a `\uXXXX` / surrogate-pair escape sample, integers, decimals,
booleans and nulls. They are generated with fixed seeds and a version-stable
64-bit generator; generation validates JSON and asserts deterministic output.

Fixture sha256 / bytes (also recorded in each `bench.toml` and receipt):

| Corpus | Bytes | SHA-256 |
|---|---:|---|
| gsoc | 24632 | `1b7bd1a456dc0d35dadf626dc267252bb173818c9589d0b65a27d928126c7011` |
| canada | 24632 | `ed5574b6925711cd334490caf539fa53f1d1fa5164ebf5af498dcd5066f97cea` |
| citm | 24649 | `b4e4b2034bed85ab5452f89c3ec366af111f31eeee120c11e50116e413fe20db` |
| twitter | 24748 | `97558e863b28e22604f30ec6391497c499018ba743bd0574085fe67e54aa39d8` |

Regenerate fixtures/scaffolding deterministically:

```bash
python3 bench/competitive/suites/json/scripts/generate_suite.py
```

`generate_suite.py` also copies the canonical templates into each workload dir
and writes each `bench.toml` with the oracle-computed `expected_sha256`.

## 3. Workload scopes

- **stream (4 workloads)**: pure-Chemical safe recursive-descent JSON scanner
  over `std::string_view` with **no DOM tree**. A safe `StreamParser` emits the
  event-transcript framing (tags `{ } [ ] N T F`, plus `K`/`S`/`D` callbacks
  framed with 1 tag byte + little-endian u64 byte length + decoded UTF-8 string/
  key bytes or raw number token bytes). Output is
  `stream events=<N> bytes=<N> fnv=<16hex>` (FNV-1a 64 over the transcript).
  A safe `JsonSaxHandler` implementation was not possible here because
  `JsonSaxHandler` is a `@static` interface with an existing implementation in
  `std/json` (compiler rejects a second implementation); the suite helper is
  pure safe Chemical and is recorded as such.
- **dom (4 workloads)**: imports safe `json` std APIs
  (`json::parse_with_limit` + `json::stringify`) to parse into `JsonValue`
  (ordered maps/vectors, raw number strings) and emit compact canonical JSON +
  newline. Scope = parse + compact print; no file I/O (fixture bytes embedded at
  compile time via `intrinsics::embed_file`).
- **typed (3 workloads)**: `json::parse_with_limit` + corpus-specific typed
  extraction using typed Chemical locals/accumulators and safe pattern
  matching/`string_view` conversions. Output is a deterministic typed summary
  line per kind:
  - canada: feature count, id sum, coordinate-pair count, fixed-point
    (×100) x/y sums, decoded name/region byte totals, FNV-1a 64 over
    name/region/geometry-type strings with NUL separators.
  - citm: order-preserving event/venue/performance counts, id sum,
    capacity sum, price ×100 sum, decoded name bytes, FNV over
    event/venue-key/name strings in insertion order.
  - twitter: status count, status id sum, user id sum, follower sum, retweet/
    favorite sums, decoded text/screen/name byte totals, FNV over
    text/screen/name strings per status.
  Coordinate/price numbers use a pure integer fixed-point parser so parity is
  exact across Chemical/Python/C without floating-point rounding. The typed
  extraction uses manual typed helpers instead of the `#json` CBI macro (keeps
  the port self-contained and portable on TCCCompiler); this is recorded scope,
  not a generic-deserializer claim.

**Reference/oracle parity driver**: `scripts/oracle.py` uses only CPython's
`json` module plus explicit raw-number hooks, independently implementing all
three output contracts. The C arm in each workload `c/` is an independent small
recursive-descent parser/serializer labelled `reference-c-not-rival`; it is a
parity/smoke reference, **not** Blood/yyjson/simdjson and not a competitive
rival. Both compare byte-for-byte with Chemical stdout.

## 4. Build/run flags, scope, allocator, safety

- Chemical: `TCCCompiler` v0.6.10 (isolated copy used for A1.20 runs sha256
  `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`),
  `--mode release_fast` (default legacy wrapping; no hidden benchmark flags),
  glibc allocator, system linker, single-threaded, whole process timed via
  fork/exec + wait4. Fixture bytes are embedded at compile time with
  `intrinsics::embed_file("fixture.json")`; timing excludes file I/O.
- C reference: host clang 21.1.8 (exploratory fallback, not pinned clang-23)
  `-O3 -march=x86-64-v3`, glibc malloc/free, same embedded fixture.
- **Safe tier**: 0 `unsafe`, 0 FFI/raw/asm tokens in all benchmark Chemical
  source (`chemical/chemical.mod` + `chemical/src/main.ch`), verified by the
  harness source-token audit and recorded in `results/a1.20-json/safe-audit.json`.
  `std`/`json` internal implementations are imported through safe APIs and are
  not benchmark source; `std` was not modified. C reference driver is not safe
  tier.
- **Threads/pthread**: Chemical `import std`/`json` links unused
  `pthread_create`/`pthread_join` symbols; no threads are spawned. Every run
  passes `--allow-pthread` explicitly as required by the harness policy; the
  zero-runtime audit passes with that declaration (no forbidden GC/scheduler/
  BendRT/refcount/unwind/VM symbols or libraries).
- Run config: 15 measured runs/arm, 3 warmup/arm, `order="ABBA"`, pinned CPU,
  A/A control (15 runs), `max_load_1m=0.5`. Measured `load_1m_observed_max`
  was 3.5–6.6 on this shared host, so all receipts have `load_ok=false`
  (exploratory); `perf stat` permission failed → instructions/cycles null.

## 5. Commands

```bash
cd chemical

# deterministic fixtures + workload scaffolding/bench.toml regeneration
python3 bench/competitive/suites/json/scripts/generate_suite.py

# one workload through the real harness (exploratory)
python3 bench/competitive/harness/run.py run \
  --suite json --workload stream-gsoc \
  --out bench/competitive/results/a1.20-json \
  --chemical-compiler "$PWD/cmake-build-debug/TCCCompiler" --allow-pthread

# all 11 sequentially + validate + honest summary
OUT=bench/competitive/results/a1.20-json \
CHEMICAL_COMPILER="$PWD/cmake-build-debug/TCCCompiler" \
  bash bench/competitive/suites/json/scripts/run_suite.sh

python3 bench/competitive/harness/run.py validate \
  --receipts bench/competitive/results/a1.20-json --host-policy current

# independent oracle / C reference parity spot check
python3 bench/competitive/suites/json/scripts/oracle.py \
  --mode dom --fixture bench/competitive/suites/json/fixtures/canada.json
```

`results/a1.20-json/validate.txt`: **PASSED (11 receipts)**, only `head_dirty=true`
exploratory warnings. Raw samples retained in `results/a1.20-json/raw/`.

## 6. Rivals unavailable (never zero)

Probed on this host (full probe JSON in
`results/a1.20-json/rivals-unavailable.json`):

- **Blood v0.0.17**: `command -v blood` empty / not found. Minimum install:
  install pinned Blood v0.0.17 into `bench/competitive/.cache/toolchains/blood`
  and verify release SHA-256.
- **yyjson** (native library, unsafe-inside tier): `pkg-config --modversion
  yyjson` fails; `/usr/include/yyjson.h` absent. Minimum install: select/pin
  yyjson release+SHA-256, build x86-64-v3 driver, record library hash.
- **simdjson** (native library, unsafe-inside tier): `pkg-config --modversion
  simdjson` fails; dev headers absent (a base-image runtime
  `libsimdjson.so.29` may exist but is not the pinned development library and is
  not used). Minimum install: pin simdjson release+SHA-256, build x86-64-v3
  driver, record library hash.
- **clang-23** claim-grade C compiler: absent; host clang 21.1.8 is labelled
  exploratory fallback.

No Blood/yyjson/simdjson timing, RSS or size is fabricated; C reference numbers
are explicitly labelled `reference-c-not-rival`.

## 7. Results, limitations, no-claims

See `bench/competitive/results/a1.20-json/summary.md` for the 11-row table
(medians/CI95, A/A, RSS, stripped/binary bytes, compile ms, load, parity
digests) and `summary.json` for full machine-readable data. Every C reference
and Python oracle output matched Chemical byte-for-byte and
`expected_sha256` in all 11 workloads; all runtime audits are clean with
`--allow-pthread`; source unsafe/FFI/raw/asm = 0/0/0/0.

Limitations / no-claims:

1. **No market/perf/size/safety claim.** Receipts are `tier=exploratory`,
   `claim.claimed=false`, `claim.targets_met=null`; load gate failed; rivals
   absent; C compiler not claim-grade.
2. **No upstream-corpus parity.** Fixtures are synthetic representative
   ~24.6 KiB shapes, not the multi-MB upstream Blood corpora; absolute timings
   and sizes cannot be compared to recorded Blood/yyjson/simdjson numbers or
   `targets.json` times. The harness mechanically records
   `target_evaluation.met=true` because the local fixture median is under the
   copied ms bar; this is an artifact of the smaller fixture, not a target-met
   result (also suite-level RSS/size gates are not per-workload target fields).
3. **C reference is not a rival and has a different stream parser shape**
   (simple AST parser for stream too; Chemical stream uses its pure streaming
   scanner). Ratio rows are diagnostic only.
4. **Heavy shared-host noise**: load 3.5–6.6; some first-pass A/A runs failed
   at 5 runs and were rerun with the 15-run/3-warmup configuration above before
   validation; timings vary across runs and `perf` counters are null.
5. **TCC debug compiler**: binaries include std/json and unused pthread symbols;
   stripped sizes ~611–631 KiB are under the 700 KiB suite bar on these
   workloads but compile time/binary size are debug-TCC exploratory, not
   release claims. No sanitizer/negative suite run was performed here.
   Release/claim-grade evidence requires provisioned Blood/yyjson/simdjson +
   pinned clang-23 + real corpora + pinned quiet host and a fresh same-host
   receipt rerun.
