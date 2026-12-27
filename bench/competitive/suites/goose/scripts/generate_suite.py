#!/usr/bin/env python3
"""Deterministic fixture + workload scaffolding generator for the A1.20 Goose suite.

Generates 16 deterministic synthetic fixtures (clearly labelled, not upstream
Goose benchmark inputs), copies canonical safe-tier Chemical templates into each
workload directory, computes the exact expected stdout via the independent
Python oracle, and writes per-workload bench.toml files with target bars copied
from bench/competitive/targets.json.  No rival numbers are invented.
"""
from __future__ import annotations

import hashlib
import json
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SUITE_DIR = HERE.parent
COMPETITIVE = SUITE_DIR.parents[1]
REPO_ROOT = COMPETITIVE.parents[1]
TARGETS_PATH = COMPETITIVE / "targets.json"
TEMPLATES = SUITE_DIR / "templates"
FIXTURES = SUITE_DIR / "fixtures"

sys.path.insert(0, str(HERE))
import oracle  # noqa: E402

WORKLOADS = [
    "sum", "push", "strlist", "records", "tree", "interp", "graph", "words",
    "particles", "sexp", "lru", "scene", "calc", "bintrees", "respond", "blur",
]
TEXT_FIXTURES = {"sum", "push", "strlist", "tree", "words", "sexp", "calc"}


class Det:
    """Version-stable deterministic 64-bit generator (not Python random)."""

    def __init__(self, seed: int) -> None:
        self.state = seed & 0xFFFFFFFFFFFFFFFF

    def next_u64(self) -> int:
        self.state = (self.state * 6364136223846793005 + 1442695040888963407) & 0xFFFFFFFFFFFFFFFF
        x = self.state
        x ^= x >> 29
        return x & 0xFFFFFFFFFFFFFFFF

    def range(self, lo: int, hi: int) -> int:
        return lo + (self.next_u64() % (hi - lo))


def make_fixtures() -> dict[str, bytes]:
    out: dict[str, bytes] = {}

    det = Det(0x1001)
    n = 120000
    vals = [str(det.range(-100000, 100001)) for _ in range(n)]
    out["sum"] = (str(n) + "\n" + "\n".join(vals) + "\n").encode()

    det = Det(0x1002)
    n = 100000
    vals = [str(det.range(0, 1000000)) for _ in range(n)]
    out["push"] = (str(n) + "\n" + "\n".join(vals) + "\n").encode()

    det = Det(0x1003)
    words = [
        "alpine", "boreal", "cobalt", "delta", "ember", "fjord", "garnet", "harbor",
        "indigo", "juniper", "kestrel", "lumen", "meadow", "nimbus", "onyx", "prairie",
        "quartz", "raven", "solstice", "tundra", "umbra", "vertex", "willow", "zephyr",
        "arbor", "basalt", "cedar", "dune", "echidna", "falcon", "glacier", "horizon",
    ]
    lines = []
    for _ in range(60000):
        w = words[det.range(0, len(words))] + words[det.range(0, len(words))]
        lines.append(w[:16])
    out["strlist"] = ("\n".join(lines) + "\n").encode()

    det = Det(0x1004)
    n = 20000
    buf = bytearray(struct.pack("<I", n))
    for i in range(n):
        buf.extend(struct.pack(
            "<IiiiIIII", i, det.range(-50000, 50001), det.range(-50000, 50001),
            det.range(-50000, 50001), det.range(0, 16), det.range(0, 256),
            det.next_u64() & MASK32, (i * 3 + 1) & MASK32))
    out["records"] = bytes(buf)

    det = Det(0x1005)
    n = 80000
    vals = [str(det.range(0, 1000001)) for _ in range(n)]
    out["tree"] = (str(n) + "\n" + "\n".join(vals) + "\n").encode()

    blocks = 15000
    buf = bytearray(struct.pack("<I", blocks * 8))
    for b in range(blocks):
        slot = b % 8
        ops = [
            (1, (b * 37 + 11) % 1000),
            (5, slot),
            (2, 0),
            (6, slot),
            (1, (b * 13 + 7) % 17),
            (5, (b + 3) % 8),
            (3, 0),
            (6, (b + 1) % 8),
        ]
        for op, imm in ops:
            buf.append(op)
            buf.extend(struct.pack("<i", imm))
    out["interp"] = bytes(buf)

    det = Det(0x1006)
    n, m = 6000, 60000
    edges = []
    for i in range(n - 1):
        edges.append((i, i + 1, 1 + (det.next_u64() % 100)))
    while len(edges) < m:
        u = det.range(0, n)
        v = det.range(0, n)
        w = 1 + (det.next_u64() % 100)
        edges.append((u, v, w))
    buf = bytearray(struct.pack("<II", n, m))
    for u, v, w in edges[:m]:
        buf.extend(struct.pack("<III", u, v, w))
    out["graph"] = bytes(buf)

    det = Det(0x1007)
    bank = [
        "alpine", "boreal", "cobalt", "delta", "ember", "fjord", "garnet", "harbor",
        "indigo", "juniper", "kestrel", "lumen", "meadow", "nimbus", "onyx", "prairie",
        "quartz", "raven", "solstice", "tundra", "umbra", "vertex", "willow", "zephyr",
    ]
    seps = [" ", " ", " ", ", ", ".\n", "\n", " - ", "; "]
    buf = bytearray()
    while len(buf) < 420000:
        w = bank[det.range(0, len(bank))]
        buf.extend(w.encode())
        buf.extend(seps[det.range(0, len(seps))].encode())
    out["words"] = bytes(buf)

    det = Det(0x1008)
    n = 16000
    buf = bytearray(struct.pack("<I", n))
    for _ in range(n):
        buf.extend(struct.pack("<IIII", det.next_u64() & 4095, det.next_u64() & 4095,
                               det.next_u64() & 63, det.next_u64() & 63))
    out["particles"] = bytes(buf)

    det = Det(0x1009)
    syms = ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta",
            "iota", "kappa", "lambda", "mu", "nu", "xi", "omicron", "pi"]

    def gen_atom() -> str:
        if det.range(0, 100) < 45:
            return str(det.range(0, 10000))
        return syms[det.range(0, len(syms))] + str(det.range(0, 100))

    def gen_sexp(depth: int) -> str:
        if depth <= 0 or det.range(0, 100) < 40:
            return gen_atom()
        cnt = det.range(1, 5)
        return "(" + " ".join(gen_sexp(depth - 1) for _ in range(cnt)) + ")"

    parts = []
    size = 0
    while size < 420000:
        s = gen_sexp(3)
        parts.append(s)
        size += len(s) + 1
    out["sexp"] = ("(" + " ".join(parts) + ")\n").encode()

    det = Det(0x100A)
    capacity, nitems = 1024, 200000
    keys = []
    for i in range(nitems):
        if keys and det.range(0, 100) < 35:
            keys.append(keys[det.range(max(0, i - 60), i)])
        else:
            keys.append(det.range(0, 3000))
    buf = bytearray(struct.pack("<II", capacity, nitems))
    for k in keys:
        buf.extend(struct.pack("<I", k))
    out["lru"] = bytes(buf)

    n = 12000
    buf = bytearray(struct.pack("<I", n))
    for i in range(n):
        parent = -1 if i < 8 else ((i - 8) // 2)
        tag = i % 17
        a = 4096 + ((i * 7) % 5) * 32
        d = 4096 + ((i * 11) % 5) * 32
        b = ((i * 3) % 4) * 64
        c = ((i * 5) % 4) * 64
        tx = (i * 37) % 4096
        ty = (i * 53) % 4096
        buf.extend(struct.pack("<iIiiiiii", parent, tag, a, b, c, d, tx, ty))
    out["scene"] = bytes(buf)

    det = Det(0x100C)

    def gen_calc(depth: int) -> str:
        if depth <= 0:
            if det.range(0, 100) < 12:
                return "-" + str(det.range(1, 40))
            return str(det.range(1, 100))
        op = ["+", "-", "*"][det.range(0, 3)]
        left = gen_calc(depth - 1)
        right = gen_calc(depth - 1)
        expr = f"{left} {op} {right}"
        if det.range(0, 100) < 45:
            expr = "(" + expr + ")"
        if det.range(0, 100) < 8:
            expr = "-(" + expr + ")"
        return expr

    lines = [gen_calc(3) for _ in range(15000)]
    out["calc"] = ("\n".join(lines) + "\n").encode()

    tasks = [(8, 3), (10, 3), (12, 3), (14, 2), (15, 2)]
    buf = bytearray(struct.pack("<I", len(tasks)))
    for depth, repeats in tasks:
        buf.extend(struct.pack("<II", depth, repeats))
    out["bintrees"] = bytes(buf)

    n = 20000
    buf = bytearray(struct.pack("<I", n))
    for i in range(n):
        buf.extend(struct.pack("<IIII", i, (i * 7) % 1000, (i * 5) % 64, i % 8))
    out["respond"] = bytes(buf)

    width, height = 480, 360
    buf = bytearray(struct.pack("<II", width, height))
    for y in range(height):
        for x in range(width):
            v = (x * 3 + y * 5 + ((x * y) % 17) + ((x // 16 + y // 16) % 7) * 11) % 256
            buf.append(v)
    out["blur"] = bytes(buf)

    return out


MASK32 = 0xFFFFFFFF


def toml_escape(s: str) -> str:
    return json.dumps(s)


def write_workload(workload: str, fixture_bytes: bytes, manifest: dict, targets: dict) -> None:
    ext = "txt" if workload in TEXT_FIXTURES else "bin"
    fixture_rel = f"fixtures/{workload}.{ext}"
    fixture_path = SUITE_DIR / fixture_rel
    fixture_path.parent.mkdir(parents=True, exist_ok=True)
    fixture_path.write_bytes(fixture_bytes)
    fixture_sha = hashlib.sha256(fixture_bytes).hexdigest()
    expected = oracle.render(workload, fixture_bytes)
    expected_sha = hashlib.sha256(expected.encode()).hexdigest()

    wdir = SUITE_DIR / workload
    chem_src = wdir / "chemical" / "src"
    chem_src.mkdir(parents=True, exist_ok=True)
    (chem_src / "common.ch").write_text((TEMPLATES / "common.ch").read_text())
    kernel_path = TEMPLATES / "kernels" / f"{workload}.ch"
    (chem_src / "main.ch").write_text(kernel_path.read_text())
    app = "goose_" + workload.replace("-", "_")
    (wdir / "chemical" / "chemical.mod").write_text(
        f"application {app}\nsource \"src\"\nimport std\nimport core\nimport fs\nimport path\nimport environment\n"
    )

    target = targets["suites"]["goose"]["workloads"][workload]
    rec = target.get("recorded", {})
    lines = [
        'schema = "bench-suite.v1"',
        'suite = "goose"',
        f'workload = "{workload}"',
        'tier = "exploratory"',
        'workload_tier = "idiomatic-safe"',
        'claim_kind = "perf"',
        f'title = "A1.20 Goose workload {workload} (safe Chemical, exploratory)"',
        "runs = 3",
        "warmup = 1",
        'order = "ABBA"',
        "max_load_1m = 0.5",
        "explicit_threads = false",
        f'fixture = "{fixture_rel}"',
        f'fixture_sha256 = "{fixture_sha}"',
        f"fixture_bytes = {len(fixture_bytes)}",
        'fixture_note = "deterministic synthetic representative fixture (not upstream Goose input/corpus)"',
        f'expected_stdout_sha256 = "{expected_sha}"',
        f"expected_stdout = {toml_escape(expected.rstrip(chr(10)))}",
        "",
        "[scope]",
        "process_included = true",
        "single_threaded = true",
        'allocator = "glibc via Chemical std vector/string/fs; TCC release_fast"',
        'linker = "system"',
        'fma = "not applicable (integer kernels; no floating point)"',
        "notes = \"Safe-tier Chemical benchmark source has 0 unsafe/FFI/raw/asm tokens; deterministic fixture loaded from argv[1]; exploratory only.\"",
        "",
        "[parity]",
        'mode = "stdout_sha256"',
        'expected = "exact stdout byte equality with independent Python oracle over the deterministic fixture"',
        "scrub_env = []",
        "",
        "[chemical]",
        'language = "chemical"',
        'source_dir = "chemical"',
        'entry = "chemical/chemical.mod"',
        'source_files = ["chemical/chemical.mod", "chemical/src/main.ch", "chemical/src/common.ch"]',
        'compiler = "TCCCompiler"',
        'mode = "release_fast"',
        'flags = ["--no-cache"]',
        'overflow_policy = "release_fast legacy wrapping (opt-in checked profile not wired); indices checked by safe vector access"',
        "safety_requirement = \"0 unsafe/FFI/raw/asm tokens in benchmark sources; clean runtime audit with explicit --allow-pthread disclosure of std/environment pthread symbols\"",
        "",
        "[target_bar]",
        f"chemical_target_ms = {target.get('chemical_target_ms')}",
    ]
    if "memory_target_mb" in target:
        lines.append(f"memory_target_mb = {target.get('memory_target_mb')}")
    if "goose_best_memory_mb" in target:
        lines.append(f"goose_best_memory_mb = {target.get('goose_best_memory_mb')}")
    if "goose_ms" in rec:
        lines.append(f"recorded_goose_ms = {rec.get('goose_ms')}")
    if "best_rival_ms" in rec:
        lines.append(f"recorded_best_rival_ms = {rec.get('best_rival_ms')}")
    if "rival" in rec:
        lines.append(f'recorded_rival = "{rec.get("rival")}"')
    lines.append('note = "bars copied from bench/competitive/targets.json as goals only; synthetic fixture and unavailable rivals mean no target is claimed met"')
    (wdir / "bench.toml").write_text("\n".join(lines) + "\n")

    manifest[workload] = {
        "fixture": fixture_rel,
        "fixture_bytes": len(fixture_bytes),
        "fixture_sha256": fixture_sha,
        "expected_stdout": expected.rstrip("\n"),
        "expected_stdout_sha256": expected_sha,
        "source_files": ["chemical/chemical.mod", "chemical/src/main.ch", "chemical/src/common.ch"],
        "target_bar": target,
    }


def main() -> int:
    targets = json.loads(TARGETS_PATH.read_text())
    fixtures = make_fixtures()
    manifest = {
        "schema": "chemical-a1.20-goose-fixture-manifest.v1",
        "suite": "goose",
        "note": "Deterministic synthetic representative fixtures; not upstream Goose benchmark inputs/corpora.",
        "generator": "bench/competitive/suites/goose/scripts/generate_suite.py",
        "oracle": "bench/competitive/suites/goose/scripts/oracle.py",
        "workloads": {},
    }
    for workload in WORKLOADS:
        write_workload(workload, fixtures[workload], manifest["workloads"], targets)
    (FIXTURES / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"generated {len(WORKLOADS)} goose workloads; manifest at {FIXTURES / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
