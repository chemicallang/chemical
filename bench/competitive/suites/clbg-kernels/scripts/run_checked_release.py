#!/usr/bin/env python3
"""Suite-local driver for the P0.7 checked-release CLBG receipts.

Why this exists: bench/competitive/harness/run.py always passes
`--mode <bench.chemical.mode>` to the Chemical compiler, so it cannot express
`--checked-release` (P0.5's flag, which rejects being combined with `--mode`).
This script imports the harness module, overrides only the Chemical compile
step and the recorded Chemical flags, then lets the harness run parity, ABBA
timing, A/A control, source/runtime audits and raw-run retention unchanged.
No harness file is modified and no receipt JSON is hand-edited.
"""
from __future__ import annotations

import argparse
import importlib.util
import shutil
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve()
COMPETITIVE = HERE.parents[3]
HARNESS = COMPETITIVE / "harness" / "run.py"
SUITES = COMPETITIVE / "suites"
REPO_ROOT = COMPETITIVE.parents[1]

spec = importlib.util.spec_from_file_location("chemical_bench_harness_run", HARNESS)
run = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(run)

_orig_make_base = run.make_base_receipt


def compile_chemical_arm_checked(bench, bench_dir, work, compiler, extra_flags, self_test):
    cfg = bench.get("chemical", {})
    src_dir_name = cfg.get("source_dir", "chemical")
    src_dir = bench_dir / src_dir_name
    dst_dir = work / "chem_src"
    run.copy_source_tree(src_dir, dst_dir)
    entry_rel = str(cfg.get("entry", f"{src_dir_name}/chemical.mod"))
    prefix = src_dir_name.rstrip("/") + "/"
    if entry_rel.startswith(prefix):
        entry_rel = entry_rel[len(prefix):]
    entry = dst_dir / entry_rel
    binary = work / "chemical.bin"
    if not compiler:
        return {"ok": False, "error": "chemical compiler not found"}
    flags = list(cfg.get("flags", [])) + list(extra_flags)
    cmd = [compiler, str(entry), "-o", str(binary), "--checked-release", "--no-cache"] + flags
    t0 = time.perf_counter()
    res = run.run_cmd(cmd, timeout=180, cwd=work)
    compile_ms = round((time.perf_counter() - t0) * 1000.0, 3)
    if res["returncode"] != 0 or not binary.exists():
        return {
            "ok": False,
            "error": f"compile failed rc={res['returncode']}: {run._first_line(res['stderr']) or run._first_line(res['stdout'])}",
            "command": run.shlex.join([str(x) for x in cmd]),
            "compile_ms": compile_ms,
            "log_tail": (res["stdout"] + "\n" + res["stderr"])[-4000:],
        }
    return {
        "ok": True, "binary": binary, "command": run.shlex.join([str(x) for x in cmd]),
        "compile_ms": compile_ms, "compiler": cmd[0],
        "log_tail": (res["stdout"] + "\n" + res["stderr"])[-1000:],
    }


def make_base_receipt_checked(args, bench, bench_dir, suite, workload, tier, self_test, status):
    receipt = _orig_make_base(args, bench, bench_dir, suite, workload, tier, self_test, status)
    receipt["variant"] = "llvm-checked-release"
    receipt["flags"]["chemical"] = ["--checked-release", "--no-cache"]
    receipt["flags"]["overflow_policy"] = (
        "checked-release: release_fast optimization + signed add/sub/mul/neg overflow "
        "traps plus bounds/div/shift checks (P0.5); default release unchanged"
    )
    receipt["scope"]["notes"] = (
        str(receipt["scope"].get("notes") or "")
        + " Profile: --checked-release --no-cache (P0.5)."
    )
    if "checked-release" not in receipt["labels"]:
        receipt["labels"] = sorted(set(receipt["labels"] + ["checked-release"]))
    return receipt


run.compile_chemical_arm = compile_chemical_arm_checked
run.make_base_receipt = make_base_receipt_checked


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--compiler", default=str(REPO_ROOT / "cmake-build-debug" / "Compiler"))
    ap.add_argument("--workloads", default="nbody,spectral-norm,fannkuch-redux,mandelbrot,binary-trees")
    ap.add_argument("--allow-pthread", action="store_true", default=True)
    ns = ap.parse_args()
    rc = 0
    for w in [x.strip() for x in ns.workloads.split(",") if x.strip()]:
        argv = [
            "run", "--suite", "clbg-kernels", "--workload", w,
            "--out", ns.out, "--chemical-compiler", ns.compiler,
            "--allow-pthread",
        ]
        print(f"bench checked-release run: {w}", flush=True)
        r = run.main(argv)
        if r != 0:
            rc = r
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
