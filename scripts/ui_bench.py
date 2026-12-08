#!/usr/bin/env python3
"""P6.4 UI benchmark plumbing: scene validation, result finalisation, counter
gate, baseline updates, and the markdown/HTML/JSON report.

This module intentionally has no third-party dependencies. It is used by
``scripts/ui-bench.sh`` and can be run directly:

    python3 scripts/ui_bench.py validate-scene
    python3 scripts/ui_bench.py rehash --write
    python3 scripts/ui_bench.py finalize --raw raw.json --out result.json ...
    python3 scripts/ui_bench.py compare --baseline-dir DIR result.json ...
    python3 scripts/ui_bench.py report --results-dir DIR --out-dir DIR
    python3 scripts/ui_bench.py self-test
"""
from __future__ import annotations

import argparse
import contextlib
import datetime as _dt
import hashlib
import html
import io
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENES_DIR = ROOT / "lang/tests/ui_bench/scenes"
BASELINES_DIR = ROOT / "lang/tests/ui_bench/baselines"
RESULTS_SCHEMA = ROOT / "lang/tests/ui_bench/results.schema.json"
COUNTER_TOLERANCE_PERCENT = 2.0
COUNTER_TOLERANCE_ABSOLUTE = {
    "nodes": 1,
    "visited": 1,
    "relaid_out": 1,
    "layout_nodes": 1,
    "commands": 2,
    "glyphs": 4,
    "paint_bytes": 4096,
    "frames": 0,
}


# ---------------------------------------------------------------------------
# Minimal JSON-schema validator (types/required/properties/items/enum/ranges)
# ---------------------------------------------------------------------------
def _is_type(value, name):
    if name == "object":
        return isinstance(value, dict)
    if name == "array":
        return isinstance(value, list)
    if name == "string":
        return isinstance(value, str)
    if name == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if name == "number":
        return (isinstance(value, (int, float)) and not isinstance(value, bool))
    if name == "boolean":
        return isinstance(value, bool)
    if name == "null":
        return value is None
    return True


def validate_schema(value, schema, path="$"):
    errors = []
    typ = schema.get("type")
    types = schema.get("type")
    if types is not None:
        names = types if isinstance(types, list) else [types]
        if not any(_is_type(value, n) for n in names):
            return [f"{path}: expected {'|'.join(names)}, got {type(value).__name__}"]
    if "enum" in schema and value not in schema["enum"]:
        errors.append(f"{path}: not one of {schema['enum']}")
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errors.append(f"{path}: shorter than minLength")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            errors.append(f"{path}: does not match {schema['pattern']}")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            errors.append(f"{path}: below minimum")
        if "exclusiveMinimum" in schema and value <= schema["exclusiveMinimum"]:
            errors.append(f"{path}: not above exclusiveMinimum")
        if "maximum" in schema and value > schema["maximum"]:
            errors.append(f"{path}: above maximum")
    if isinstance(value, dict):
        props = schema.get("properties", {})
        for key in schema.get("required", []):
            if key not in value:
                errors.append(f"{path}: missing required '{key}'")
        if schema.get("additionalProperties") is False:
            for key in value:
                if key not in props:
                    errors.append(f"{path}: unknown field '{key}'")
        for key, sub in props.items():
            if key in value:
                errors.extend(validate_schema(value[key], sub, f"{path}.{key}"))
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errors.append(f"{path}: fewer than minItems")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            errors.append(f"{path}: more than maxItems")
        if "items" in schema:
            for i, item in enumerate(value):
                errors.extend(validate_schema(item, schema["items"], f"{path}[{i}]"))
    return errors


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def dump_json(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


# ---------------------------------------------------------------------------
# Scenes
# ---------------------------------------------------------------------------
def scene_files():
    return sorted(p for p in SCENES_DIR.glob("*.json") if p.name != "schema.json")


def canonical_scene_hash(scene):
    payload = {k: v for k, v in scene.items() if k != "scene_hash"}
    return hashlib.sha256(
        json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest()


def validate_scenes(strict=True):
    schema = load_json(SCENES_DIR / "schema.json")
    problems = []
    names = []
    for path in scene_files():
        data = load_json(path)
        names.append(path.stem)
        errs = validate_schema(data, schema)
        if data.get("name") != path.stem:
            errs.append(f"{path}: scene name '{data.get('name')}' does not match file stem")
        expected = canonical_scene_hash(data)
        if data.get("scene_hash") != expected:
            errs.append(
                f"{path}: scene_hash mismatch (stored {data.get('scene_hash')}, computed {expected}); "
                "run scripts/ui_bench.py rehash --write"
            )
        problems.extend(errs)
    return names, problems


def cmd_validate_scene(_args):
    names, problems = validate_scenes()
    if problems:
        for p in problems:
            print(f"ui-bench: {p}", file=sys.stderr)
        return 1
    print(f"ui-bench: {len(names)} scenes valid: {', '.join(names)}", file=sys.stderr)
    return 0


def cmd_rehash(args):
    for path in scene_files():
        data = load_json(path)
        data["scene_hash"] = canonical_scene_hash(data)
        if args.write:
            dump_json(path, data)
    names, problems = validate_scenes()
    if problems:
        for p in problems:
            print(f"ui-bench: {p}", file=sys.stderr)
        return 1
    print(f"ui-bench: rehashed {len(names)} scenes", file=sys.stderr)
    return 0


def cmd_scene_args(args):
    data = load_json(args.scene)
    values = [
        ("--width", data["viewport"]["width"]),
        ("--height", data["viewport"]["height"]),
        ("--scale", data["scale"]),
        ("--nodes", data["node_count"]),
        ("--frames", data["frames"]),
        ("--warmup", data["warmup_frames"]),
        ("--row-height", data["row_height"]),
        ("--font-px", data["font_px"]),
        ("--text", 1 if data["text"] else 0),
        ("--velocity", data["velocity"]),
        ("--seed", data["seed"]),
        ("--scene-hash", data["scene_hash"]),
    ]
    for key, value in values:
        print(key)
        print(value)
    return 0


# ---------------------------------------------------------------------------
# Metadata and result finalisation
# ---------------------------------------------------------------------------
def git_commit():
    try:
        commit = subprocess.check_output(
            ["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True
        ).strip()
        dirty = bool(
            subprocess.check_output(
                ["git", "-C", str(ROOT), "status", "--porcelain"], text=True
            ).strip()
        )
        return commit, dirty
    except Exception:
        return "", True


def machine_info():
    cpu = ""
    try:
        for line in Path("/proc/cpuinfo").read_text(encoding="utf-8").splitlines():
            if line.lower().startswith("model name"):
                cpu = line.split(":", 1)[1].strip()
                break
    except Exception:
        cpu = platform.processor()
    os_name = f"{platform.system()} {platform.release()} {platform.machine()}"
    fingerprint_src = f"{cpu}|{platform.system()}|{platform.machine()}|{platform.release()}"
    fingerprint = hashlib.sha256(fingerprint_src.encode("utf-8")).hexdigest()[:16]
    return {
        "os": os_name,
        "arch": platform.machine(),
        "cpu": cpu or "unknown",
        "fingerprint": fingerprint,
    }


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def stripped_size(exe):
    try:
        if shutil.which("strip") is None:
            return None
        with tempfile.NamedTemporaryFile(prefix="ui-bench-strip-", delete=False) as tmp:
            tmp_path = tmp.name
        shutil.copy2(exe, tmp_path)
        subprocess.run(["strip", tmp_path], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        size = os.path.getsize(tmp_path)
        os.unlink(tmp_path)
        return size
    except Exception:
        return None


def percentile(sorted_values, p):
    if not sorted_values:
        return None
    n = len(sorted_values)
    rank = int((p / 100.0) * n + 0.999999999)  # nearest-rank, 1-based
    rank = max(1, min(n, rank))
    return sorted_values[rank - 1]


def frame_stats(samples):
    values = sorted(int(x) for x in samples)
    n = len(values)
    return {
        "samples": n,
        "p50": percentile(values, 50),
        "p95": percentile(values, 95),
        "p99": percentile(values, 99),
        "p999": percentile(values, 99.9) if n >= 2000 else None,
        "max": values[-1] if values else None,
        "mean": round(sum(values) / n, 3) if n else None,
    }


def cmd_finalize(args):
    raw = load_json(args.raw)
    samples = raw.get("samples_us", [])
    if not isinstance(samples, list) or not samples:
        print("ui-bench: raw result has no samples", file=sys.stderr)
        return 1
    commit, dirty = git_commit()
    machine = machine_info()
    font_bytes = None
    font_sha = None
    if args.font and Path(args.font).is_file():
        font_bytes = os.path.getsize(args.font)
        font_sha = sha256_file(args.font)
    binary_bytes = os.path.getsize(args.exe) if args.exe and Path(args.exe).is_file() else None
    binary_stripped = stripped_size(args.exe) if args.exe else None
    # The TCC/LLVM outputs are already stripped in release mode; GNU strip can
    # add section metadata and grow such a file. Never report a "stripped" size
    # larger than the measured binary.
    if binary_bytes is not None and binary_stripped is not None and binary_stripped > binary_bytes:
        binary_stripped = binary_bytes
    result = {
        "schema": 1,
        "scenario": raw["scenario"],
        "profile": args.profile,
        "backend": args.backend,
        "build": args.build,
        "renderer": raw.get("renderer", "cpu"),
        "scene_hash": raw["scene_hash"],
        "frames": raw["frames"],
        "warmup_frames": raw["warmup_frames"],
        "run_total_us": raw.get("run_total_us"),
        "samples_us": [int(x) for x in samples],
        "frame_us": frame_stats(samples),
        "counters": raw["counters"],
        "scene": raw["scene"],
        "machine": machine,
        "commit": commit,
        "dirty": dirty,
        "generated_at": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "binary_bytes": binary_bytes,
        "binary_stripped_bytes": binary_stripped,
        "font_bytes": font_bytes,
        "font_sha256": font_sha,
        "wasm_bytes": None,
        "wasm_note": "not measured: no WASM backend in P6.4",
        "runner": raw.get("runner", "ui_bench/1"),
    }
    schema = load_json(RESULTS_SCHEMA)
    errs = validate_schema(result, schema)
    if errs:
        for e in errs:
            print(f"ui-bench: result schema: {e}", file=sys.stderr)
        return 1
    dump_json(args.out, result)
    return 0


# ---------------------------------------------------------------------------
# Counter gate / baseline update
# ---------------------------------------------------------------------------
def tolerance_for(baseline):
    tol = baseline.get("tolerance", {}) if isinstance(baseline, dict) else {}
    percent = float(tol.get("percent", COUNTER_TOLERANCE_PERCENT))
    absolute = dict(COUNTER_TOLERANCE_ABSOLUTE)
    absolute.update({k: int(v) for k, v in tol.get("absolute", {}).items()})
    return percent, absolute


def baseline_path_for(baseline_dir, profile):
    return Path(baseline_dir) / f"{profile}.json"


def compare_one(baseline, result, percent, absolute):
    scenario = result["scenario"]
    entry = baseline.get("scenes", {}).get(scenario)
    failures = []
    deltas = []
    if entry is None:
        return [f"{scenario}: no baseline entry"], deltas
    if entry.get("scene_hash") != result.get("scene_hash"):
        failures.append(
            f"{scenario}: scene hash changed (baseline {entry.get('scene_hash')}, "
            f"candidate {result.get('scene_hash')})"
        )
    base_counters = entry.get("counters", {})
    cand_counters = result.get("counters", {})
    for key, base_value in base_counters.items():
        # `frames` records the runtime frame budget (warmup + samples), not a
        # performance counter; a longer nightly wall-clock run must not fail the
        # counter gate.
        if key == "frames":
            continue
        if not isinstance(base_value, (int, float)) or isinstance(base_value, bool):
            continue
        cand_value = cand_counters.get(key)
        if not isinstance(cand_value, (int, float)) or isinstance(cand_value, bool):
            failures.append(f"{scenario}: counter '{key}' missing from candidate")
            deltas.append(
                {"scenario": scenario, "counter": key, "baseline": base_value,
                 "candidate": cand_value, "delta_pct": None, "allowed": None,
                 "status": "missing"}
            )
            continue
        allowed = max(float(base_value) * (1.0 + percent / 100.0), float(base_value) + absolute.get(key, 0))
        status = "ok" if cand_value <= allowed else "regression"
        if status == "regression":
            failures.append(
                f"{scenario}: counter '{key}' regressed: baseline {base_value}, "
                f"candidate {cand_value}, allowed {allowed:.3f}"
            )
        delta = None if base_value == 0 else round((cand_value - base_value) * 100.0 / base_value, 3)
        deltas.append(
            {"scenario": scenario, "counter": key, "baseline": base_value,
             "candidate": cand_value, "delta_pct": delta,
             "allowed": round(allowed, 3), "status": status}
        )
    return failures, deltas


def load_baseline_for(result, args):
    if args.baseline:
        return Path(args.baseline)
    return baseline_path_for(args.baseline_dir, result["profile"])


def cmd_compare(args):
    percent = COUNTER_TOLERANCE_PERCENT
    absolute = dict(COUNTER_TOLERANCE_ABSOLUTE)
    results = []
    schema = load_json(RESULTS_SCHEMA)
    for path in args.results:
        try:
            data = load_json(path)
        except Exception as exc:
            print(f"ui-bench: cannot read result {path}: {exc}", file=sys.stderr)
            return 1
        errs = validate_schema(data, schema)
        if errs:
            for err in errs:
                print(f"ui-bench: result schema {path}: {err}", file=sys.stderr)
            return 1
        results.append(data)
    verdicts = []
    failures = []
    all_deltas = []
    missing_baselines = []
    for result in results:
        bpath = load_baseline_for(result, args)
        if not bpath.is_file():
            missing_baselines.append(str(bpath))
            failures.append(f"{result['profile']}: no baseline at {bpath}")
            verdicts.append({"profile": result["profile"], "status": "no-baseline"})
            continue
        baseline = load_json(bpath)
        p, a = tolerance_for(baseline)
        percent, absolute = p, a
        if baseline.get("profile") and baseline["profile"] != result["profile"]:
            failures.append(
                f"{result['profile']}: baseline profile mismatch ({baseline['profile']})"
            )
        f, deltas = compare_one(baseline, result, percent, absolute)
        all_deltas.extend(
            [{**d, "profile": result["profile"], "backend": result.get("backend", "")} for d in deltas]
        )
        failures.extend([f"{result['profile']}: {x}" for x in f])
        verdicts.append(
            {"profile": result["profile"], "scenario": result["scenario"],
             "status": "fail" if f else "pass", "failures": f}
        )
    if args.json:
        print(json.dumps({"status": "fail" if failures else "pass",
                          "tolerance_percent": percent,
                          "results": verdicts,
                          "failures": failures,
                          "deltas": all_deltas}, sort_keys=True))
    else:
        if results:
            print_summary_table(results, all_deltas)
        for f in failures:
            print(f"ui-bench: GATE FAIL: {f}", file=sys.stderr)
        if not failures:
            print(f"ui-bench: counter gate PASS ({len(results)} result(s), {percent:g}% tolerance)", file=sys.stderr)
    if missing_baselines and not any(Path(p).is_file() for p in missing_baselines):
        return 3
    return 1 if failures else 0


def cmd_update_baseline(args):
    if not args.approved:
        print("ui-bench: baseline update requires --approved (CHEMICAL_UI_UPDATE_BASELINE=1)", file=sys.stderr)
        return 2
    results = [load_json(p) for p in args.results]
    if not results:
        print("ui-bench: no results to write", file=sys.stderr)
        return 1
    profiles = {r["profile"] for r in results}
    if len(profiles) != 1:
        print("ui-bench: update-baseline needs exactly one profile per invocation", file=sys.stderr)
        return 2
    profile = results[0]["profile"]
    path = Path(args.baseline) if args.baseline else baseline_path_for(args.baseline_dir, profile)
    baseline = load_json(path) if path.is_file() else {
        "schema": 1, "profile": profile, "platform": "linux-x86_64",
    }
    baseline.setdefault("scenes", {})
    tolerance = {
        "percent": COUNTER_TOLERANCE_PERCENT,
        "absolute": dict(COUNTER_TOLERANCE_ABSOLUTE),
    }
    baseline["tolerance"] = tolerance
    baseline["profile"] = profile
    baseline["backend"] = results[0].get("backend")
    baseline["build"] = results[0].get("build")
    machine = machine_info()
    baseline["machine"] = machine
    baseline["machine_fingerprint"] = machine["fingerprint"]
    baseline["generated_at"] = _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    commit, dirty = git_commit()
    baseline["commit"] = commit
    baseline["dirty"] = dirty
    for result in results:
        baseline["scenes"][result["scenario"]] = {
            "scene_hash": result["scene_hash"],
            "frames": result["frames"],
            "warmup_frames": result["warmup_frames"],
            "counters": result["counters"],
        }
    dump_json(path, baseline)
    print(f"ui-bench: updated baseline {path}", file=sys.stderr)
    return 0


def print_summary_table(results, deltas):
    rows = []
    by_scenario = {}
    for d in deltas:
        by_scenario.setdefault((d["scenario"], d.get("backend", "")), []).append(d)
    for r in results:
        key = (r["scenario"], r.get("backend", ""))
        ds = by_scenario.get(key, [])
        status = "PASS"
        if not ds:
            status = "NO-BASE"
        elif any(x["status"] != "ok" for x in ds):
            status = "FAIL"
        fr = r.get("frame_us", {})
        rows.append(
            [
                r["scenario"],
                r.get("backend", "?"),
                r.get("build", "?"),
                str(r.get("frames", "")),
                _fmt_num(fr.get("p50")),
                _fmt_num(fr.get("p95")),
                _fmt_num(fr.get("p99")),
                str(r.get("counters", {}).get("nodes", "")),
                str(r.get("counters", {}).get("commands", "")),
                status,
            ]
        )
    headers = ["scenario", "backend", "build", "frames", "p50 us", "p95 us", "p99 us", "nodes", "commands", "gate"]
    widths = [max(len(str(h)), *(len(str(row[i])) for row in rows)) for i, h in enumerate(headers)]
    line = "  ".join(str(h).ljust(widths[i]) for i, h in enumerate(headers))
    print(line)
    print("  ".join("-" * w for w in widths))
    for row in rows:
        print("  ".join(str(row[i]).ljust(widths[i]) for i in range(len(headers))))


def _fmt_num(value):
    if value is None:
        return "-"
    return f"{value:.0f}"


# ---------------------------------------------------------------------------
# Report generator
# ---------------------------------------------------------------------------
def counter_deltas_for(result, baseline, percent, absolute):
    entry = (baseline or {}).get("scenes", {}).get(result["scenario"])
    if entry is None:
        return []
    _, deltas = compare_one(baseline, result, percent, absolute)
    return deltas


def cmd_report(args):
    results_dir = Path(args.results_dir)
    result_paths = sorted(results_dir.rglob("*.json"))
    results = []
    for path in result_paths:
        try:
            data = load_json(path)
        except Exception:
            continue
        if data.get("schema") == 1 and "scenario" in data and "counters" in data:
            data["_path"] = str(path)
            results.append(data)
    if not results:
        print(f"ui-bench: no result JSON under {results_dir}", file=sys.stderr)
        return 1
    baseline_dir = Path(args.baseline_dir)
    baselines = {}
    deltas = []
    for result in results:
        bpath = baseline_path_for(baseline_dir, result["profile"])
        if bpath.is_file():
            baseline = load_json(bpath)
            baselines[result["profile"]] = baseline
            p, a = tolerance_for(baseline)
            deltas.extend(
                [{**d, "profile": result["profile"], "backend": result.get("backend", "")}
                 for d in counter_deltas_for(result, baseline, p, a)]
            )
    machine = machine_info()
    commit, dirty = git_commit()
    profiles = sorted({r["profile"] for r in results})
    report = {
        "schema": 1,
        "title": args.title,
        "generated_at": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "commit": commit,
        "dirty": dirty,
        "machine": machine,
        "profiles": profiles,
        "results": [{k: v for k, v in r.items() if k != "_path"} for r in results],
        "counter_deltas": deltas,
        "limits": [
            "CPU headless rasterizer only; no GPU claim.",
            "No WASM backend or WASM bundle was measured.",
            "font_bytes is the pinned test font asset used for deterministic text, not an embedded app font.",
            "Wall-clock timings are machine-specific and are not the CI counter gate.",
        ],
    }
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    dump_json(out_dir / "report.json", report)
    (out_dir / "report.md").write_text(render_markdown(report), encoding="utf-8")
    (out_dir / "report.html").write_text(render_html(report), encoding="utf-8")
    print(f"ui-bench: report written to {out_dir}/report.{{md,html,json}}", file=sys.stderr)
    return 0


def _scenario_rows(report):
    rows = []
    for r in sorted(report["results"], key=lambda x: (x["profile"], x["scenario"])):
        fr = r.get("frame_us", {})
        rows.append(
            {
                "scenario": r["scenario"],
                "profile": r["profile"],
                "backend": r.get("backend", ""),
                "build": r.get("build", ""),
                "frames": r.get("frames", ""),
                "p50": fr.get("p50"),
                "p95": fr.get("p95"),
                "p99": fr.get("p99"),
                "p999": fr.get("p999"),
                "max": fr.get("max"),
                "nodes": r.get("counters", {}).get("nodes"),
                "commands": r.get("counters", {}).get("commands"),
                "glyphs": r.get("counters", {}).get("glyphs"),
                "binary": r.get("binary_stripped_bytes") or r.get("binary_bytes"),
                "font": r.get("font_bytes"),
                "wasm": r.get("wasm_bytes"),
                "hash": r.get("scene_hash", "")[:12],
            }
        )
    return rows


def render_markdown(report):
    rows = _scenario_rows(report)
    lines = []
    lines.append(f"# {report['title']}")
    lines.append("")
    lines.append(f"**Generated:** {report['generated_at']}  ")
    lines.append(f"**Commit:** `{report['commit']}`{' (dirty)' if report['dirty'] else ''}  ")
    lines.append(
        f"**Machine:** {report['machine']['cpu']} · {report['machine']['os']} "
        f"(fingerprint `{report['machine']['fingerprint']}`)  "
    )
    lines.append(f"**Profiles:** {', '.join(report['profiles'])}")
    lines.append("")
    lines.append("## Scenarios")
    lines.append("")
    lines.append("| Scenario | Profile | Backend | Build | Frames | p50 µs | p95 µs | p99 µs | Max µs | Nodes | Commands | Glyphs | Binary B | Font B | WASM B | Hash |")
    lines.append("|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|")
    for r in rows:
        lines.append(
            "| {scenario} | {profile} | {backend} | {build} | {frames} | {p50} | {p95} | {p99} | {max} | {nodes} | {commands} | {glyphs} | {binary} | {font} | {wasm} | `{hash}` |".format(
                **{**r, "p50": _fmt_num(r["p50"]), "p95": _fmt_num(r["p95"]),
                   "p99": _fmt_num(r["p99"]), "max": _fmt_num(r["max"]),
                   "binary": r["binary"] if r["binary"] is not None else "n/a",
                   "font": r["font"] if r["font"] is not None else "n/a",
                   "wasm": r["wasm"] if r["wasm"] is not None else "n/a"}
            )
        )
    lines.append("")
    lines.append("p99.9 is reported only for ≥2000 samples; otherwise the JSON has `p999: null` and the table omits it.")
    lines.append("")
    lines.append("## Counter deltas")
    lines.append("")
    if report["counter_deltas"]:
        lines.append("| Profile | Scenario | Counter | Baseline | Candidate | Δ% | Allowed | Status |")
        lines.append("|---|---|---|---:|---:|---:|---:|---|")
        for d in report["counter_deltas"]:
            delta = "n/a" if d.get("delta_pct") is None else f"{d['delta_pct']:+.3f}%"
            lines.append(
                f"| {d['profile']} | {d['scenario']} | {d['counter']} | {d['baseline']} | "
                f"{d['candidate']} | {delta} | {d.get('allowed', 'n/a')} | {d['status']} |"
            )
    else:
        lines.append("No committed counter baseline was found for these profiles; counter deltas are unavailable.")
    lines.append("")
    lines.append("## Limits and honesty")
    lines.append("")
    for limit in report["limits"]:
        lines.append(f"- {limit}")
    lines.append("")
    lines.append("TCC/LLVM frame times above are full `run_headless` frames: view → reconcile → layout → display → paint → raster. ")
    lines.append("They include the CPU rasterizer and the scene's canvas paint. They are wall-clock samples, not synthetic counters.")
    lines.append("")
    return "\n".join(lines)


def render_html(report):
    rows = _scenario_rows(report)
    def esc(v):
        return html.escape("" if v is None else str(v))
    body = []
    body.append("<!doctype html><html><head><meta charset='utf-8'>")
    body.append(f"<title>{esc(report['title'])}</title>")
    body.append(
        "<style>body{font-family:system-ui,sans-serif;max-width:1300px;margin:2rem auto;padding:0 1rem;color:#111}"
        "table{border-collapse:collapse;width:100%;margin:1rem 0;font-size:.9rem}"
        "th,td{border:1px solid #ccc;padding:.35rem .5rem;text-align:right}"
        "th:first-child,td:first-child,th:nth-child(2),td:nth-child(2){text-align:left}"
        "th{background:#f3f4f6}code{background:#f3f4f6;padding:.1rem .25rem;border-radius:4px}"
        ".pass{color:#166534}.fail,.regression{color:#991b1b;font-weight:600}</style></head><body>"
    )
    body.append(f"<h1>{esc(report['title'])}</h1>")
    body.append(
        f"<p><strong>Generated:</strong> {esc(report['generated_at'])}<br>"
        f"<strong>Commit:</strong> <code>{esc(report['commit'])}</code>{' (dirty)' if report['dirty'] else ''}<br>"
        f"<strong>Machine:</strong> {esc(report['machine']['cpu'])} · {esc(report['machine']['os'])} "
        f"(fingerprint <code>{esc(report['machine']['fingerprint'])}</code>)<br>"
        f"<strong>Profiles:</strong> {esc(', '.join(report['profiles']))}</p>"
    )
    body.append("<h2>Scenarios</h2><table><thead><tr>")
    headers = ["Scenario", "Profile", "Backend", "Build", "Frames", "p50 µs", "p95 µs",
               "p99 µs", "Max µs", "Nodes", "Commands", "Glyphs", "Binary B", "Font B", "WASM B", "Hash"]
    for h in headers:
        body.append(f"<th>{esc(h)}</th>")
    body.append("</tr></thead><tbody>")
    for r in rows:
        body.append("<tr>")
        vals = [r["scenario"], r["profile"], r["backend"], r["build"], r["frames"],
                _fmt_num(r["p50"]), _fmt_num(r["p95"]), _fmt_num(r["p99"]), _fmt_num(r["max"]),
                r["nodes"], r["commands"], r["glyphs"],
                r["binary"] if r["binary"] is not None else "n/a",
                r["font"] if r["font"] is not None else "n/a",
                r["wasm"] if r["wasm"] is not None else "n/a",
                f"`{r['hash']}`"]
        for v in vals:
            body.append(f"<td>{esc(v)}</td>")
        body.append("</tr>")
    body.append("</tbody></table>")
    body.append("<h2>Counter deltas</h2>")
    if report["counter_deltas"]:
        body.append("<table><thead><tr><th>Profile</th><th>Scenario</th><th>Counter</th>"
                    "<th>Baseline</th><th>Candidate</th><th>Δ%</th><th>Allowed</th><th>Status</th></tr></thead><tbody>")
        for d in report["counter_deltas"]:
            delta = "n/a" if d.get("delta_pct") is None else f"{d['delta_pct']:+.3f}%"
            body.append(
                f"<tr><td>{esc(d['profile'])}</td><td>{esc(d['scenario'])}</td>"
                f"<td>{esc(d['counter'])}</td><td>{esc(d['baseline'])}</td>"
                f"<td>{esc(d['candidate'])}</td><td>{esc(delta)}</td>"
                f"<td>{esc(d.get('allowed', 'n/a'))}</td>"
                f"<td class='{esc(d['status'])}'>{esc(d['status'])}</td></tr>"
            )
        body.append("</tbody></table>")
    else:
        body.append("<p>No committed counter baseline was found for these profiles.</p>")
    body.append("<h2>Limits and honesty</h2><ul>")
    for limit in report["limits"]:
        body.append(f"<li>{esc(limit)}</li>")
    body.append("</ul>")
    body.append("<p>TCC/LLVM frame times are full <code>run_headless</code> frames: "
                "view → reconcile → layout → display → paint → raster.</p>")
    body.append("</body></html>")
    return "\n".join(body)


# ---------------------------------------------------------------------------
# Self-test (gate logic, schema, report)
# ---------------------------------------------------------------------------
def _sample_result(scenario="static-1k", counters=None, scene_hash="a" * 64, samples=None, profile="debug_quick-tcc-linux-x86_64"):
    if counters is None:
        counters = {"nodes": 10, "visited": 10, "relaid_out": 10, "layout_nodes": 10,
                    "commands": 20, "glyphs": 0, "paint_bytes": 1000, "frames": 5}
    if samples is None:
        samples = [100, 110, 120, 130, 140]
    return {
        "schema": 1, "scenario": scenario, "profile": profile, "backend": "tcc",
        "build": "debug_quick", "renderer": "cpu", "scene_hash": scene_hash,
        "frames": 5, "warmup_frames": 1, "run_total_us": 1000,
        "samples_us": samples, "frame_us": frame_stats(samples),
        "counters": counters,
        "scene": {"width": 100, "height": 100, "scale": 1.0, "node_count": 10,
                  "row_height": 0.0, "font_px": 0, "text": False, "velocity": 0.0, "seed": 0},
        "machine": {"os": "test", "arch": "x", "cpu": "test", "fingerprint": "test"},
        "commit": "test", "dirty": False, "generated_at": "2026-01-01T00:00:00Z",
        "binary_bytes": 100, "binary_stripped_bytes": 90, "font_bytes": 10,
        "font_sha256": "b" * 64, "wasm_bytes": None, "wasm_note": "not measured",
        "runner": "ui_bench/1",
    }


def cmd_self_test(_args):
    checks = 0
    def silent(fn, *fn_args):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return fn(*fn_args)
    def ok(cond, label):
        nonlocal checks
        checks += 1
        if not cond:
            raise AssertionError(label)

    names, problems = validate_scenes()
    ok(not problems, "committed scenes validate and rehash")
    ok(len(names) >= 7, "all P6.4 scenes present")
    schema = load_json(RESULTS_SCHEMA)
    ok(not validate_schema(_sample_result(), schema), "valid result passes schema")
    bad = _sample_result()
    bad["counters"]["nodes"] = "many"
    ok(bool(validate_schema(bad, schema)), "invalid result fails schema")

    with tempfile.TemporaryDirectory(prefix="ui-bench-selftest-") as td:
        td = Path(td)
        result = _sample_result()
        baseline = {
            "schema": 1, "profile": result["profile"], "platform": "linux-x86_64",
            "tolerance": {"percent": 2.0, "absolute": dict(COUNTER_TOLERANCE_ABSOLUTE)},
            "scenes": {"static-1k": {"scene_hash": result["scene_hash"],
                                     "counters": dict(result["counters"])}},
        }
        bpath = td / "baseline.json"
        rpath = td / "result.json"
        dump_json(bpath, baseline)
        dump_json(rpath, result)

        clean_failures, _ = compare_one(baseline, result, 2.0, dict(COUNTER_TOLERANCE_ABSOLUTE))
        ok(not clean_failures, "clean result passes counter gate")

        regressed = json.loads(json.dumps(result))
        regressed["counters"]["commands"] = int(regressed["counters"]["commands"] * 1.05) + 3
        regressed["counters"]["nodes"] = regressed["counters"]["nodes"] + 2
        failures, _ = compare_one(baseline, regressed, 2.0, dict(COUNTER_TOLERANCE_ABSOLUTE))
        ok(bool(failures), "tampered/regressed result fails counter gate")

        tampered = json.loads(json.dumps(result))
        tampered["scene_hash"] = "c" * 64
        failures, _ = compare_one(baseline, tampered, 2.0, dict(COUNTER_TOLERANCE_ABSOLUTE))
        ok(bool(failures), "scene-hash change fails gate")

        # compare command exit codes: clean 0, regression 1, missing baseline 3
        ns = argparse.Namespace(baseline=str(bpath), baseline_dir=str(td / "none"),
                                results=[str(rpath)], json=True)
        ok(silent(cmd_compare, ns) == 0, "compare exits 0 on clean")
        dump_json(rpath, regressed)
        ok(silent(cmd_compare, ns) == 1, "compare exits 1 on regression")
        ns2 = argparse.Namespace(baseline=None, baseline_dir=str(td / "none"),
                                 results=[str(rpath)], json=True)
        ok(silent(cmd_compare, ns2) == 3, "compare exits 3 without baseline")

        # baseline update requires explicit approval
        ns3 = argparse.Namespace(approved=False, baseline=None, baseline_dir=str(td),
                                 results=[str(rpath)])
        ok(silent(cmd_update_baseline, ns3) == 2, "baseline update refuses without approval")
        ns4 = argparse.Namespace(approved=True, baseline=str(bpath), baseline_dir=str(td),
                                 results=[str(rpath)])
        ok(silent(cmd_update_baseline, ns4) == 0, "baseline update works when approved")
        ok(load_json(bpath)["scenes"]["static-1k"]["counters"] == regressed["counters"],
           "baseline update writes counters")

        # report generation
        results_dir = td / "results"
        out_dir = td / "report"
        dump_json(results_dir / "r.json", result)
        ns5 = argparse.Namespace(results_dir=str(results_dir), baseline_dir=str(td),
                                 out_dir=str(out_dir), title="Self test")
        ok(silent(cmd_report, ns5) == 0, "report generation succeeds")
        ok((out_dir / "report.md").stat().st_size > 200, "markdown report non-empty")
        ok((out_dir / "report.html").stat().st_size > 200, "html report non-empty")
        ok(load_json(out_dir / "report.json")["schema"] == 1, "report json schema marker")

    print(f"ui-bench self-test: PASS ({checks} checks)", file=sys.stderr)
    return 0


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def build_parser():
    parser = argparse.ArgumentParser(prog="ui_bench.py")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("validate-scene")
    p.set_defaults(func=cmd_validate_scene)

    p = sub.add_parser("rehash")
    p.add_argument("--write", action="store_true")
    p.set_defaults(func=cmd_rehash)

    p = sub.add_parser("scene-args")
    p.add_argument("--scene", required=True)
    p.set_defaults(func=cmd_scene_args)

    p = sub.add_parser("finalize")
    p.add_argument("--raw", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--profile", required=True)
    p.add_argument("--backend", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--exe", required=True)
    p.add_argument("--font", default="")
    p.set_defaults(func=cmd_finalize)

    p = sub.add_parser("compare")
    p.add_argument("--baseline", default="")
    p.add_argument("--baseline-dir", default=str(BASELINES_DIR))
    p.add_argument("--json", action="store_true")
    p.add_argument("results", nargs="+")
    p.set_defaults(func=cmd_compare)

    p = sub.add_parser("update-baseline")
    p.add_argument("--approved", action="store_true")
    p.add_argument("--baseline", default="")
    p.add_argument("--baseline-dir", default=str(BASELINES_DIR))
    p.add_argument("results", nargs="+")
    p.set_defaults(func=cmd_update_baseline)

    p = sub.add_parser("report")
    p.add_argument("--results-dir", required=True)
    p.add_argument("--baseline-dir", default=str(BASELINES_DIR))
    p.add_argument("--out-dir", required=True)
    p.add_argument("--title", default="Chemical UI benchmark report (P6.4)")
    p.set_defaults(func=cmd_report)

    p = sub.add_parser("self-test")
    p.set_defaults(func=cmd_self_test)
    return parser


def main(argv=None):
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
