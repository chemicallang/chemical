#!/usr/bin/env python3
"""Release A self-build claim-grade suite/runner (bounded Chemical std/libs corpus).

DRY-RUN BY DEFAULT: validates the pinned corpus snapshot and prints the exact
commands; it never compiles or times anything unless --execute is passed.
--smoke is a tiny exploratory smoke (1 measured sample/arm, 0 warmup, tier
exploratory/self-test) and is never a claim.

Two Chemical release compilers are the paired self arms:
  chemical (subject) = cmake-build-release/TCCCompiler (pinned hash in pins.toml)
  rival (self arm)   = cmake-build-release/Compiler (LLVM; pinned hash in pins.toml)
Both compile the same 175-file bounded first-party corpus snapshot (corpus +
lang/libs cstd/core/std/json/path/osrand/crypto/encoding manifest). Whole
compiler wall/RSS is measured via fork/exec + wait4 on a pinned CPU; produced
binaries are executed and exact stdout SHA-256 parity is required. Receipts are
chemical-bench.v1 and validate/gate through the shared harness.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import shutil
import signal
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

SUITE_DIR = Path(__file__).resolve().parent
COMPETITIVE_DIR = SUITE_DIR.parents[1]
REPO_ROOT = SUITE_DIR.parents[3]
CORPUS_DIR = SUITE_DIR / "corpus"
MANIFEST_PATH = CORPUS_DIR / "manifest.json"
TARGETS_PATH = COMPETITIVE_DIR / "targets.json"
SCHEMA = "chemical-bench.v1"
RAW_SCHEMA = "chemical-bench.raw-runs.v1"
DEFAULT_OUT = COMPETITIVE_DIR / "results" / "v0.6.11" / "self-build"

_spec = importlib.util.spec_from_file_location(
    "chemical_bench_harness", COMPETITIVE_DIR / "harness" / "run.py"
)
harness = importlib.util.module_from_spec(_spec)
assert _spec is not None and _spec.loader is not None
_spec.loader.exec_module(harness)


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str | None:
    return harness.sha256_file(path)


def load_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def dump_json(path: Path, obj) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(obj, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def read_load1() -> float:
    try:
        return os.getloadavg()[0]
    except OSError:
        return 0.0


# ---------------------------------------------------------------------------
# Snapshot / pin verification
# ---------------------------------------------------------------------------
def verify_corpus_manifest(manifest: dict) -> list[str]:
    errors: list[str] = []
    entries = manifest.get("files", [])
    if not entries:
        return ["manifest has no file entries"]
    actual_entries = []
    for rel, want_sha in entries:
        p = REPO_ROOT / rel
        if not p.is_file():
            errors.append(f"corpus snapshot file missing: {rel}")
            continue
        got = sha256_file(p)
        if got != want_sha:
            errors.append(f"corpus snapshot file changed: {rel} sha256 {got} != pinned {want_sha}")
        actual_entries.append([rel, got])
    actual_entries.sort()
    tree = sha256_bytes(json.dumps(actual_entries, sort_keys=True, separators=(",", ":")).encode())
    if tree != manifest.get("tree_sha256"):
        errors.append(f"corpus tree_sha256 mismatch: {tree} != pinned {manifest.get('tree_sha256')}")
    return errors


def verify_chemical_pin(compiler_path: str) -> dict:
    out = {"path": str(Path(compiler_path).resolve()), "ok": False, "reason": None,
           "sha256": None, "pin_name": None, "bytes": None}
    p = Path(compiler_path).resolve()
    if not p.is_file():
        out["reason"] = f"compiler missing: {p}"
        return out
    out["sha256"] = sha256_file(p)
    out["bytes"] = p.stat().st_size
    try:
        pins = harness.load_toml(COMPETITIVE_DIR / "pins.toml")
    except Exception as exc:  # noqa: BLE001
        out["reason"] = f"cannot parse pins.toml: {exc}"
        return out
    entries = pins.get("compilers", {}).get("chemical", {}).get("binaries", [])
    for e in entries:
        epath = (REPO_ROOT / str(e.get("path", ""))).resolve()
        if epath == p or (epath.name == p.name and epath.parent.name == p.parent.name):
            out["pin_name"] = e.get("name")
            if out["sha256"] == e.get("sha256"):
                out["ok"] = True
            else:
                out["reason"] = f"sha256 mismatch vs pins.toml {e.get('name')}: {out['sha256']} != {e.get('sha256')}"
            return out
    out["reason"] = f"compiler {p} not listed in pins.toml [compilers.chemical].binaries"
    return out


def compiler_version(path: str) -> str:
    res = harness.run_cmd([path, "--version"], timeout=15)
    return harness._first_line((res.get("stdout") or res.get("stderr") or "")) or "unknown"


# ---------------------------------------------------------------------------
# Isolated process execution (fork/exec + wait4 + CPU affinity)
# ---------------------------------------------------------------------------
def run_wait4(cmd: list[str], cwd: Path, env: dict, timeout: float,
              stdout_path: Path, stderr_path: Path, cpu: int | None) -> dict:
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
            if cpu is not None:
                try:
                    os.sched_setaffinity(0, {cpu})
                except OSError:
                    pass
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
        if not timed_out and timeout > 0 and elapsed > timeout:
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
        "stdout_sha256": sha256_file(stdout_path) or sha256_bytes(b""),
        "stdout_bytes": stdout_path.stat().st_size if stdout_path.exists() else 0,
        "stderr_bytes": stderr_path.stat().st_size if stderr_path.exists() else 0,
    }


def copy_corpus(dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(CORPUS_DIR, dst, ignore=shutil.ignore_patterns("manifest.json"))
    (dst / "out").mkdir(parents=True, exist_ok=True)


def make_env_dirs(base: Path) -> tuple[Path, Path]:
    home = base / "home"
    tmp = base / "tmp"
    if base.exists():
        shutil.rmtree(base)
    home.mkdir(parents=True, exist_ok=True)
    tmp.mkdir(parents=True, exist_ok=True)
    return home, tmp


def build_env(home: Path, tmp: Path) -> dict:
    env = dict(os.environ)
    env["HOME"] = str(home)
    env["TMPDIR"] = str(tmp)
    env["TMP"] = str(tmp)
    env["TEMP"] = str(tmp)
    env["XDG_CACHE_HOME"] = str(home / ".cache")
    env["XDG_CONFIG_HOME"] = str(home / ".config")
    env["XDG_DATA_HOME"] = str(home / ".local" / "share")
    env["LC_ALL"] = "C"
    env["LANG"] = "C"
    for k in ("RUSTFLAGS", "CARGO_BUILD_JOBS", "CARGO_INCREMENTAL", "FILE_ORDER_SEED"):
        env.pop(k, None)
    return env


def apply_edit(work: Path, idx: int, manifest: dict) -> dict:
    edit = manifest["workloads"]["self-build-warm"]["edit"]
    p = work / "src" / "main.ch"
    baseline = p.read_bytes()
    base_mtime_ns = p.stat().st_mtime_ns
    text = baseline.decode()
    anchor = edit["baseline"]
    if text.count(anchor) != 1:
        raise RuntimeError(f"edit anchor count {text.count(anchor)} != 1 in {p}")
    new_text = text.replace(anchor, edit["edited"], 1)
    if new_text == text:
        raise RuntimeError("edit did not change source")
    new_bytes = new_text.encode()
    new_mtime = max(time.time_ns(), base_mtime_ns + (idx + 1) * 1_000_000_000)
    tmp = p.with_name(f".{p.name}.tmp.{os.getpid()}")
    tmp.write_bytes(new_bytes)
    os.replace(tmp, p)
    os.utime(p, ns=(new_mtime, new_mtime))
    return {"file": "src/main.ch", "baseline_sha256": sha256_bytes(baseline),
            "edited_sha256": sha256_bytes(new_bytes),
            "mtime_ns_before": base_mtime_ns, "mtime_ns_after": new_mtime}


def restore_edit(work: Path, base_bytes: bytes, base_mtime_ns: int) -> dict:
    p = work / "src" / "main.ch"
    tmp = p.with_name(f".{p.name}.tmp.{os.getpid()}")
    tmp.write_bytes(base_bytes)
    os.replace(tmp, p)
    os.utime(p, ns=(base_mtime_ns, base_mtime_ns))
    restored = p.read_bytes()
    return {"restored_sha256": sha256_bytes(restored),
            "matches_baseline": restored == base_bytes}


def stripped_size(binary: Path, work: Path) -> int:
    strip_bin = shutil.which("strip")
    if not strip_bin:
        return binary.stat().st_size
    dst = work / "out" / (binary.name + ".stripped")
    shutil.copy2(binary, dst)
    res = harness.run_cmd([strip_bin, "--strip-all", str(dst)], timeout=30)
    if res["returncode"] == 0 and dst.exists():
        size = dst.stat().st_size
        dst.unlink(missing_ok=True)
        return size
    return binary.stat().st_size


# ---------------------------------------------------------------------------
# One compile + parity execution sample
# ---------------------------------------------------------------------------
def run_compile_sample(compiler: str, workload: str, tag: str, idx: int, *,
                       manifest: dict, scratch: Path, logs_dir: Path, out_dir: Path,
                       cpu: int | None, timeout: float, persistent: dict | None = None,
                       apply_body_edit: bool = False, setup: bool = False) -> dict:
    cold = workload == "self-build-cold"
    if persistent is not None:
        work = persistent["work"]
        env = build_env(persistent["home"], persistent["tmp"])
        cleanup = False
    else:
        work = scratch / "work" / tag / f"sample-{idx}"
        env_base = scratch / "env" / tag / f"sample-{idx if not setup else 'setup'}"
        home, tmp = make_env_dirs(env_base)
        env = build_env(home, tmp)
        copy_corpus(work)
        cleanup = True
    log_dir = logs_dir / workload / tag
    log_dir.mkdir(parents=True, exist_ok=True)
    label = f"setup" if setup else f"sample{idx}"
    try:
        main_src = work / "src" / "main.ch"
        original_bytes = main_src.read_bytes()
        original_mtime = main_src.stat().st_mtime_ns
        edit_info = None
        restore_info = None
        if apply_body_edit and not setup:
            edit_info = apply_edit(work, idx, manifest)
        out_bin = work / "out" / "app.bin"
        if out_bin.exists():
            out_bin.unlink()
        cmd = [compiler, str(work / "chemical.mod"), "--mode", "release_fast",
               "-o", str(out_bin)]
        if cold:
            cmd.append("--no-cache")
        load_before = read_load1()
        res = run_wait4(cmd, work, env, timeout,
                        log_dir / f"{label}.compile.stdout.log",
                        log_dir / f"{label}.compile.stderr.log", cpu)
        load_after = read_load1()
        entry = {
            "label": label, "sample": idx, "arm_tag": tag, "command": cmd,
            "cwd": str(work), "compile": res, "load_before": load_before,
            "load_after": load_after, "edit": None, "restore": None,
            "parity_ok": False, "stdout_sha256": None, "binary_bytes": None,
            "stripped_bytes": None, "binary_run": None,
        }
        if edit_info is not None:
            # strip non-serializable bytes before recording
            entry["edit"] = {k: v for k, v in edit_info.items() if k != "baseline_bytes"}
        if apply_body_edit and not setup:
            restore_info = restore_edit(work, original_bytes, original_mtime)
            entry["restore"] = restore_info
        if res["exit_code"] != 0 or res["timed_out"] or not out_bin.exists():
            entry["error"] = f"compile failed rc={res['exit_code']} timed_out={res['timed_out']}"
            return entry
        # Parity: execute produced binary and compare exact stdout digest.
        b = run_wait4([str(out_bin)], work, env, 60.0,
                      log_dir / f"{label}.binary.stdout.log",
                      log_dir / f"{label}.binary.stderr.log", cpu)
        entry["binary_run"] = b
        entry["stdout_sha256"] = b["stdout_sha256"]
        entry["binary_bytes"] = out_bin.stat().st_size
        entry["stripped_bytes"] = stripped_size(out_bin, work)
        expected = manifest["expected_stdout_sha256"]
        entry["parity_ok"] = (
            b["exit_code"] == 0 and not b["timed_out"]
            and b["stdout_sha256"] == expected
        )
        if restore_info is not None and not restore_info.get("matches_baseline"):
            entry["parity_ok"] = False
            entry["error"] = "restore mismatch after edit"
        return entry
    finally:
        if cleanup:
            shutil.rmtree(work, ignore_errors=True)
            shutil.rmtree(env_base, ignore_errors=True)


def prepare_warm_context(scratch: Path, tag: str) -> dict:
    work = scratch / "work" / tag / "warm"
    copy_corpus(work)
    home, tmp = make_env_dirs(scratch / "env" / tag / "warm")
    return {"work": work, "home": home, "tmp": tmp}


# ---------------------------------------------------------------------------
# Workload execution + receipt
# ---------------------------------------------------------------------------
def make_measurement(entries: list[dict]) -> dict:
    samples = [e["compile"]["wall_ms"] for e in entries]
    stats = harness.summarize_samples(samples)
    rss = [e["compile"]["peak_rss_mib"] for e in entries]
    bins = [e["binary_bytes"] for e in entries if e.get("binary_bytes") is not None]
    strips = [e["stripped_bytes"] for e in entries if e.get("stripped_bytes") is not None]
    return {
        "samples_ms": samples,
        "median_ms": stats["median_ms"],
        "ci95_ms": stats["ci95_ms"],
        "mad_ms": stats["mad_ms"],
        "instructions": None,
        "cycles": None,
        "perf_note": "perf stat unavailable/denied on pinned host (perf_event_paranoid=4); null, never zero",
        "peak_rss_mib": round(max(rss), 3) if rss else 0.0,
        "median_rss_mib": round(statistics.median(rss), 3) if rss else 0.0,
        "stripped_bytes": int(statistics.median(strips)) if strips else 0,
        "binary_bytes": int(statistics.median(bins)) if bins else 0,
        "compile_ms": stats["median_ms"],
        "sample_details": entries,
    }


def execute_workload(workload: str, args, manifest: dict, targets: dict,
                     chem_pin: dict, rival_pin: dict, scratch: Path, out_dir: Path,
                     logs_dir: Path) -> int:
    chem = str(Path(args.chemical_compiler).resolve())
    rival = str(Path(args.rival_compiler).resolve())
    smoke = bool(args.smoke)
    runs = 1 if smoke else int(args.runs)
    warmup = 0 if smoke else int(args.warmup)
    aa_runs = (5 if args.aa_runs is None else int(args.aa_runs)) if smoke else int(args.aa_runs if args.aa_runs is not None else runs)
    order = args.order
    seed = args.seed if args.seed is not None else 20261229 if smoke else int.from_bytes(os.urandom(4), "big")
    max_load = 1000.0 if smoke else float(args.max_load)
    cpu = None if args.no_pin else int(args.cpu)
    cold = workload == "self-build-cold"
    warm = not cold
    body_edit = warm

    def sample(compiler: str, tag: str, idx: int, persistent=None, setup=False) -> dict:
        return run_compile_sample(
            compiler, workload, tag, idx, manifest=manifest, scratch=scratch,
            logs_dir=logs_dir, out_dir=out_dir, cpu=cpu, timeout=float(args.cmd_timeout),
            persistent=persistent, apply_body_edit=body_edit, setup=setup,
        )

    # Persistent warm contexts (one setup build per arm, unmeasured).
    contexts: dict[str, dict] = {}
    setup_records = []
    if warm:
        for tag, compiler in (("chemical", chem), ("rival", rival), ("aa_a", chem), ("aa_b", chem)):
            ctx = prepare_warm_context(scratch, f"{workload}-{tag}")
            setup_res = sample(compiler, tag, -1, persistent=ctx, setup=True)
            setup_records.append({"tag": tag, "result": setup_res})
            if not setup_res.get("parity_ok"):
                print(f"self-build: setup build failed for {tag}: {setup_res.get('error') or setup_res.get('compile')}", file=sys.stderr)
                return 3
            contexts[tag] = ctx

    # Warmup (measured separately; never included in samples).
    for i in range(warmup):
        for tag, compiler, ctx in (("chemical", chem, contexts.get("chemical")),
                                   ("rival", rival, contexts.get("rival"))):
            r = sample(compiler, tag, 1000 + i, persistent=ctx)
            if not r["parity_ok"]:
                print(f"self-build: warmup failed {tag}: {r.get('error') or r.get('compile')}", file=sys.stderr)
                return 3

    order_seq = harness.generate_order(runs, order, seed)
    chem_entries: list[dict] = []
    rival_entries: list[dict] = []
    load_samples = [read_load1()]
    executed_order = []
    for idx, arm in enumerate(order_seq):
        compiler = chem if arm == "chemical" else rival
        ctx = contexts.get(arm) if warm else None
        r = sample(compiler, arm, idx, persistent=ctx)
        executed_order.append(arm)
        load_samples.extend([r["load_before"], r["load_after"]])
        if not r["parity_ok"]:
            print(f"self-build: sample {idx} ({arm}) failed parity/compile: {r.get('error') or r['compile']}", file=sys.stderr)
            return 3
        if arm == "chemical":
            chem_entries.append(r)
        else:
            rival_entries.append(r)

    # A/A control: two independent invocations/workspaces of the same subject compiler.
    aa_contexts = contexts if warm else {}
    aa_a_entries, aa_b_entries = [], []
    aa_seq = harness.generate_order(aa_runs, order, seed ^ 0x5A5A5A5A)
    for idx, arm in enumerate(aa_seq):
        tag = "aa_a" if arm == "chemical" else "aa_b"
        ctx = aa_contexts.get(tag)
        r = sample(chem, tag, 5000 + idx, persistent=ctx)
        load_samples.extend([r["load_before"], r["load_after"]])
        if not r["parity_ok"]:
            print(f"self-build: A/A sample {idx} failed: {r.get('error') or r['compile']}", file=sys.stderr)
            return 3
        (aa_a_entries if arm == "chemical" else aa_b_entries).append(r)
    aa_a = [e["compile"]["wall_ms"] for e in aa_a_entries]
    aa_b = [e["compile"]["wall_ms"] for e in aa_b_entries]
    aa_stats = harness.ratio_stats(aa_a, aa_b)
    aa_ci = aa_stats["ci95"]
    aa_ok = bool(aa_a and aa_b and aa_ci[0] <= 1.0 <= aa_ci[1]
                 and 0.9 <= (aa_stats["median"] or 0.0) <= 1.1)

    chem_meas = make_measurement(chem_entries)
    rival_meas = make_measurement(rival_entries)
    ratio_est = harness.ratio_stats(chem_meas["samples_ms"], rival_meas["samples_ms"])
    verdict = harness.derive_verdict(ratio_est["ci95"], True)
    ratio = {"median": ratio_est["median"], "ci95": ratio_est["ci95"], "verdict": verdict,
             "definition": "self diagnostic: TCC subject compile median ms / LLVM self-arm compile median ms (not an external rival claim)"}
    load_max = max(load_samples) if load_samples else read_load1()
    load_ok = load_max <= max_load + 1e-9

    # Safety audits: benchmark source token audit + produced binary runtime audit.
    source_audit = harness.audit_source_files(CORPUS_DIR, ["chemical.mod", "src/main.ch"])
    sample_bin = Path(chem_entries[0]["cwd"]) / "out" / "app.bin"
    if not sample_bin.exists():
        # cold workspace was cleaned; rebuild one tiny artifact for runtime audit
        tmp_work = scratch / "audit-work"
        copy_corpus(tmp_work)
        out_bin = tmp_work / "out" / "app.bin"
        h, t = make_env_dirs(scratch / "audit-env")
        env = build_env(h, t)
        hr = harness.run_cmd([chem, str(tmp_work / "chemical.mod"), "--mode", "release_fast",
                              "--no-cache", "-o", str(out_bin)], timeout=180, cwd=tmp_work, env=env)
        sample_bin = out_bin if hr["returncode"] == 0 and out_bin.exists() else None
        if sample_bin is None:
            print("self-build: could not build artifact for runtime audit", file=sys.stderr)
            return 3
    rta = harness.audit_runtime_binary(sample_bin, allow_pthread=True)

    commit = harness.git_commit_info(args.base)
    env = harness.host_environment()
    env["load_1m_max"] = round(load_max, 4)
    env["steal_jiffies_end"] = harness.read_steal_jiffies()
    tier = "exploratory" if smoke else str(args.tier)
    self_test = smoke
    claim_kind = "self-test" if smoke else str(args.claim)

    chem_ver = compiler_version(chem)
    rival_ver = compiler_version(rival)
    if "TCCCompiler" in Path(chem).name:
        comp_kind = "tcc"
    elif Path(chem).name == "Compiler":
        comp_kind = "llvm"
    else:
        comp_kind = "unknown"
    chem_sha = chem_pin.get("sha256")
    rival_sha = rival_pin.get("sha256")
    compiler_info = {
        "binary_sha256": chem_sha,
        "tcc_sha256": chem_sha if comp_kind == "tcc" else None,
        "llvm_sha256": chem_sha if comp_kind == "llvm" else None,
        "path": chem,
        "version": chem_ver,
        "kind": comp_kind,
    }
    # Validation only reviews rival/self arm pin match for non-exploratory claims.
    rivals_entry = [{
        "name": "chemical-llvm-self",
        "version": rival_ver,
        "pinned": "chemical-release-llvm-self",
        "pinned_match": bool(rival_pin.get("ok")),
        "compiler_sha256": rival_sha,
        "flags": ["--mode release_fast", "--no-cache" if cold else "warm-cache"],
        "path": rival,
        "arm_role": "Chemical release LLVM compiler paired as self arm; not an external rival",
    }]
    pins = harness.make_pins_receipt_dict()
    pins["self_build"] = {
        "corpus_manifest": str(MANIFEST_PATH.relative_to(REPO_ROOT)),
        "corpus_tree_sha256": manifest["tree_sha256"],
        "corpus_file_count": manifest["file_count"],
        "chemical_pin_name": chem_pin.get("pin_name"),
        "chemical_pin_ok": chem_pin.get("ok"),
        "rival_self_pin_name": rival_pin.get("pin_name"),
        "rival_self_pin_ok": rival_pin.get("ok"),
        "pinned_clang23": {k: harness.resolve_pinned_clang23().get(k) for k in ("available", "pinned_match", "version", "sha256", "path", "reason")},
        "pinned_rust": {k: harness.resolve_pinned_rust().get(k) for k in ("available", "pinned_match", "pinned_version", "reason")},
    }
    commands = sorted({repr(e["command"]) for e in chem_entries + rival_entries})
    parity = {
        "ok": True,
        "mode": "digest",
        "stdout_sha256": manifest["expected_stdout_sha256"],
        "rival_stdout_sha256": manifest["expected_stdout_sha256"],
        "expected_sha256": manifest["expected_stdout_sha256"],
        "size_bytes": len(manifest["expected_stdout"].encode()),
        "max_diff": None,
        "scrub": {"applied": False, "env": {}},
        "reason": "compiled corpus binary executed after each build; exact stdout SHA-256 matches manifest for both self arms",
    }
    config = {
        "runs": runs,
        "warmup": warmup,
        "warmup_processes": warmup * 2,
        "order": order,
        "executed_order": executed_order,
        "pinned": cpu is not None,
        "cpu_pin": cpu,
        "pin_mechanism": "sched_setaffinity" if cpu is not None else None,
        "allowed_cpus": sorted(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else None,
        "max_load_1m": max_load,
        "load_1m_observed_max": round(load_max, 4),
        "load_ok": load_ok,
        "random_seed": seed,
        "aa_runs": aa_runs,
        "workload": workload,
        "cache_isolation": "cold: fresh workspace + isolated HOME/TMPDIR/XDG + --no-cache per sample; warm: one unmeasured setup build per arm then measured body-edit rebuild reusing workflow-local cache, restored from pristine bytes+mtime after every sample",
        "corpus_snapshot": {"manifest_sha256": sha256_file(MANIFEST_PATH), "tree_sha256": manifest["tree_sha256"], "file_count": manifest["file_count"]},
        "setup_builds": [{"tag": s["tag"], "wall_ms": s["result"]["compile"]["wall_ms"]} for s in setup_records],
    }
    flags = {
        "chemical": ["--mode release_fast", "--no-cache" if cold else "warm-cache"],
        "rival": ["--mode release_fast", "--no-cache" if cold else "warm-cache"],
        "overflow_policy": "release_fast legacy wrapping (unchecked); self suite measures compile workflow, not runtime safety",
        "runtime": "none (compiled binary executed once per sample for parity only)",
        "allow_pthread": True,
    }
    scope = {
        "process_included": True,
        "single_threaded": False,
        "allocator": "not-applicable (compiler process; glibc system)",
        "linker": "system default",
        "fma": "not-applicable (integer u64 corpus)",
        "notes": "Self-build compile benchmark: whole compiler process wall time/RSS via fork/exec+wait4 on pinned CPU; corpus is a bounded first-party Chemical library snapshot (manifest-pinned); two Chemical release compilers paired; no external rival claim.",
    }
    target_eval = harness.evaluate_targets(targets, "self-build", workload, chem_meas, ratio, tier, "ok")
    claim = {
        "kind": claim_kind,
        "targets_met": (target_eval["met"] if (target_eval.get("evaluated") and tier != "exploratory" and not self_test) else None),
        "claimed": False,
        "losses": [f"{c['name']} actual={c['actual']} {c['op']} limit={c['limit']} {c.get('unit','')}" for c in target_eval.get("checks", []) if not c["met"]],
    }
    if not aa_ok:
        claim["losses"].append("A/A control did not pass")
    if not load_ok:
        claim["losses"].append(f"load_1m {load_max:.3f} > max_load_1m {max_load}")
    if cpu is None:
        claim["losses"].append("CPU not pinned")
    if not chem_pin.get("ok"):
        claim["losses"].append(f"chemical compiler pin mismatch: {chem_pin.get('reason')}")
    if not rival_pin.get("ok"):
        claim["losses"].append(f"self-arm compiler pin mismatch: {rival_pin.get('reason')}")
    if source_audit.get("unsafe_tokens", 0) != 0:
        claim["losses"].append("unsafe token in self-build corpus source")
    if not rta.get("ok"):
        claim["losses"].append("zero-runtime audit failed: " + "; ".join(rta.get("reasons", [])))
    if tier == "exploratory" or self_test:
        claim["losses"].append("exploratory/self-test smoke: never a claim")

    labels = [tier]
    if tier == "exploratory":
        labels.append("exploratory")
    if self_test:
        labels.append("self-test")
    labels.append("not-a-claim" if (tier == "exploratory" or self_test) else "claim-candidate")

    raw_path = out_dir / "raw" / f"self-build-{workload}.runs.json"
    raw_doc = {
        "schema": RAW_SCHEMA,
        "suite": "self-build",
        "workload": workload,
        "generated_at": now_iso(),
        "config": {k: config[k] for k in ("runs", "warmup", "order", "executed_order", "random_seed",
                                          "pinned", "cpu_pin", "max_load_1m", "load_1m_observed_max")},
        "load_samples": load_samples,
        "parity": parity,
        "chemical": {"samples_ms": chem_meas["samples_ms"], "runs": chem_entries},
        "rival": {"samples_ms": rival_meas["samples_ms"], "runs": rival_entries},
        "aa_control": {
            "ok": aa_ok, "samples_a_ms": aa_a, "samples_b_ms": aa_b,
            "ratio": aa_stats["median"], "ci95": aa_ci,
        },
        "setup": setup_records,
    }
    dump_json(raw_path, raw_doc)
    receipt = {
        "schema": SCHEMA,
        "suite": "self-build",
        "workload": workload,
        "variant": "chemical-tcc-vs-chemical-llvm-self",
        "tier": tier,
        "status": "ok",
        "labels": sorted(set(labels)),
        "self_test": self_test,
        "chemical_version": chem_ver,
        "commit": commit,
        "compiler": compiler_info,
        "rivals": rivals_entry,
        "pins": pins,
        "flags": flags,
        "scope": scope,
        "source_sha256": {
            "chemical": manifest["tree_sha256"],
            "rival": manifest["tree_sha256"],
            "workload_inputs": sha256_file(MANIFEST_PATH) or "unavailable",
        },
        "environment": env,
        "config": config,
        "parity": parity,
        "measurements": {"chemical": chem_meas, "rival": rival_meas},
        "ratio": ratio,
        "aa_control": {
            "ok": aa_ok,
            "ratio": aa_stats["median"],
            "ci95": aa_ci,
            "runs": aa_runs,
            "median_a_ms": round(statistics.median(aa_a), 6) if aa_a else None,
            "median_b_ms": round(statistics.median(aa_b), 6) if aa_b else None,
            "samples_a_ms": aa_a,
            "samples_b_ms": aa_b,
            "order": order,
            "note": None if aa_ok else "A/A control did not pass; receipt cannot support a claim",
        },
        "safety": {
            "tier_unsafe_tokens": source_audit.get("unsafe_tokens", 0),
            "unsafe_tokens": source_audit.get("unsafe_tokens", 0),
            "ffi_tokens": source_audit.get("ffi_tokens", 0),
            "raw_tokens": source_audit.get("raw_tokens", 0),
            "asm_tokens": source_audit.get("asm_tokens", 0),
            "source_audit": source_audit,
            "compiler_safety_audit": {
                "available": False, "unsafe_ops": None, "raw_ptr_ops": None,
                "ffi_in_bench_source": None,
                "note": "corpus token scan executed; compiler --safety-report JSON hook not enabled for this compile benchmark",
            },
            "negative_tests": {
                "suite": "negative", "passed": None, "count": None,
                "note": "paired negative/safety suites are correctness gates; record suite run in release/PR evidence",
            },
            "sanitizers": [],
            "runtime_audit": rta,
        },
        "target_evaluation": target_eval,
        "claim": claim,
        "artifacts": {
            "raw_runs": raw_path.relative_to(out_dir).as_posix(),
            "raw_runs_sha256": sha256_file(raw_path),
            "commands": commands,
            "receipt_path": f"self-build-{workload}.json",
            "generated_at": now_iso(),
            "schema_sha256": sha256_file(COMPETITIVE_DIR / "receipt.schema.json"),
            "harness_sha256": sha256_file(COMPETITIVE_DIR / "harness" / "run.py"),
            "runner_sha256": sha256_file(Path(__file__).resolve()),
            "logs_dir": str(logs_dir.relative_to(out_dir)) if logs_dir.is_relative_to(out_dir) else str(logs_dir),
        },
        "unavailable": None,
    }
    receipt_path = out_dir / f"self-build-{workload}.json"
    dump_json(receipt_path, receipt)
    print(json.dumps({
        "receipt": str(receipt_path), "workload": workload, "tier": tier,
        "self_test": self_test, "chemical_median_ms": chem_meas["median_ms"],
        "self_llvm_median_ms": rival_meas["median_ms"],
        "ratio_median": ratio["median"], "aa_ok": aa_ok,
        "target_met": target_eval.get("met"), "claim_claimed": False,
        "samples": runs,
    }, sort_keys=True))
    return 0


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--execute", action="store_true", help="actually compile/time (default is dry-run)")
    ap.add_argument("--dry-run", action="store_true", help="explicit dry-run (default; prints commands/checks only)")
    ap.add_argument("--smoke", action="store_true", help="tiny exploratory smoke (1 run/arm, 0 warmup, never a claim)")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--targets", default=str(TARGETS_PATH))
    ap.add_argument("--workloads", default="self-build-cold,self-build-warm")
    ap.add_argument("--runs", type=int, default=10)
    ap.add_argument("--warmup", type=int, default=3)
    ap.add_argument("--aa-runs", type=int, default=None)
    ap.add_argument("--order", choices=["ABBA", "random"], default="ABBA")
    ap.add_argument("--seed", type=int, default=None)
    ap.add_argument("--cpu", type=int, default=11)
    ap.add_argument("--no-pin", action="store_true")
    ap.add_argument("--max-load", type=float, default=0.5)
    ap.add_argument("--tier", choices=["strict-1to1", "idiomatic-safe", "unchecked-internal", "exploratory"], default="strict-1to1")
    ap.add_argument("--claim", choices=["feature", "perf", "size", "compile", "safety"], default="compile")
    ap.add_argument("--base", default=None)
    ap.add_argument("--chemical-compiler", default=str(REPO_ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--rival-compiler", default=str(REPO_ROOT / "cmake-build-release" / "Compiler"))
    ap.add_argument("--scratch", default=None)
    ap.add_argument("--cmd-timeout", type=float, default=600.0)
    args = ap.parse_args(argv)
    if args.dry_run:
        args.execute = False

    manifest = load_json(MANIFEST_PATH)
    targets = load_json(Path(args.targets))
    workloads = [w.strip() for w in args.workloads.split(",") if w.strip()]
    for w in workloads:
        if w not in ("self-build-cold", "self-build-warm"):
            print(f"self-build: unknown workload {w!r}", file=sys.stderr)
            return 2
    errors = verify_corpus_manifest(manifest)
    chem_pin = verify_chemical_pin(args.chemical_compiler)
    rival_pin = verify_chemical_pin(args.rival_compiler)
    pinned_clang = harness.resolve_pinned_clang23()
    pinned_rust = harness.resolve_pinned_rust()
    if errors:
        for e in errors:
            print(f"self-build: snapshot error: {e}", file=sys.stderr)
    if not chem_pin["ok"]:
        print(f"self-build: chemical compiler pin FAILED: {chem_pin['reason']}", file=sys.stderr)
    if not rival_pin["ok"]:
        print(f"self-build: self-arm compiler pin FAILED: {rival_pin['reason']}", file=sys.stderr)

    smoke = bool(args.smoke)
    runs = 1 if smoke else args.runs
    warmup = 0 if smoke else args.warmup
    cpu = None if args.no_pin else args.cpu
    out_dir = Path(args.out).resolve()
    scratch = Path(args.scratch).resolve() if args.scratch else Path(f"/var/tmp/chem-self-build-{os.getpid()}")

    print("# Chemical self-build suite (bounded first-party Chemical corpus snapshot)")
    print(f"# manifest: files={manifest['file_count']} tree_sha256={manifest['tree_sha256']} manifest_sha256={sha256_file(MANIFEST_PATH)}")
    print(f"# expected stdout sha256: {manifest['expected_stdout_sha256']}")
    print(f"# chemical (subject): {args.chemical_compiler} sha256={chem_pin.get('sha256')} pin_ok={chem_pin['ok']}")
    print(f"# rival (Chemical LLVM self arm): {args.rival_compiler} sha256={rival_pin.get('sha256')} pin_ok={rival_pin['ok']}")
    print(f"# pinned scope tools: clang-23 available={pinned_clang.get('available')} pinned_match={pinned_clang.get('pinned_match')} ({pinned_clang.get('reason')})")
    print(f"# pinned scope tools: rust-cargo available={pinned_rust.get('available')} pinned_match={pinned_rust.get('pinned_match')} ({pinned_rust.get('reason')})")
    print(f"# out={out_dir} runs={runs} warmup={warmup} order={args.order} cpu={cpu} max_load={1000.0 if smoke else args.max_load} smoke={smoke}")
    for w in workloads:
        cold = w == "self-build-cold"
        flags = " --no-cache" if cold else ""
        print(f"# workload {w}: setup=one unmeasured pristine build per arm" if not cold else f"# workload {w}: cold isolated build per sample")
        for label, comp in (("chemical", args.chemical_compiler), ("rival-self", args.rival_compiler)):
            print(f"+ {comp} <work>/{'corpus'}/chemical.mod --mode release_fast{flags} -o <work>/out/app.bin  # {label}")
        print(f"# after each build: execute <work>/out/app.bin; require stdout sha256={manifest['expected_stdout_sha256']}")
        print(f"# receipt: {out_dir / ('self-build-' + w + '.json')} raw: {out_dir / 'raw' / ('self-build-' + w + '.runs.json')}")

    preflight_errors = list(errors)
    if not chem_pin["ok"]:
        preflight_errors.append(chem_pin["reason"] or "chemical pin failed")
    if not rival_pin["ok"]:
        preflight_errors.append(rival_pin["reason"] or "self-arm pin failed")
    if not smoke:
        if not (pinned_clang.get("available") and pinned_clang.get("pinned_match")):
            preflight_errors.append(f"pinned clang-23 not available/verified: {pinned_clang.get('reason')}")
        if not (pinned_rust.get("available") and pinned_rust.get("pinned_match")):
            preflight_errors.append(f"pinned rust/cargo 1.100.1 not available/verified: {pinned_rust.get('reason')}")
    if preflight_errors and not args.execute:
        print("# DRY-RUN BLOCKED: " + "; ".join(preflight_errors), file=sys.stderr)
        return 1
    if not args.execute:
        print("# DRY-RUN only: no compile/timing performed. Re-run with --execute on an idle/quiesced host.")
        return 0 if not preflight_errors else 1
    if preflight_errors:
        for e in preflight_errors:
            print(f"self-build: blocking error: {e}", file=sys.stderr)
        return 1

    # Fresh output directory policy: only README.md may pre-exist.
    if out_dir.exists():
        existing = [p for p in out_dir.rglob("*") if p.is_file() and p.relative_to(out_dir).as_posix() != "README.md"]
        if existing:
            print(f"self-build: output dir already populated ({existing[0].relative_to(out_dir)}); use a fresh results dir", file=sys.stderr)
            return 1
    out_dir.mkdir(parents=True, exist_ok=True)
    logs_dir = out_dir / "logs"
    scratch.mkdir(parents=True, exist_ok=True)
    load_start = read_load1()
    max_load = 1000.0 if smoke else float(args.max_load)
    if load_start > max_load + 1e-9:
        print(f"self-build: host not quiet (load_1m {load_start:.3f} > {max_load}); refusing claim timing", file=sys.stderr)
        return 1
    try:
        for w in workloads:
            print(f"[self-build] RUN {w} runs={runs} warmup={warmup} cpu={cpu}", flush=True)
            rc = execute_workload(w, args, manifest, targets, chem_pin, rival_pin, scratch, out_dir, logs_dir)
            if rc != 0:
                return rc
        return 0
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
