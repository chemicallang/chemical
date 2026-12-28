#!/usr/bin/env python3
"""Exploratory ABBA benchmark for A1.15 M1b per-module --check cache.

Uses the deterministic compile-scale generator (small scale, 50 packages,
21k LOC) and measures cache-on vs cache-off for cold/warm-noop/comment/leaf/
mid/signature-break checks. Raw exploratory receipts only; not a claim.

All generated trees/scratch live under /var/tmp/chem-tmp; only JSON/raw logs
under bench/competitive/results/a1.15-cache/ are written.
"""
from __future__ import annotations

import hashlib
import json
import os
import platform
import shutil
import signal
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
# .../chemical/bench/competitive/results/a1.15-cache -> parents[3] is chemical/
REPO = HERE.parents[3]
SUITE = REPO / "bench" / "competitive" / "suites" / "compile-scale"
GENERATOR = SUITE / "generator.py"
COMPILER = REPO / "cmake-build-debug" / "TCCCompiler"
SCRATCH = Path("/var/tmp/chem-tmp/a115-m1b-bench")
RESULTS = HERE
SALT = "compile-baseline-v1"
SEED = "1"
TIMEOUT = 180.0


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def read_load1() -> float:
    try:
        return os.getloadavg()[0]
    except OSError:
        return float("nan")


def run_wait4(cmd: list[str], cwd: Path, env: dict, stdout_path: Path, stderr_path: Path) -> dict:
    stdout_path.parent.mkdir(parents=True, exist_ok=True)
    stderr_path.parent.mkdir(parents=True, exist_ok=True)
    out_f = stdout_path.open("wb")
    err_f = stderr_path.open("wb")
    t0 = time.monotonic()
    pid = os.fork()
    if pid == 0:
        try:
            os.setsid()
            os.chdir(cwd)
            os.dup2(out_f.fileno(), 1)
            os.dup2(err_f.fileno(), 2)
            out_f.close()
            err_f.close()
            os.execvpe(cmd[0], cmd, env)
        except BaseException as exc:  # noqa: BLE001
            try:
                os.write(2, f"exec failed: {exc}\n".encode())
            finally:
                os._exit(127)
    out_f.close()
    err_f.close()
    timed_out = False
    status = 0
    ru = None
    kill_deadline = None
    while True:
        done, st, r = os.wait4(pid, os.WNOHANG)
        if done == pid:
            status = st
            ru = r
            break
        elapsed = time.monotonic() - t0
        if not timed_out and TIMEOUT > 0 and elapsed > TIMEOUT:
            timed_out = True
            try:
                os.killpg(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            kill_deadline = time.monotonic() + 5.0
        if timed_out and kill_deadline is not None and time.monotonic() > kill_deadline:
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            kill_deadline = time.monotonic() + 5.0
        time.sleep(0.002 if elapsed < 0.2 else 0.01)
    wall_ms = round((time.monotonic() - t0) * 1000.0, 3)
    if os.WIFEXITED(status):
        exit_code = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        exit_code = -os.WTERMSIG(status)
    else:
        exit_code = -999
    return {
        "wall_ms": wall_ms,
        "user_ms": round((ru.ru_utime if ru else 0.0) * 1000.0, 3),
        "sys_ms": round((ru.ru_stime if ru else 0.0) * 1000.0, 3),
        "peak_rss_mib": round(((ru.ru_maxrss if ru else 0) / 1024.0), 3),
        "exit_code": exit_code,
        "timed_out": timed_out,
        "stdout_sha256": sha256_file(stdout_path) if stdout_path.exists() else None,
        "stderr_sha256": sha256_file(stderr_path) if stderr_path.exists() else None,
        "stdout_bytes": stdout_path.stat().st_size if stdout_path.exists() else 0,
        "stderr_bytes": stderr_path.stat().st_size if stderr_path.exists() else 0,
    }


def normalized_output_sha(path: Path) -> str | None:
    """Hash stdout/stderr after dropping pre-existing TCC build.lab JIT
    warnings (<string>:... lines), whose line numbers are not stable across
    processes in Debug builds. Used only for cross-arm output parity."""
    if not path.exists():
        return None
    h = hashlib.sha256()
    for line in path.read_bytes().splitlines(keepends=True):
        if line.startswith(b"<string>:"):
            continue
        h.update(line)
    return h.hexdigest()


def hardlink_tree(src: Path, dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    dst.mkdir(parents=True, exist_ok=True)
    for root, dirs, files in os.walk(src):
        rel = Path(root).relative_to(src)
        out_dir = dst / rel
        out_dir.mkdir(parents=True, exist_ok=True)
        for d in dirs:
            (out_dir / d).mkdir(parents=True, exist_ok=True)
        for name in files:
            s = Path(root) / name
            d = out_dir / name
            try:
                os.link(s, d)
            except OSError:
                shutil.copy2(s, d)


def clean_chemical_build_dirs(root: Path) -> None:
    for base in [root / "app" / "build"] + sorted(root.glob("pkg_*/build")):
        if base.exists():
            shutil.rmtree(base)


def setup_env(home: Path, tmp: Path, arm_cache: str) -> dict:
    home.mkdir(parents=True, exist_ok=True)
    tmp.mkdir(parents=True, exist_ok=True)
    env = {
        k: v for k, v in os.environ.items()
        if not k.startswith("CHEM_") and k not in
        ("FILE_ORDER_SEED", "RUSTFLAGS", "RUSTDOCFLAGS")
    }
    env.update({
        "HOME": str(home),
        "TMPDIR": str(tmp),
        "TMP": str(tmp),
        "TEMP": str(tmp),
        "XDG_CACHE_HOME": str(home / ".cache"),
        "XDG_CONFIG_HOME": str(home / ".config"),
        "XDG_DATA_HOME": str(home / ".local" / "share"),
        "LC_ALL": "C",
        "LANG": "C",
        "FILE_ORDER_SEED": SEED,
    })
    if arm_cache == "off":
        env["CHEM_DISABLE_INCREMENTAL_CACHE"] = "1"
    return env


def edit_source(root: Path, workflow: str) -> None:
    if workflow == "comment-edit-check":
        p = root / "pkg_49" / "src" / "f_00.ch"
        text = p.read_text(encoding="utf-8")
        p.unlink()
        tmp = p.with_name(p.name + ".tmp")
        tmp.write_text("// a1.15 exploratory comment edit\n" + text, encoding="utf-8")
        os.replace(tmp, p)
    elif workflow == "leaf-body-edit-check":
        p = root / "pkg_49" / "src" / "f_00.ch"
        text = p.read_text(encoding="utf-8")
        p.unlink()
        tmp = p.with_name(p.name + ".tmp")
        tmp.write_text(text.replace("x = x + y", "x = y + x", 1), encoding="utf-8")
        os.replace(tmp, p)
    elif workflow == "mid-body-edit-check":
        p = root / "pkg_25" / "src" / "f_00.ch"
        text = p.read_text(encoding="utf-8")
        p.unlink()
        tmp = p.with_name(p.name + ".tmp")
        tmp.write_text(text.replace("x = x + y", "x = y + x", 1), encoding="utf-8")
        os.replace(tmp, p)
    elif workflow == "signature-break-check":
        p = root / "pkg_25" / "src" / "entry.ch"
        text = p.read_text(encoding="utf-8")
        p.unlink()
        tmp = p.with_name(p.name + ".tmp")
        new = text.replace("public func pkg_25_entry(a : u64, b : u64) : u64 {",
                           "public func pkg_25_entry(a : u64, b : u64, c : u64) : u64 {")
        new = new.replace("    var v : u64 = a ^ b\n",
                          "    var v : u64 = a ^ b ^ c\n")
        tmp.write_text(new, encoding="utf-8")
        os.replace(tmp, p)


WORKFLOWS = [
    "cold-check",
    "warm-noop-check",
    "comment-edit-check",
    "leaf-body-edit-check",
    "mid-body-edit-check",
    "signature-break-check",
]
EDIT_WORKFLOWS = {
    "comment-edit-check", "leaf-body-edit-check",
    "mid-body-edit-check", "signature-break-check",
}
# ABBAABBA: 4 samples per arm, balanced ordering.
ARM_SEQUENCE = ["on", "off", "off", "on", "on", "off", "off", "on"]


def cache_stats(root: Path) -> dict:
    cache_root = root / "app" / "build" / "incremental-cache" / "v1"
    files = 0
    entries = 0
    diags = 0
    size = 0
    if cache_root.exists():
        for p in cache_root.rglob("*"):
            if p.is_file():
                files += 1
                size += p.stat().st_size
                if "/entries/" in p.as_posix():
                    entries += 1
                if "/diag/" in p.as_posix():
                    diags += 1
    return {"bytes": size, "files": files, "entries": entries, "diag_blobs": diags}


def stats_summary(vals: list[float]) -> dict:
    if not vals:
        return {"median_ms": None, "min_ms": None, "max_ms": None, "mean_ms": None}
    return {
        "median_ms": round(statistics.median(vals), 3),
        "min_ms": round(min(vals), 3),
        "max_ms": round(max(vals), 3),
        "mean_ms": round(statistics.mean(vals), 3),
    }


def main() -> int:
    if not COMPILER.exists():
        print(f"compiler missing: {COMPILER}", file=sys.stderr)
        return 2
    SCRATCH.mkdir(parents=True, exist_ok=True)
    pristine = SCRATCH / "pristine-small"
    if not (pristine / "manifest.json").exists():
        subprocess.run(
            [sys.executable, str(GENERATOR), "--language", "chemical", "--scale", "small",
             "--salt", SALT, "--out", str(pristine), "--force"],
            check=True, stdout=subprocess.DEVNULL,
        )
    manifest = json.loads((pristine / "manifest.json").read_text(encoding="utf-8"))
    try:
        shutil.copy2(pristine / "manifest.json", RESULTS / "m1b_manifest-small.json")
    except OSError:
        pass
    compiler_sha = sha256_file(COMPILER)
    compiler_bytes = COMPILER.stat().st_size
    host = {
        "hostname": platform.node(),
        "platform": platform.platform(),
        "cpu_count": os.cpu_count(),
        "load1_start": read_load1(),
    }

    raw_dir = RESULTS / "m1b_raw"
    raw_dir.mkdir(parents=True, exist_ok=True)
    summary = {
        "schema": "chem-a1.15-cache-m1b-bench.v1",
        "labels": ["exploratory", "not-a-claim", "small-scale", "M1b-module-cache-decl-materialization"],
        "generated_at": now_iso(),
        "host": host,
        "compiler": {
            "path": str(COMPILER),
            "sha256": compiler_sha,
            "bytes": compiler_bytes,
            "version": "0.6.10",
            "target": "x86_64-linux-gnu (TCCCompiler)",
        },
        "generator": {
            "path": str(GENERATOR.relative_to(REPO)),
            "scale": "small",
            "salt": SALT,
            "source_tree_sha256": manifest["source_tree_sha256"],
            "packages": manifest["packages"],
            "functions": manifest["function_count"],
            "non_blank_loc": manifest["non_blank_loc"],
        },
        "config": {
            "runs_per_arm": 4,
            "arm_sequence": ARM_SEQUENCE,
            "fortune": "ABBAABBA (4 runs per arm)",
            "file_order_seed": SEED,
            "command": "<TCCCompiler> app/chemical.mod --check -o out/check.bin",
            "cache_arm_on": "default (incremental cache enabled)",
            "cache_arm_off": "CHEM_DISABLE_INCREMENTAL_CACHE=1",
            "isolated_env": "fresh HOME/TMPDIR/XDG per sample; build dirs restored from per-workflow backup",
            "warm_setup": "one unmeasured cache-on check in fixed workspace before warm/edit/signature samples",
            "cold_samples": "build dirs removed before each sample",
            "note": "M1b per-module check cache + body-eliding canonical interface hash + lazy declaration-only materialization for whitelisted modules; generics/comptime/impls fall back to full check. Compare against M1a summary.json (not re-run here) and cache-off arm.",
        },
        "workflows": {},
        "environment_end": {"load1_end": read_load1()},
    }

    work = SCRATCH / "work"
    cache_backup = SCRATCH / "cache_backup"
    sample_counter = 0

    edited_rel = {
        "comment-edit-check": Path("pkg_49/src/f_00.ch"),
        "leaf-body-edit-check": Path("pkg_49/src/f_00.ch"),
        "mid-body-edit-check": Path("pkg_25/src/f_00.ch"),
        "signature-break-check": Path("pkg_25/src/entry.ch"),
    }

    def atomic_replace_from(src: Path, dst: Path) -> None:
        tmp = dst.with_name(dst.name + ".restore.tmp")
        tmp.write_bytes(src.read_bytes())
        os.replace(tmp, dst)

    def run_sample(workflow: str, arm: str) -> dict:
        nonlocal sample_counter
        sample_counter += 1
        home = SCRATCH / "env" / f"{workflow}-{arm}-{sample_counter}" / "home"
        tmp = SCRATCH / "env" / f"{workflow}-{arm}-{sample_counter}" / "tmp"
        env = setup_env(home, tmp, arm)
        report_path = SCRATCH / "env" / f"{workflow}-{arm}-{sample_counter}" / "report.json"
        env["CHEM_INCREMENTAL_CACHE_REPORT"] = str(report_path)
        out_path = raw_dir / f"{workflow}-{arm}-{sample_counter}.stdout"
        err_path = raw_dir / f"{workflow}-{arm}-{sample_counter}.stderr"
        cmd = [str(COMPILER), "app/chemical.mod", "--check", "-o", "out/check.bin"]
        res = run_wait4(cmd, work, env, out_path, err_path)
        report = None
        if report_path.exists():
            report = json.loads(report_path.read_text(encoding="utf-8"))
        cstats = cache_stats(work)
        res.update({
            "workflow": workflow,
            "arm": arm,
            "run": sample_counter,
            "report": report,
            "cache": cstats,
            "stdout_normalized_sha256": normalized_output_sha(out_path),
            "stderr_normalized_sha256": normalized_output_sha(err_path),
            "load1": read_load1(),
        })
        shutil.rmtree(home.parent, ignore_errors=True)
        return res

    for workflow in WORKFLOWS:
        shutil.rmtree(work, ignore_errors=True)
        shutil.rmtree(cache_backup, ignore_errors=True)
        cache_root = work / "app" / "build" / "incremental-cache" / "v1"
        if workflow != "cold-check":
            hardlink_tree(pristine, work)
            clean_chemical_build_dirs(work)
            # Warm setup (unmeasured) in the fixed workspace path so absolute
            # paths baked into build.lab.o remain valid for every sample.
            setup_env_dir = SCRATCH / "env" / f"{workflow}-setup"
            shutil.rmtree(setup_env_dir, ignore_errors=True)
            setup_env_obj = setup_env(setup_env_dir / "home", setup_env_dir / "tmp", "on")
            setup_cmd = [str(COMPILER), "app/chemical.mod", "--check", "-o", "out/check.bin"]
            setup = subprocess.run(setup_cmd, cwd=work, env=setup_env_obj,
                                   capture_output=True, timeout=TIMEOUT)
            if setup.returncode != 0:
                print(f"setup failed for {workflow}: {setup.returncode}", file=sys.stderr)
                return 1
            shutil.rmtree(setup_env_dir, ignore_errors=True)
            if workflow in EDIT_WORKFLOWS:
                shutil.copytree(cache_root, cache_backup)

        samples = []
        edited_path = edited_rel.get(workflow)
        for arm in ARM_SEQUENCE:
            if workflow == "cold-check":
                # Cold: pristine source inodes, no build dirs, no incremental cache.
                hardlink_tree(pristine, work)
                clean_chemical_build_dirs(work)
            elif workflow in EDIT_WORKFLOWS:
                # Restore only the edited source file + reset the small
                # incremental cache dir; source files not edited keep their
                # inodes/ctimes so the stat hash memo is exercised faithfully.
                atomic_replace_from(pristine / edited_path, work / edited_path)
                shutil.rmtree(cache_root, ignore_errors=True)
                shutil.copytree(cache_backup, cache_root)
                edit_source(work, workflow)
            # warm-noop runs repeatedly in the same warm workspace (hits do not
            # mutate sources or cache state).
            samples.append(run_sample(workflow, arm))

        on_samples = [s for s in samples if s["arm"] == "on"]
        off_samples = [s for s in samples if s["arm"] == "off"]
        expected_exit = 1 if workflow == "signature-break-check" else 0
        # Output hashes per arm (fresh full check vs cached hit/whole-job miss).
        parity = {
            "expected_exit_code": expected_exit,
            "all_exit_codes_ok": all(s["exit_code"] == expected_exit for s in samples),
            "stdout_sha256_equal_across_runs": len({s["stdout_sha256"] for s in samples}) == 1,
            "stderr_sha256_equal_across_runs": len({s["stderr_sha256"] for s in samples}) == 1,
            "stdout_normalized_sha256_equal_across_runs": len({s["stdout_normalized_sha256"] for s in samples}) == 1,
            "stderr_normalized_sha256_equal_across_runs": len({s["stderr_normalized_sha256"] for s in samples}) == 1,
            "stdout_hashes": sorted({s["stdout_sha256"] for s in samples}),
            "stderr_hashes": sorted({s["stderr_sha256"] for s in samples}),
            "normalized_note": "normalized output drops pre-existing <string>: TCC build.lab JIT compile warnings whose line numbers vary in Debug builds; warm/edit/signature parity holds raw too",
        }
        on_reports = [s["report"] for s in on_samples if s["report"]]
        off_reports = [s["report"] for s in off_samples if s["report"]]
        wf = {
            "workflow": workflow,
            "samples": samples,
            "summary_ms": {
                "cache_on": stats_summary([s["wall_ms"] for s in on_samples]),
                "cache_off": stats_summary([s["wall_ms"] for s in off_samples]),
            },
            "rss_mib_median": {
                "cache_on": round(statistics.median([s["peak_rss_mib"] for s in on_samples]), 3),
                "cache_off": round(statistics.median([s["peak_rss_mib"] for s in off_samples]), 3),
            },
            "parity": parity,
            "counters": {
                "cache_on_samples": [
                    {
                        "entries": r.get("entries"),
                        "module_entries": r.get("module_entries"),
                        "modules": {k: r.get("modules", {}).get(k) for k in
                                    ("total", "full_checked", "decl_materialized", "cache_hit", "failed",
                                     "full_checked_names", "decl_materialized_names", "cache_hit_names")},
                        "phases": r.get("phases"),
                        "diagnostics": r.get("diagnostics"),
                        "hashes": r.get("hashes"),
                        "keys": r.get("keys"),
                    }
                    for r in on_reports
                ],
                "cache_off_enabled": [r.get("enabled") for r in off_reports],
            },
            "cache_state_median": {
                "cache_on": {
                    k: statistics.median([s["cache"][k] for s in on_samples])
                    for k in ("bytes", "files", "entries", "diag_blobs")
                },
                "cache_off": {
                    k: statistics.median([s["cache"][k] for s in off_samples])
                    for k in ("bytes", "files", "entries", "diag_blobs")
                },
            },
            "parity_ok": bool(parity["all_exit_codes_ok"]
                              and parity["stdout_normalized_sha256_equal_across_runs"]
                              and parity["stderr_normalized_sha256_equal_across_runs"]),
        }
        summary["workflows"][workflow] = wf
        print(f"{workflow}: on={wf['summary_ms']['cache_on']['median_ms']} ms "
              f"off={wf['summary_ms']['cache_off']['median_ms']} ms "
              f"rss_on={wf['rss_mib_median']['cache_on']} rss_off={wf['rss_mib_median']['cache_off']} "
              f"parity={wf['parity_ok']}", flush=True)

    summary["environment_end"] = {"load1_end": read_load1()}
    out_json = RESULTS / "m1b_summary.json"
    out_json.write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"wrote {out_json}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
