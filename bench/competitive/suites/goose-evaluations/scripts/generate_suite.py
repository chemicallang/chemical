#!/usr/bin/env python3
"""Deterministic fixture + workload scaffolding generator for A1.20 Goose-evaluations.

Generates 4 deterministic synthetic fixtures representing the ninja build graph,
YAML tree, jq-core JSON query and JSON tree evaluations, copies safe-tier
Chemical templates into each workload directory, computes expected stdout via
the independent Python oracle, and writes per-workload bench.toml files with
target bars copied from bench/competitive/targets.json.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SUITE_DIR = HERE.parent
COMPETITIVE = SUITE_DIR.parents[1]
TARGETS_PATH = COMPETITIVE / "targets.json"
TEMPLATES = SUITE_DIR / "templates"
FIXTURES = SUITE_DIR / "fixtures"

sys.path.insert(0, str(HERE))
import oracle  # noqa: E402

WORKLOADS = ["ninja-build-graph", "yaml-tree", "jq-core", "json-tree"]
KERNELS = {
    "ninja-build-graph": "ninja",
    "yaml-tree": "yaml",
    "jq-core": "jq_core",
    "json-tree": "json_tree",
}
JSON_WORKLOADS = {"jq-core", "json-tree"}


class Det:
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

    # ninja-build-graph
    n = 4000
    lines = [
        "rule cc",
        "  command = cc -c $in -o $out",
        "rule link",
        "  command = link $in -o $out",
    ]
    for i in range(n):
        deps = []
        if i > 0:
            deps.append(i - 1)
        if i >= 3:
            deps.append(i - 3)
        if i % 5 == 0 and i > 0:
            deps.append(i // 2)
        dep_txt = "".join(f" obj/t_{d:04d}.o" for d in sorted(set(deps)))
        rule = "link" if (i % 97 == 0) else "cc"
        lines.append(f"build obj/t_{i:04d}.o: {rule} src/s_{i:04d}.c{dep_txt}")
    lines.append(f"default obj/t_{n - 1:04d}.o")
    out["ninja-build-graph"] = ("\n".join(lines) + "\n").encode()

    # yaml-tree
    tiers = ["frontend", "backend", "worker"]
    regions = ["us-east", "eu-west", "ap-south"]
    ylines = [
        "version: 1",
        "name: goose-yaml-fixture",
        "services:",
    ]
    for i in range(500):
        ylines.append(f"  - name: svc_{i:04d}")
        ylines.append(f"    port: {8000 + (i % 1000)}")
        ylines.append(f"    enabled: {'true' if i % 3 != 0 else 'false'}")
        ylines.append("    labels:")
        ylines.append(f"      tier: {tiers[i % len(tiers)]}")
        ylines.append(f"      region: {regions[(i // 3) % len(regions)]}")
        ylines.append(f"      shard: {i % 16}")
    ylines.extend([
        "limits:",
        "  retries: 3",
        "  timeout: 30",
        "  workers: 8",
    ])
    out["yaml-tree"] = ("\n".join(ylines) + "\n").encode()

    # jq-core
    det = Det(0x2003)
    words = ["alpha", "boreal", "cobalt", "delta", "ember", "fjord", "garnet", "harbor"]
    items = []
    for i in range(1400):
        active = (i % 4) != 0
        score = det.range(-20, 121)
        items.append({
            "id": 1000 + i,
            "name": f"{words[i % len(words)]}-{i:04d}",
            "score": score,
            "active": active,
            "tags": [words[(i + j) % len(words)] for j in range(3)],
            "user": {"id": i % 97, "name": f"user-{i % 97:03d}", "level": i % 5},
        })
    jq_doc = {
        "meta": {"generator": "goose-jq-core-fixture", "version": 1},
        "items": items,
        "total": len(items),
    }
    out["jq-core"] = (json.dumps(jq_doc, ensure_ascii=False, separators=(",", ":")) + "\n").encode()

    # json-tree
    det = Det(0x2004)
    records = []
    for i in range(900):
        name = f"record-{i:04d}"
        if i == 0:
            name = 'record-0000 "quoted" \\ slash\nline\ttab caf\u00e9'
        rec = {
            "id": i if i % 9 else -i,
            "name": name,
            "active": (i % 5) != 0,
            "score": det.range(-50, 200),
            "tags": [words[(i + j) % len(words)] for j in range(i % 4)],
            "metrics": {"x": det.range(-1000, 1000), "y": det.range(0, 5000),
                        "ratio": "not-a-float"},
            "nested": {
                "flags": [True, False, None],
                "depth": {"a": {"b": [i % 7, i % 11, {"c": det.range(0, 99)}]}},
            },
            "note": None if i % 7 == 0 else f"note-{i % 23}",
        }
        records.append(rec)
    tree_doc = {
        "meta": {"generator": "goose-json-tree-fixture", "version": 1,
                 "tags": ["json", "tree", "goose"], "ok": True, "missing": None},
        "records": records,
        "summary": {"count": len(records), "checksum_hint": 42},
    }
    out["json-tree"] = (json.dumps(tree_doc, ensure_ascii=False, separators=(",", ":")) + "\n").encode()
    return out


def toml_escape(s: str) -> str:
    return json.dumps(s)


def write_workload(workload: str, fixture_bytes: bytes, manifest: dict, targets: dict) -> None:
    fixture_rel = f"fixtures/{workload}.json" if workload in JSON_WORKLOADS else (
        f"fixtures/{workload}.yaml" if workload == "yaml-tree" else f"fixtures/{workload}.ninja")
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
    kernel = TEMPLATES / "kernels" / f"{KERNELS[workload]}.ch"
    (chem_src / "main.ch").write_text(kernel.read_text())
    app = "goose_eval_" + workload.replace("-", "_")
    imports = ["std", "core", "fs", "path", "environment"]
    if workload in JSON_WORKLOADS:
        imports.append("json")
    mod = f"application {app}\nsource \"src\"\n" + "".join(f"import {m}\n" for m in imports)
    (wdir / "chemical" / "chemical.mod").write_text(mod)

    target = targets["suites"]["goose-evaluations"]["workloads"][workload]
    rec = target.get("recorded", {})
    lines = [
        'schema = "bench-suite.v1"',
        'suite = "goose-evaluations"',
        f'workload = "{workload}"',
        'tier = "exploratory"',
        'workload_tier = "idiomatic-safe"',
        'claim_kind = "perf"',
        f'title = "A1.20 Goose evaluation {workload} (safe Chemical, exploratory)"',
        "runs = 3",
        "warmup = 1",
        'order = "ABBA"',
        "max_load_1m = 0.5",
        "explicit_threads = false",
        f'fixture = "{fixture_rel}"',
        f'fixture_sha256 = "{fixture_sha}"',
        f"fixture_bytes = {len(fixture_bytes)}",
        'fixture_note = "deterministic synthetic representative fixture (not upstream Goose/real-world corpus)"',
        f'expected_stdout_sha256 = "{expected_sha}"',
        f"expected_stdout = {toml_escape(expected.rstrip(chr(10)))}",
        "",
        "[scope]",
        "process_included = true",
        "single_threaded = true",
        'allocator = "glibc via Chemical std vector/string/fs/json; TCC release_fast"',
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
    if "goose_ms" in rec:
        lines.append(f"recorded_goose_ms = {rec.get('goose_ms')}")
    if "expert_rival_ms" in rec:
        lines.append(f"recorded_expert_rival_ms = {rec.get('expert_rival_ms')}")
    if "rival" in rec:
        lines.append(f'recorded_rival = "{rec.get("rival")}"')
    if target.get("loss"):
        lines.append("recorded_goose_loss = true")
    if target.get("note"):
        lines.append(f'note = {toml_escape("targets.json note: " + target.get("note"))}')
    else:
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
        "schema": "chemical-a1.20-goose-evaluations-fixture-manifest.v1",
        "suite": "goose-evaluations",
        "note": "Deterministic synthetic representative fixtures; not upstream Goose/real-world corpora.",
        "generator": "bench/competitive/suites/goose-evaluations/scripts/generate_suite.py",
        "oracle": "bench/competitive/suites/goose-evaluations/scripts/oracle.py",
        "workloads": {},
    }
    for workload in WORKLOADS:
        write_workload(workload, fixtures[workload], manifest["workloads"], targets)
    (FIXTURES / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"generated {len(WORKLOADS)} goose-evaluations workloads; manifest at {FIXTURES / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
