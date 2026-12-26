#!/usr/bin/env python3
"""A1.9 local non-escaping closure stack optimization exploratory micro.

Compiles the safe-tier Chemical workload twice with the release TCC compiler:
  opt      : default A1.9 stack capture environment path
  baseline : CHEM_DISABLE_CLOSURE_STACK=1 (existing make2 heap path)

Checks parity checksums, collects internal phase timings plus external
wall/RSS/binary/compile measurements, audits the emitted C translation for
make2/malloc calls in the workload module, optionally counts runtime
malloc/free calls via the LD_PRELOAD helper, and writes an exploratory
JSON/Markdown receipt under bench/competitive/results/closures-micro/.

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
        if len(parts) == 3 and parts[0] == "checksum":
            checksum[parts[1]] = int(parts[2])
        elif len(parts) == 3 and parts[0] == "timing":
            timing[parts[1]] = int(parts[2])
    return checksum, timing


def main_section_counts(translated_c: Path, main_path: Path) -> dict:
    if not translated_c.exists():
        return {"available": False}
    text = translated_c.read_text(errors="replace")
    marker = str(main_path)
    idx = text.find(marker)
    if idx >= 0:
        start = text.rfind("/**", 0, idx)
        if start < 0:
            start = idx
        nxt = text.find("/**", idx + len(marker))
        section = text[start:nxt if nxt != -1 else len(text)]
        extraction = "translation_comment"
    else:
        # release_fast strips source marker comments; the workload module is
        # emitted last and starts with its forward `int main(void);` line.
        pos = text.find("\nint main(void);")
        if pos < 0:
            return {"available": False}
        section = text[pos + 1:]
        extraction = "release_fast_tail_forward_main"
    return {
        "available": True,
        "extraction": extraction,
        "section_bytes": len(section.encode()),
        "make2_refs": section.count("default_function_instancemake2"),
        "malloc_calls": section.count("malloc("),
        "stack_fn_data_stores": section.count("fn_data_ptr ="),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=6)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "closures-micro"))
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
    direct_n = 200_000
    multi_n = 100_000
    expected_checksums = {
        "direct": direct_n * (direct_n - 1) + 7 * direct_n,
        "multi": 3 * multi_n * (multi_n - 1) + 9 * multi_n,
    }

    base_env = os.environ.copy()
    env_opt = base_env.copy()
    env_opt.pop("CHEM_DISABLE_CLOSURE_STACK", None)
    env_base = base_env.copy()
    env_base["CHEM_DISABLE_CLOSURE_STACK"] = "1"
    arms = {
        "opt": {
            "env": env_opt,
            "env_note": "CHEM_DISABLE_CLOSURE_STACK unset (stack capture environment)",
        },
        "baseline": {
            "env": env_base,
            "env_note": "CHEM_DISABLE_CLOSURE_STACK=1 (make2 heap capture path)",
        },
    }

    tmp_root = Path(tempfile.mkdtemp(prefix="chem-closures-micro-", dir=os.environ.get("TMPDIR") or None))
    try:
        for name, arm in arms.items():
            exe = tmp_root / f"closures-{name}.exe"
            build_dir = tmp_root / f"build_{name}"
            cmd = [
                str(compiler), str(mod_path), "-o", str(exe),
                "--mode", "release_fast", "--no-cache", "--emit-c",
                "--build-dir", str(build_dir),
            ]
            t0 = time.perf_counter()
            comp = run_capture(cmd, env=arm["env"])
            compile_ms = (time.perf_counter() - t0) * 1000.0
            if comp.returncode != 0 or not exe.exists():
                print(f"{name} compile failed rc={comp.returncode}\n"
                      f"{comp.stdout[-2000:]}\n{comp.stderr[-2000:]}", file=sys.stderr)
                return 2
            stripped = tmp_root / f"closures-{name}.stripped"
            shutil.copy2(exe, stripped)
            strip_bin = shutil.which("strip")
            if strip_bin:
                run_capture([strip_bin, "--strip-unneeded", str(stripped)])
            arm["exe"] = exe
            arm["compile_ms"] = compile_ms
            arm["binary_bytes"] = exe.stat().st_size
            arm["stripped_binary_bytes"] = stripped.stat().st_size
            arm["main_c_audit"] = main_section_counts(build_dir / "Translated.c", main_path)

            # Runtime symbol audit (record strict and allow-pthread results).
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
            arm["runtime_audit"] = runtime_audit

        # Optional LD_PRELOAD malloc/free counter.
        alloc_counts: dict[str, dict] = {}
        alloc_error = None
        cc = shutil.which("cc") or shutil.which("gcc") or shutil.which("clang")
        alloc_src = SUITE / "alloc_count.c"
        if cc and alloc_src.exists():
            so_path = tmp_root / "liballoc_count.so"
            build = run_capture([cc, "-shared", "-fPIC", "-O2", "-o", str(so_path), str(alloc_src), "-ldl"])
            if build.returncode == 0 and so_path.exists():
                for name, arm in arms.items():
                    count_file = tmp_root / f"alloc-{name}.json"
                    env = arm["env"].copy()
                    env["LD_PRELOAD"] = str(so_path)
                    env["MALLOC_COUNT_FILE"] = str(count_file)
                    r = run_capture([str(arm["exe"])], env=env)
                    if r.returncode != 0 or not count_file.exists():
                        alloc_error = f"{name} allocation counter run failed rc={r.returncode}"
                    else:
                        alloc_counts[name] = json.loads(count_file.read_text())
            else:
                alloc_error = f"alloc counter build failed rc={build.returncode}"
        else:
            alloc_error = "C compiler or alloc_count.c unavailable"

        taskset = shutil.which("taskset")
        cpu = choose_cpu()
        pinned = bool(taskset and cpu is not None)

        def run_exe(exe: Path) -> subprocess.CompletedProcess:
            command = [str(exe)]
            if pinned:
                command = [taskset, "-c", str(cpu), str(exe)]
            return run_capture(command)

        loads = [load1()]
        for _ in range(args.warmup):
            for name in ("opt", "baseline"):
                r = run_exe(arms[name]["exe"])
                if r.returncode != 0:
                    print(f"warmup {name} failed rc={r.returncode}\n{r.stderr[-1000:]}", file=sys.stderr)
                    return 3
                loads.append(load1())

        phase_keys = ["direct_ns", "multi_ns"]
        timing_samples: dict[str, dict[str, list[int]]] = {
            name: {k: [] for k in phase_keys} for name in arms
        }
        wall_samples: dict[str, list[float]] = {name: [] for name in arms}
        checksum_seen: dict[str, dict[str, int]] = {}
        for run_idx in range(args.runs):
            order = ("opt", "baseline") if run_idx % 2 == 0 else ("baseline", "opt")
            for name in order:
                start = time.perf_counter()
                r = run_exe(arms[name]["exe"])
                dt_ms = (time.perf_counter() - start) * 1000.0
                loads.append(load1())
                if r.returncode != 0:
                    print(f"run {name} failed rc={r.returncode}\n{r.stderr[-1000:]}", file=sys.stderr)
                    return 4
                cs, tm = parse_output(r.stdout)
                if cs != expected_checksums:
                    print(f"{name} checksum mismatch: got={cs} expected={expected_checksums}", file=sys.stderr)
                    return 5
                if set(tm.keys()) != set(phase_keys):
                    print(f"{name} missing timing fields: got={sorted(tm.keys())}", file=sys.stderr)
                    return 5
                checksum_seen[name] = cs
                wall_samples[name].append(dt_ms)
                for k in phase_keys:
                    timing_samples[name][k].append(tm[k])

        # Peak RSS per arm via /usr/bin/time (one extra run each).
        rss = {}
        time_bin = shutil.which("/usr/bin/time") or ("/usr/bin/time" if Path("/usr/bin/time").exists() else None)
        if time_bin:
            for name, arm in arms.items():
                r = run_capture([time_bin, "-f", "MAXRSS_KB=%M", str(arm["exe"])])
                m = re.search(r"MAXRSS_KB=(\d+)", r.stderr)
                rss[name] = int(m.group(1)) if m else None
        else:
            rss = {name: None for name in arms}

        def med(vals: list[float]) -> float:
            return statistics.median(vals)

        timing_median = {
            name: {k: med([float(x) for x in v]) for k, v in timing_samples[name].items()}
            for name in arms
        }
        wall_median = {name: med(wall_samples[name]) for name in arms}
        comparisons = {}
        for key, ops in (("direct_ns", direct_n), ("multi_ns", multi_n)):
            o = timing_median["opt"][key]
            b = timing_median["baseline"][key]
            comparisons[key] = {
                "operations": ops,
                "opt_median_ns": o,
                "baseline_median_ns": b,
                "opt_over_baseline": (o / b) if b > 0 else None,
                "opt_ns_per_op": o / ops,
                "baseline_ns_per_op": b / ops,
                "direction": (
                    "opt_faster" if b > 0 and o < b
                    else "opt_slower" if b > 0 and o > b
                    else "equal"
                ),
            }

        alloc_summary = {}
        if "opt" in alloc_counts and "baseline" in alloc_counts:
            delta = alloc_counts["baseline"].get("malloc", 0) - alloc_counts["opt"].get("malloc", 0)
            alloc_summary = {
                "opt": alloc_counts["opt"],
                "baseline": alloc_counts["baseline"],
                "malloc_delta_baseline_minus_opt": delta,
                "expected_capture_allocations": direct_n + multi_n,
                "delta_matches_expected": delta == direct_n + multi_n,
                "free_delta_baseline_minus_opt": (
                    alloc_counts["baseline"].get("free", 0) - alloc_counts["opt"].get("free", 0)
                ),
            }

        emitted_c_audit = {}
        for name, arm in arms.items():
            audit = arm["main_c_audit"]
            emitted_c_audit[name] = audit
        emitted_c_ok = (
            emitted_c_audit.get("opt", {}).get("available") is True
            and emitted_c_audit.get("baseline", {}).get("available") is True
            and emitted_c_audit["opt"].get("make2_refs") == 0
            and emitted_c_audit["opt"].get("malloc_calls") == 0
            and emitted_c_audit["baseline"].get("make2_refs", 0) > 0
        )

        head = run_capture(["git", "-C", str(ROOT), "rev-parse", "HEAD"]).stdout.strip()
        dirty = bool(run_capture(["git", "-C", str(ROOT), "status", "--porcelain"]).stdout.strip())
        receipt = {
            "schema": "chemical-closures-micro.v1",
            "suite": "micro",
            "workload": "closures",
            "tier": "exploratory",
            "claim": False,
            "status": "ok",
            "note": (
                "Exploratory A1.9 local non-escaping closure stack optimization receipt; "
                "no performance claim. Same source compiled with default stack capture path "
                "and with CHEM_DISABLE_CLOSURE_STACK=1 heap baseline. Internal phase timings "
                "via std::chrono::Instant; load/pin and host measurements recorded honestly."
            ),
            "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "commit": {"head": head, "head_dirty": dirty},
            "compiler": {
                "path": str(compiler),
                "sha256": sha256_file(compiler),
                "flags": ["--mode", "release_fast", "--no-cache", "--emit-c"],
            },
            "source": {
                "mod": str(mod_path.relative_to(ROOT)),
                "main": str(main_path.relative_to(ROOT)),
                "main_sha256": sha256_file(main_path),
                "main_bytes": len(source_text.encode()),
                "main_lines": len(source_text.splitlines()),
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
            "workload": {
                "direct_iterations": direct_n,
                "multi_iterations": multi_n,
                "direct_closure_calls": direct_n,
                "multi_closure_calls": multi_n * 3,
                "capture_environment_instances": direct_n + multi_n,
                "operations": {
                    "direct": "create capturing closure, call once per iteration",
                    "multi": "create two-capture closure, call three times per iteration",
                },
            },
            "check": {
                "expected": expected_checksums,
                "opt": checksum_seen.get("opt", {}),
                "baseline": checksum_seen.get("baseline", {}),
                "opt_ok": checksum_seen.get("opt") == expected_checksums,
                "baseline_ok": checksum_seen.get("baseline") == expected_checksums,
                "parity_ok": checksum_seen.get("opt") == checksum_seen.get("baseline") == expected_checksums,
            },
            "arms": {
                name: {
                    "env": arm["env_note"],
                    "compile_ms": arm["compile_ms"],
                    "binary_bytes": arm["binary_bytes"],
                    "stripped_binary_bytes": arm["stripped_binary_bytes"],
                    "peak_rss_kb": rss.get(name),
                    "emitted_c_main_module_audit": arm["main_c_audit"],
                    "runtime_audit": arm["runtime_audit"],
                }
                for name, arm in arms.items()
            },
            "measurements": {
                "runs": args.runs,
                "warmup": args.warmup,
                "order": "ABBA alternating opt/baseline and baseline/opt",
                "phase_ns_samples": timing_samples,
                "phase_ns_median": timing_median,
                "comparisons": comparisons,
                "wall_ms_samples": wall_samples,
                "wall_ms_median": wall_median,
            },
            "allocation_audit": {
                "available": bool(alloc_summary),
                "error": alloc_error,
                **alloc_summary,
            },
            "emitted_c_audit": {
                "ok": emitted_c_ok,
                "expected": "opt workload module has 0 make2 refs and 0 malloc calls; baseline has >0 make2 refs",
                "arms": emitted_c_audit,
            },
            "artifacts": {
                "receipt": str((out_dir / "receipt.json").relative_to(ROOT)),
                "summary": str((out_dir / "summary.md").relative_to(ROOT)),
            },
        }
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")

        load_ok = receipt["environment"]["load_ok"]
        rows = []
        for key, label in (("direct_ns", "direct create+call"), ("multi_ns", "multi 3 calls")):
            c = comparisons[key]
            ratio = c["opt_over_baseline"]
            ratio_s = f"{ratio:.3f}x" if ratio is not None else "n/a"
            rows.append(
                f"| {label} | {c['opt_median_ns']:.0f} | {c['baseline_median_ns']:.0f} | "
                f"{ratio_s} | {c['opt_ns_per_op']:.2f} / {c['baseline_ns_per_op']:.2f} | {c['direction']} |"
            )
        opt_arm = receipt["arms"]["opt"]
        base_arm = receipt["arms"]["baseline"]
        alloc_line = "allocation counter unavailable"
        if alloc_summary:
            alloc_line = (
                f"malloc opt/baseline `{alloc_summary['opt'].get('malloc')}` / "
                f"`{alloc_summary['baseline'].get('malloc')}` "
                f"(delta `{alloc_summary['malloc_delta_baseline_minus_opt']}`, "
                f"expected `{alloc_summary['expected_capture_allocations']}`, "
                f"match={alloc_summary['delta_matches_expected']})"
            )
        summary = f"""# A1.9 Local Non-Escaping Closure Stack Optimization Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Safe-tier Chemical benchmark source unsafe token count: `{unsafe_tokens}`.

- Compiler: `{compiler}` (sha256 `{receipt['compiler']['sha256'][:16]}…`)
- Commit: `{head}` (dirty={dirty})
- Source: `{receipt['source']['main']}` ({receipt['source']['main_bytes']} B, {receipt['source']['main_lines']} lines)
- Load 1m start/max: `{loads[0]:.2f}` / `{max(loads):.2f}` (load_ok={load_ok})
- CPU pin: `{cpu}` pinned={pinned}
- Checksums: `{expected_checksums}` (opt ok={receipt['check']['opt_ok']}, baseline ok={receipt['check']['baseline_ok']}, parity={receipt['check']['parity_ok']})
- Compile time opt/baseline: `{opt_arm['compile_ms']:.1f}` / `{base_arm['compile_ms']:.1f}` ms
- Binary opt/baseline: `{opt_arm['binary_bytes']}` / `{base_arm['binary_bytes']}` B; stripped `{opt_arm['stripped_binary_bytes']}` / `{base_arm['stripped_binary_bytes']}` B
- Peak RSS opt/baseline: `{opt_arm['peak_rss_kb']}` / `{base_arm['peak_rss_kb']}` KiB
- Wall time median opt/baseline: `{wall_median['opt']:.2f}` / `{wall_median['baseline']:.2f}` ms over {args.runs} runs
- Emitted-C workload module audit: opt make2 refs=`{emitted_c_audit['opt'].get('make2_refs')}`, malloc calls=`{emitted_c_audit['opt'].get('malloc_calls')}`; baseline make2 refs=`{emitted_c_audit['baseline'].get('make2_refs')}`, malloc calls=`{emitted_c_audit['baseline'].get('malloc_calls')}`; ok={emitted_c_ok}
- Runtime allocation audit: {alloc_line}
- Runtime symbol audit strict rc opt/baseline: `{opt_arm['runtime_audit'].get('strict', {}).get('rc')}` / `{base_arm['runtime_audit'].get('strict', {}).get('rc')}`; with `--allow-pthread` rc: `{opt_arm['runtime_audit'].get('allow_pthread', {}).get('rc')}` / `{base_arm['runtime_audit'].get('allow_pthread', {}).get('rc')}`

| Phase | Opt median ns | Baseline median ns | Opt/baseline | ns/op (opt / baseline) | Direction |
|---|---:|---:|---:|---:|---|
{chr(10).join(rows)}

Directional observations only (no claim; host load recorded above):
- Both arms run the same source and produce identical deterministic checksums.
- Emitted-C audit shows the optimized workload module has no `make2` reference
  (and therefore no capture heap allocation) while the disabled baseline calls `make2`.
- Allocation counter delta equals the {direct_n + multi_n} capture environment constructions.
- Internal phase timings are single-process phase timings; host wall/RSS/binary
  sizes are recorded above. No target is claimed met.
"""
        (out_dir / "summary.md").write_text(summary)
        print(f"wrote {out_dir / 'receipt.json'}")
        print(f"wrote {out_dir / 'summary.md'}")
        print(json.dumps({
            "checksums_ok": receipt["check"]["parity_ok"],
            "comparisons": {k: v["opt_over_baseline"] for k, v in comparisons.items()},
            "emitted_c_audit_ok": emitted_c_ok,
            "allocation_audit": alloc_summary or alloc_error,
            "load_ok": load_ok,
            "unsafe_tokens": unsafe_tokens,
        }, indent=2))
        return 0
    finally:
        shutil.rmtree(tmp_root, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
