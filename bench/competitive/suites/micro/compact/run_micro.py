#!/usr/bin/env python3
"""A1.8 CompactVec / VarString exploratory micro benchmark.

Compiles the safe-tier Chemical workload with the release TCC compiler, checks
deterministic checksums and layout bytes, collects internal phase timings +
external wall/RSS/size/compile measurements, audits runtime symbols and source
unsafe tokens, and writes an exploratory JSON/Markdown receipt under
bench/competitive/results/compact-micro/.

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


def source_stats(path: Path) -> dict:
    text = path.read_text()
    return {
        "path": str(path.relative_to(ROOT)),
        "bytes": len(text.encode()),
        "lines": len(text.splitlines()),
        "sha256": sha256_file(path),
        "whitespace_tokens": len(text.split()),
        "unsafe_token_count": len(re.findall(r"\bunsafe\b", text)),
        "unsafe_block_or_call_count": len(re.findall(r"\bunsafe\s*[{(]", text)),
        "public_unsafe_func_count": len(re.findall(r"\bpublic\s+unsafe\s+func\b", text)),
    }


def parse_output(stdout: str) -> tuple[list[int], dict[str, int], dict[str, int]]:
    layout: list[int] = []
    checksums: dict[str, int] = {}
    timings: dict[str, int] = {}
    for line in stdout.splitlines():
        parts = line.strip().split()
        if len(parts) == 5 and parts[0] == "layout":
            layout = [int(x) for x in parts[1:]]
        elif len(parts) == 3 and parts[0] == "checksum":
            checksums[parts[1]] = int(parts[2])
        elif len(parts) == 3 and parts[0] == "timing":
            timings[parts[1]] = int(parts[2])
    return layout, checksums, timings


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=6)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "compact-micro"))
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    mod_path = SUITE / "chemical" / "chemical.mod"
    main_path = SUITE / "chemical" / "src" / "main.ch"
    compact_std_path = ROOT / "lang" / "libs" / "std" / "src" / "compact.ch"
    main_stats = source_stats(main_path)
    compact_stats = source_stats(compact_std_path)
    unsafe_tokens = main_stats["unsafe_token_count"]

    expected_layout = [16, 24, 16, 32]
    expected_checksums = {
        "cv_grow": 59999900000,
        "sv_grow": 59999900000,
        "cv_read": 199999000000,
        "sv_read": 199999000000,
        "cv_write": 20001700000,
        "sv_write": 20001700000,
        "cv_clear": 4032000,
        "sv_clear": 4032000,
        "cs_len": 1200000,
        "ss_len": 1200000,
        "cs_sum": 212175000,
        "ss_sum": 212175000,
        "cs_clear": 128000,
        "ss_clear": 128000,
        "utf8_cv_len": 15,
        "utf8_ss_len": 15,
        "utf8_cv_sum": 2124,
        "utf8_ss_sum": 2124,
    }
    timing_keys = [
        "cv_grow_ns", "sv_grow_ns",
        "cv_read_ns", "sv_read_ns",
        "cv_write_ns", "sv_write_ns",
        "cv_clear_ns", "sv_clear_ns",
        "cs_append_ns", "ss_append_ns",
        "cs_read_ns", "ss_read_ns",
        "cs_clear_ns", "ss_clear_ns",
    ]
    pairs = [
        ("vec_grow", "cv_grow_ns", "sv_grow_ns", 200000, "push from empty"),
        ("vec_read", "cv_read_ns", "sv_read_ns", 2000000, "indexed at() read"),
        ("vec_write", "cv_write_ns", "sv_write_ns", 2000000, "indexed set() write"),
        ("vec_clear", "cv_clear_ns", "sv_clear_ns", 128000, "push+clear element"),
        ("str_append", "cs_append_ns", "ss_append_ns", 50000, "24-byte record append"),
        ("str_read", "cs_read_ns", "ss_read_ns", 3600000, "indexed at() byte read"),
        ("str_clear", "cs_clear_ns", "ss_clear_ns", 2000, "64-byte append+clear cycle"),
    ]

    tmp_root = Path(tempfile.mkdtemp(prefix="chem-compact-micro-", dir=os.environ.get("TMPDIR") or None))
    try:
        exe = tmp_root / "compact-micro.exe"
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

        timing_samples: dict[str, list[int]] = {k: [] for k in timing_keys}
        wall_ms_samples: list[float] = []
        layout_seen: list[int] = []
        checksum_seen: dict[str, int] = {}
        for _ in range(args.runs):
            start = time.perf_counter()
            r = run_exe()
            dt_ms = (time.perf_counter() - start) * 1000.0
            loads.append(load1())
            if r.returncode != 0:
                print(f"run failed rc={r.returncode}\n{r.stderr[-1000:]}", file=sys.stderr)
                return 4
            layout, cs, tm = parse_output(r.stdout)
            if layout != expected_layout:
                print(f"layout mismatch: got={layout} expected={expected_layout}", file=sys.stderr)
                return 5
            if cs != expected_checksums:
                print(f"checksum mismatch: got={cs} expected={expected_checksums}", file=sys.stderr)
                return 5
            if set(tm.keys()) != set(timing_keys):
                print(f"missing timing fields: got={sorted(tm.keys())}", file=sys.stderr)
                return 5
            layout_seen = layout
            checksum_seen = cs
            wall_ms_samples.append(dt_ms)
            for k in timing_keys:
                timing_samples[k].append(tm[k])

        def med(vals: list[float]) -> float:
            return statistics.median(vals)

        timing_median = {k: med([float(x) for x in v]) for k, v in timing_samples.items()}
        comparisons = {}
        directional_wins = []
        directional_losses = []
        for name, ckey, skey, ops, unit in pairs:
            cns = timing_median[ckey]
            sns = timing_median[skey]
            ratio = cns / sns if sns > 0 else None
            entry = {
                "compact_key": ckey,
                "std_key": skey,
                "operations": ops,
                "unit": unit,
                "compact_median_ns": cns,
                "std_median_ns": sns,
                "compact_ns_per_op": cns / ops,
                "std_ns_per_op": sns / ops,
                "compact_over_std": ratio,
                "direction": (
                    "compact_faster" if ratio is not None and ratio < 1.0
                    else "compact_slower" if ratio is not None and ratio > 1.0
                    else "equal"
                ),
            }
            comparisons[name] = entry
            if ratio is not None and ratio < 1.0:
                directional_wins.append(name)
            elif ratio is not None and ratio > 1.0:
                directional_losses.append(name)

        rss_kb = None
        time_bin = shutil.which("/usr/bin/time") or shutil.which("time")
        if time_bin:
            r = run_capture([time_bin, "-f", "MAXRSS_KB=%M", str(exe)])
            m = re.search(r"MAXRSS_KB=(\d+)", r.stderr)
            if m:
                rss_kb = int(m.group(1))

        stripped = tmp_root / "compact-micro.stripped"
        shutil.copy2(exe, stripped)
        strip_bin = shutil.which("strip")
        if strip_bin:
            run_capture([strip_bin, "--strip-unneeded", str(stripped)])
        binary_bytes = exe.stat().st_size
        stripped_bytes = stripped.stat().st_size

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

        head = run_capture(["git", "-C", str(ROOT), "rev-parse", "HEAD"]).stdout.strip()
        dirty = bool(run_capture(["git", "-C", str(ROOT), "status", "--porcelain"]).stdout.strip())
        receipt = {
            "schema": "chemical-compact-micro.v1",
            "suite": "micro",
            "workload": "compact",
            "tier": "exploratory",
            "claim": False,
            "status": "ok",
            "note": (
                "Exploratory A1.8 CompactVec/VarString receipt; no perf claim. "
                "Internal phase timings via std::chrono::Instant; load/pin recorded honestly. "
                "VarString validates UTF-8 on every append while std::string does not, so "
                "append is expected to be slower; compact header/read results are directional only."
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
                "main_sha256": main_stats["sha256"],
                "main_unsafe_token_count": unsafe_tokens,
                "safe_tier_no_unsafe": unsafe_tokens == 0,
                "main_stats": main_stats,
                "compact_std_source": compact_stats,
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
            "layout": {
                "order": ["CompactVec<u64>", "vector<u64>", "VarString", "std::string"],
                "bytes": layout_seen,
                "expected_bytes": expected_layout,
                "ok": layout_seen == expected_layout,
            },
            "check": {
                "checksums": checksum_seen,
                "expected": expected_checksums,
                "ok": checksum_seen == expected_checksums,
            },
            "workload": {
                "vec_elements": 200000,
                "vec_read_passes": 10,
                "vec_write_passes": 10,
                "clear_cycles": 2000,
                "clear_elements_per_cycle": 64,
                "string_records": 50000,
                "string_bytes_per_record": 24,
                "string_read_passes": 3,
                "utf8_probe": "héllo 水 😀",
                "operations": {name: unit for name, _, _, _, unit in pairs},
            },
            "measurements": {
                "runs": args.runs,
                "warmup": args.warmup,
                "timing_ns_samples": timing_samples,
                "timing_ns_median": timing_median,
                "comparisons": comparisons,
                "directional_wins": directional_wins,
                "directional_losses": directional_losses,
                "wall_ms_samples": wall_ms_samples,
                "wall_ms_median": med(wall_ms_samples),
                "peak_rss_kb": rss_kb,
                "binary_bytes": binary_bytes,
                "stripped_binary_bytes": stripped_bytes,
            },
            "runtime_audit": runtime_audit,
            "artifacts": {
                "receipt": str((out_dir / "receipt.json").relative_to(ROOT)),
                "summary": str((out_dir / "summary.md").relative_to(ROOT)),
            },
        }
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")

        def fmt(x: float) -> str:
            return f"{x:.3f}"

        load_ok = receipt["environment"]["load_ok"]
        rss_str = f"{rss_kb} KiB" if rss_kb is not None else "unavailable"
        rows = []
        for name, _, _, ops, unit in pairs:
            c = comparisons[name]
            ratio = c["compact_over_std"]
            ratio_s = f"{ratio:.3f}x" if ratio is not None else "n/a"
            rows.append(
                f"| {name} | {c['compact_median_ns']:.0f} | {c['std_median_ns']:.0f} | "
                f"{ratio_s} | {c['compact_ns_per_op']:.2f} / {c['std_ns_per_op']:.2f} | {unit} |"
            )
        summary = f"""# A1.8 CompactVec / VarString Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Safe-tier Chemical benchmark source unsafe token count: `{unsafe_tokens}`.
> `compact.ch` whitespace tokens `{compact_stats['whitespace_tokens']}`,
> `unsafe` token occurrences `{compact_stats['unsafe_token_count']}`,
> `public unsafe func` count `{compact_stats['public_unsafe_func_count']}`.

- Compiler: `{compiler}` (sha256 `{receipt['compiler']['sha256'][:16]}…`)
- Commit: `{head}` (dirty={dirty})
- Compile time: `{compile_ms:.1f}` ms
- Load 1m start/max: `{loads[0]:.2f}` / `{max(loads):.2f}` (load_ok={load_ok})
- CPU pin: `{cpu}` pinned={pinned}
- Layout bytes `[CompactVec<u64>, vector<u64>, VarString, std::string]`: `{layout_seen}` (ok={layout_seen == expected_layout})
- Checksums: all {len(expected_checksums)} parity checksums match (ok={checksum_seen == expected_checksums})
- Peak RSS: `{rss_str}`; binary `{binary_bytes}` B, stripped `{stripped_bytes}` B
- Runtime audit strict rc: `{runtime_audit.get('strict', {}).get('rc')}`, with `--allow-pthread` rc: `{runtime_audit.get('allow_pthread', {}).get('rc')}`
- Wall time median: `{med(wall_ms_samples):.2f}` ms over {args.runs} runs

| Phase | Compact median ns | std median ns | Compact/std | ns/op (compact / std) | Operation |
|---|---:|---:|---:|---:|---|
{chr(10).join(rows)}

Directional observations only (no claim; host load recorded above):
- CompactVec header `16 B` vs `vector` `24 B`; VarString `16 B` vs `string` `32 B`.
- Directional compact wins: `{', '.join(directional_wins) if directional_wins else 'none'}`.
- Directional compact losses: `{', '.join(directional_losses) if directional_losses else 'none'}`.
- VarString append validates UTF-8 per call whereas `std::string::append_view` does not;
  it is expected to lose on append unless input validation dominates differently.
- Internal timings are single-process phase timings; external wall/RSS and binary sizes are
  recorded above. No target is claimed met.
"""
        (out_dir / "summary.md").write_text(summary)
        print(f"wrote {out_dir / 'receipt.json'}")
        print(f"wrote {out_dir / 'summary.md'}")
        print(json.dumps({
            "layout": layout_seen,
            "checksums_ok": True,
            "comparisons": {k: v["compact_over_std"] for k, v in comparisons.items()},
            "wins": directional_wins,
            "losses": directional_losses,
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
