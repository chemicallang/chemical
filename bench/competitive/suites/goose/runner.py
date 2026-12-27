#!/usr/bin/env python3
"""A1.20 Goose suite exploratory benchmark runner (goose + goose-evaluations).

Builds the safe-tier Chemical workloads sequentially with one supplied
TCCCompiler, verifies exact stdout parity against the deterministic fixture
oracle before timing, then records whole-process wall time + wait4 peak RSS +
binary/compile sizes, source/runtime audits and honest rival probes.

Exploratory only: deterministic synthetic fixtures (not upstream Goose inputs),
rivals are probed and recorded unavailable/not-measured, and the shared host is
not claim-grade.  No claim is made and targets.json bars are never claimed met.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import random
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
SUITE = HERE.name
ROOT = HERE.parents[3]
COMPETITIVE = ROOT / "bench" / "competitive"
TARGETS_PATH = COMPETITIVE / "targets.json"
AUDIT_WRAPPER = COMPETITIVE / "harness" / "audit_runtime.py"
MANIFEST_PATH = HERE / "fixtures" / "manifest.json"
PROBE_SCRIPT = HERE / "rivals" / "probe.py"

if SUITE == "goose":
    WORKLOADS = [
        "sum", "push", "strlist", "records", "tree", "interp", "graph", "words",
        "particles", "sexp", "lru", "scene", "calc", "bintrees", "respond", "blur",
    ]
    RESULTS_SCHEMA = "chemical-a1.20-goose.v1"
    RAW_SCHEMA = "chemical-a1.20-goose.raw-runs.v1"
elif SUITE == "goose-evaluations":
    WORKLOADS = ["ninja-build-graph", "yaml-tree", "jq-core", "json-tree"]
    RESULTS_SCHEMA = "chemical-a1.20-goose-evaluations.v1"
    RAW_SCHEMA = "chemical-a1.20-goose-evaluations.raw-runs.v1"
else:
    raise SystemExit(f"unexpected suite directory: {SUITE}")

UNSAFE_TOKEN_RE = re.compile(r"\bunsafe\b")
FFI_TOKEN_RE = re.compile(r"@extern\b|\bextern\s+(?:func|var)\b")
RAW_TOKEN_RE = re.compile(r"&\s*raw\b|\*\s*mut\b|\*\s*const\b")
ASM_TOKEN_RE = re.compile(r"\basm\s*\(")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def strip_comments_and_strings(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r"//[^\n]*", " ", text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    text = re.sub(r"'(?:\\.|[^'\\])*'", "''", text)
    text = re.sub(r"`(?:\\.|[^`\\])*`", "``", text, flags=re.S)
    return text


def audit_chemical_sources(workload: str, rel_files: list[str]) -> dict:
    wdir = HERE / workload
    files = sorted(set(rel_files) | {"chemical/chemical.mod"})
    by_file = {}
    totals = {"unsafe": 0, "ffi": 0, "raw": 0, "asm": 0}
    raw_text_unsafe = 0
    for rel in files:
        p = wdir / rel
        raw = p.read_text(encoding="utf-8")
        raw_text_unsafe += len(UNSAFE_TOKEN_RE.findall(raw))
        code = strip_comments_and_strings(raw)
        counts = {
            "path": str(p.relative_to(ROOT)),
            "bytes": len(raw.encode()),
            "lines": len(raw.splitlines()),
            "sha256": sha256_file(p),
            "unsafe_tokens": len(UNSAFE_TOKEN_RE.findall(code)),
            "ffi_tokens": len(FFI_TOKEN_RE.findall(code)),
            "raw_tokens": len(RAW_TOKEN_RE.findall(code)),
            "asm_tokens": len(ASM_TOKEN_RE.findall(code)),
        }
        by_file[str(p.relative_to(ROOT))] = counts
        for k_src, k_dst in (("unsafe_tokens", "unsafe"), ("ffi_tokens", "ffi"),
                             ("raw_tokens", "raw"), ("asm_tokens", "asm")):
            totals[k_dst] += counts[k_src]
    return {
        "files": [str((wdir / rel)) for rel in files],
        "tokens_by_file": by_file,
        "unsafe_tokens": totals["unsafe"],
        "ffi_tokens": totals["ffi"],
        "raw_tokens": totals["raw"],
        "asm_tokens": totals["asm"],
        "raw_text_unsafe_token_count": raw_text_unsafe,
        "safe_tier_zero_unsafe": totals["unsafe"] == 0,
    }


def audit_template_sources() -> dict:
    files = sorted(p for p in (HERE / "templates").rglob("*") if p.is_file() and p.suffix == ".ch")
    by_file = {}
    totals = {"unsafe": 0, "ffi": 0, "raw": 0, "asm": 0}
    raw_text_unsafe = 0
    for p in files:
        raw = p.read_text(encoding="utf-8")
        raw_text_unsafe += len(UNSAFE_TOKEN_RE.findall(raw))
        code = strip_comments_and_strings(raw)
        counts = {
            "path": str(p.relative_to(ROOT)),
            "sha256": sha256_file(p),
            "unsafe_tokens": len(UNSAFE_TOKEN_RE.findall(code)),
            "ffi_tokens": len(FFI_TOKEN_RE.findall(code)),
            "raw_tokens": len(RAW_TOKEN_RE.findall(code)),
            "asm_tokens": len(ASM_TOKEN_RE.findall(code)),
        }
        by_file[str(p.relative_to(ROOT))] = counts
        for k_src, k_dst in (("unsafe_tokens", "unsafe"), ("ffi_tokens", "ffi"),
                             ("raw_tokens", "raw"), ("asm_tokens", "asm")):
            totals[k_dst] += counts[k_src]
    return {
        "files": [str(p.relative_to(ROOT)) for p in files],
        "tokens_by_file": by_file,
        "unsafe_tokens": totals["unsafe"],
        "ffi_tokens": totals["ffi"],
        "raw_tokens": totals["raw"],
        "asm_tokens": totals["asm"],
        "raw_text_unsafe_token_count": raw_text_unsafe,
    }


def load1() -> float:
    try:
        return float(Path("/proc/loadavg").read_text().split()[0])
    except OSError:
        return -1.0


def cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if line.lower().startswith("model name"):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or "unknown"


def choose_cpu() -> int | None:
    try:
        cpus = sorted(os.sched_getaffinity(0))
        return cpus[-1] if cpus else None
    except (AttributeError, OSError):
        return None


TIME_BIN = shutil.which("time") or ("/usr/bin/time" if os.path.exists("/usr/bin/time") else None)


def run_measured(cmd: list[str], cpu: int | None) -> dict:
    tmp_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    rss_path = None
    rss_method = "wait4 ru_maxrss"
    use_time = bool(TIME_BIN and os.path.exists(TIME_BIN))
    if use_time:
        fd, rss_path = tempfile.mkstemp(prefix="rss-", dir=tmp_dir)
        os.close(fd)
        exec_cmd = [TIME_BIN, "-f", "%M", "-o", rss_path, "--"] + cmd
        rss_method = f"{TIME_BIN} -f %M child ru_maxrss (wrapper floor ~1.5 MiB)"
    else:
        exec_cmd = cmd
    with tempfile.TemporaryFile(dir=tmp_dir) as out_f, tempfile.TemporaryFile(dir=tmp_dir) as err_f:
        t0 = time.perf_counter()
        pid = os.fork()
        if pid == 0:
            try:
                os.dup2(out_f.fileno(), 1)
                os.dup2(err_f.fileno(), 2)
                if cpu is not None and hasattr(os, "sched_setaffinity"):
                    os.sched_setaffinity(0, {cpu})
                os.execvp(exec_cmd[0], exec_cmd)
            except BaseException:
                os._exit(127)
        _, status, ru = os.wait4(pid, 0)
        wall_ms = (time.perf_counter() - t0) * 1000.0
        out_f.seek(0)
        err_f.seek(0)
        stdout = out_f.read().decode("utf-8", "replace")
        stderr = err_f.read().decode("utf-8", "replace")
    rss_kb = int(ru.ru_maxrss)
    if rss_path is not None:
        try:
            txt = Path(rss_path).read_text().strip()
            if txt:
                rss_kb = int(txt.splitlines()[-1].strip())
        except (OSError, ValueError):
            pass
        try:
            os.unlink(rss_path)
        except OSError:
            pass
    if os.WIFEXITED(status):
        rc = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        rc = -os.WTERMSIG(status)
    else:
        rc = -1
    return {
        "wall_ms": wall_ms,
        "maxrss_kb": rss_kb,
        "rss_method": rss_method,
        "rc": rc,
        "stdout": stdout,
        "stderr": stderr,
    }


def stats(samples: list[float]) -> dict:
    if not samples:
        return {}
    med = statistics.median(samples)
    mean = statistics.fmean(samples)
    mad = statistics.median([abs(x - med) for x in samples])
    return {"median": med, "mean": mean, "min": min(samples), "max": max(samples), "mad": mad}


def bootstrap_ci(samples: list[float], n_boot: int = 1200) -> list[float]:
    if not samples:
        return [0.0, 0.0]
    rounded = [round(float(x), 6) for x in samples]
    seed = int(hashlib.sha256(json.dumps(rounded, sort_keys=True).encode()).hexdigest()[:12], 16)
    rng = random.Random(seed)
    n = len(rounded)
    boots = sorted(statistics.median([rounded[rng.randrange(n)] for _ in range(n)]) for _ in range(n_boot))
    lo = boots[int((len(boots) - 1) * 0.025)]
    hi = boots[int((len(boots) - 1) * 0.975)]
    return [round(lo, 6), round(hi, 6)]


def run_runtime_audit(binary: Path, allow_pthread: bool) -> dict:
    cmd = [sys.executable, str(AUDIT_WRAPPER), "--json"]
    if allow_pthread:
        cmd.append("--allow-pthread")
    cmd.append(str(binary))
    proc = subprocess.run(cmd, capture_output=True, text=True)
    try:
        payload = json.loads(proc.stdout)
    except json.JSONDecodeError:
        payload = {"raw_stdout": proc.stdout[-2000:], "raw_stderr": proc.stderr[-1000:]}
    return {"command": " ".join(cmd), "rc": proc.returncode, "result": payload}


def compile_workload(compiler: Path, workload: str, work: Path) -> dict:
    wdir = HERE / workload / "chemical"
    mod = wdir / "chemical.mod"
    exe = work / f"{SUITE}-{workload}.bin"
    build = work / f"build-{workload}"
    cmd = [str(compiler), str(mod), "-o", str(exe),
           "--mode", "release_fast", "--no-cache", "--build-dir", str(build)]
    t0 = time.perf_counter()
    proc = subprocess.run(cmd, capture_output=True, text=True, cwd=str(work))
    compile_ms = (time.perf_counter() - t0) * 1000.0
    if proc.returncode != 0 or not exe.exists():
        raise RuntimeError(
            f"compile failed for {workload} rc={proc.returncode}\n"
            f"stdout tail:\n{proc.stdout[-2000:]}\nstderr tail:\n{proc.stderr[-2000:]}"
        )
    stripped = work / f"{SUITE}-{workload}.stripped"
    shutil.copy2(exe, stripped)
    strip_cmd = None
    strip_bin = shutil.which("strip")
    if strip_bin:
        strip_cmd = [strip_bin, "--strip-all", str(stripped)]
        sp = subprocess.run(strip_cmd, capture_output=True, text=True)
        if sp.returncode != 0:
            strip_cmd = None
            shutil.copy2(exe, stripped)
    return {
        "command": " ".join(cmd),
        "compile_ms": compile_ms,
        "exe": exe,
        "binary_bytes": exe.stat().st_size,
        "stripped_bytes": stripped.stat().st_size,
        "stripped_kib": stripped.stat().st_size / 1024.0,
        "strip_command": " ".join(strip_cmd) if strip_cmd else None,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-debug" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--warmup", type=int, default=1)
    ap.add_argument("--out-dir", default=str(COMPETITIVE / "results" / "a1.20-goose" / SUITE))
    ap.add_argument("--work-dir", default="/var/tmp/chem-work-a1.20-goose")
    ap.add_argument("--workloads", default="")
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    manifest = json.loads(MANIFEST_PATH.read_text())["workloads"]
    targets = json.loads(TARGETS_PATH.read_text())
    suite_target = targets["suites"][SUITE]
    selected = [w.strip() for w in args.workloads.split(",") if w.strip()] or WORKLOADS

    sys.path.insert(0, str(HERE / "scripts"))
    import oracle  # noqa: E402

    work_root = Path(args.work_dir)
    work_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=f"{SUITE}-run-", dir=str(work_root)))

    cpu = choose_cpu()
    pinned = bool(cpu is not None and hasattr(os, "sched_setaffinity"))
    load_samples = [load1()]
    host_env = {
        "cpu": cpu_model(),
        "vcpus": os.cpu_count(),
        "os": platform.platform(),
        "kernel": platform.release(),
        "arch": platform.machine(),
        "cpu_pin": cpu,
        "pinned": pinned,
        "pin_mechanism": "sched_setaffinity in forked child" if pinned else None,
        "load_1m_start": load_samples[0],
        "load_1m_max": load_samples[0],
        "load_ok": False,
    }

    probe_proc = subprocess.run([sys.executable, str(PROBE_SCRIPT), "--json"],
                                capture_output=True, text=True)
    try:
        rivals = json.loads(probe_proc.stdout)
    except json.JSONDecodeError:
        rivals = {"schema": "chemical-rival-probe.v1", "suite": SUITE,
                  "error": "probe failed", "stdout_tail": probe_proc.stdout[-1000:],
                  "stderr_tail": probe_proc.stderr[-1000:], "rivals": []}
    (out_dir / "rival_probes.json").write_text(json.dumps(rivals, indent=2, sort_keys=True) + "\n")

    results_workloads = {}
    raw_runs = {}
    for workload in selected:
        wstatus = {"stage": "compile"}
        info = manifest[workload]
        try:
            wdir = HERE / workload
            fixture_path = HERE / info["fixture"]
            fixture_bytes = fixture_path.read_bytes()
            if sha256_bytes(fixture_bytes) != info["fixture_sha256"]:
                raise RuntimeError(f"fixture sha256 mismatch for {workload}")
            expected = oracle.render(workload, fixture_bytes)
            if expected != info["expected_stdout"] + "\n":
                raise RuntimeError(f"oracle output drift for {workload}")
            expected_sha = sha256_bytes(expected.encode())

            comp = compile_workload(compiler, workload, work)
            src_audit = audit_chemical_sources(workload, info.get("source_files", []))
            if not src_audit["safe_tier_zero_unsafe"]:
                raise RuntimeError(f"{workload}: source unsafe token audit failed")
            rt_allow = run_runtime_audit(comp["exe"], allow_pthread=True)
            rt_strict = run_runtime_audit(comp["exe"], allow_pthread=False)
            if not rt_allow["result"].get("ok"):
                raise RuntimeError(f"{workload}: runtime audit failed: {rt_allow['result'].get('reasons')}")

            run_cmd = [str(comp["exe"]), str(fixture_path)]
            load_samples.append(load1())
            wstatus = {"stage": "parity"}
            pre = run_measured(run_cmd, cpu)
            load_samples.append(load1())
            if pre["rc"] != 0:
                raise RuntimeError(f"{workload}: parity run rc={pre['rc']} stderr={pre['stderr'][-500:]}")
            observed_sha = sha256_bytes(pre["stdout"].encode())
            if pre["stdout"] != expected or observed_sha != expected_sha:
                raise RuntimeError(
                    f"{workload}: parity mismatch expected={expected_sha} observed={observed_sha}\n"
                    f"expected={expected[:200]!r}\nobserved={pre['stdout'][:200]!r}")
            parity = {
                "ok": True,
                "mode": "stdout_sha256",
                "stdout_sha256": observed_sha,
                "expected_stdout_sha256": expected_sha,
                "oracle_verified": True,
                "stdout_bytes": len(pre["stdout"].encode()),
                "expected_stdout": expected.rstrip("\n"),
                "observed_stdout": pre["stdout"].rstrip("\n"),
                "preflight": {
                    "command": " ".join(run_cmd),
                    "rc": pre["rc"],
                    "wall_ms": pre["wall_ms"],
                    "maxrss_kb": pre["maxrss_kb"],
                },
            }

            wstatus = {"stage": "timing"}
            samples_ms: list[float] = []
            rss_kb: list[int] = []
            stdout_shas: list[str] = []
            for wi in range(args.warmup):
                r = run_measured(run_cmd, cpu)
                load_samples.append(load1())
                if r["rc"] != 0 or r["stdout"] != expected:
                    raise RuntimeError(f"{workload}: warmup {wi} parity failed rc={r['rc']}")
            for ri in range(args.runs):
                r = run_measured(run_cmd, cpu)
                load_samples.append(load1())
                if r["rc"] != 0:
                    raise RuntimeError(f"{workload}: run {ri} rc={r['rc']} stderr={r['stderr'][-400:]}")
                sh = sha256_bytes(r["stdout"].encode())
                if r["stdout"] != expected:
                    raise RuntimeError(f"{workload}: run {ri} parity mismatch sha={sh}")
                samples_ms.append(r["wall_ms"])
                rss_kb.append(r["maxrss_kb"])
                stdout_shas.append(sh)

            st = stats(samples_ms)
            peak_rss_mib = max(rss_kb) / 1024.0 if rss_kb else 0.0
            med_rss_mib = statistics.median(rss_kb) / 1024.0 if rss_kb else 0.0
            target = suite_target["workloads"][workload]
            target_ms = target.get("chemical_target_ms")
            speed_numeric = (st["median"] <= target_ms) if target_ms is not None else None
            mem_target = target.get("memory_target_mb")
            mem_numeric = (peak_rss_mib <= mem_target) if mem_target is not None else None
            target_info = {
                "bars": target,
                "recorded_targets_from": "bench/competitive/targets.json",
                "numeric_checks": [
                    {
                        "name": "median_wall_ms_vs_target_ms",
                        "measured": st["median"],
                        "bar": target_ms,
                        "numeric_pass": speed_numeric,
                        "comparable": False,
                        "note": "target bar is for Goose large/upstream workload; this run uses a deterministic synthetic representative fixture (not directly comparable)",
                    }
                ],
                "targets_met": False,
                "claim_eligible": False,
                "reason": ("Exploratory local smoke: deterministic synthetic representative fixture (not upstream Goose workload/corpus), "
                           "rivals unavailable/not-measured, shared-host load recorded; bars are goals, not claimed results."),
            }
            if mem_target is not None:
                target_info["numeric_checks"].append({
                    "name": "peak_rss_mib_vs_memory_target_mb",
                    "measured": peak_rss_mib,
                    "bar": mem_target,
                    "numeric_pass": mem_numeric,
                    "comparable": False,
                    "note": "target memory bar is for full Goose workload scale; fixture is smaller synthetic input",
                })

            wres = {
                "name": workload,
                "tier": "exploratory",
                "workload_tier": "idiomatic-safe",
                "status": "measured_exploratory",
                "rival_status": "unavailable",
                "fixture": {
                    "path": str(fixture_path.relative_to(ROOT)),
                    "bytes": len(fixture_bytes),
                    "sha256": info["fixture_sha256"],
                },
                "compile": {
                    "command": comp["command"],
                    "compile_ms": comp["compile_ms"],
                    "binary_bytes": comp["binary_bytes"],
                    "stripped_bytes": comp["stripped_bytes"],
                    "stripped_kib": comp["stripped_kib"],
                    "strip_command": comp["strip_command"],
                    "binaries_retained": False,
                },
                "source_audit": src_audit,
                "runtime_audit": {
                    "allow_pthread": rt_allow,
                    "strict": rt_strict,
                    "pthread_note": "import std/fs/path/environment links unused pthread_create/pthread_join symbols; workloads are single-threaded (explicit_threads=false); --allow-pthread used for the clean audit.",
                },
                "parity": parity,
                "measurements": {
                    "runs": args.runs,
                    "warmup": args.warmup,
                    "samples_ms": samples_ms,
                    "median_ms": st["median"],
                    "mean_ms": st["mean"],
                    "min_ms": st["min"],
                    "max_ms": st["max"],
                    "mad_ms": st["mad"],
                    "ci95_ms": bootstrap_ci(samples_ms),
                    "rss_kb_samples": rss_kb,
                    "peak_rss_mib": peak_rss_mib,
                    "median_rss_mib": med_rss_mib,
                    "binary_bytes": comp["binary_bytes"],
                    "stripped_bytes": comp["stripped_bytes"],
                    "stripped_kib": comp["stripped_kib"],
                    "compile_ms": comp["compile_ms"],
                    "rss_method": pre.get("rss_method"),
                    "scope": "whole process spawn-to-exit wall time including fixture read and stdout write; peak RSS reported by /usr/bin/time -f %M child ru_maxrss (wrapper floor ~1.5 MiB) when available, else wait4 ru_maxrss",
                },
                "targets": target_info,
                "rivals": {
                    "status": "unavailable",
                    "measurements": None,
                    "entries": [{"name": r["name"], "pinned": r["pinned"], "status": r["status"]}
                                for r in rivals.get("rivals", [])],
                },
                "commands": {
                    "compile": comp["command"],
                    "parity": " ".join(run_cmd),
                    "timing": " ".join(run_cmd),
                    "strip": comp["strip_command"],
                    "runtime_audit_allow_pthread": rt_allow["command"],
                    "runtime_audit_strict": rt_strict["command"],
                },
            }
            results_workloads[workload] = wres
            raw_runs[workload] = {
                "samples_ms": samples_ms,
                "rss_kb_samples": rss_kb,
                "rss_method": pre.get("rss_method"),
                "stdout_sha256_samples": stdout_shas,
                "expected_stdout": expected,
                "observed_stdout": pre["stdout"],
                "commands": [comp["command"], " ".join(run_cmd)],
            }
            print(f"{SUITE}/{workload}: ok median={st['median']:.3f} ms "
                  f"peak_rss={peak_rss_mib:.2f} MiB stripped={comp['stripped_kib']:.1f} KiB "
                  f"parity=exact unsafe={src_audit['unsafe_tokens']}")
        except Exception as exc:
            results_workloads[workload] = {
                "name": workload, "status": "error", "error": f"{wstatus['stage']}: {exc}",
                "tier": "exploratory", "claim": False,
            }
            print(f"{SUITE}/{workload}: ERROR {wstatus['stage']}: {exc}", file=sys.stderr)
            shutil.rmtree(work, ignore_errors=True)
            return 3

    load_max = max(load_samples) if load_samples else load_samples[0]
    host_env["load_1m_max"] = load_max
    host_env["load_ok"] = load_max <= 0.5
    head = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    dirty = bool(subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain"], capture_output=True, text=True).stdout.strip())
    ver = subprocess.run([str(compiler), "--version"], capture_output=True, text=True).stdout.strip()
    template_audit = audit_template_sources()

    results = {
        "schema": RESULTS_SCHEMA,
        "suite": SUITE,
        "tier": "exploratory",
        "workload_tier": "idiomatic-safe",
        "status": "exploratory",
        "claim": False,
        "targets_met": False,
        "labels": ["exploratory", "not-a-claim", "a1.20", "synthetic-representative-fixtures", "rivals-unavailable-or-not-measured"],
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "commit": {"head": head, "head_dirty": dirty},
        "compiler": {
            "path": str(compiler),
            "sha256": sha256_file(compiler),
            "version": ver,
            "flags": ["--mode", "release_fast", "--no-cache"],
            "kind": "tcc",
            "note": "A single copied TCCCompiler (+ required libtcc.so beside it) was used for all runs; worktree was not rebuilt.",
        },
        "environment": host_env,
        "fixture_manifest": {
            "path": str(MANIFEST_PATH.relative_to(ROOT)),
            "sha256": sha256_file(MANIFEST_PATH),
            "generator": f"bench/competitive/suites/{SUITE}/scripts/generate_suite.py",
            "oracle": f"bench/competitive/suites/{SUITE}/scripts/oracle.py",
            "note": "Deterministic synthetic representative fixtures; not upstream Goose inputs/corpora.",
        },
        "targets_source": {
            "path": "bench/competitive/targets.json",
            "suite": SUITE,
            "gates": suite_target.get("gates", {}),
            "workloads": suite_target["workloads"],
        },
        "rivals": rivals,
        "template_safe_tier_audit": template_audit,
        "harness_validation": {
            "attempted": False,
            "reason": ("Suite-local exploratory results schema used because rivals are unavailable/unmeasured: the harness run "
                       "would emit an unavailable-only status receipt with no Chemical measurements. This JSON records raw "
                       "commands, samples, parity, audits and honest unavailable rival rows; no claim is made."),
            "validator_command": "python3 bench/competitive/harness/run.py validate --receipts <receipts-dir> --host-policy current",
        },
        "workloads": results_workloads,
        "limitations": [
            "Deterministic fixtures are synthetic representative workloads inspired by Goose workload names, not upstream Goose inputs/corpora or exact Goose algorithms at full scale.",
            "Pinned Goose v2026.6 binary is absent on this host (probe recorded unavailable with minimum install commands); no rival timing/RSS/size is fabricated.",
            "Python oracle is a correctness reference only, not a rival timing claim.",
            "Host is shared and not claim-grade; load may exceed the 0.5 gate; exploratory only, no target bar claimed met.",
            "Source has 0 unsafe/FFI/raw/asm tokens; runtime audit is clean only with explicit --allow-pthread disclosure of unused std/environment pthread symbols.",
        ],
        "artifacts": {
            "results_json": str(out_dir / "results.json"),
            "raw_runs_json": str(out_dir / "raw_runs.json"),
            "rival_probes_json": str(out_dir / "rival_probes.json"),
            "summary_md": str(out_dir / "summary.md"),
        },
    }
    (out_dir / "results.json").write_text(json.dumps(results, indent=2, sort_keys=True) + "\n")
    (out_dir / "raw_runs.json").write_text(json.dumps({
        "schema": RAW_SCHEMA,
        "suite": SUITE,
        "workloads": raw_runs,
    }, indent=2, sort_keys=True) + "\n")

    lines = []
    lines.append(f"# A1.20 {SUITE} benchmark results (exploratory)\n")
    lines.append("> Exploratory local results, **not** a claim-grade receipt and **not** a market/performance claim. ")
    lines.append("> No target bar is claimed met. Rivals are unavailable or not measured and carry no fabricated numbers.\n")
    lines.append(f"- Suite: `{SUITE}` (targets tier `idiomatic-safe`; local tier `exploratory`)")
    lines.append(f"- Commit: `{head}` (dirty={dirty})")
    lines.append(f"- Compiler: `{compiler}` (sha256 `{results['compiler']['sha256']}`; `{ver}`)")
    lines.append(f"- Host: {host_env['cpu']}, {host_env['vcpus']} vCPUs, {host_env['os']}, kernel {host_env['kernel']}")
    lines.append(f"- CPU pin: `{host_env['cpu_pin']}` pinned={host_env['pinned']}; load1m start/max `{host_env['load_1m_start']:.2f}`/`{load_max:.2f}` (load_ok={host_env['load_ok']})")
    lines.append(f"- Fixtures: {len(selected)} deterministic synthetic representative fixtures (see fixture manifest and limitations); not upstream Goose inputs.")
    lines.append("- Rivals: " + "; ".join(f"{r['name']} {r['pinned']} = {r['status']}" for r in rivals.get("rivals", [])) + "\n")
    lines.append("| Workload | Runs | Median wall ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity SHA-256 | Unsafe | Runtime audit |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---|")
    for w in selected:
        r = results_workloads[w]
        if r.get("status") != "measured_exploratory":
            lines.append(f"| `{w}` | - | - | - | - | - | - | - | ERROR | - | - |")
            continue
        m = r["measurements"]
        ra = r["runtime_audit"]["allow_pthread"]["result"]
        lines.append(f"| `{w}` | {m['runs']} (+{m['warmup']} warmup) | {m['median_ms']:.3f} | "
                     f"{m['min_ms']:.3f}/{m['max_ms']:.3f} | {m['peak_rss_mib']:.2f} | "
                     f"{m['stripped_kib']:.1f} | {m['binary_bytes']} | {m['compile_ms']:.1f} | "
                     f"`{r['parity']['stdout_sha256']}` | {r['source_audit']['unsafe_tokens']} | "
                     f"ok={ra.get('ok')} forbidden={ra.get('forbidden_count')} |")
    lines.append("\n## Target bars copied from targets.json (goals, not claims)\n")
    lines.append("| Workload | target ms (full Goose bar) | measured median ms (synthetic fixture) | comparable? |")
    lines.append("|---|---:|---:|---|")
    for w in selected:
        r = results_workloads[w]
        if r.get("status") != "measured_exploratory":
            continue
        target = suite_target["workloads"][w]
        lines.append(f"| `{w}` | {target.get('chemical_target_ms')} | {r['measurements']['median_ms']:.3f} | no (synthetic fixture vs Goose workload scale) |")
    lines.append("\n## Parity, source/runtime audits and unavailable rivals\n")
    all_unsafe = sum(r["source_audit"]["unsafe_tokens"] for r in results_workloads.values() if r.get("status") == "measured_exploratory")
    all_ffi = sum(r["source_audit"]["ffi_tokens"] for r in results_workloads.values() if r.get("status") == "measured_exploratory")
    all_raw = sum(r["source_audit"]["raw_tokens"] for r in results_workloads.values() if r.get("status") == "measured_exploratory")
    all_asm = sum(r["source_audit"]["asm_tokens"] for r in results_workloads.values() if r.get("status") == "measured_exploratory")
    lines.append(f"- Exact stdout parity verified against independent Python oracle on every preflight and timing run for all {len(selected)} workloads.")
    lines.append(f"- Safe-tier source audit totals across benchmark Chemical sources: unsafe={all_unsafe}, ffi={all_ffi}, raw={all_raw}, asm={all_asm}.")
    lines.append(f"- Template source audit: unsafe={template_audit['unsafe_tokens']}, ffi={template_audit['ffi_tokens']}, raw={template_audit['raw_tokens']}, asm={template_audit['asm_tokens']}.")
    for w in selected:
        r = results_workloads[w]
        if r.get("status") != "measured_exploratory":
            continue
        ra = r["runtime_audit"]["allow_pthread"]["result"]
        lines.append(f"- `{w}` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): ok={ra.get('ok')}, "
                     f"linked_libs={ra.get('linked_libs')}, forbidden={ra.get('forbidden_count')}, unexpected_libs={ra.get('unexpected_libs')}.")
    for rv in rivals.get("rivals", []):
        lines.append(f"- Rival `{rv['name']}` pinned `{rv['pinned']}`: **{rv['status']}** — {rv.get('reason')}")
        for inst in rv.get("minimum_install", []):
            lines.append(f"  - install: {inst}")
    lines.append("\n## Exact commands\n")
    for w in selected:
        r = results_workloads[w]
        if r.get("status") != "measured_exploratory":
            continue
        lines.append(f"- `{w}` compile: `{r['compile']['command']}`")
        lines.append(f"- `{w}` parity/timing: `{r['commands']['timing']}` (runs={r['measurements']['runs']}, warmup={r['measurements']['warmup']}, pin={host_env['cpu_pin']})")
    lines.append("\n## Limitations / no-claims\n")
    for lim in results["limitations"]:
        lines.append(f"- {lim}")
    lines.append("- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`.")
    lines.append("")
    (out_dir / "summary.md").write_text("\n".join(lines))

    print(f"wrote {out_dir / 'results.json'}")
    print(f"wrote {out_dir / 'summary.md'}")
    shutil.rmtree(work, ignore_errors=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
