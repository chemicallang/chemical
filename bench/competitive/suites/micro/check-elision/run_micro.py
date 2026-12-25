#!/usr/bin/env python3
"""A1.4 check-elision micro benchmark (exploratory receipt, not a harness claim).

Compiles the same Chemical workload twice with the release TCC compiler and
--checked-release: baseline (no @checkfree -> checks kept) and elided (@checkfree
-> A1.4 elision). Verifies parity, runs an ABBA timing block, captures the
check-report proof and MIR cond_br counts, and writes a JSON + Markdown receipt
under bench/competitive/results/check-elision-micro/.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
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
    return float(Path("/proc/loadavg").read_text().split()[0])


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


def run_cmd(cmd: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, env=env)


def compile_arm(compiler: Path, source_mod: Path, out_exe: Path, build_dir: Path,
                extra_flags: list[str], dump: bool = False) -> tuple[int, str, str]:
    if build_dir.exists():
        shutil.rmtree(build_dir)
    build_dir.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    if dump:
        env["MIR_C_DUMP"] = "accumulate"
    cmd = [str(compiler), str(source_mod), "--checked-release", "--no-cache",
           "--build-dir", str(build_dir), "-o", str(out_exe)] + extra_flags
    r = run_cmd(cmd, env)
    return r.returncode, r.stdout, r.stderr


def timed_run(exe: Path, taskset: str | None, cpu: int | None) -> tuple[int, float]:
    cmd = [str(exe)]
    if taskset and cpu is not None:
        cmd = [taskset, "-c", str(cpu), str(exe)]
    t0 = time.perf_counter()
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    return r.returncode, dt_ms


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=6, help="measured runs per arm (ABBA balanced)")
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "check-elision-micro"))
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    tmp = Path(tempfile.mkdtemp(prefix="chem-check-elision-micro-"))
    try:
        baseline_src = SUITE / "chemical-baseline" / "chemical.mod"
        elided_src = SUITE / "chemical" / "chemical.mod"
        base_exe = tmp / "baseline.exe"
        elided_exe = tmp / "elided.exe"
        rc_b, _, err_b = compile_arm(compiler, baseline_src, base_exe, tmp / "b",
                                     [], dump=True)
        rc_e, _, err_e = compile_arm(compiler, elided_src, elided_exe, tmp / "e",
                                     [], dump=True)
        if rc_b != 0 or rc_e != 0:
            print(f"compile failed baseline={rc_b} elided={rc_e}\n{err_b[-1000:]}\n{err_e[-1000:]}",
                  file=sys.stderr)
            return 2

        # Separate report compile (does not affect the timed binaries).
        report_build = tmp / "report_build"
        rc_r, _, report_err = compile_arm(compiler, elided_src, tmp / "report.exe",
                                          report_build, ["--check-report", "--bce-report"])
        report_lines = [l for l in report_err.splitlines()
                        if l.startswith("check-report") or l.startswith("bce-report")]
        elided_check_lines = [l for l in report_lines
                              if "function=checkelision_accumulate" in l]
        elided_summary = [l for l in report_lines
                          if l.startswith("check-report summary total=8 ")]
        baseline_condbr = sum(1 for l in err_b.splitlines()
                              if l.startswith("  cond_br ") or " cond_br " in l)
        elided_condbr = sum(1 for l in err_e.splitlines()
                            if l.startswith("  cond_br ") or " cond_br " in l)

        # Parity: both exit 0 and emit identical stdout.
        pb = run_cmd([str(base_exe)])
        pe = run_cmd([str(elided_exe)])
        parity = {
            "baseline_rc": pb.returncode,
            "elided_rc": pe.returncode,
            "baseline_stdout_sha256": hashlib.sha256(pb.stdout.encode()).hexdigest(),
            "elided_stdout_sha256": hashlib.sha256(pe.stdout.encode()).hexdigest(),
            "stdout_bytes": len(pe.stdout.encode()),
            "ok": pb.returncode == 0 and pe.returncode == 0 and pb.stdout == pe.stdout,
        }
        if not parity["ok"]:
            print("parity failed", file=sys.stderr)
            return 3

        taskset = shutil.which("taskset")
        cpu = choose_cpu()
        pinned = bool(taskset and cpu is not None)
        loads = [load1()]
        for _ in range(args.warmup):
            timed_run(base_exe, taskset, cpu)
            timed_run(elided_exe, taskset, cpu)
            loads.append(load1())

        # Balanced ABBA; with even run counts the blocks are A B B A repeated.
        seq: list[str] = []
        block = ["elided", "baseline", "baseline", "elided"]
        while len(seq) < args.runs * 2:
            seq.extend(block)
        seq = seq[: args.runs * 2]
        samples = {"elided": [], "baseline": []}
        for arm in seq:
            exe = elided_exe if arm == "elided" else base_exe
            rc, ms = timed_run(exe, taskset, cpu)
            if rc != 0:
                print(f"timed run failed arm={arm} rc={rc}", file=sys.stderr)
                return 4
            samples[arm].append(ms)
            loads.append(load1())

        med_e = statistics.median(samples["elided"])
        med_b = statistics.median(samples["baseline"])
        load_max = max(loads)
        load_ok = load_max <= 0.5
        receipt = {
            "schema": "chemical-check-elision-micro.v1",
            "suite": "micro",
            "workload": "check-elision",
            "tier": "exploratory",
            "claim": False,
            "note": "Exploratory A1.4 check-elision receipt; not a claim-grade benchmark and no perf claim is made unless load/pin gates pass.",
            "compiler": {
                "path": str(compiler),
                "sha256": hashlib.sha256(compiler.read_bytes()).hexdigest(),
                "flags_baseline": ["--checked-release", "--no-cache"],
                "flags_elided": ["--checked-release", "--no-cache"],
                "flags_report": ["--checked-release", "--no-cache", "--check-report", "--bce-report"],
            },
            "source": {
                "baseline": "bench/competitive/suites/micro/check-elision/chemical-baseline/src/main.ch",
                "elided": "bench/competitive/suites/micro/check-elision/chemical/src/main.ch",
                "difference": "elided adds only @checkfree to accumulate",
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
            },
            "proof": {
                "elided_check_report_lines": elided_check_lines,
                "elided_report_summary_total8": elided_summary,
                "report_compile_rc": rc_r,
                "mir_cond_br_count_baseline": baseline_condbr,
                "mir_cond_br_count_elided": elided_condbr,
            },
            "measurements": {
                "baseline_ms": {"samples": samples["baseline"], "median": med_b},
                "elided_ms": {"samples": samples["elided"], "median": med_e},
                "ratio_elided_over_baseline": med_e / med_b if med_b else None,
                "delta_percent": ((med_e / med_b) - 1.0) * 100.0 if med_b else None,
            },
            "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        }
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
        md = [
            "# A1.4 Check-Elision Micro Receipt (Exploratory)",
            "",
            "> Exploratory receipt; not a claim-grade benchmark. See `receipt.json` for raw samples and gates.",
            "",
            f"- Compiler: `{compiler}`",
            f"- Load 1m start/max: `{loads[0]:.2f}` / `{load_max:.2f}` (load_ok={str(load_ok).lower()})",
            f"- CPU pin: `{cpu}` pinned={str(pinned).lower()}",
            f"- Parity: `{parity['ok']}` (both exit 0, stdout sha `{parity['elided_stdout_sha256'][:16]}…`, {parity['stdout_bytes']} B)",
            f"- Elided check report: `{elided_summary[0] if elided_summary else 'missing'}`",
            f"- MIR `cond_br` count in `accumulate`: baseline `{baseline_condbr}` -> elided `{elided_condbr}`",
            "",
            "| Arm | Runs | Median ms | Raw ms |",
            "|---|---:|---:|---|",
            f"| baseline (no @checkfree) | {len(samples['baseline'])} | {med_b:.3f} | {', '.join(f'{x:.3f}' for x in samples['baseline'])} |",
            f"| elided (@checkfree) | {len(samples['elided'])} | {med_e:.3f} | {', '.join(f'{x:.3f}' for x in samples['elided'])} |",
            "",
            f"Elided/baseline ratio: **{med_e / med_b:.4f}** ({((med_e / med_b) - 1.0) * 100.0:+.2f}%).",
            "",
            "Proof lines:",
            "```",
            *elided_check_lines[:12],
            "```",
            "",
        ]
        (out_dir / "summary.md").write_text("\n".join(md) + "\n")
        print(f"wrote {out_dir / 'receipt.json'} ratio={med_e / med_b:.4f} load_ok={load_ok}")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
