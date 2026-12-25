#!/usr/bin/env python3
"""Extra micro: TCCCompiler compile time / binary size / parity / quick timing.

Primary P0.7 timing receipts use the LLVM `Compiler`. This script records the
same five ports built with `cmake-build-debug/TCCCompiler --mode release_fast
--no-cache` so the TCC compile-time/size/runtime trade-off is visible. It
writes extra/tcc-micro.json (not a claim receipt). Binaries live in /tmp only.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import shutil
import statistics
import tempfile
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

WORKLOADS = ["nbody", "spectral-norm", "fannkuch-redux", "mandelbrot", "binary-trees"]
DIGESTS = {
    "nbody": "9e6262e9c055ce334b0a857555496545c90e536b87df2c7b30bc3732e06650fa",
    "spectral-norm": "f9d5b5e3eb7657cf1bbba4cc856651864df9cd9fd9a6be9b9bc5fcbb67150deb",
    "fannkuch-redux": "26f4debed9b9f8db7609e17f35756a3f72c1d85d40977a4377a1ef34ffc4d4c8",
    "mandelbrot": "3f891c7f87b1fd1268f19f7d3e82a389d807f95319d04e35cfe594d1fc95e67f",
    "binary-trees": "649d7d2dd74192fff66aa69399dcc95c951567a228b64d7abb74f6dfa8f423c0",
}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--compiler", default=str(REPO_ROOT / "cmake-build-debug" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--cpu", type=int, default=None)
    ns = ap.parse_args()
    out_path = Path(ns.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    compiler = str(Path(ns.compiler).resolve())
    results = {
        "schema": "chemical-bench.extra-micro.v1",
        "generated_at": run.now_iso(),
        "note": "Extra micro only; primary P0.7 receipts use the LLVM Compiler. Exploratory, not a claim.",
        "compiler": {
            "path": compiler,
            "version": run.tool_version(compiler, ["--version"]),
            "sha256": run.sha256_file(Path(compiler)),
        },
        "workloads": {},
    }
    for w in WORKLOADS:
        bench_dir = SUITES / "clbg-kernels" / w
        bench = run.load_toml(bench_dir / "bench.toml")
        work = Path(tempfile.mkdtemp(prefix=f"chemical-tcc-micro-{w}-"))
        try:
            src = bench_dir / bench["chemical"]["source_dir"]
            dst = work / "chem_src"
            run.copy_source_tree(src, dst)
            binary = work / "chemical.bin"
            cmd = [compiler, str(dst / "chemical.mod"), "-o", str(binary),
                   "--mode", "release_fast", "--no-cache"]
            t0 = time.perf_counter()
            res = run.run_cmd(cmd, timeout=180, cwd=work)
            compile_ms = round((time.perf_counter() - t0) * 1000.0, 3)
            if res["returncode"] != 0 or not binary.exists():
                results["workloads"][w] = {
                    "ok": False, "error": run._first_line(res["stderr"]) or run._first_line(res["stdout"]),
                    "compile_ms": compile_ms, "command": run.shlex.join(cmd),
                }
                continue
            stripped, original = run.strip_size(binary, work)
            pre = run.measure_once(binary, [], cpu=ns.cpu, timeout=120)
            parity_ok = pre["exit_code"] == 0 and pre["stdout_sha256"] == DIGESTS[w] and not pre["timed_out"]
            samples = [pre["wall_ms"]]
            rss_kb = [pre["maxrss_kb"]]
            for _ in range(max(0, ns.runs - 1)):
                r = run.measure_once(binary, [], cpu=ns.cpu, timeout=120)
                samples.append(r["wall_ms"])
                rss_kb.append(r["maxrss_kb"])
            stats = run.summarize_samples(samples)
            rta = run.audit_runtime_binary(binary, allow_pthread=True)
            results["workloads"][w] = {
                "ok": True,
                "command": run.shlex.join(cmd),
                "compile_ms": compile_ms,
                "binary_bytes": original,
                "stripped_bytes": stripped,
                "stripped_kib": round(stripped / 1024.0, 3),
                "parity_ok": parity_ok,
                "stdout_sha256": pre["stdout_sha256"],
                "expected_sha256": DIGESTS[w],
                "samples_ms": samples,
                "median_ms": stats["median_ms"],
                "ci95_ms": stats["ci95_ms"],
                "mad_ms": stats["mad_ms"],
                "peak_rss_mib": round(max(rss_kb) / 1024.0, 4) if rss_kb else 0.0,
                "runtime_audit_ok_with_allow_pthread": rta["ok"],
                "pthread_symbols": rta.get("pthread_symbols", []),
            }
            print(f"tcc micro {w}: compile={compile_ms}ms stripped={stripped}B median={stats['median_ms']}ms parity={parity_ok}")
        finally:
            shutil.rmtree(work, ignore_errors=True)
    out_path.write_text(json.dumps(results, indent=2, sort_keys=True) + "\n")
    print(f"wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
