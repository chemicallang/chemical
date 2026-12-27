#!/usr/bin/env python3
"""A1.11 construct-in-destination exploratory micro + copy/parity audit.

Compiles the safe-tier Chemical workload with the release TCC compiler twice:
  opt      : default A1.11 destination-aware lowering
  baseline : CHEM_DISABLE_CONSTRUCT_IN_DEST=1 (exact temp+move/copy baseline)

Checks checksum/drop/drop_sum parity, collects structural copy evidence from
emitted MIR and C, measures ABBA wall/RSS/binary/compile, and writes an
exploratory receipt (claim=false) under bench/competitive/results/
construct-dest-micro/. Not claim-grade; no performance claim is made.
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


def run_cmd(cmd: list[str], env: dict[str, str] | None = None,
            timeout: int = 240) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, env=env,
                          timeout=timeout)


def make_env(disabled: bool) -> dict[str, str]:
    env = os.environ.copy()
    env.pop("CHEM_DISABLE_CONSTRUCT_IN_DEST", None)
    if disabled:
        env["CHEM_DISABLE_CONSTRUCT_IN_DEST"] = "1"
    return env


def parse_output(stdout: str) -> tuple[dict[str, int], dict[str, int]]:
    counters: dict[str, int] = {}
    timing: dict[str, int] = {}
    for line in stdout.splitlines():
        parts = line.strip().split()
        if len(parts) == 2 and parts[0] in ("checksum", "drops", "drop_sum"):
            counters[parts[0]] = int(parts[1])
        elif len(parts) == 3 and parts[0] == "timing":
            timing[parts[1]] = int(parts[2])
    return counters, timing


def compile_arm(compiler: Path, mod: Path, exe: Path, build_dir: Path,
                env: dict[str, str], dump_mir: bool = False) -> dict:
    if build_dir.exists():
        shutil.rmtree(build_dir)
    build_dir.mkdir(parents=True, exist_ok=True)
    cmd = [str(compiler), str(mod), "--mode", "release_fast", "--no-cache",
           "--emit-c", "--jobs", "1", "--build-dir", str(build_dir), "-o", str(exe)]
    cenv = env.copy()
    if dump_mir:
        cenv["MIR_C_DUMP"] = "cdest_micro"
        cenv["CHEM_MIR_LOWER_WORKERS"] = "1"
    t0 = time.perf_counter()
    r = run_cmd(cmd, env=cenv)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    if r.returncode != 0:
        raise RuntimeError(f"compile failed rc={r.returncode}\n{r.stderr[-2000:]}")
    mir = r.stderr if dump_mir else ""
    mir_push = ""
    if dump_mir:
        bdir2 = Path(str(build_dir) + "_pushdump")
        if bdir2.exists():
            shutil.rmtree(bdir2)
        bdir2.mkdir(parents=True, exist_ok=True)
        cmd2 = [str(compiler), str(mod), "--mode", "release_fast", "--no-cache",
                "--jobs", "1", "--build-dir", str(bdir2),
                "-o", str(exe.with_suffix(".pushdump.exe"))]
        cenv2 = env.copy()
        cenv2["MIR_C_DUMP"] = "push"
        cenv2["CHEM_MIR_LOWER_WORKERS"] = "1"
        r2 = run_cmd(cmd2, env=cenv2)
        if r2.returncode == 0:
            mir_push = r2.stderr
        shutil.rmtree(bdir2, ignore_errors=True)
    return {"compile_ms": dt_ms, "exe_bytes": exe.stat().st_size,
            "stripped_bytes": stripped_size(exe), "mir": mir, "mir_push": mir_push}


def stripped_size(exe: Path) -> int:
    tmp = exe.with_suffix(exe.suffix + ".stripped")
    shutil.copyfile(exe, tmp)
    run_cmd(["strip", str(tmp)])
    n = tmp.stat().st_size
    tmp.unlink(missing_ok=True)
    return n


def mir_copy_counts(mir: str) -> dict[str, int]:
    """Structural copy evidence over module MIR functions in the dump."""
    lines = mir.splitlines()
    # Restrict to functions emitted for the workload module (and its reachable
    # std vector<Record> instantiations are not identical across arms, so
    # report the whole-dump difference too). The module functions are those
    # inside `==== MIR cdest_micro_* ====` / `==== MIR main ====`.
    mod_lines: list[str] = []
    in_mod = False
    for line in lines:
        if line.startswith("==== MIR "):
            name = line[len("==== MIR "):].split()[0]
            in_mod = name.startswith("cdest_micro") or name == "main"
            continue
        if in_mod:
            mod_lines.append(line)
    mod_text = "\n".join(mod_lines)
    all_text = "\n".join(lines)
    def counts(text: str) -> dict[str, int]:
        move_init = len(re.findall(r"\bmove_init\b", text))
        # Aggregate load+store spill pattern (Param copy in old lowering).
        agg_spills = len(re.findall(
            r"=\s*load[^\n]*\n\s*store\s+p\d+,\s*%v", text))
        field_stores = len(re.findall(r"\bstore\s+\S+,\s*c\d+,\s*%v", text))
        sret_stores = len(re.findall(r"\bstore\s+%v\d+,\s*p\d+", text))
        return {
            "move_init": move_init,
            "aggregate_param_spills": agg_spills,
            "field_stores": field_stores,
            "sret_or_whole_stores": sret_stores,
        }
    mod = counts(mod_text)
    allc = counts(all_text)
    return {
        "module_move_init": mod["move_init"],
        "module_aggregate_param_spills": mod["aggregate_param_spills"],
        "module_field_stores": mod["field_stores"],
        "module_sret_or_whole_stores": mod["sret_or_whole_stores"],
        "all_move_init": allc["move_init"],
        "all_aggregate_param_spills": allc["aggregate_param_spills"],
        "all_sret_or_whole_stores": allc["sret_or_whole_stores"],
    }


def push_copy_counts(mir: str) -> dict[str, int]:
    text = "\n".join(mir.splitlines())
    return {
        "push_move_init": len(re.findall(r"\bmove_init\b", text)),
        "push_aggregate_param_spills": len(re.findall(
            r"=\s*load[^\n]*\n\s*store\s+p\d+,\s*%v", text)),
    }


def c_copy_audit(build_dir: Path) -> dict:
    translated = build_dir / "Translated.c"
    if not translated.exists():
        return {"available": False}
    text = translated.read_text(errors="replace")
    # Locate the workload module tail: functions prefixed cdest_micro_ and main.
    mod_functions = re.findall(
        r"^(?:static\s+)?(?:void|int)\s+(cdest_micro_[A-Za-z0-9_]+|main)\s*\([^;{]*\)\s*\{",
        text, flags=re.M)
    return {
        "available": True,
        "translated_c_bytes": len(text.encode()),
        "workload_function_decls": len(mod_functions),
        "memcpy_calls_total": text.count("memcpy("),
        "memset_calls_total": text.count("memset("),
        "whole_place_assigns_total": len(re.findall(
            r"__chx_p\d+\s*=\s*__chx_p\d+", text)),
    }


def run_arm(exe: Path, cpu: int | None, timeout: int = 120) -> tuple[int, dict[str, int], dict[str, int], float, int]:
    cmd = [str(exe)]
    if cpu is not None and shutil.which("taskset"):
        cmd = ["taskset", "-c", str(cpu), str(exe)]
    t0 = time.perf_counter()
    r = run_cmd(cmd, timeout=timeout)
    dt = (time.perf_counter() - t0) * 1000.0
    counters, timing = parse_output(r.stdout)
    # /usr/bin/time not portable; use resource from child through wait4 if available
    rss = -1
    try:
        import resource
        # subprocess.run reaps; report maxrss of children via RUSAGE_CHILDREN delta is noisy;
        # fall back to /proc-based wrapper only when explicitly requested.
    except Exception:
        pass
    return r.returncode, counters, timing, dt, rss


def run_with_rss(cmd: list[str], timeout: int = 120) -> tuple[int, str, int]:
    """Run command and measure its own peak RSS with /usr/bin/time -f %M if present."""
    if shutil.which("time") and Path("/usr/bin/time").exists():
        wcmd = ["/usr/bin/time", "-f", "%M"] + cmd
        r = run_cmd(wcmd, timeout=timeout)
        rss = -1
        lines = r.stderr.strip().splitlines()
        if lines:
            try:
                rss = int(lines[-1].strip())
            except ValueError:
                rss = -1
        return r.returncode, r.stdout, rss
    r = run_cmd(cmd, timeout=timeout)
    return r.returncode, r.stdout, -1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=6)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "construct-dest-micro"))
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    mod_path = SUITE / "chemical" / "chemical.mod"
    source_path = SUITE / "chemical" / "src" / "main.ch"
    source_text = source_path.read_text()
    unsafe_tokens = len(re.findall(r"\bunsafe\b", source_text))

    env_opt = make_env(False)
    env_base = make_env(True)
    arms = {
        "opt": {"env": env_opt, "disabled": False,
                "desc": "default A1.11 construct-in-destination"},
        "baseline": {"env": env_base, "disabled": True,
                     "desc": "CHEM_DISABLE_CONSTRUCT_IN_DEST=1 exact baseline"},
    }

    tmp = Path(tempfile.mkdtemp(prefix="chem-cdest-micro-", dir=os.environ.get("TMPDIR") or None))
    try:
        artifacts: dict[str, dict] = {}
        for arm_name, arm in arms.items():
            exe = tmp / f"{arm_name}.exe"
            bdir = tmp / f"{arm_name}_build"
            art = compile_arm(compiler, mod_path, exe, bdir, arm["env"], dump_mir=True)
            rc, counters, timing, _, _ = run_arm(exe, None)
            art.update({
                "exe": exe,
                "build_dir": bdir,
                "compile_rc": rc,
                "counters": counters,
                "timing_internal": timing,
                "mir_copy_counts": mir_copy_counts(art["mir"]),
                "push_copy_counts": push_copy_counts(art["mir_push"]),
                "c_copy_audit": c_copy_audit(bdir),
                "source_sha256": sha256_file(source_path),
            })
            artifacts[arm_name] = art

        opt_c = artifacts["opt"]["counters"]
        base_c = artifacts["baseline"]["counters"]
        parity_ok = (opt_c == base_c)
        # Oracle: exact drops/drop_sum/checksum computed by workload semantics.
        N = 100000
        BOX_N = 20000
        # per struct iteration drops: r, nested.inner, take temp, p, slot payload = 5
        # vector phase: 2 elements per iteration dropped with vector = 2*N
        # box phase: one boxed record per iteration = BOX_N
        expected_drops = 5 * N + 2 * N + BOX_N
        # sums for oracle
        def sum_i(n: int) -> int:
            return n * (n - 1) // 2
        # struct phase drop_sum:
        # r=a=x; nested.inner.a=x; take temp a=x+1; p a=7/8; slot payload a=x+2
        struct_sum = sum_i(N) * 4 + 3 * N + (N // 2) * 7 + (N // 2) * 8
        vector_sum = sum_i(N) + 4 * N  # r1 a = j+4 per iter (r0 a = j+3 dropped too)
        vector_sum += sum_i(N) + 3 * N  # wait: each vec has 2 records per iter:
        # pushed per j: record A a=j+3, record B a=j+4 -> both dropped at scope end
        vector_sum = (sum_i(N) + 3 * N) + (sum_i(N) + 4 * N)
        box_sum = sum_i(BOX_N)
        expected_drop_sum = struct_sum + vector_sum + box_sum
        oracle_ok = (opt_c.get("drops") == expected_drops and
                     opt_c.get("drop_sum") == expected_drop_sum)

        # Structural copy counts
        def delta(key: str) -> int:
            return (artifacts["baseline"]["mir_copy_counts"][key] -
                    artifacts["opt"]["mir_copy_counts"][key])
        copy_delta = {
            "move_init_eliminated": delta("all_move_init"),
            "aggregate_param_spills_eliminated": delta("all_aggregate_param_spills"),
            "sret_or_whole_stores_eliminated": delta("all_sret_or_whole_stores"),
            "module_move_init_before": artifacts["baseline"]["mir_copy_counts"]["module_move_init"],
            "module_move_init_after": artifacts["opt"]["mir_copy_counts"]["module_move_init"],
            "module_aggregate_param_spills_before": artifacts["baseline"]["mir_copy_counts"]["module_aggregate_param_spills"],
            "module_aggregate_param_spills_after": artifacts["opt"]["mir_copy_counts"]["module_aggregate_param_spills"],
            "module_sret_or_whole_stores_before": artifacts["baseline"]["mir_copy_counts"]["module_sret_or_whole_stores"],
            "module_sret_or_whole_stores_after": artifacts["opt"]["mir_copy_counts"]["module_sret_or_whole_stores"],
        }

        push_delta = {
            "push_move_init_before": artifacts["baseline"]["push_copy_counts"]["push_move_init"],
            "push_move_init_after": artifacts["opt"]["push_copy_counts"]["push_move_init"],
            "push_aggregate_param_spills_before": artifacts["baseline"]["push_copy_counts"]["push_aggregate_param_spills"],
            "push_aggregate_param_spills_after": artifacts["opt"]["push_copy_counts"]["push_aggregate_param_spills"],
        }
        copy_delta.update(push_delta)

        # Timing ABBA
        cpu = choose_cpu()
        load_start = load1()
        load_max = load_start
        samples: dict[str, dict[str, list[float]]] = {
            "opt": {"wall_ms": [], "struct_ns": [], "vector_ns": [], "box_ns": [], "rss_kb": []},
            "baseline": {"wall_ms": [], "struct_ns": [], "vector_ns": [], "box_ns": [], "rss_kb": []},
        }
        # warmup
        for _ in range(args.warmup):
            for arm_name in ("opt", "baseline"):
                run_arm(artifacts[arm_name]["exe"], cpu)
        order = ["opt", "baseline", "baseline", "opt"] * ((args.runs + 3) // 4)
        for arm_name in order[: args.runs * 2]:
            arm = arms[arm_name]
            exe = artifacts[arm_name]["exe"]
            inner_cmd = [str(exe)]
            if cpu is not None and shutil.which("taskset"):
                inner_cmd = ["taskset", "-c", str(cpu), str(exe)]
            rc, stdout, rss = run_with_rss(inner_cmd)
            counters, timing = parse_output(stdout)
            # parse wall timing separately via timed run for wall_ms
            _, _, _, wall_ms, _ = run_arm(exe, cpu)
            load_now = load1()
            load_max = max(load_max, load_now)
            samples[arm_name]["wall_ms"].append(wall_ms)
            samples[arm_name]["rss_kb"].append(rss)
            for k in ("struct_ns", "vector_ns", "box_ns"):
                samples[arm_name][k].append(timing.get(k, -1))

        def med(xs: list[float]) -> float:
            ys = [x for x in xs if x is not None and x >= 0]
            return float(statistics.median(ys)) if ys else -1.0

        summary = {}
        for arm_name in ("opt", "baseline"):
            summary[arm_name] = {
                "wall_ms_median": med(samples[arm_name]["wall_ms"]),
                "struct_ns_median": med(samples[arm_name]["struct_ns"]),
                "vector_ns_median": med(samples[arm_name]["vector_ns"]),
                "box_ns_median": med(samples[arm_name]["box_ns"]),
                "rss_kb_median": med(samples[arm_name]["rss_kb"]),
                "compile_ms": artifacts[arm_name]["compile_ms"],
                "exe_bytes": artifacts[arm_name]["exe_bytes"],
                "stripped_bytes": artifacts[arm_name]["stripped_bytes"],
            }
        ratios = {}
        for key in ("wall_ms_median", "struct_ns_median", "vector_ns_median", "box_ns_median"):
            b = summary["baseline"][key]
            o = summary["opt"][key]
            ratios[key] = (o / b) if b and b > 0 else None

        load_ok = load_max <= 0.5
        receipt = {
            "schema": "construct-dest-micro-exploratory.v1",
            "date": datetime.now(timezone.utc).isoformat(),
            "claim": False,
            "tier": "exploratory",
            "host": {
                "platform": platform.platform(),
                "cpu_model": cpu_model(),
                "cpu_pinned": cpu,
                "load1_start": load_start,
                "load1_max": load_max,
                "load_ok": load_ok,
            },
            "workload": {
                "source_path": str(source_path.relative_to(ROOT)),
                "source_sha256": sha256_file(source_path),
                "unsafe_tokens": unsafe_tokens,
                "safe_tier": unsafe_tokens == 0,
                "N": N,
                "BOX_N": BOX_N,
            },
            "compiler": {
                "path": str(compiler),
                "sha256": sha256_file(compiler),
                "release_tcc_bytes": compiler.stat().st_size,
            },
            "parity": {
                "checksum_drops_drop_sum_equal": parity_ok,
                "opt": opt_c,
                "baseline": base_c,
                "expected_drops": expected_drops,
                "expected_drop_sum": expected_drop_sum,
                "oracle_ok": oracle_ok,
            },
            "copy_evidence": copy_delta,
            "artifacts": {
                arm: {
                    "mir_copy_counts": artifacts[arm]["mir_copy_counts"],
                    "push_copy_counts": artifacts[arm]["push_copy_counts"],
                    "c_copy_audit": artifacts[arm]["c_copy_audit"],
                } for arm in arms
            },
            "measurements": {
                "arms": summary,
                "ratios_opt_over_baseline": ratios,
                "raw_samples": samples,
                "order": "ABBA",
                "runs": args.runs,
                "warmup": args.warmup,
                "note": "Exploratory only; wall/RSS may be noisy; no claim",
            },
        }
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")

        # Markdown summary
        md = []
        md.append("# A1.11 construct-in-destination micro — exploratory receipt\n")
        md.append(f"- **claim:** `false` (exploratory; load_ok={load_ok}, max_load={load_max:.2f})")
        md.append(f"- **date:** {receipt['date']}")
        md.append(f"- **host:** {receipt['host']['cpu_model']} (pinned cpu={cpu})")
        md.append(f"- **source:** `{receipt['workload']['source_path']}` unsafe_tokens={unsafe_tokens}")
        md.append(f"- **compiler:** `{compiler}` ({compiler.stat().st_size} B, sha256 `{receipt['compiler']['sha256'][:16]}…`)\n")
        md.append("## Parity / exact counters\n")
        md.append("| Arm | checksum | drops | drop_sum |")
        md.append("|---|---:|---:|---:|")
        for arm in ("opt", "baseline"):
            c = artifacts[arm]["counters"]
            md.append(f"| {arm} | {c.get('checksum')} | {c.get('drops')} | {c.get('drop_sum')} |")
        md.append(f"\nExpected drops={expected_drops}, drop_sum={expected_drop_sum}; oracle_ok={oracle_ok}, parity={parity_ok}.\n")
        md.append("## Structural copy evidence (MIR dump)\n")
        md.append("| Metric | Baseline | Opt | Eliminated |")
        md.append("|---|---:|---:|---:|")
        c = copy_delta
        md.append(f"| module move_init | {c['module_move_init_before']} | {c['module_move_init_after']} | {c['module_move_init_before']-c['module_move_init_after']} |")
        md.append(f"| module aggregate param spills | {c['module_aggregate_param_spills_before']} | {c['module_aggregate_param_spills_after']} | {c['module_aggregate_param_spills_before']-c['module_aggregate_param_spills_after']} |")
        md.append(f"| module sret/whole stores | {c['module_sret_or_whole_stores_before']} | {c['module_sret_or_whole_stores_after']} | {c['module_sret_or_whole_stores_before']-c['module_sret_or_whole_stores_after']} |")
        md.append(f"| all MIR move_init | - | - | {c['move_init_eliminated']} |")
        md.append(f"| all MIR aggregate param spills | - | - | {c['aggregate_param_spills_eliminated']} |")
        md.append(f"| vector push-family move_init | {c['push_move_init_before']} | {c['push_move_init_after']} | {c['push_move_init_before']-c['push_move_init_after']} |")
        md.append(f"| vector push-family aggregate param spills | {c['push_aggregate_param_spills_before']} | {c['push_aggregate_param_spills_after']} | {c['push_aggregate_param_spills_before']-c['push_aggregate_param_spills_after']} |\n")
        md.append("## Emitted-C copy audit (whole translation unit)\n")
        for arm_name in ("opt", "baseline"):
            ca = artifacts[arm_name]["c_copy_audit"]
            md.append(f"- {arm_name}: bytes={ca.get('translated_c_bytes')}, memcpy={ca.get('memcpy_calls_total')}, memset={ca.get('memset_calls_total')}, whole-place assigns={ca.get('whole_place_assigns_total')}")
        md.append("")
        md.append("## Timings (median; exploratory)\n")
        md.append("| Metric | Opt | Baseline | Opt/Baseline |")
        md.append("|---|---:|---:|---:|")
        for label, key in (("wall ms", "wall_ms_median"), ("struct phase ns", "struct_ns_median"),
                           ("vector phase ns", "vector_ns_median"), ("box phase ns", "box_ns_median"),
                           ("RSS KB", "rss_kb_median"), ("compile ms", "compile_ms")):
            o = summary["opt"][key]
            b = summary["baseline"][key]
            ratio = ratios.get(key)
            rtxt = f"{ratio:.3f}x" if ratio is not None else "-"
            md.append(f"| {label} | {o:.1f} | {b:.1f} | {rtxt} |")
        md.append(f"\nBinary sizes: opt {summary['opt']['exe_bytes']} B / baseline {summary['baseline']['exe_bytes']} B (stripped {summary['opt']['stripped_bytes']} / {summary['baseline']['stripped_bytes']} B).\n")
        (out_dir / "summary.md").write_text("\n".join(md) + "\n")

        print(json.dumps({
            "parity_ok": parity_ok,
            "oracle_ok": oracle_ok,
            "copy_evidence": copy_delta,
            "opt": summary["opt"],
            "baseline": summary["baseline"],
            "ratios": ratios,
        }, indent=2))
        return 0 if (parity_ok and oracle_ok and unsafe_tokens == 0) else 1
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
