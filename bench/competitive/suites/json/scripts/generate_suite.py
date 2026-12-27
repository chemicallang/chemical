#!/usr/bin/env python3
"""Deterministic fixture + workload scaffolding generator for the JSON suite.

The upstream Blood JSON corpora (gsoc/canada/citm/twitter) are NOT present in
this repository.  This script therefore generates clearly labelled,
deterministic synthetic *representative* fixtures with corpus-inspired shapes
and records that caveat in every workload's bench.toml and in the suite README.
They are NOT byte- or size-parity copies of the upstream corpora and must not
be reported as such.

Usage:
    python3 bench/competitive/suites/json/scripts/generate_suite.py
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SUITE = HERE.parent
COMPETITIVE = SUITE.parents[1]
WORKSPACES = {
    "stream-gsoc": ("stream", "gsoc"),
    "stream-canada": ("stream", "canada"),
    "stream-citm": ("stream", "citm"),
    "stream-twitter": ("stream", "twitter"),
    "dom-twitter": ("dom", "twitter"),
    "dom-canada": ("dom", "canada"),
    "dom-citm": ("dom", "citm"),
    "dom-gsoc": ("dom", "gsoc"),
    "typed-canada": ("typed", "canada"),
    "typed-citm": ("typed", "citm"),
    "typed-twitter": ("typed", "twitter"),
}
CORPORA = ("gsoc", "canada", "citm", "twitter")
TARGET_BYTES = 24576
SEEDS = {
    "gsoc": 0x9E3779B97F4A7C15,
    "canada": 0xD1B54A32D192ED03,
    "citm": 0x94D049BB133111EB,
    "twitter": 0xBF58476D1CE4E5B9,
}
UNICODE_ESCAPE_SAMPLE = "\\u00e9\\u6771\\u4eac\\uD83D\\uDE00"

sys.path.insert(0, str(HERE))
import oracle  # noqa: E402


class Det:
    """Cross-version deterministic 64-bit PCG-style generator (not Python random)."""

    def __init__(self, seed: int) -> None:
        self.state = seed & 0xFFFFFFFFFFFFFFFF

    def next_u64(self) -> int:
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) & 0xFFFFFFFFFFFFFFFF
        x = self.state
        x ^= x >> 29
        return x & 0xFFFFFFFFFFFFFFFF

    def rrange(self, lo: int, hi: int) -> int:
        return lo + (self.next_u64() % (hi - lo))

    def choice(self, seq):
        return seq[self.next_u64() % len(seq)]


WORDS = [
    "alpine", "boreal", "cobalt", "delta", "ember", "fjord", "garnet", "harbor",
    "indigo", "juniper", "kestrel", "lumen", "meadow", "nimbus", "onyx", "prairie",
    "quartz", "raven", "solstice", "tundra", "umbra", "vertex", "willow", "zephyr",
]
UNICODE_WORDS = ["M\u00fcnchen", "T\u014dky\u014d", "caf\u00e9", "S\u00e3o Paulo", "K\u00f6ln", "\u6771\u4eac"]
ESCAPE_TEXT = "line1\nline2\t\"quoted\"\\slash"


def compact(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def grow_items(root: dict, key: str, seed: int, make_item) -> None:
    """Append deterministic items to root[key] until compact JSON reaches TARGET_BYTES."""
    rng = Det(seed)
    arr = root[key]
    i = 0
    while True:
        arr.append(make_item(rng, i))
        i += 1
        if len(compact(root).encode("utf-8")) >= TARGET_BYTES:
            break


def finalize(root: dict) -> str:
    body = compact(root)
    # Substitute a valid JSON \uXXXX escape sample (same characters as literal
    # UTF-8 would be) to exercise escape decoding without changing the JSON model.
    body = body.replace("__UESC_MARKER__", UNICODE_ESCAPE_SAMPLE)
    return body + "\n"


# ---------------------------------------------------------------------------
# Corpus-inspired representative fixture families
# ---------------------------------------------------------------------------
def make_gsoc_text() -> str:
    root = {"kind": "gsoc", "year": 2018, "batch": 1, "organizations": []}

    def item(rng: Det, i: int):
        name = rng.choice(WORDS) + " " + rng.choice(WORDS)
        if i == 0:
            name = "caf\u00e9 __UESC_MARKER__"
        total = rng.rrange(0, 50000)
        return {
            "id": 1000 + i,
            "login": f"org-{i:04d}-{rng.choice(WORDS)}",
            "name": name,
            "active": (i % 5) != 4,
            "mentor": {
                "id": 500000 + i,
                "name": rng.choice(UNICODE_WORDS) + " " + rng.choice(WORDS),
                "github": f"mentor-{i % 97}",
            },
            "tags": [
                f"tag-{rng.choice(WORDS)}",
                f"topic-{rng.rrange(1, 40)}",
                f"year-{2016 + (i % 4)}",
            ],
            "summary": None if i % 9 == 0 else (
                ESCAPE_TEXT if i == 1 else
                f"Deterministic project summary {i}: {rng.choice(WORDS)} work with {rng.choice(WORDS)}."
            ),
            "stars": total,
            "score": (rng.rrange(-800, 800) / 8.0),
            "metrics": [rng.rrange(0, 1000), rng.rrange(0, 1000), rng.rrange(0, 1000)],
        }

    grow_items(root, "organizations", SEEDS["gsoc"], item)
    return finalize(root)


def make_canada_text() -> str:
    root = {"kind": "canada", "type": "FeatureCollection", "features": []}

    def ring(rng: Det, count: int):
        pts = []
        for k in range(count):
            x = -141.0 + rng.rrange(0, 356) * 0.25
            y = 41.0 + rng.rrange(0, 116) * 0.25
            pts.append([x, y])
        return pts

    def item(rng: Det, i: int):
        name = rng.choice(WORDS).title() + " Region " + str(i)
        region = rng.choice(WORDS) + "/" + rng.choice(WORDS)
        if i == 0:
            name = "M\u00fcnchen __UESC_MARKER__"
            region = "Qu\u00e9bec"
        if i % 3 == 0:
            geom = {
                "type": "MultiPolygon",
                "coordinates": [[ring(rng, rng.rrange(3, 6))], [ring(rng, rng.rrange(3, 6))]],
            }
        else:
            geom = {
                "type": "Polygon",
                "coordinates": [ring(rng, rng.rrange(8, 18))],
            }
        return {
            "type": "Feature",
            "id": 10000 + i,
            "properties": {
                "name": name,
                "region": region,
                "note": None if i % 7 == 0 else "coastal zone",
                "rank": rng.rrange(1, 1000),
            },
            "geometry": geom,
        }

    grow_items(root, "features", SEEDS["canada"], item)
    return finalize(root)


def make_citm_text() -> str:
    events = {}
    venues = {}
    perfs = []
    root = {"kind": "citm", "events": events, "venues": venues, "performances": perfs}

    # fill events/venues first to approximate target; then performances
    rng = Det(SEEDS["citm"])
    i = 0
    while len(compact(root).encode("utf-8")) < TARGET_BYTES // 2:
        eid = 300000000 + rng.rrange(0, 999999) * 10 + i
        name = rng.choice(WORDS).title() + " " + rng.choice(WORDS) + f" {i}"
        if i == 0:
            name = "caf\u00e9 __UESC_MARKER__"
        events[str(eid)] = {
            "id": eid,
            "name": name,
            "description": None if i % 4 == 0 else "event description " + rng.choice(WORDS),
            "subTopicIds": [rng.rrange(100, 999), rng.rrange(100, 999)],
            "subjectCode": rng.choice(["ALT", "MUS", "TEA", "OPR"]),
            "logo": None,
        }
        i += 1
    j = 0
    while len(compact(root).encode("utf-8")) < (TARGET_BYTES * 2) // 3:
        vid = 700000000 + rng.rrange(0, 999999) * 10 + j
        venues[str(vid)] = {
            "id": vid,
            "name": rng.choice(UNICODE_WORDS) + " Hall " + str(j),
            "capacity": 50 + rng.rrange(0, 5000),
            "address": {
                "city": rng.choice(UNICODE_WORDS),
                "country": rng.choice(["DE", "CA", "JP", "FR", "BR"]),
            },
            "seats": rng.rrange(10, 200),
        }
        j += 1
    event_keys = list(events.keys())
    venue_keys = list(venues.keys())
    p = 0
    while len(compact(root).encode("utf-8")) < TARGET_BYTES:
        prices = [rng.rrange(10, 400) for _ in range(rng.rrange(1, 4))]
        perfs.append({
            "id": 50000000 + rng.rrange(0, 999999) + p,
            "eventId": int(rng.choice(event_keys)),
            "venueId": int(rng.choice(venue_keys)),
            "start": 1700000000 + rng.rrange(0, 1000000),
            "end": 1700003600 + rng.rrange(0, 1000000),
            "prices": prices,
        })
        p += 1
    return finalize(root)


def make_twitter_text() -> str:
    root = {
        "kind": "twitter",
        "search_metadata": {"count": 0, "max_id": 900000000000},
        "statuses": [],
    }

    def item(rng: Det, i: int):
        uname = rng.choice(WORDS).title() + " " + rng.choice(UNICODE_WORDS)
        if i == 0:
            uname = "caf\u00e9 __UESC_MARKER__"
        text = (
            ESCAPE_TEXT
            if i == 1
            else f"Status {i} about {rng.choice(WORDS)} and {rng.choice(WORDS)} #{rng.choice(WORDS)} {rng.choice(UNICODE_WORDS)}"
        )
        return {
            "created_at": "Sun Dec 27 12:00:00 +0000 2026",
            "id": 900000000000 - i * 1000 - rng.rrange(0, 999),
            "text": text,
            "truncated": (i % 11) == 0,
            "retweet_count": rng.rrange(0, 5000),
            "favorite_count": rng.rrange(0, 8000),
            "lang": rng.choice(["en", "de", "ja", "fr"]),
            "in_reply_to_status_id": None if i % 3 else 800000000000 - i,
            "user": {
                "id": 10000000 + i * 37 + rng.rrange(0, 36),
                "screen_name": f"{rng.choice(WORDS)}_{i}",
                "name": uname,
                "followers_count": rng.rrange(0, 200000),
                "verified": (i % 13) == 0,
                "description": None if i % 5 == 0 else "bio " + rng.choice(WORDS),
            },
            "entities": {
                "hashtags": [{"text": rng.choice(WORDS)}, {"text": rng.choice(WORDS)}],
                "urls": [] if i % 2 else [{"url": f"https://example.invalid/{i}"}],
            },
        }

    grow_items(root, "statuses", SEEDS["twitter"], item)
    root["search_metadata"]["count"] = len(root["statuses"])
    return finalize(root)


FIXTURE_BUILDERS = {
    "gsoc": make_gsoc_text,
    "canada": make_canada_text,
    "citm": make_citm_text,
    "twitter": make_twitter_text,
}


# ---------------------------------------------------------------------------
# Workload scaffolding + bench.toml generation
# ---------------------------------------------------------------------------
def c_string_header(data: bytes) -> str:
    chunks = []
    cur = []
    line_len = 0
    for b in data:
        if 32 <= b <= 126 and b not in (34, 92):
            tok = chr(b)
        elif b == 34:
            tok = '\\"'
        elif b == 92:
            tok = "\\\\"
        elif b == 10:
            tok = "\\n"
        elif b == 9:
            tok = "\\t"
        elif b == 13:
            tok = "\\r"
        else:
            tok = f"\\{b:03o}"
        cur.append(tok)
        line_len += len(tok)
        if line_len >= 96:
            chunks.append("".join(cur))
            cur = []
            line_len = 0
    if cur:
        chunks.append("".join(cur))
    lines = [
        "/* Generated deterministically by scripts/generate_suite.py. */",
        "#ifndef JSON_BENCH_FIXTURE_H",
        "#define JSON_BENCH_FIXTURE_H",
        f"#define FIXTURE_LEN {len(data)}u",
        "static const char FIXTURE[] =",
    ]
    for idx, chunk in enumerate(chunks):
        sep = ";" if idx == len(chunks) - 1 else ""
        lines.append(f'    "{chunk}"{sep}')
    lines.append("#endif")
    return "\n".join(lines) + "\n"


def load_targets() -> dict:
    with open(COMPETITIVE / "targets.json", encoding="utf-8") as f:
        return json.load(f)


def bench_toml(workload: str, mode: str, corpus: str, expected_sha: str,
               target: dict, fixture_bytes: int, fixture_sha: str) -> str:
    target_lines = []
    for key in sorted(target.keys()):
        val = target[key]
        if isinstance(val, dict):
            inner = ", ".join(f"{k} = {json.dumps(v)}" for k, v in sorted(val.items()))
            target_lines.append(f"{key} = {{ {inner} }}")
        else:
            target_lines.append(f"{key} = {json.dumps(val)}")
    target_block = "\n".join(target_lines)
    if mode == "stream":
        scope_desc = (
            "Pure-Chemical streaming JSON scan (recursive descent over std::string_view; "
            "no DOM tree built; equivalent SAX-style event transcript framing); output is "
            "deterministic event count + transcript bytes + FNV-1a 64 digest."
        )
    elif mode == "dom":
        scope_desc = (
            "DOM parse into JsonValue + compact canonical re-serialization (parse+print); "
            "output is the compact JSON bytes plus trailing newline."
        )
    else:
        scope_desc = (
            "DOM parse + corpus-specific typed extraction of selected fields into typed "
            "locals/accumulators (ids, counts, fixed-point coordinate/price sums, hashed strings); "
            "output is a deterministic typed summary line."
        )
    return f'''schema = "bench-suite.v1"
suite = "json"
workload = "{workload}"
tier = "exploratory"
workload_tier = "idiomatic-safe"
claim_kind = "perf"
title = "JSON {mode} representative fixture ({corpus}); exploratory C-reference parity smoke"
labels = ["exploratory", "not-a-claim", "representative-fixture", "reference-c-not-rival"]
runs = 15
warmup = 3
order = "ABBA"
max_load_1m = 0.5
explicit_threads = false
allow_pthread = false

[kernel]
name = "{workload}"
json_mode = "{mode}"
representative_corpus = "{corpus}"
fixture = "chemical/src/fixture.json"
fixture_bytes = {fixture_bytes}
fixture_sha256 = "{fixture_sha}"
corpus_caveat = "Upstream Blood gsoc/canada/citm/twitter corpora are absent from this repo; this fixture is a deterministic synthetic representative shape, NOT the upstream corpus."
scope = "{scope_desc}"
rivals_declared = ["blood v0.0.17", "yyjson", "simdjson"]
rivals_status = "unavailable on this host; only an independently written C reference driver (not a rival) is used for parity/smoke timing"
reporting = "Exploratory evidence only. Do not cite the C reference ratio, target time comparison, or this fixture timing as a Blood/yyjson/simdjson or upstream-corpus claim."

[target_bars_from_targets_json]
{target_block}
targets_note = "Copied from bench/competitive/targets.json for the named workload; bars are goals, not measurements. Target ms values were recorded on the full upstream corpora and are not comparable to this representative fixture; no target-met claim is made."
blood_recorded_note = "Blood v0.0.17 unavailable on this host; recorded values in targets.json are directional context only, never copied as measurements."

[scope]
process_included = true
single_threaded = true
allocator = "glibc malloc via Chemical safe std (string/vector/ordered_map) and C reference malloc/free"
linker = "system"
fma = "not applicable (no floating-point arithmetic in the output path; coordinate/price parsing is fixed-point integer)"
notes = "Whole-process wall time via fork/exec + wait4. Fixture bytes are embedded at compile time with intrinsics::embed_file so timing excludes file I/O. Chemical import std/json links unused pthread_create/pthread_join symbols; workloads spawn no threads and declare --allow-pthread. C arm is an independent simple recursive-descent reference driver labelled reference-c-not-rival, NOT Blood/yyjson/simdjson."

[parity]
mode = "stdout_sha256"
expected_sha256 = "{expected_sha}"
scrub_env = []

[chemical]
language = "chemical"
source_dir = "chemical"
entry = "chemical/chemical.mod"
source_files = ["chemical/chemical.mod", "chemical/src/main.ch"]
compiler = "TCCCompiler"
mode = "release_fast"
flags = []
no_cache = true
overflow_policy = "release_fast default (legacy wrapping); safe-tier source has 0 unsafe/FFI/raw/asm tokens; std json library internals are not benchmark source"
safety_requirement = "0 unsafe/FFI/raw/asm tokens in benchmark sources; zero-runtime audit with explicit --allow-pthread disclosure for unused std pthread symbols"

[rival]
name = "reference-c-not-rival"
language = "c"
source_dir = "c"
source = "c/main.c"
compiler = "clang"
flags = ["-O3", "-march=x86-64-v3"]
pinned = "not-a-rival-reference"
tier = "exploratory"
note = "Independent C reference driver for parity/smoke only; NOT a Blood/yyjson/simdjson rival and cannot support a comparative claim. Host clang may be 21.1.8 rather than pinned clang-23."
'''


def sync_suite(fixtures: dict[str, bytes], targets: dict, write_scaffold: bool) -> None:
    d = targets["suites"]["json"]["workloads"]
    for workload, (mode, corpus) in WORKSPACES.items():
        wdir = SUITE / workload
        cdir = wdir / "chemical"
        sdir = cdir / "src"
        rdir = wdir / "c"
        for path in (sdir, rdir):
            path.mkdir(parents=True, exist_ok=True)
        fixture_bytes = fixtures[corpus]
        (sdir / "fixture.json").write_bytes(fixture_bytes)
        (rdir / "fixture.h").write_text(c_string_header(fixture_bytes), encoding="utf-8")
        if write_scaffold:
            shutil.copyfile(SUITE / "templates" / "chemical" / "chemical.mod", cdir / "chemical.mod")
            shutil.copyfile(SUITE / "templates" / "chemical" / f"{mode}.ch", sdir / "main.ch")
            shutil.copyfile(SUITE / "templates" / "c" / f"{mode}.c", rdir / "main.c")
            shutil.copyfile(SUITE / "templates" / "c" / "common.h", rdir / "json_ref.h")
        text = fixture_bytes.decode("utf-8")
        expected = hashlib.sha256(oracle.render(mode, text)).hexdigest()
        toml = bench_toml(workload, mode, corpus, expected, d[workload],
                          len(fixture_bytes), hashlib.sha256(fixture_bytes).hexdigest())
        (wdir / "bench.toml").write_text(toml, encoding="utf-8")
        print(f"{workload}: fixture={corpus}:{len(fixture_bytes)}B mode={mode} expected_sha256={expected}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fixtures-only", action="store_true",
                    help="only (re)write fixtures/ and prints, do not sync workload dirs")
    args = ap.parse_args(argv)

    fixtures_dir = SUITE / "fixtures"
    fixtures_dir.mkdir(parents=True, exist_ok=True)
    fixtures: dict[str, bytes] = {}
    for corpus in CORPORA:
        text = FIXTURE_BUILDERS[corpus]()
        data = text.encode("utf-8")
        # Validate determinism and JSON validity as part of generation.
        json.loads(text)
        (fixtures_dir / f"{corpus}.json").write_bytes(data)
        fixtures[corpus] = data
        print(f"fixture {corpus}: {len(data)} bytes sha256={hashlib.sha256(data).hexdigest()}")

    if args.fixtures_only:
        return 0

    targets = load_targets()
    sync_suite(fixtures, targets, write_scaffold=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
