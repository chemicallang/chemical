#!/usr/bin/env python3
"""Run the Release A pre-A compatibility corpus with a Chemical TCCCompiler.

This is an exploratory source/observable-behavior compatibility checker, not a
claim-grade benchmark. It compiles each self-contained program in an isolated
copy of its source tree with ``--mode debug_quick --no-cache``, runs the built
program, records return codes and stdout/stderr SHA-256 digests, and can compare
a baseline compiler result against a current compiler result.

Primary usage:
    python3 run.py --compiler /path/to/TCCCompiler \
        --out results/current.json

    python3 run.py --compiler /path/to/current/TCCCompiler \
        --baseline-compiler /path/to/baseline/TCCCompiler \
        --out results/compare.json

    python3 run.py --compare-results baseline.json current.json \
        --out results/comparison.json

Only Python 3 stdlib is used. No files are written into the corpus source tree
except the optional ``--out`` result path.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

SCHEMA_RESULT = "chemical.compat-corpus.result.v1"
SCHEMA_COMPARISON = "chemical.compat-corpus.comparison.v1"
HERE = Path(__file__).resolve().parent
PROGRAMS_DIR = HERE / "programs"

DEFAULT_WORK_DIR = Path(os.environ.get("CHEM_COMPAT_WORK_DIR", "/var/tmp/chem-work-compat"))


def utc_now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_sha256(path: Path) -> str:
    entries: list[list[str]] = []
    for p in sorted(path.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(path).as_posix()
        if rel == "build" or rel.startswith("build/"):
            continue
        entries.append([rel, sha256_file(p)])
    payload = json.dumps(entries, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return sha256_bytes(payload.encode("utf-8"))


def clean_env(workroot: Path) -> dict[str, str]:
    env = {}
    for key, value in os.environ.items():
        # Keep default semantics: inherited CHEM_* toggles must not alter the
        # compiler or generated program behavior.
        if key.startswith("CHEM_"):
            continue
        env[key] = value
    env.update({
        "LC_ALL": "C",
        "LANG": "C",
        "TZ": "UTC",
        "HOME": str(workroot),
        "TMPDIR": str(workroot / "tmp"),
    })
    return env


def mkdir_work_root(base: Path, prefix: str, keep: bool) -> Path:
    base.mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix=prefix, dir=str(base)))


def discover_programs(selected: list[str] | None) -> list[Path]:
    if not PROGRAMS_DIR.is_dir():
        raise SystemExit(f"programs directory missing: {PROGRAMS_DIR}")
    found = sorted(p for p in PROGRAMS_DIR.iterdir()
                   if p.is_dir() and (p / "chemical.mod").is_file())
    if not found:
        raise SystemExit(f"no programs with chemical.mod under {PROGRAMS_DIR}")
    if selected:
        wanted = set(selected)
        names = {p.name for p in found}
        unknown = sorted(wanted - names)
        if unknown:
            raise SystemExit(f"unknown program(s): {', '.join(unknown)}")
        found = [p for p in found if p.name in wanted]
    return found


def compiler_info(compiler: Path) -> dict[str, Any]:
    compiler = compiler.expanduser().resolve()
    if not compiler.is_file():
        raise SystemExit(f"compiler not found: {compiler}")
    if not os.access(compiler, os.X_OK):
        raise SystemExit(f"compiler not executable: {compiler}")
    return {
        "path": str(compiler),
        "sha256": sha256_file(compiler),
        "size_bytes": compiler.stat().st_size,
    }


def capture_process(cmd: list[str], cwd: Path, env: dict[str, str],
                    timeout: float) -> dict[str, Any]:
    try:
        proc = subprocess.run(
            cmd,
            cwd=str(cwd),
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout,
            check=False,
        )
        return {
            "returncode": proc.returncode,
            "timed_out": False,
            "stdout_bytes": len(proc.stdout),
            "stderr_bytes": len(proc.stderr),
            "stdout_sha256": sha256_bytes(proc.stdout),
            "stderr_sha256": sha256_bytes(proc.stderr),
        }
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout or b""
        err = exc.stderr or b""
        return {
            "returncode": None,
            "timed_out": True,
            "stdout_bytes": len(out),
            "stderr_bytes": len(err),
            "stdout_sha256": sha256_bytes(out),
            "stderr_sha256": sha256_bytes(err),
        }


def run_one_program(program_dir: Path, compiler: Path, run_root: Path,
                    mode: str, compile_timeout: float, run_timeout: float,
                    res_dir: Path | None) -> dict[str, Any]:
    name = program_dir.name
    source_sha = tree_sha256(program_dir)
    project = run_root / "projects" / name
    project.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(program_dir, project)
    bin_dir = run_root / "bin"
    bin_dir.mkdir(parents=True, exist_ok=True)
    out_bin = bin_dir / name
    tmp_dir = run_root / "tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    env = clean_env(run_root)

    mod_path = project / "chemical.mod"
    cmd = [
        str(compiler),
        str(mod_path),
        "-o", str(out_bin),
        "--mode", mode,
        "--no-cache",
    ]
    if res_dir is not None:
        cmd.extend(["--res", str(res_dir)])

    compile_res = capture_process(cmd, project, env, compile_timeout)
    result: dict[str, Any] = {
        "name": name,
        "source_sha256": source_sha,
        "compile": compile_res,
        "run": None,
        "status": "compile_failed",
    }

    if compile_res["returncode"] == 0 and not compile_res["timed_out"] and out_bin.is_file():
        run_res = capture_process([str(out_bin)], project, env, run_timeout)
        result["run"] = run_res
        if run_res["timed_out"]:
            result["status"] = "run_timeout"
        elif run_res["returncode"] != 0:
            result["status"] = "run_failed"
        else:
            result["status"] = "ok"
    elif compile_res["timed_out"]:
        result["status"] = "compile_timeout"
    return result


def run_suite(compiler: Path, programs: list[Path], work_dir: Path,
              mode: str, compile_timeout: float, run_timeout: float,
              res_dir: Path | None, keep_work: bool, label: str) -> dict[str, Any]:
    info = compiler_info(compiler)
    root = mkdir_work_root(work_dir, f"compat-{label}-", keep_work)
    try:
        results = []
        for program_dir in programs:
            results.append(run_one_program(
                program_dir, Path(info["path"]), root, mode,
                compile_timeout, run_timeout, res_dir,
            ))
        statuses = [r["status"] for r in results]
        summary = {
            "program_count": len(results),
            "ok": statuses.count("ok"),
            "compile_ok": sum(1 for r in results
                              if r["compile"]["returncode"] == 0
                              and not r["compile"]["timed_out"]),
            "compile_failed": sum(1 for s in statuses
                                  if s in ("compile_failed", "compile_timeout")),
            "run_failed": sum(1 for s in statuses
                              if s in ("run_failed", "run_timeout")),
        }
        return {
            "schema": SCHEMA_RESULT,
            "kind": "exploratory-compat-corpus",
            "claim": False,
            "generated_at": utc_now(),
            "mode": mode,
            "flags": ["--no-cache", f"--mode {mode}"],
            "corpus": {
                "path": str(HERE),
                "source_tree_sha256": tree_sha256(HERE / "programs"),
                "program_count": len(programs),
                "programs": [p.name for p in programs],
            },
            "compiler": info,
            "programs": results,
            "summary": summary,
        }
    finally:
        if keep_work:
            print(f"[run.py] kept work root: {root}", file=sys.stderr)
        else:
            shutil.rmtree(root, ignore_errors=True)


def result_by_name(result: dict[str, Any]) -> dict[str, dict[str, Any]]:
    return {entry["name"]: entry for entry in result.get("programs", [])}


def compare_results(baseline: dict[str, Any], current: dict[str, Any]) -> dict[str, Any]:
    base_map = result_by_name(baseline)
    cur_map = result_by_name(current)
    names = sorted(set(base_map) | set(cur_map))
    mismatches: list[dict[str, Any]] = []
    exceptions: list[dict[str, Any]] = []
    per_program: dict[str, Any] = {}

    def add_mismatch(program: str, field: str, base_val: Any, cur_val: Any) -> None:
        mismatches.append({
            "program": program,
            "field": field,
            "baseline": base_val,
            "current": cur_val,
        })

    for name in names:
        b = base_map.get(name)
        c = cur_map.get(name)
        entry: dict[str, Any] = {
            "baseline_status": b.get("status") if b else "missing",
            "current_status": c.get("status") if c else "missing",
            "mismatches": [],
            "exceptions": [],
        }
        if b is None or c is None:
            side = "baseline" if b is None else "current"
            msg = f"program missing from {side} result"
            entry["exceptions"].append({"kind": "missing_program", "detail": msg})
            exceptions.append({"program": name, "kind": "missing_program", "detail": msg})
            entry["status"] = "exception"
            per_program[name] = entry
            continue

        # Source must be identical across the two runs.
        if b.get("source_sha256") != c.get("source_sha256"):
            add_mismatch(name, "source_sha256", b.get("source_sha256"), c.get("source_sha256"))
            entry["mismatches"].append("source_sha256")

        # Compile status is observable compatibility; compiler warning text is
        # deliberately not compared (paths/warnings may differ legitimately).
        b_compile = b.get("compile") or {}
        c_compile = c.get("compile") or {}
        for field in ("returncode", "timed_out"):
            if b_compile.get(field) != c_compile.get(field):
                add_mismatch(name, f"compile.{field}", b_compile.get(field), c_compile.get(field))
                entry["mismatches"].append(f"compile.{field}")

        # Non-zero/absent run exceptions are always reported even if both sides
        # fail identically; the corpus is expected to run cleanly.
        for side_label, side in (("baseline", b), ("current", c)):
            status = side.get("status")
            if status == "compile_failed":
                exceptions.append({
                    "program": name,
                    "side": side_label,
                    "kind": "compile_failed",
                    "detail": f"compiler exit code {side.get('compile', {}).get('returncode')}",
                })
            elif status == "compile_timeout":
                exceptions.append({
                    "program": name,
                    "side": side_label,
                    "kind": "compile_timeout",
                    "detail": "compiler timed out",
                })
            elif status == "run_timeout":
                exceptions.append({
                    "program": name,
                    "side": side_label,
                    "kind": "run_timeout",
                    "detail": "program timed out",
                })
            elif status == "run_failed":
                exceptions.append({
                    "program": name,
                    "side": side_label,
                    "kind": "run_failed",
                    "detail": f"program exit code {side.get('run', {}).get('returncode')}",
                })

        b_run = b.get("run")
        c_run = c.get("run")
        if b_run is None or c_run is None:
            if (b_run is None) != (c_run is None):
                add_mismatch(name, "run.present", b_run is not None, c_run is not None)
                entry["mismatches"].append("run.present")
        else:
            for field in ("returncode", "timed_out", "stdout_sha256", "stderr_sha256"):
                if b_run.get(field) != c_run.get(field):
                    add_mismatch(name, f"run.{field}", b_run.get(field), c_run.get(field))
                    entry["mismatches"].append(f"run.{field}")

        entry["exceptions"] = [e for e in exceptions if e["program"] == name]
        if entry["mismatches"]:
            entry["status"] = "mismatch"
        elif entry["exceptions"]:
            entry["status"] = "exception"
        else:
            entry["status"] = "match"
        per_program[name] = entry

    matched = sum(1 for v in per_program.values() if v["status"] == "match")
    mismatched = sum(1 for v in per_program.values() if v["status"] == "mismatch")
    excepted = len({e["program"] for e in exceptions})
    return {
        "schema": SCHEMA_COMPARISON,
        "kind": "exploratory-compat-corpus-comparison",
        "claim": False,
        "generated_at": utc_now(),
        "baseline_compiler": baseline.get("compiler"),
        "current_compiler": current.get("compiler"),
        "corpus": {
            "baseline": baseline.get("corpus"),
            "current": current.get("corpus"),
            "source_tree_match": (
                baseline.get("corpus", {}).get("source_tree_sha256")
                == current.get("corpus", {}).get("source_tree_sha256")
            ),
        },
        "programs": per_program,
        "mismatches": mismatches,
        "exceptions": exceptions,
        "summary": {
            "program_count": len(names),
            "matched": matched,
            "mismatched": mismatched,
            "programs_with_exceptions": excepted,
            "ok": not mismatches and not exceptions,
        },
    }


def write_json(path: Path, obj: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, sort_keys=True)
        f.write("\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--compiler", help="TCCCompiler binary to test")
    parser.add_argument("--baseline-compiler",
                        help="optional pre-A baseline TCCCompiler binary; runs and compares both")
    parser.add_argument("--compare-baseline", metavar="RESULT_JSON",
                        help="compare current run against a previously saved baseline result JSON")
    parser.add_argument("--compare-results", nargs=2, metavar=("BASELINE_JSON", "CURRENT_JSON"),
                        help="compare two saved result JSON files without running a compiler")
    parser.add_argument("--out", help="write JSON result here (default: stdout)")
    parser.add_argument("--work-dir", default=str(DEFAULT_WORK_DIR),
                        help=f"parent directory for isolated compile work trees (default: {DEFAULT_WORK_DIR})")
    parser.add_argument("--mode", default="debug_quick", help="compiler --mode value (default: debug_quick)")
    parser.add_argument("--res", help="optional --res resource directory passed to the compiler")
    parser.add_argument("--program", action="append", dest="programs",
                        help="run only this program directory name (repeatable)")
    parser.add_argument("--compile-timeout", type=float, default=120.0,
                        help="compile timeout seconds per program (default: 120)")
    parser.add_argument("--run-timeout", type=float, default=30.0,
                        help="program run timeout seconds per program (default: 30)")
    parser.add_argument("--keep-work", action="store_true", help="keep isolated work trees (debugging only)")
    args = parser.parse_args(argv)

    res_dir = Path(args.res).expanduser().resolve() if args.res else None
    if res_dir is not None and not res_dir.is_dir():
        raise SystemExit(f"--res directory not found: {res_dir}")

    if args.compare_results:
        base_path, cur_path = (Path(p) for p in args.compare_results)
        with open(base_path, encoding="utf-8") as f:
            baseline = json.load(f)
        with open(cur_path, encoding="utf-8") as f:
            current = json.load(f)
        comparison = compare_results(baseline, current)
        if args.out:
            write_json(Path(args.out), comparison)
        else:
            json.dump(comparison, sys.stdout, indent=2, sort_keys=True)
            sys.stdout.write("\n")
        summary = comparison["summary"]
        print(
            f"[compat-corpus] compared {summary['program_count']} programs: "
            f"matched={summary['matched']} mismatched={summary['mismatched']} "
            f"exceptions={summary['programs_with_exceptions']}",
            file=sys.stderr,
        )
        return 0 if summary["ok"] else 1

    if not args.compiler:
        parser.error("--compiler is required unless --compare-results is used")
    if args.compare_baseline and args.baseline_compiler:
        parser.error("use only one of --compare-baseline and --baseline-compiler")

    programs = discover_programs(args.programs)
    work_dir = Path(args.work_dir).expanduser().resolve()

    if args.baseline_compiler:
        baseline_compiler = Path(args.baseline_compiler)
        current_compiler = Path(args.compiler)
        baseline_run = run_suite(
            baseline_compiler, programs, work_dir, args.mode,
            args.compile_timeout, args.run_timeout, res_dir,
            args.keep_work, "baseline",
        )
        current_run = run_suite(
            current_compiler, programs, work_dir, args.mode,
            args.compile_timeout, args.run_timeout, res_dir,
            args.keep_work, "current",
        )
        comparison = compare_results(baseline_run, current_run)
        output = {
            "schema": SCHEMA_COMPARISON,
            "kind": "exploratory-compat-corpus-comparison",
            "claim": False,
            "generated_at": utc_now(),
            "baseline": baseline_run,
            "current": current_run,
            "comparison": comparison,
        }
        if args.out:
            write_json(Path(args.out), output)
        else:
            json.dump(output, sys.stdout, indent=2, sort_keys=True)
            sys.stdout.write("\n")
        summary = comparison["summary"]
        print(
            f"[compat-corpus] baseline vs current: {summary['program_count']} programs "
            f"matched={summary['matched']} mismatched={summary['mismatched']} "
            f"exceptions={summary['programs_with_exceptions']}",
            file=sys.stderr,
        )
        return 0 if summary["ok"] else 1

    current_run = run_suite(
        Path(args.compiler), programs, work_dir, args.mode,
        args.compile_timeout, args.run_timeout, res_dir,
        args.keep_work, "current",
    )
    if args.compare_baseline:
        baseline_path = Path(args.compare_baseline)
        with open(baseline_path, encoding="utf-8") as f:
            baseline_run = json.load(f)
        comparison = compare_results(baseline_run, current_run)
        output = {
            "schema": SCHEMA_COMPARISON,
            "kind": "exploratory-compat-corpus-comparison",
            "claim": False,
            "generated_at": utc_now(),
            "baseline": baseline_run,
            "current": current_run,
            "comparison": comparison,
        }
        if args.out:
            write_json(Path(args.out), output)
        else:
            json.dump(output, sys.stdout, indent=2, sort_keys=True)
            sys.stdout.write("\n")
        summary = comparison["summary"]
        print(
            f"[compat-corpus] baseline result vs current: {summary['program_count']} programs "
            f"matched={summary['matched']} mismatched={summary['mismatched']} "
            f"exceptions={summary['programs_with_exceptions']}",
            file=sys.stderr,
        )
        return 0 if summary["ok"] else 1

    if args.out:
        write_json(Path(args.out), current_run)
    else:
        json.dump(current_run, sys.stdout, indent=2, sort_keys=True)
        sys.stdout.write("\n")
    summary = current_run["summary"]
    print(
        f"[compat-corpus] {summary['program_count']} programs: "
        f"ok={summary['ok']} compile_failed={summary['compile_failed']} "
        f"run_failed={summary['run_failed']}",
        file=sys.stderr,
    )
    return 0 if summary["compile_failed"] == 0 and summary["run_failed"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
