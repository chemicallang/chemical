#!/usr/bin/env python3
"""A1.6 Arena/GenArena exploratory micro benchmark.

Compiles the safe-tier Chemical workload with the release TCC compiler, checks
deterministic checksums, collects internal phase timings + external wall/RSS/
size/compile measurements, audits runtime symbols, and writes an exploratory
JSON/Markdown receipt under bench/competitive/results/arena-micro/.

This is NOT a claim-grade harness receipt and makes no performance claim.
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
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
SUITE = Path(__file__).resolve().parent


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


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


def run_capture(cmd: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, env=env)


def parse_output(stdout: str) -> tuple[dict[str, int], dict[str, int]]:
    checksum: dict[str, int] = {}
    timing: dict[str, int] = {}
    for line in stdout.splitlines():
        parts = line.strip().split()
        if len(parts) == 5 and parts[0] == "checksum":
            checksum = {
                "gen": int(parts[1]),
                "arena": int(parts[2]),
                "clear": int(parts[3]),
                "reset": int(parts[4]),
            }
        elif len(parts) == 3 and parts[0] == "timing":
            timing[parts[1]] = int(parts[2])
    return checksum, timing


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=6)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "arena-micro"))
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    mod_path = SUITE / "chemical" / "chemical.mod"
    main_path = SUITE / "chemical" / "src" / "main.ch"
    source_text = main_path.read_text()
    unsafe_tokens = len(re.findall(r"\bunsafe\b", source_text))

    tmp_root = Path(tempfile.mkdtemp(prefix="chem-arena-micro-", dir=os.environ.get("TMPDIR") or None))
    try:
        exe = tmp_root / "arena-micro.exe"
        build_dir = tmp_root / "build"
        cmd = [
            str(compiler), str(mod_path), "-o", str(exe),
            "--mode", "release_fast", "--no-cache", "--build-dir", str(build_dir),
        ]
        t0 = time.perf_counter()
        comp = run_capture(cmd)
        compile_ms = (time.perf_counter() - t0) * 1000.0
        if comp.returncode != 0 or not exe.exists():
            print(f"compile failed rc={comp.returncode}\n{comp.stdout[-2000:]}\n{comp.stderr[-2000:]}",
                  file=sys.stderr)
            return 2

        expected_checksum = {
            "gen": 500001500000,
            "arena": 500001500000,
            "clear": 4032000,
            "reset": 1200000,
        }

        taskset = shutil.which("taskset")
        cpu = choose_cpu()
        pinned = bool(taskset and cpu is not None)

        def run_exe() -> subprocess.CompletedProcess:
            command = [str(exe)]
            if pinned:
                command = [taskset, "-c", str(cpu), str(exe)]
            return run_capture(command)

        loads = [load1()]
        for _ in range(args.warmup):
            r = run_exe()
            if r.returncode != 0:
                print(f"warmup failed rc={r.returncode}\n{r.stderr[-1000:]}", file=sys.stderr)
                return 3
            loads.append(load1())

        wall_ms_samples: list[float] = []
        phase_samples: dict[str, list[int]] = {
            "gen_ns": [], "arena_ns": [], "clear_ns": [],
            "reset_ns": [], "empty_reset_ns": [],
        }
        checksum = None
        for _ in range(args.runs):
            start = time.perf_counter()
            r = run_exe()
            dt_ms = (time.perf_counter() - start) * 1000.0
            loads.append(load1())
            if r.returncode != 0:
                print(f"run failed rc={r.returncode}\n{r.stderr[-1000:]}", file=sys.stderr)
                return 4
            cs, tm = parse_output(r.stdout)
            if cs != expected_checksum:
                print(f"checksum mismatch: got={cs} expected={expected_checksum}", file=sys.stderr)
                return 5
            if set(tm.keys()) != set(phase_samples.keys()):
                print(f"missing timing fields: got={sorted(tm.keys())}", file=sys.stderr)
                return 5
            checksum = cs
            wall_ms_samples.append(dt_ms)
            for k in phase_samples:
                phase_samples[k].append(tm[k])

        # Peak RSS of the benchmark process via /usr/bin/time (one extra run).
        rss_kb = None
        time_bin = shutil.which("/usr/bin/time") or shutil.which("time")
        if time_bin:
            r = run_capture([time_bin, "-f", "MAXRSS_KB=%M", str(exe)])
            m = re.search(r"MAXRSS_KB=(\d+)", r.stderr)
            if m:
                rss_kb = int(m.group(1))

        # Binary sizes (original and stripped copy).
        stripped = tmp_root / "arena-micro.stripped"
        shutil.copy2(exe, stripped)
        strip_bin = shutil.which("strip")
        if strip_bin:
            run_capture([strip_bin, "--strip-unneeded", str(stripped)])
        binary_bytes = exe.stat().st_size
        stripped_bytes = stripped.stat().st_size

        # Runtime symbol audit (record both strict and declared-pthread results).
        audit_script = ROOT / "bench" / "competitive" / "harness" / "audit_runtime.py"
        runtime_audit = {}
        if audit_script.exists():
            strict = run_capture([sys.executable, str(audit_script), "--json", str(exe)])
            allow = run_capture([sys.executable, str(audit_script), "--allow-pthread", "--json", str(exe)])
            def parse_audit(p: subprocess.CompletedProcess) -> dict:
                try:
                    payload = json.loads(p.stdout)
                except json.JSONDecodeError:
                    payload = {"raw_stdout": p.stdout[-2000:], "raw_stderr": p.stderr[-1000:]}
                return {"rc": p.returncode, "result": payload}
            runtime_audit = {
                "strict": parse_audit(strict),
                "allow_pthread": parse_audit(allow),
            }

        def med(vals: list[float]) -> float:
            return statistics.median(vals)

        phase_median = {k: med([float(x) for x in v]) for k, v in phase_samples.items()}
        gen_cycles = 1_000_000
        arena_cycles = 1_000_000
        clear_cycles = 2_000
        clear_elems = 64
        reset_cycles = 10_000
        reset_elems = 16
        empty_resets = 1_000_000

        derived = {
            "gen_ns_per_iteration": phase_median["gen_ns"] / gen_cycles,
            "gen_ns_per_elementary_op": phase_median["gen_ns"] / (gen_cycles * 3),
            "arena_ns_per_iteration": phase_median["arena_ns"] / arena_cycles,
            "arena_ns_per_elementary_op": phase_median["arena_ns"] / (arena_cycles * 3),
            "clear_ns_per_cycle_including_64_inserts": phase_median["clear_ns"] / clear_cycles,
            "clear_ns_per_element_including_insert": phase_median["clear_ns"] / (clear_cycles * clear_elems),
            "reset_ns_per_cycle_including_16_allocs": phase_median["reset_ns"] / reset_cycles,
            "reset_ns_per_element_including_alloc": phase_median["reset_ns"] / (reset_cycles * reset_elems),
            "empty_reset_ns_per_reset": phase_median["empty_reset_ns"] / empty_resets,
        }

        head = run_capture(["git", "-C", str(ROOT), "rev-parse", "HEAD"]).stdout.strip()
        dirty = bool(run_capture(["git", "-C", str(ROOT), "status", "--porcelain"]).stdout.strip())
        receipt = {
            "schema": "chemical-arena-micro.v1",
            "suite": "micro",
            "workload": "arena",
            "tier": "exploratory",
            "claim": False,
            "status": "ok",
            "note": (
                "Exploratory A1.6 Arena/GenArena receipt; no perf claim. "
                "Internal phase timings via std::chrono::Instant; load/pin recorded honestly. "
                "Arena/GenArena clear/reset drop values per element because std has no "
                "TriviallyDrop marker in this additive phase; research ~65 ns alloc/~41 ns "
                "reset figures are directional context only, not apples-to-apples targets."
            ),
            "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "commit": {"head": head, "head_dirty": dirty},
            "compiler": {
                "path": str(compiler),
                "sha256": sha256_file(compiler),
                "flags": ["--mode", "release_fast", "--no-cache"],
                "compile_ms": compile_ms,
            },
            "source": {
                "mod": str(mod_path.relative_to(ROOT)),
                "main": str(main_path.relative_to(ROOT)),
                "main_sha256": sha256_file(main_path),
                "unsafe_token_count": unsafe_tokens,
                "safe_tier_no_unsafe": unsafe_tokens == 0,
            },
            "environment": {
                "cpu": cpu_model(),
                "vcpus": os.cpu_count(),
                "os": platform.platform(),
                "load_1m_start": loads[0],
                "load_1m_max": max(loads),
                "load_ok": max(loads) <= 0.5,
                "cpu_pin": cpu,
                "pinned": pinned,
            },
            "check": {
                "checksums": checksum,
                "expected": expected_checksum,
                "ok": checksum == expected_checksum,
            },
            "workload": {
                "gen_cycles": gen_cycles,
                "arena_cycles": arena_cycles,
                "clear_cycles": clear_cycles,
                "clear_elements_per_cycle": clear_elems,
                "reset_cycles": reset_cycles,
                "reset_elements_per_cycle": reset_elems,
                "empty_resets": empty_resets,
                "operations": {
                    "gen": "insert -> get_mut -> remove (3 elementary ops/cycle)",
                    "arena": "alloc -> get_mut -> remove (3 elementary ops/cycle)",
                    "clear": "64 inserts + clear (drops live values, bumps slot generations)",
                    "reset": "16 allocs + reset (drops live values, clears slots, bumps epoch)",
                    "empty_reset": "reset on empty Arena (epoch bump only)",
                },
            },
            "measurements": {
                "runs": args.runs,
                "warmup": args.warmup,
                "phase_ns_samples": phase_samples,
                "phase_ns_median": phase_median,
                "derived": derived,
                "wall_ms_samples": wall_ms_samples,
                "wall_ms_median": med(wall_ms_samples),
                "peak_rss_kb": rss_kb,
                "binary_bytes": binary_bytes,
                "stripped_binary_bytes": stripped_bytes,
            },
            "directional_research_targets": {
                "reference_only": True,
                "alloc_ns_target": 65.0,
                "reset_ns_target": 41.0,
                "note": (
                    "Research §4.5 published Blood-equivalent directional targets (~65 ns alloc, "
                    "~41 ns reset for no-drop/O(1) reset designs). Recorded actuals above are "
                    "different operations and this receipt is exploratory with no claim."
                ),
            },
            "runtime_audit": runtime_audit,
            "artifacts": {
                "receipt": str((out_dir / "receipt.json").relative_to(ROOT)),
                "summary": str((out_dir / "summary.md").relative_to(ROOT)),
            },
        }
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")

        def fmt(x: float) -> str:
            return f"{x:.2f}"

        load_ok = receipt["environment"]["load_ok"]
        rss_str = f"{rss_kb} KiB" if rss_kb is not None else "unavailable"
        summary = f"""# A1.6 Arena / GenArena Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Source safe-tier unsafe token count: `{unsafe_tokens}`.

- Compiler: `{compiler}` (sha256 `{receipt['compiler']['sha256'][:16]}…`)
- Commit: `{head}` (dirty={dirty})
- Compile time: `{compile_ms:.1f}` ms
- Load 1m start/max: `{loads[0]:.2f}` / `{max(loads):.2f}` (load_ok={load_ok})
- CPU pin: `{cpu}` pinned={pinned}
- Checksums: `{checksum}` (expected `{expected_checksum}`, ok={checksum == expected_checksum})
- Peak RSS: `{rss_str}`; binary `{binary_bytes}` B, stripped `{stripped_bytes}` B
- Runtime audit strict rc: `{runtime_audit.get('strict', {}).get('rc')}`, with `--allow-pthread` rc: `{runtime_audit.get('allow_pthread', {}).get('rc')}` (see receipt for details)
- Wall time median: `{med(wall_ms_samples):.2f}` ms over {args.runs} runs

| Phase | Median ns | Derived |
|---|---:|---:|
| GenArena insert/get_mut/remove (1e6 cycles) | {phase_median['gen_ns']:.0f} | {derived['gen_ns_per_iteration']:.2f} ns/cycle, {derived['gen_ns_per_elementary_op']:.2f} ns/op |
| Arena alloc/get_mut/remove (1e6 cycles) | {phase_median['arena_ns']:.0f} | {derived['arena_ns_per_iteration']:.2f} ns/cycle, {derived['arena_ns_per_elementary_op']:.2f} ns/op |
| GenArena 64 insert + clear (2000 cycles) | {phase_median['clear_ns']:.0f} | {derived['clear_ns_per_cycle_including_64_inserts']:.2f} ns/cycle, {derived['clear_ns_per_element_including_insert']:.2f} ns/element |
| Arena 16 alloc + reset (10000 cycles) | {phase_median['reset_ns']:.0f} | {derived['reset_ns_per_cycle_including_16_allocs']:.2f} ns/cycle, {derived['reset_ns_per_element_including_alloc']:.2f} ns/element |
| Arena empty reset (1e6 resets) | {phase_median['empty_reset_ns']:.0f} | {derived['empty_reset_ns_per_reset']:.2f} ns/reset |

Directional research context only: ~65 ns alloc / ~41 ns reset (research §4.5,
no-drop O(1) reset design). This phase uses normal per-element drop semantics
(no `TriviallyDrop` marker exists in std), so reset/clear timings include drop
scans and are not direct equivalents; no claim is made.
"""
        (out_dir / "summary.md").write_text(summary)
        print(f"wrote {out_dir / 'receipt.json'}")
        print(f"wrote {out_dir / 'summary.md'}")
        print(json.dumps({
            "checksums": checksum,
            "derived": derived,
            "compile_ms": compile_ms,
            "binary_bytes": binary_bytes,
            "stripped_bytes": stripped_bytes,
            "peak_rss_kb": rss_kb,
            "load_ok": load_ok,
            "unsafe_tokens": unsafe_tokens,
        }, indent=2))
        return 0
    finally:
        shutil.rmtree(tmp_root, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
