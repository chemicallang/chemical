#!/usr/bin/env python3
"""A1.5 origin-inference compile-latency micro benchmark (exploratory).

Compiles equivalent explicit-lifetime and inferred-origin Chemical sources with
the release TCC compiler, verifies runtime parity, measures --check latency and
full compile latency with balanced ABBA runs on a pinned CPU, records host load,
binary sizes and peak compile RSS, and writes a receipt under
bench/competitive/results/origin-inference/.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
SUITE = Path(__file__).resolve().parent


def load1() -> float:
    try:
        return float(Path("/proc/loadavg").read_text().split()[0])
    except OSError:
        return -1.0


def cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if line.startswith("model name"):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or "unknown"


def choose_cpu() -> int | None:
    try:
        cpus = sorted(os.sched_getaffinity(0))
        return cpus[0] if cpus else None
    except (AttributeError, OSError):
        return None


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def abba_sequence(runs: int) -> list[str]:
    seq: list[str] = []
    block = ["inferred", "explicit", "explicit", "inferred"]
    while len(seq) < runs * 2:
        seq.extend(block)
    return seq[: runs * 2]


def time_command(cmd: list[str], taskset: str | None, cpu: int | None):
    full = ([] if not (taskset and cpu is not None) else [taskset, "-c", str(cpu)]) + cmd
    t0 = time.perf_counter()
    r = subprocess.run(full, capture_output=True, text=True)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    return r, dt_ms


def compile_cmd(compiler: Path, mod: Path, build_dir: Path, exe: Path | None,
                check: bool) -> list[str]:
    cmd = [str(compiler), str(mod), "--no-cache", "--build-dir", str(build_dir)]
    if check:
        cmd.append("--check")
    else:
        cmd += ["-o", str(exe)]
    return cmd


def measure_rss(compiler: Path, mod: Path, build_dir: Path) -> int | None:
    time_bin = shutil.which("/usr/bin/time") or shutil.which("time")
    if not time_bin:
        return None
    if build_dir.exists():
        shutil.rmtree(build_dir)
    build_dir.mkdir(parents=True, exist_ok=True)
    cmd = [time_bin, "-v", str(compiler), str(mod), "--check", "--no-cache",
           "--build-dir", str(build_dir)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    m = re.search(r"Maximum resident set size \(kbytes\):\s*(\d+)", r.stderr)
    return int(m.group(1)) if m else None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=6)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "origin-inference"))
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    mods = {
        "explicit": SUITE / "chemical-explicit" / "chemical.mod",
        "inferred": SUITE / "chemical-inferred" / "chemical.mod",
    }
    srcs = {
        "explicit": SUITE / "chemical-explicit" / "src" / "main.ch",
        "inferred": SUITE / "chemical-inferred" / "src" / "main.ch",
    }
    for arm in ("explicit", "inferred"):
        if not mods[arm].exists() or not srcs[arm].exists():
            print(f"missing generated source for {arm}; run generate.py", file=sys.stderr)
            return 2

    taskset = shutil.which("taskset")
    cpu = choose_cpu()
    pinned = bool(taskset and cpu is not None)
    loads = [load1()]

    tmp = Path(tempfile.mkdtemp(prefix="chem-origin-inference-",
                                dir=os.environ.get("TMPDIR") or None))
    try:
        # Full compile + parity, then check-mode and full-compile timing.
        exes = {}
        compile_meta = {}
        for arm in ("explicit", "inferred"):
            exe = tmp / f"{arm}.exe"
            bdir = tmp / f"parity-{arm}"
            r, ms = time_command(
                compile_cmd(compiler, mods[arm], bdir, exe, check=False),
                taskset, cpu)
            if r.returncode != 0 or not exe.exists():
                print(f"compile failed arm={arm} rc={r.returncode}\n{r.stderr[-1000:]}",
                      file=sys.stderr)
                return 2
            stripped = tmp / f"{arm}.stripped.exe"
            shutil.copy2(exe, stripped)
            if shutil.which("strip"):
                subprocess.run(["strip", "--strip-all", str(stripped)],
                               capture_output=True)
            compile_meta[arm] = {
                "binary_bytes": exe.stat().st_size,
                "stripped_bytes": stripped.stat().st_size,
                "first_compile_ms": ms,
            }
            exes[arm] = exe

        p_run = {}
        for arm in ("explicit", "inferred"):
            cmd = [str(exes[arm])]
            if pinned:
                cmd = [taskset, "-c", str(cpu)] + cmd
            r = subprocess.run(cmd, capture_output=True, text=True)
            p_run[arm] = r
        parity = {
            "explicit_rc": p_run["explicit"].returncode,
            "inferred_rc": p_run["inferred"].returncode,
            "explicit_stdout_sha256": sha256_bytes(p_run["explicit"].stdout.encode()),
            "inferred_stdout_sha256": sha256_bytes(p_run["inferred"].stdout.encode()),
            "stdout": p_run["inferred"].stdout.strip(),
            "stdout_bytes": len(p_run["inferred"].stdout.encode()),
            "ok": (p_run["explicit"].returncode == 0 and
                   p_run["inferred"].returncode == 0 and
                   p_run["explicit"].stdout == p_run["inferred"].stdout),
        }
        if not parity["ok"]:
            print("parity failed", file=sys.stderr)
            return 3

        # Warmup (alternating arms, check mode; remains untimed).
        for _ in range(args.warmup):
            for arm in ("inferred", "explicit"):
                b = tmp / f"warm-{arm}"
                if b.exists():
                    shutil.rmtree(b)
                r, _ = time_command(compile_cmd(compiler, mods[arm], b, None, check=True),
                                    taskset, cpu)
                if r.returncode != 0:
                    print(f"warmup check failed arm={arm}\n{r.stderr[-1000:]}",
                          file=sys.stderr)
                    return 4
            loads.append(load1())

        seq = abba_sequence(args.runs)
        samples = {"check": {"explicit": [], "inferred": []},
                   "compile": {"explicit": [], "inferred": []}}
        compile_sizes = {"explicit": [], "inferred": []}
        for mode, check in (("check", True), ("compile", False)):
            for idx, arm in enumerate(seq):
                b = tmp / f"{mode}-{idx}-{arm}"
                if b.exists():
                    shutil.rmtree(b)
                exe = None if check else (tmp / f"{mode}-{idx}-{arm}.exe")
                r, ms = time_command(
                    compile_cmd(compiler, mods[arm], b, exe, check=check),
                    taskset, cpu)
                if r.returncode != 0:
                    print(f"timed {mode} failed arm={arm} rc={r.returncode}\n{r.stderr[-1000:]}",
                          file=sys.stderr)
                    return 5
                if exe is not None:
                    if not exe.exists():
                        print(f"missing exe {mode} arm={arm}", file=sys.stderr)
                        return 6
                    compile_sizes[arm].append(exe.stat().st_size)
                samples[mode][arm].append(ms)
                loads.append(load1())

        rss = {"explicit": measure_rss(compiler, mods["explicit"], tmp / "rss-explicit"),
               "inferred": measure_rss(compiler, mods["inferred"], tmp / "rss-inferred")}

        def stats(values: list[float]) -> dict:
            med = statistics.median(values)
            mad = statistics.median([abs(v - med) for v in values])
            return {
                "samples_ms": values,
                "median_ms": med,
                "mad_ms": mad,
                "min_ms": min(values),
                "max_ms": max(values),
            }

        measurements = {}
        for mode in ("check", "compile"):
            e = stats(samples[mode]["explicit"])
            i = stats(samples[mode]["inferred"])
            ratio = i["median_ms"] / e["median_ms"] if e["median_ms"] else None
            measurements[mode] = {
                "explicit": e,
                "inferred": i,
                "ratio_inferred_over_explicit": ratio,
                "delta_percent": (ratio - 1.0) * 100.0 if ratio is not None else None,
                "target_reduction_percent": 15.0,
                "target_ratio_max": 0.85,
                "target_met": bool(ratio is not None and ratio <= 0.85),
            }

        load_max = max(loads)
        load_ok = load_max <= 0.5
        receipt = {
            "schema": "chemical-origin-inference-micro.v1",
            "suite": "micro",
            "workload": "origin-inference",
            "tier": "exploratory",
            "claim": False,
            "note": "Exploratory A1.5 origin-inference compile-latency receipt; no perf claim unless load/conditions are claim-grade.",
            "compiler": {
                "path": str(compiler),
                "sha256": sha256_file(compiler),
                "check_flags": ["--check", "--no-cache"],
                "compile_flags": ["--no-cache"],
            },
            "source": {
                "explicit": str(srcs["explicit"].relative_to(ROOT)),
                "inferred": str(srcs["inferred"].relative_to(ROOT)),
                "explicit_bytes": srcs["explicit"].stat().st_size,
                "inferred_bytes": srcs["inferred"].stat().st_size,
                "explicit_sha256": sha256_file(srcs["explicit"]),
                "inferred_sha256": sha256_file(srcs["inferred"]),
                "generator": "bench/competitive/suites/micro/origin-inference/generate.py",
                "functions": 5000,
            },
            "environment": {
                "cpu": cpu_model(),
                "vcpus": os.cpu_count(),
                "os": platform.platform(),
                "load_1m_start": loads[0],
                "load_1m_max": load_max,
                "load_ok": load_ok,
                "cpu_pin": cpu,
                "pinned": pinned,
                "taskset": taskset,
            },
            "parity": parity,
            "config": {
                "order": "ABBA",
                "runs_per_arm": args.runs,
                "warmup_per_arm": args.warmup,
                "executed_order": seq,
                "build_isolation": "fresh --build-dir per run; --no-cache",
            },
            "measurements": measurements,
            "sizes": {
                "binary_bytes_first_compile": {a: compile_meta[a]["binary_bytes"] for a in ("explicit", "inferred")},
                "stripped_bytes": {a: compile_meta[a]["stripped_bytes"] for a in ("explicit", "inferred")},
                "timed_compile_binary_bytes": compile_sizes,
            },
            "compile_peak_rss_kb": rss,
            "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        }
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
        c = measurements["check"]
        f = measurements["compile"]
        md = [
            "# A1.5 Origin-Inference Compile-Latency Micro (Exploratory)",
            "",
            "> Exploratory receipt; not a claim-grade benchmark unless the load/pin and",
            "> repetition gates are met. See `receipt.json` for all raw samples and hashes.",
            "",
            f"- Compiler: `{compiler}`",
            f"- Sources: explicit `{receipt['source']['explicit_bytes']}` B vs inferred `{receipt['source']['inferred_bytes']}` B (5000 functions each)",
            f"- CPU: `{cpu_model()}`; pin CPU `{cpu}` (`pinned={str(pinned).lower()}`)",
            f"- Load 1m start/max: `{loads[0]:.2f}` / `{load_max:.2f}` (`load_ok={str(load_ok).lower()}`)",
            f"- Parity: `{parity['ok']}` (`{parity['stdout']}`, sha `{parity['inferred_stdout_sha256'][:16]}…`)",
            f"- Binary bytes (first compile): explicit `{compile_meta['explicit']['binary_bytes']}`, inferred `{compile_meta['inferred']['binary_bytes']}`",
            f"- Stripped bytes: explicit `{compile_meta['explicit']['stripped_bytes']}`, inferred `{compile_meta['inferred']['stripped_bytes']}`",
            f"- Check peak RSS (KB): explicit `{rss['explicit']}`, inferred `{rss['inferred']}`",
            "",
            "| Mode | Explicit median ms (MAD) | Inferred median ms (MAD) | Ratio I/E | Delta | Target ≤0.85 |",
            "|---|---:|---:|---:|---:|---|",
            f"| `--check` | {c['explicit']['median_ms']:.3f} ({c['explicit']['mad_ms']:.3f}) | {c['inferred']['median_ms']:.3f} ({c['inferred']['mad_ms']:.3f}) | {c['ratio_inferred_over_explicit']:.4f} | {c['delta_percent']:+.2f}% | {'PASS' if c['target_met'] else 'FAIL'} |",
            f"| full compile | {f['explicit']['median_ms']:.3f} ({f['explicit']['mad_ms']:.3f}) | {f['inferred']['median_ms']:.3f} ({f['inferred']['mad_ms']:.3f}) | {f['ratio_inferred_over_explicit']:.4f} | {f['delta_percent']:+.2f}% | {'PASS' if f['target_met'] else 'FAIL'} |",
            "",
            "Raw check samples (ms):",
            "",
            f"- explicit: {', '.join(f'{v:.3f}' for v in c['explicit']['samples_ms'])}",
            f"- inferred: {', '.join(f'{v:.3f}' for v in c['inferred']['samples_ms'])}",
            "",
            "Raw full-compile samples (ms):",
            "",
            f"- explicit: {', '.join(f'{v:.3f}' for v in f['explicit']['samples_ms'])}",
            f"- inferred: {', '.join(f'{v:.3f}' for v in f['inferred']['samples_ms'])}",
            "",
        ]
        (out_dir / "summary.md").write_text("\n".join(md) + "\n")
        print(f"wrote {out_dir / 'receipt.json'} check_ratio={c['ratio_inferred_over_explicit']:.4f} "
              f"compile_ratio={f['ratio_inferred_over_explicit']:.4f} load_ok={load_ok}")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
