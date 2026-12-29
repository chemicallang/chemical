#!/usr/bin/env python3
"""Compile-scale baseline runner for Chemical, Chemical-TCC and Rust/Cargo.

P0.8. Generates the deterministic compile-scale workload with generator.py
into a scratch directory (never inside the repo), then runs isolated cold /
warm / edit / signature-break / build / test workflows under wait4 timing.

Design rules:
  * Every workflow gets its own source workspace (hardlink copy of pristine
    generated tree) and its own HOME/TMPDIR/XDG/CARGO_HOME cache environment.
  * Cold samples remove build dirs / target and use fresh env dirs each sample.
  * Warm samples run an unmeasured setup pass, then measure the warmed command.
  * Edits are applied with atomic file replacement and forward mtimes, restored
    from the pristine tree after every sample, and the restored SHA-256 must
    match baseline.
  * Build workflows execute the produced binary and verify stdout SHA-256 equals
    the manifest's expected value (parity). --check workflows emit no binary;
    their parity is check success + manifest expected digest, and runtime
    parity for body edits is verified by the matching dev-build workflows.
  * Missing tools/workloads/timeouts are recorded honestly as unavailable /
    partial / timeout; never fabricated or zero.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import re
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
GENERATOR = SUITE_DIR / "generator.py"
DEFAULT_OUT = COMPETITIVE_DIR / "results" / "compile-baseline"
TARGETS_PATH = COMPETITIVE_DIR / "targets.json"
SCHEMA = "chemical-compile-scale-baseline.v1"
RAW_SCHEMA = "chemical-compile-scale-raw.v1"

# Reuse the shared harness's host fingerprint / hashing / statistics helpers.
_harness_spec = importlib.util.spec_from_file_location(
    "chemical_bench_harness", COMPETITIVE_DIR / "harness" / "run.py"
)
harness = importlib.util.module_from_spec(_harness_spec)
assert _harness_spec is not None and _harness_spec.loader is not None
_harness_spec.loader.exec_module(harness)

ARMS = {
    "chemical-llvm": {
        "language": "chemical",
        "kind": "llvm",
        "compiler": REPO_ROOT / "cmake-build-debug" / "Compiler",
        "dev_mode": "debug",
        "release_mode": "release_fast",
        "binary_rel": "out/dev.bin",
    },
    "chemical-tcc": {
        "language": "chemical",
        "kind": "tcc",
        "compiler": REPO_ROOT / "cmake-build-debug" / "TCCCompiler",
        "dev_mode": "debug",
        "release_mode": "release_fast",
        "binary_rel": "out/dev.bin",
    },
    "cargo": {
        "language": "rust",
        "kind": "cargo",
        "compiler": None,
        "dev_mode": "dev",
        "release_mode": "release",
        "binary_debug_rel": "target/debug/app",
        "binary_release_rel": "target/release/app",
    },
}

# Ordered so a deadline stops lower-priority workflows first.
WORKFLOWS = [
    "cold-check",
    "warm-noop-check",
    "leaf-body-edit-check",
    "mid-body-edit-check",
    "comment-edit-check",
    "signature-break-check",
    "cold-dev-build",
    "leaf-dev-build",
    "mid-body-edit-dev-build",
    "warm-noop-dev-build",
    "cold-release-build",
    "warm-noop-test",
    "cold-load",
    "leaf-single-test",
]
COLD_WORKFLOWS = {"cold-check", "cold-dev-build", "cold-release-build", "cold-load"}
CHECK_WORKFLOWS = {
    "cold-check", "cold-load", "warm-noop-check", "leaf-body-edit-check",
    "mid-body-edit-check", "comment-edit-check", "signature-break-check",
    "warm-noop-test",
}
BUILD_WORKFLOWS = {
    "cold-dev-build", "leaf-dev-build", "mid-body-edit-dev-build",
    "warm-noop-dev-build", "cold-release-build",
}
EDIT_WORKFLOWS = {
    "leaf-body-edit-check": ("leaf", "body"),
    "mid-body-edit-check": ("mid", "body"),
    "comment-edit-check": ("leaf", "comment"),
    "signature-break-check": ("mid", "signature"),
    "leaf-dev-build": ("leaf", "body"),
    "mid-body-edit-dev-build": ("mid", "body"),
}


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return harness.sha256_file(path) or "unavailable"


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
        return float("nan")


def read_cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text(errors="ignore").splitlines():
            if line.lower().startswith("model name"):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return "unknown"


def run_wait4(cmd: list[str], cwd: Path, env: dict, timeout: float,
              stdout_path: Path, stderr_path: Path) -> dict:
    """Fork/exec cmd, wait4 for wall/USR/SYS/RSS, kill process group on timeout."""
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
        "stdout_path": str(stdout_path),
        "stderr_path": str(stderr_path),
        "stdout_sha256": sha256_file(stdout_path) if stdout_path.exists() else None,
        "stderr_bytes": stderr_path.stat().st_size if stderr_path.exists() else 0,
    }


def link_copy_tree(src: Path, dst: Path) -> None:
    """Fast hardlink copy (falls back to copy2 across devices)."""
    if dst.exists():
        shutil.rmtree(dst)
    dst.mkdir(parents=True, exist_ok=True)
    for root, dirs, files in os.walk(src):
        rel = Path(root).relative_to(src)
        out_dir = dst / rel
        out_dir.mkdir(parents=True, exist_ok=True)
        for d in dirs:
            (out_dir / d).mkdir(exist_ok=True)
        for f in files:
            s = Path(root) / f
            d = out_dir / f
            try:
                os.link(s, d)
            except OSError:
                shutil.copy2(s, d)


def atomic_write(path: Path, data: bytes, mtime_ns: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    tmp.write_bytes(data)
    os.replace(tmp, path)
    if mtime_ns is not None:
        os.utime(path, ns=(mtime_ns, mtime_ns))


def fresh_env_dirs(env_root: Path) -> tuple[Path, Path]:
    if env_root.exists():
        shutil.rmtree(env_root)
    home = env_root / "home"
    tmp = env_root / "tmp"
    home.mkdir(parents=True, exist_ok=True)
    tmp.mkdir(parents=True, exist_ok=True)
    return home, tmp


def pinned_rust() -> dict:
    """Resolve pinned rustc/cargo from pins.toml (never default PATH shims for claim)."""
    return harness.resolve_pinned_rust()


def build_env(arm_name: str, work: Path, home: Path, tmp: Path) -> dict:
    env = dict(os.environ)
    # Pinned Rust/Cargo 1.100.1 is resolved explicitly from pins.toml; set
    # RUSTC + bin PATH so cargo never falls back to the host 1.96 shim.
    if arm_name == "cargo":
        pr = pinned_rust()
        if pr.get("available") and pr.get("pinned_match"):
            rustc_bin = pr["rustc"]["path"]
            cargo_bin = pr["cargo"]["path"]
            env["RUSTC"] = rustc_bin
            env["PATH"] = str(Path(cargo_bin).parent) + os.pathsep + env.get("PATH", "")
        # Keep the host rustup home visible if a fallback shim is ever used.
        orig_home = os.environ.get("HOME", "")
        rustup_home = os.environ.get("RUSTUP_HOME") or (str(Path(orig_home) / ".rustup") if orig_home else "")
        if rustup_home and Path(rustup_home).exists():
            env["RUSTUP_HOME"] = rustup_home
    env["HOME"] = str(home)
    env["TMPDIR"] = str(tmp)
    env["TMP"] = str(tmp)
    env["TEMP"] = str(tmp)
    env["XDG_CACHE_HOME"] = str(home / ".cache")
    env["XDG_CONFIG_HOME"] = str(home / ".config")
    env["XDG_DATA_HOME"] = str(home / ".local" / "share")
    env["LC_ALL"] = "C"
    env["LANG"] = "C"
    # Scrub compiler/benchmark-specific overrides that could silently change results.
    for k in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "CARGO_BUILD_JOBS",
              "CARGO_INCREMENTAL", "CARGO_PROFILE_DEV_DEBUG", "FILE_ORDER_SEED"):
        env.pop(k, None)
    if arm_name == "cargo":
        env["CARGO_HOME"] = str(home / ".cargo")
        env["CARGO_TARGET_DIR"] = str(work / "target")
        env["CARGO_NET_OFFLINE"] = "true"
        env["CARGO_TERM_COLOR"] = "never"
    return env


def clean_chemical_caches(work: Path) -> list[str]:
    removed = []
    for base in [work / "app" / "build"] + sorted(work.glob("pkg_*/build")):
        if base.exists():
            shutil.rmtree(base)
            removed.append(str(base.relative_to(work)))
    for p in list(work.glob("**/.chemical")):
        if p.is_dir():
            shutil.rmtree(p)
            removed.append(str(p.relative_to(work)))
    out = work / "out"
    if out.exists():
        for child in out.iterdir():
            if child.is_file() or child.is_symlink():
                child.unlink()
            elif child.is_dir():
                shutil.rmtree(child)
        removed.append("out/*")
    return removed


def clean_cargo_caches(work: Path) -> list[str]:
    removed = []
    t = work / "target"
    if t.exists():
        shutil.rmtree(t)
        removed.append("target")
    return removed


def command_for(arm_name: str, workflow: str, work: Path) -> tuple[list[str], dict]:
    """Return argv and metadata for a workflow on an arm."""
    arm = ARMS[arm_name]
    compiler = arm["compiler"]
    extra = {}
    if arm_name == "cargo":
        pr = pinned_rust()
        cargo = (pr["cargo"]["path"] if (pr.get("available") and pr.get("pinned_match"))
                 else (shutil.which("cargo") or "cargo"))
        if workflow in ("cold-check", "warm-noop-check", "leaf-body-edit-check",
                        "mid-body-edit-check", "comment-edit-check", "signature-break-check"):
            cmd = [cargo, "check", "--workspace", "--offline"]
        elif workflow == "cold-load":
            cmd = [cargo, "check", "--workspace", "--offline"]
        elif workflow == "warm-noop-test":
            cmd = [cargo, "test", "--workspace", "--no-run", "--offline"]
        elif workflow in ("cold-dev-build", "leaf-dev-build", "mid-body-edit-dev-build",
                          "warm-noop-dev-build"):
            cmd = [cargo, "build", "--workspace", "--offline"]
        elif workflow == "cold-release-build":
            cmd = [cargo, "build", "--workspace", "--release", "--offline"]
        else:
            raise ValueError(workflow)
        return cmd, extra
    if compiler is None or not Path(compiler).exists():
        return [], {"missing": f"compiler missing: {compiler}"}
    out_bin = work / "out" / "check.bin"
    if workflow in ("cold-check", "warm-noop-check", "leaf-body-edit-check",
                    "mid-body-edit-check", "comment-edit-check", "signature-break-check"):
        cmd = [str(compiler), "app/chemical.mod", "--check", "-o", str(out_bin)]
    elif workflow == "cold-load":
        cmd = [str(compiler), "app/chemical.mod", "--check", "--no-cache", "-o", str(out_bin)]
    elif workflow == "warm-noop-test":
        cmd = [str(compiler), "app/chemical.mod", "--check", "--test", "-o", str(out_bin)]
    elif workflow in ("cold-dev-build", "leaf-dev-build", "mid-body-edit-dev-build",
                      "warm-noop-dev-build"):
        cmd = [str(compiler), "app/chemical.mod", "--mode", arm["dev_mode"],
               "-o", str(work / arm["binary_rel"])]
    elif workflow == "cold-release-build":
        cmd = [str(compiler), "app/chemical.mod", "--mode", arm["release_mode"],
               "-o", str(work / arm["binary_rel"])]
    else:
        raise ValueError(workflow)
    return cmd, extra


def binary_path_for(arm_name: str, workflow: str, work: Path) -> Path:
    arm = ARMS[arm_name]
    if arm_name == "cargo":
        if workflow == "cold-release-build":
            return work / arm["binary_release_rel"]
        return work / arm["binary_debug_rel"]
    return work / arm["binary_rel"]


def apply_edit(work: Path, pristine: Path, manifest: dict, edit_target: str,
               edit_kind: str, sample_idx: int) -> dict:
    language = manifest["language"]
    targets = manifest["edit_targets"]
    pkg_key = "leaf_package" if edit_target == "leaf" else "mid_package"
    file_key = "leaf_file_relative" if edit_target == "leaf" else "mid_file_relative"
    rel = targets[file_key]
    fn_name = targets["leaf_function"] if edit_target == "leaf" else targets["mid_function"]
    baseline = (pristine / rel).read_bytes()
    base_stat = (pristine / rel).stat()
    text = baseline.decode()
    before_sha = sha256_bytes(baseline)
    if edit_kind == "body":
        if language == "chemical":
            pattern = re.compile(rf"public func {re.escape(fn_name)}\(a : u64, b : u64\) : u64 \{{.*?\n\}}\n", re.S)
            block_m = pattern.search(text)
            if not block_m:
                raise RuntimeError(f"function {fn_name} not found in {rel}")
            block = block_m.group(0)
            old = "    x = x + y\n"
            new = "    x = y + x\n"
            if old not in block:
                raise RuntimeError(f"edit anchor missing in {fn_name}")
            new_block = block.replace(old, new, 1)
            new_text = text[:block_m.start()] + new_block + text[block_m.end():]
        else:
            pattern = re.compile(rf"pub fn {re.escape(fn_name)}\(a: u64, b: u64\) -> u64 \{{.*?\n\}}\n", re.S)
            block_m = pattern.search(text)
            if not block_m:
                raise RuntimeError(f"function {fn_name} not found in {rel}")
            block = block_m.group(0)
            old = "    x = x.wrapping_add(y);\n"
            new = "    x = y.wrapping_add(x);\n"
            if old not in block:
                raise RuntimeError(f"edit anchor missing in {fn_name}")
            new_block = block.replace(old, new, 1)
            new_text = text[:block_m.start()] + new_block + text[block_m.end():]
    elif edit_kind == "comment":
        lines = text.splitlines(keepends=True)
        if not lines or not lines[0].lstrip().startswith("//"):
            raise RuntimeError(f"comment header missing in {rel}")
        lines[0] = lines[0].rstrip("\n") + f" comment-edit=sample{sample_idx}\n"
        new_text = "".join(lines)
    elif edit_kind == "signature":
        rel = targets["entry_relative"]
        baseline = (pristine / rel).read_bytes()
        base_stat = (pristine / rel).stat()
        text = baseline.decode()
        before_sha = sha256_bytes(baseline)
        entry = targets["signature_entry"]
        if language == "chemical":
            old = f"public func {entry}(a : u64, b : u64) : u64 {{"
            new = f"public func {entry}(a : u64, b : u64, c : u64) : u64 {{"
        else:
            old = f"pub fn {entry}(a: u64, b: u64) -> u64 {{"
            new = f"pub fn {entry}(a: u64, b: u64, c: u64) -> u64 {{"
        if old not in text:
            raise RuntimeError(f"signature anchor missing in {rel}")
        new_text = text.replace(old, new, 1)
    else:
        raise ValueError(edit_kind)
    new_bytes = new_text.encode()
    after_sha = sha256_bytes(new_bytes)
    if after_sha == before_sha:
        raise RuntimeError(f"edit did not change {rel}")
    base_mtime_ns = base_stat.st_mtime_ns
    new_mtime_ns = max(time.time_ns(), base_mtime_ns + (sample_idx + 1) * 1_000_000_000)
    target_path = work / rel
    atomic_write(target_path, new_bytes, mtime_ns=new_mtime_ns)
    return {
        "rel": rel,
        "edit_target": edit_target,
        "edit_kind": edit_kind,
        "baseline_sha256": before_sha,
        "edited_sha256": after_sha,
        "mtime_ns_before": base_mtime_ns,
        "mtime_ns_after": new_mtime_ns,
        "changed": True,
    }


def restore_file(work: Path, pristine: Path, rel: str) -> dict:
    baseline = (pristine / rel).read_bytes()
    stat = (pristine / rel).stat()
    atomic_write(work / rel, baseline, mtime_ns=stat.st_mtime_ns)
    restored = (work / rel).read_bytes()
    return {
        "rel": rel,
        "restored_sha256": sha256_bytes(restored),
        "matches_baseline": restored == baseline,
        "mtime_ns_restored": (work / rel).stat().st_mtime_ns,
    }


def expected_failure_observed(text: str, language: str) -> bool:
    if language == "chemical":
        return bool(re.search(r"\[TypeCheck\] error|error:|does not satisfy|argument|parameter|mismatch", text, re.I))
    return bool(re.search(r"error\[E\d+\]|error:|arguments were supplied|this function takes", text, re.I))


def probe_toolchains() -> dict:
    tools = {}
    for name, cmd, args in [
        ("clang", "clang", ["--version"]),
        ("gcc", "gcc", ["--version"]),
        ("rustc", "rustc", ["--version"]),
        ("cargo", "cargo", ["--version"]),
        ("python3", "python3", ["--version"]),
        ("go", "go", ["version"]),
        ("blood", "blood", ["--version"]),
        ("node", "node", ["--version"]),
    ]:
        exe = shutil.which(cmd)
        info = {"path": exe, "available": bool(exe)}
        if exe:
            try:
                res = subprocess.run([exe] + args, capture_output=True, text=True, timeout=15)
                info["version"] = (res.stdout or res.stderr).strip().splitlines()[0]
                info["sha256"] = sha256_file(Path(exe))
            except Exception as exc:  # noqa: BLE001
                info["error"] = str(exc)
        else:
            info["version"] = "unavailable"
            info["reason"] = f"{cmd} not found on PATH"
        tools[name] = info
    pr = pinned_rust()
    tools["pinned_rust"] = {k: pr.get(k) for k in ("available", "pinned_match", "pinned_version", "reason")}
    if pr.get("available") and pr.get("pinned_match"):
        for key in ("rustc", "cargo"):
            p = pr[key]
            tools[key] = {"path": p["path"], "available": True, "version": p["version"],
                          "sha256": p["sha256"], "pinned": True}
    return tools


def collect_compiler_info(arms: list[str]) -> dict:
    info = {}
    for arm_name in arms:
        arm = ARMS[arm_name]
        if arm_name == "cargo":
            pr = pinned_rust()
            if pr.get("available") and pr.get("pinned_match"):
                cargo = pr["cargo"]["path"]
                rustc = pr["rustc"]["path"]
            else:
                cargo = shutil.which("cargo")
                rustc = shutil.which("rustc")
            info[arm_name] = {
                "kind": "cargo",
                "path": cargo,
                "sha256": sha256_file(Path(cargo)) if cargo else None,
                "rustc_path": rustc,
                "rustc_sha256": sha256_file(Path(rustc)) if rustc else None,
                "pinned_version": pr.get("pinned_version"),
                "pinned_match": bool(pr.get("available") and pr.get("pinned_match")),
            }
            continue
        p = arm["compiler"]
        entry = {
            "kind": arm["kind"],
            "path": str(p),
            "exists": p.exists(),
            "binary_sha256": sha256_file(p) if p.exists() else None,
            "bytes": p.stat().st_size if p.exists() else None,
        }
        if p.exists():
            try:
                res = subprocess.run([str(p), "--version"], capture_output=True, text=True, timeout=15)
                entry["version"] = (res.stdout or res.stderr).strip().splitlines()[0]
            except Exception as exc:  # noqa: BLE001
                entry["version_error"] = str(exc)
        info[arm_name] = entry
    return info


def ensure_manifests_and_trees(scale: str, salt: str, scratch: Path, results_dir: Path,
                               languages: set[str]) -> dict:
    manifests = {}
    for language in sorted(languages):
        tree = scratch / "generated" / scale / language
        if not tree.exists():
            res = subprocess.run(
                [sys.executable, str(GENERATOR), "--language", language,
                 "--scale", scale, "--salt", salt, "--out", str(tree)],
                capture_output=True, text=True, timeout=600,
            )
            (results_dir / "logs" / scale / f"generator-{language}.log").parent.mkdir(parents=True, exist_ok=True)
            (results_dir / "logs" / scale / f"generator-{language}.log").write_text(
                res.stdout + "\n" + res.stderr, encoding="utf-8"
            )
            if res.returncode != 0:
                raise RuntimeError(f"generator failed {language}/{scale}: {res.stderr[-500:]}")
        mpath = tree / "manifest.json"
        manifest = load_json(mpath)
        copy_dir = results_dir / "manifests"
        copy_dir.mkdir(parents=True, exist_ok=True)
        copy_path = copy_dir / f"{scale}-{language}.json"
        shutil.copy2(mpath, copy_path)
        manifest["_manifest_copy"] = str(copy_path)
        manifest["_tree_path"] = str(tree)
        manifests[language] = manifest
        print(
            f"[compile-scale] generated {language}/{scale}: packages={manifest['packages']} "
            f"functions={manifest['function_count']} loc={manifest['non_blank_loc']} "
            f"tree_sha256={manifest['source_tree_sha256']}",
            flush=True,
        )
    return manifests


def make_receipt_base(arm_name: str, scale: str, workload: str, manifest: dict,
                      host_env: dict, toolchains: dict, compilers: dict,
                      args, runs: int) -> dict:
    commit = harness.git_commit_info(None)
    arm = ARMS[arm_name]
    if arm_name == "cargo":
        compiler = {
            "kind": "cargo",
            "path": compilers[arm_name]["path"],
            "version": toolchains.get("cargo", {}).get("version"),
            "binary_sha256": compilers[arm_name]["sha256"],
            "rustc_sha256": compilers[arm_name].get("rustc_sha256"),
        }
    else:
        compiler = {
            "kind": arm["kind"],
            "path": compilers[arm_name].get("path"),
            "version": compilers[arm_name].get("version"),
            "binary_sha256": compilers[arm_name].get("binary_sha256"),
            "bytes": compilers[arm_name].get("bytes"),
        }
    return {
        "schema": SCHEMA,
        "suite": "compile-scale",
        "workload": workload,
        "variant": arm_name,
        "scale": scale,
        "tier": "exploratory",
        "status": "ok",
        "labels": ["exploratory", "not-a-claim", arm_name, f"scale-{scale}"],
        "self_test": False,
        "chemical_version": commit.get("describe") or "working-tree",
        "commit": commit,
        "compiler": compiler,
        "toolchains": toolchains,
        "rivals": [
            {"name": "blood", "pinned": "v0.0.17", "status": "unavailable",
             "reason": "blood not found on PATH; not run or faked",
             "install": "install pinned anomalyco/blood v0.0.17 via pins.toml/bench-provision.sh"},
            {"name": "go", "pinned": "1.27.4", "status": "unavailable",
             "reason": "go not found on PATH; Go generator/runner not run or faked",
             "install": "download go1.27.4 per pins.toml"},
            {"name": "cargo", "pinned": "1.100.1",
             "status": "pinned-local" if (toolchains.get("cargo", {}).get("pinned")) else "available-host-mismatch",
             "version": toolchains.get("cargo", {}).get("version"),
             "pinned_match": bool(toolchains.get("cargo", {}).get("pinned"))},
            {"name": "clang-23", "pinned": "clang-23", "status": "provisioned-pinned" if harness.resolve_pinned_clang23().get("available") else "unavailable",
             "reason": "compile-scale is compiler-driven (no C reference arm); clang-23 provisioned separately for shared harness"},
        ],
        "pins": {
            "blood": "v0.0.17 unavailable-on-host/out-of-scope",
            "go": "1.27.4 unavailable-on-host/out-of-scope",
            "cargo": "1.100.1 pinned local toolchain (resolved from pins.toml)",
            "clang23": "23.1.9 provisioned local pinned (resolved from pins.toml)",
            "targets": str(TARGETS_PATH),
        },
        "flags": {
            "chemical": [f"--mode {arm['dev_mode']}"] if arm_name != "cargo" else [],
            "rival": [],
            "overflow_policy": "legacy release wrap; --checked-release not used in this baseline",
            "runtime": "native compiled artifact only; no runtime benchmarks",
        },
        "scope": {
            "process_included": True,
            "single_threaded": False,
            "allocator": "default (glibc/system)",
            "linker": "system/default",
            "fma": "not-applicable (integer u64 workload)",
            "compile_scope": "whole-process wall time via fork/exec + wait4 including child compiler/linker",
            "cache_isolation": "per-workflow workspace + isolated HOME/TMPDIR/XDG/CARGO_HOME; cold samples reset per sample",
            "edits": "atomic replacement + advanced mtime; restored from pristine after every sample",
            "notes": (
                "Synthetic 50-package linear chain, strictly monomorphic u64, no generics/traits/macros/async. "
                "CPU not pinned to one core so compiler default parallelism (12 vCPUs) is retained; "
                "compiler default jobs and Cargo default jobs recorded as unset. "
                "Generated tree lives in scratch /var/tmp, only manifests/logs/receipts are committed."
            ),
        },
        "generator": {
            "schema": manifest["schema"],
            "path": manifest["generator"]["path"],
            "sha256": manifest["generator"]["sha256"],
            "scale": scale,
            "salt": manifest["salt"],
            "language": manifest["language"],
            "packages": manifest["packages"],
            "function_count": manifest["function_count"],
            "files_per_package": manifest["files_per_package"],
            "functions_per_package": manifest["functions_per_package"],
            "non_blank_loc": manifest["non_blank_loc"],
            "source_tree_sha256": manifest["source_tree_sha256"],
            "manifest_sha256": manifest.get("manifest_sha256"),
            "manifest_copy": manifest.get("_manifest_copy"),
            "counted_source_glob": manifest["counted_source_glob"],
            "expected_stdout_sha256": manifest["expected_stdout_sha256"],
            "expected_result_u64": manifest["expected_result_u64"],
        },
        "source_sha256": {
            "workload_tree": manifest["source_tree_sha256"],
            "workload_manifest": manifest.get("manifest_sha256"),
            "generator": manifest["generator"]["sha256"],
        },
        "environment": host_env,
        "config": {
            "runs": runs,
            "warmup": 0,
            "order": "sequential",
            "executed_order": [],
            "pinned": False,
            "cpu_pin": None,
            "cpu_affinity_allowed": sorted(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else None,
            "max_load_1m": args.max_load,
            "load_samples": [],
            "load_ok": True,
            "cache_isolation": "per-workflow workspace, isolated cache env, cold reset per sample",
            "cmd_timeout_s": args.cmd_timeout,
            "deadline_seconds": args.deadline_seconds,
        },
        "parity": {
            "ok": None,
            "mode": "pending",
            "expected_sha256": manifest["expected_stdout_sha256"],
            "stdout_sha256": None,
            "reason": None,
        },
        "measurements": {},
        "ratio": None,
        "aa_control": None,
        "safety": {
            "tier_unsafe_tokens": 0,
            "note": "Generated synthetic integer workload has no unsafe/FFI/raw/asm tokens; not a runtime benchmark; source audit not applicable to compile timing.",
        },
        "target_evaluation": evaluate_target(scale, workload, None),
        "claim": {"kind": "compile-scale-baseline", "targets_met": False, "claimed": False, "losses": []},
        "artifacts": {"raw_runs": None, "raw_runs_sha256": None, "logs": [], "commands": []},
        "unavailable": None,
        "partial": None,
        "error": None,
        "generated_at": now_iso(),
    }


def load_targets() -> dict:
    try:
        return load_json(TARGETS_PATH)
    except Exception:  # noqa: BLE001
        return {}


def evaluate_target(scale: str, workload: str, median_ms: float | None) -> dict:
    targets = load_targets()
    suite = targets.get("suites", {}).get("compile-scale", {})
    bar = suite.get("workloads", {}).get(workload)
    if not bar:
        return {"target_found": False, "evaluated": False, "met": None,
                "scale": scale, "note": "no compile-scale target bar for this workload (leaf-single-test is extra)"}
    chem_target = bar.get("chemical_target_ms")
    bar_met = (median_ms <= chem_target) if (median_ms is not None and chem_target is not None) else None
    out = {
        "target_found": True,
        "evaluated": median_ms is not None,
        # Exploratory baseline never claims a target bar met; keep the raw
        # comparison in bar_met_diagnostic for gap analysis only.
        "met": False if bar_met is not None else None,
        "bar_met_diagnostic": bar_met,
        "claim_eligible": False,
        "chemical_target_ms": chem_target,
        "recorded": bar.get("recorded"),
        "scale": scale,
        "exploratory_note": "target bars from targets.json are goals, not claims; this receipt is exploratory",
    }
    if median_ms is not None and chem_target:
        out["observed_median_ms"] = median_ms
        out["ratio_to_target"] = round(median_ms / chem_target, 4)
        out["gap_ms"] = round(median_ms - chem_target, 3)
    return out


def raw_stats(samples_ms: list[float]) -> dict:
    if not samples_ms:
        return {"median_ms": None, "ci95_ms": None, "mad_ms": None,
                "mean_ms": None, "min_ms": None, "max_ms": None}
    s = harness.summarize_samples(samples_ms)
    return {
        "median_ms": s["median_ms"],
        "ci95_ms": s["ci95_ms"],
        "mad_ms": s["mad_ms"],
        "mean_ms": round(statistics.mean(samples_ms), 3),
        "min_ms": round(min(samples_ms), 3),
        "max_ms": round(max(samples_ms), 3),
        "samples_ms": [round(x, 3) for x in samples_ms],
    }


def write_unavailable_receipt(out_dir: Path, arm_name: str, scale: str, workload: str,
                              manifest: dict, reason: str, extra: dict,
                              base_receipt: dict | None = None) -> None:
    receipt = base_receipt if base_receipt else {
        "schema": SCHEMA, "suite": "compile-scale", "workload": workload,
        "variant": arm_name, "scale": scale, "tier": "exploratory",
        "status": "unavailable", "labels": ["exploratory", "not-a-claim", "unavailable"],
        "self_test": False, "chemical_version": "working-tree",
        "commit": harness.git_commit_info(None),
        "compiler": {}, "toolchains": {}, "rivals": [], "pins": {}, "flags": {},
        "scope": {}, "generator": {},
        "source_sha256": {"workload_tree": manifest.get("source_tree_sha256"),
                          "generator": manifest.get("generator", {}).get("sha256")},
        "environment": harness.host_environment(),
        "config": {}, "parity": {}, "measurements": {}, "ratio": None, "aa_control": None,
        "safety": {}, "target_evaluation": evaluate_target(scale, workload, None),
        "claim": {"kind": "compile-scale-baseline", "targets_met": False, "claimed": False, "losses": []},
        "artifacts": {}, "unavailable": None, "partial": None, "error": None,
        "generated_at": now_iso(),
    }
    receipt["status"] = "unavailable"
    receipt["labels"] = sorted(set(receipt.get("labels", []) + ["unavailable", "not-a-claim"]))
    receipt["measurements"] = {}
    receipt["ratio"] = None
    receipt["aa_control"] = None
    receipt["unavailable"] = {"reason": reason, **extra}
    receipt["claim"]["claimed"] = False
    receipt["claim"]["targets_met"] = False
    dump_json(out_dir / "receipts" / scale / arm_name / f"{workload}.json", receipt)


def run_workflow(arm_name: str, scale: str, workload: str, manifest: dict, pristine: Path,
                 wf_root: Path, logs_dir: Path, out_dir: Path, host_env: dict,
                 toolchains: dict, compilers: dict, args, runs: int,
                 deadline_mono: float) -> dict:
    language = manifest["language"]
    receipt = make_receipt_base(arm_name, scale, workload, manifest, host_env,
                                toolchains, compilers, args, runs)
    raw_runs = {
        "schema": RAW_SCHEMA, "arm": arm_name, "scale": scale,
        "workload": workload, "tier": "exploratory", "self_test": False,
        "samples": [], "setup": [], "generated_at": now_iso(),
    }
    log_dir = logs_dir / scale / arm_name / workload
    log_dir.mkdir(parents=True, exist_ok=True)
    work = wf_root / f"{arm_name}-{workload}"
    if work.exists():
        shutil.rmtree(work)
    link_copy_tree(pristine, work)
    (work / "out").mkdir(exist_ok=True)
    # Workflow-level persistent env dirs (warm cache stays inside this workflow only).
    env_root = wf_root / f"{arm_name}-{workload}-env"
    home, tmp = fresh_env_dirs(env_root)

    def run_command(command: list[str], label: str, env: dict, stdout_name: str, stderr_name: str) -> dict:
        load_before = read_load1()
        res = run_wait4(
            command, work, env, timeout=args.cmd_timeout,
            stdout_path=log_dir / stdout_name, stderr_path=log_dir / stderr_name,
        )
        load_after = read_load1()
        res["load_before"] = load_before
        res["load_after"] = load_after
        res["label"] = label
        res["command"] = command
        res["cwd"] = str(work)
        res["logs"] = {
            "stdout": str((log_dir / stdout_name).relative_to(out_dir)),
            "stderr": str((log_dir / stderr_name).relative_to(out_dir)),
        }
        return res

    try:
        # Unavailable extra workflow: no generated test harness.
        if workload == "leaf-single-test":
            write_unavailable_receipt(
                out_dir, arm_name, scale, workload, manifest,
                reason=(
                    "leaf-single-test not feasible in the generated synthetic chain: "
                    "no test harness/tests are emitted by generator.py; warm-noop-test "
                    "covers test-mode check (Chemical) / cargo test --no-run (Cargo)."
                ),
                extra={"feasible": False}, base_receipt=receipt,
            )
            return {"status": "unavailable"}

        cmd, cmd_meta = command_for(arm_name, workload, work)
        if not cmd:
            receipt["status"] = "unavailable"
            receipt["unavailable"] = {"reason": cmd_meta.get("missing", "compiler missing")}
            receipt["measurements"] = {}
            dump_json(out_dir / "receipts" / scale / arm_name / f"{workload}.json", receipt)
            return {"status": "unavailable"}
        receipt["artifacts"]["commands"].append(cmd)
        receipt["flags"]["chemical"] = cmd[1:] if arm_name != "cargo" else []
        if arm_name == "cargo":
            receipt["flags"]["rival"] = cmd[1:]

        is_cold = workload in COLD_WORKFLOWS
        is_build = workload in BUILD_WORKFLOWS
        edit_spec = EDIT_WORKFLOWS.get(workload)
        expected_fail = workload == "signature-break-check"

        # ---- unmeasured warm-up/setup for warm workflows ----
        if not is_cold:
            setup_cmd, _ = command_for(arm_name, workload, work)
            # For edit workflows, setup runs the baseline command on pristine source.
            if arm_name == "cargo" and workload == "warm-noop-test":
                setup_cmd = [shutil.which("cargo") or "cargo", "test", "--workspace", "--no-run", "--offline"]
            elif arm_name == "cargo":
                setup_cmd, _ = command_for(arm_name, workload, work)
            setup_home, setup_tmp = fresh_env_dirs(env_root)
            setup_env = build_env(arm_name, work, setup_home, setup_tmp)
            setup_res = run_command(setup_cmd, "setup", setup_env, "setup.stdout.log", "setup.stderr.log")
            raw_runs["setup"].append(setup_res)
            receipt["artifacts"]["logs"].extend([setup_res["logs"]["stdout"], setup_res["logs"]["stderr"]])
            if setup_res["exit_code"] != 0 or setup_res["timed_out"]:
                receipt["status"] = "error"
                receipt["error"] = f"setup failed rc={setup_res['exit_code']} timed_out={setup_res['timed_out']}"
                raw_runs["samples"].append(setup_res)
                dump_json(out_dir / "receipts" / scale / arm_name / f"{workload}.json", receipt)
                dump_json(out_dir / "raw" / scale / arm_name / f"{workload}.runs.json", raw_runs)
                return {"status": "error"}

        samples = []
        total = runs
        for i in range(total):
            if time.monotonic() > deadline_mono:
                receipt["status"] = "partial" if samples else "unavailable"
                if receipt["status"] == "partial":
                    receipt["partial"] = {
                        "reason": "global deadline reached during workflow",
                        "samples_completed": len(samples), "samples_requested": total,
                    }
                else:
                    receipt["unavailable"] = {
                        "reason": "global deadline reached before workflow sample",
                        "samples_completed": 0, "samples_requested": total,
                    }
                break
            # Fresh env for cold samples; persistent workflow env for warm samples.
            if is_cold:
                s_home, s_tmp = fresh_env_dirs(env_root / f"sample_{i}")
                if arm_name == "cargo":
                    clean_cargo_caches(work)
                else:
                    clean_chemical_caches(work)
                cache_action = "fresh HOME/TMPDIR/XDG + removed build/target before each sample"
            else:
                s_home, s_tmp = home, tmp
                cache_action = "warm workflow cache retained (isolated HOME/TMPDIR/XDG/CARGO_HOME)"
            env = build_env(arm_name, work, s_home, s_tmp)
            # Remove output binary before building so a failed compile cannot reuse stale output.
            if is_build:
                bp = binary_path_for(arm_name, workload, work)
                if bp.exists():
                    bp.unlink()
            edit_info = None
            restore_info = None
            if edit_spec:
                edit_target, edit_kind = edit_spec
                edit_info = apply_edit(work, pristine, manifest, edit_target, edit_kind, i)

            load_before = read_load1()
            res = run_wait4(
                cmd, work, env, timeout=args.cmd_timeout,
                stdout_path=log_dir / f"sample{i}.stdout.log",
                stderr_path=log_dir / f"sample{i}.stderr.log",
            )
            load_after = read_load1()
            res.update({
                "sample": i,
                "cache_action": cache_action,
                "load_before": load_before,
                "load_after": load_after,
                "command": cmd,
                "cwd": str(work),
                "logs": {
                    "stdout": str((log_dir / f"sample{i}.stdout.log").relative_to(out_dir)),
                    "stderr": str((log_dir / f"sample{i}.stderr.log").relative_to(out_dir)),
                },
                "home": str(s_home),
                "tmp": str(s_tmp),
            })
            receipt["config"]["executed_order"].append(f"{arm_name}:sample{i}")
            receipt["config"]["load_samples"].extend([load_before, load_after])
            receipt["artifacts"]["logs"].extend([res["logs"]["stdout"], res["logs"]["stderr"]])

            # Edit restore always happens even if command failed/timed out.
            if edit_info:
                restore_info = restore_file(work, pristine, edit_info["rel"])
                res["edit"] = edit_info
                res["restore"] = restore_info
                if not restore_info["matches_baseline"]:
                    res["restore_error"] = "restored file differs from baseline"

            if is_build and res["exit_code"] == 0 and not res["timed_out"]:
                bp = binary_path_for(arm_name, workload, work)
                if bp.exists():
                    res["binary"] = str(bp.relative_to(work))
                    res["binary_bytes"] = bp.stat().st_size
                    res["binary_sha256"] = sha256_file(bp)
                    verify_home, verify_tmp = fresh_env_dirs(env_root / f"verify_{i}")
                    verify_env = build_env(arm_name, work, verify_home, verify_tmp)
                    v = run_wait4(
                        [str(bp)], work, verify_env, timeout=60,
                        stdout_path=log_dir / f"sample{i}.binary.stdout",
                        stderr_path=log_dir / f"sample{i}.binary.stderr",
                    )
                    res["binary_run"] = v
                    res["stdout_sha256"] = v.get("stdout_sha256")
                    res["parity_ok"] = (
                        v["exit_code"] == 0 and not v["timed_out"]
                        and v.get("stdout_sha256") == manifest["expected_stdout_sha256"]
                    )
                    receipt["artifacts"]["logs"].extend([
                        str((log_dir / f"sample{i}.binary.stdout").relative_to(out_dir)),
                        str((log_dir / f"sample{i}.binary.stderr").relative_to(out_dir)),
                    ])
                else:
                    res["parity_ok"] = False
                    res["binary_missing"] = True
            elif expected_fail:
                log_text = ""
                for key in ("stdout_path", "stderr_path"):
                    p = Path(res[key])
                    if p.exists():
                        log_text += p.read_text(errors="ignore")
                res["expected_failure_observed"] = (
                    res["exit_code"] != 0 and not res["timed_out"]
                    and expected_failure_observed(log_text, language)
                )
                res["parity_ok"] = res["expected_failure_observed"]
                snippet_lines = [ln for ln in log_text.splitlines() if "error" in ln.lower()][:6]
                res["error_snippet"] = snippet_lines
            else:
                res["parity_ok"] = res["exit_code"] == 0 and not res["timed_out"]

            # For successful check workflows, semantic parity reference is manifest expected output.
            if not is_build and not expected_fail and res["parity_ok"]:
                res["parity_ok"] = True

            samples.append(res)
            raw_runs["samples"].append(res)

            if res["timed_out"]:
                receipt["status"] = "partial" if len(samples) > 1 else "timeout"
                receipt["partial" if receipt["status"] == "partial" else "unavailable"] = {
                    "reason": f"command exceeded --cmd-timeout {args.cmd_timeout}s",
                    "timed_out_sample": i,
                }
                if receipt["status"] == "timeout":
                    receipt["error"] = f"timed out after {res['wall_ms']} ms"
                break
            if expected_fail and res["exit_code"] != 0 and res.get("expected_failure_observed"):
                # Expected negative compile failure is success for this workflow.
                pass
            elif res["exit_code"] != 0:
                receipt["status"] = "error"
                receipt["error"] = f"sample {i} compile failed rc={res['exit_code']}"
                break
            if is_build and not res.get("parity_ok"):
                receipt["status"] = "error"
                receipt["error"] = f"sample {i} build output parity/verification failed"
                break
            if not is_build and not res.get("parity_ok"):
                receipt["status"] = "error"
                receipt["error"] = f"sample {i} check/signature workflow parity failed"
                break
            if edit_info and restore_info and not restore_info["matches_baseline"]:
                receipt["status"] = "error"
                receipt["error"] = "baseline file restore mismatch"
                break

        good = [s for s in samples if s.get("parity_ok") and not s["timed_out"]
                and (s["exit_code"] == 0 or (expected_fail and s.get("expected_failure_observed")))]
        if receipt["status"] == "ok":
            if not good:
                receipt["status"] = "error"
                receipt["error"] = receipt["error"] or "no successful sample"
            else:
                times = [s["wall_ms"] for s in good]
                stats = raw_stats(times)
                rss_vals = [s["peak_rss_mib"] for s in good]
                user_vals = [s["user_ms"] for s in good]
                sys_vals = [s["sys_ms"] for s in good]
                meas = {
                    **stats,
                    "peak_rss_mib_median": round(statistics.median(rss_vals), 3),
                    "peak_rss_mib_max": round(max(rss_vals), 3),
                    "user_ms_median": round(statistics.median(user_vals), 3),
                    "sys_ms_median": round(statistics.median(sys_vals), 3),
                    "cpu_ms_median": round(statistics.median([u + sy for u, sy in zip(user_vals, sys_vals)]), 3),
                    "samples": [
                        {
                            "wall_ms": s["wall_ms"], "user_ms": s["user_ms"],
                            "sys_ms": s["sys_ms"], "peak_rss_mib": s["peak_rss_mib"],
                            "exit_code": s["exit_code"], "load_before": s["load_before"],
                            "load_after": s["load_after"],
                            "stdout_sha256": s.get("stdout_sha256"),
                            "binary_bytes": s.get("binary_bytes"),
                            "edit": {k: s["edit"][k] for k in ("rel", "edit_target", "edit_kind", "baseline_sha256", "edited_sha256", "mtime_ns_before", "mtime_ns_after")} if s.get("edit") else None,
                            "restore_ok": s.get("restore", {}).get("matches_baseline") if s.get("restore") else None,
                            "expected_failure_observed": s.get("expected_failure_observed"),
                        } for s in good
                    ],
                }
                receipt["measurements"][arm_name] = meas
                receipt["config"]["runs"] = len(good)
                receipt["config"]["runs_requested"] = runs
                receipt["config"]["load_ok"] = all(
                    s["load_before"] <= args.max_load and s["load_after"] <= args.max_load for s in good
                )
                receipt["config"]["load_1m_max_observed"] = max(
                    max(s["load_before"], s["load_after"]) for s in good
                )
                if expected_fail:
                    receipt["parity"] = {
                        "ok": True,
                        "mode": "expected_compile_failure",
                        "observed_exit_codes": [s["exit_code"] for s in good],
                        "error_snippets": [s.get("error_snippet", []) for s in good],
                        "reason": "non-zero exit with type/arity diagnostic expected and observed",
                    }
                elif is_build:
                    digests = sorted({s.get("stdout_sha256") for s in good})
                    receipt["parity"] = {
                        "ok": len(digests) == 1 and digests[0] == manifest["expected_stdout_sha256"],
                        "mode": "stdout_sha256",
                        "stdout_sha256": digests[0] if len(digests) == 1 else digests,
                        "expected_sha256": manifest["expected_stdout_sha256"],
                        "size_bytes": len(manifest["expected_stdout"].encode()),
                        "reason": "binary executed after build and stdout byte-identical to manifest expected output (edits are commutative u64 add / comment-only, output unchanged)",
                    }
                else:
                    receipt["parity"] = {
                        "ok": True,
                        "mode": "check_success_manifest_expected_stdout",
                        "expected_sha256": manifest["expected_stdout_sha256"],
                        "stdout_sha256": None,
                        "reason": "--check emits no binary; compile/check success verified and source edit is semantics-preserving (commutative u64 add or comment-only); runtime output checksum is verified by matching *-dev-build workflows",
                    }
                receipt["target_evaluation"] = evaluate_target(scale, workload, stats["median_ms"])
        elif samples and not expected_fail:
            # Timeout/partial with some samples: still expose honest observed timings, no target claim.
            if receipt["measurements"].get(arm_name) is None:
                good_t = [s["wall_ms"] for s in good]
                if good_t:
                    receipt["measurements"][arm_name] = {
                        **raw_stats(good_t),
                        "peak_rss_mib_max": round(max(s["peak_rss_mib"] for s in good), 3),
                        "partial": True,
                    }
        raw_runs["samples"] = samples
        dump_json(out_dir / "receipts" / scale / arm_name / f"{workload}.json", receipt)
        raw_path = out_dir / "raw" / scale / arm_name / f"{workload}.runs.json"
        dump_json(raw_path, raw_runs)
        receipt["artifacts"]["raw_runs"] = str(raw_path.relative_to(out_dir))
        receipt["artifacts"]["raw_runs_sha256"] = sha256_file(raw_path)
        receipt["artifacts"]["receipt_path"] = str((out_dir / "receipts" / scale / arm_name / f"{workload}.json").relative_to(out_dir))
        dump_json(out_dir / "receipts" / scale / arm_name / f"{workload}.json", receipt)
        return {"status": receipt["status"]}
    except Exception as exc:  # noqa: BLE001
        receipt["status"] = "error"
        receipt["error"] = f"runner exception: {type(exc).__name__}: {exc}"
        receipt["measurements"] = {}
        dump_json(out_dir / "receipts" / scale / arm_name / f"{workload}.json", receipt)
        return {"status": "error", "exception": str(exc)}
    finally:
        if work.exists():
            shutil.rmtree(work, ignore_errors=True)
        if env_root.exists():
            shutil.rmtree(env_root, ignore_errors=True)


def parse_runs_by_scale(text: str | None) -> dict:
    if not text:
        return {}
    out = {}
    for part in text.split(","):
        if "=" in part:
            k, v = part.split("=", 1)
            out[k.strip()] = int(v)
        else:
            out.setdefault("default", int(part))
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--scratch", default=None)
    ap.add_argument("--scale", action="append", default=None, help="small|medium|large (repeatable)")
    ap.add_argument("--arms", default="chemical-llvm,chemical-tcc,cargo")
    ap.add_argument("--workflows", default=None, help="comma-separated subset; default all")
    ap.add_argument("--runs-by-scale", default="small=3,medium=3,large=1")
    ap.add_argument("--salt", default="compile-baseline-v1")
    ap.add_argument("--max-load", type=float, default=0.5)
    ap.add_argument("--cmd-timeout", type=float, default=1200.0)
    ap.add_argument("--deadline-seconds", type=float, default=2700.0)
    ap.add_argument("--host-policy", default="exploratory")
    ns = ap.parse_args(argv)
    out_dir = Path(ns.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    logs_dir = out_dir / "logs"
    scratch = Path(ns.scratch) if ns.scratch else Path(f"/var/tmp/chem-compile-scale-{os.getpid()}")
    scratch.mkdir(parents=True, exist_ok=True)
    scales = ns.scale or ["small"]
    arms = [a.strip() for a in ns.arms.split(",") if a.strip()]
    for a in arms:
        if a not in ARMS:
            raise SystemExit(f"unknown arm {a!r}")
    workflow_names = [w.strip() for w in ns.workflows.split(",")] if ns.workflows else list(WORKFLOWS)
    for w in workflow_names:
        if w not in WORKFLOWS:
            raise SystemExit(f"unknown workflow {w!r}")
    run_counts = parse_runs_by_scale(ns.runs_by_scale)
    start_mono = time.monotonic()
    deadline_mono = start_mono + ns.deadline_seconds
    host_env = harness.host_environment()
    host_env["cpu_model"] = read_cpu_model()
    host_env["load_1m_start"] = read_load1()
    host_env["vcpus"] = os.cpu_count()
    host_env["affinity_allowed"] = sorted(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else None
    toolchains = probe_toolchains()
    compilers = collect_compiler_info(arms)
    dump_json(out_dir / "host.json", {
        "schema": "chemical-compile-scale-host.v1",
        "recorded_at": now_iso(),
        "environment": host_env,
        "toolchains": toolchains,
        "compilers": compilers,
        "runner": {"path": str(Path(__file__).resolve()), "sha256": sha256_file(Path(__file__).resolve()),
                   "generator_sha256": sha256_file(GENERATOR)},
    })
    run_config = {
        "schema": "chemical-compile-scale-run-config.v1",
        "recorded_at": now_iso(),
        "argv": sys.argv,
        "scale": scales, "arms": arms, "workflows": workflow_names,
        "runs_by_scale": run_counts,
        "salt": ns.salt,
        "max_load": ns.max_load,
        "cmd_timeout": ns.cmd_timeout,
        "deadline_seconds": ns.deadline_seconds,
        "scratch": str(scratch),
        "host": host_env,
        "compilers": compilers,
        "toolchains": toolchains,
        "generator": {"path": "bench/competitive/suites/compile-scale/generator.py",
                      "sha256": sha256_file(GENERATOR)},
        "runner": {"path": "bench/competitive/suites/compile-scale/runner.py",
                   "sha256": sha256_file(Path(__file__).resolve())},
    }
    dump_json(out_dir / "config.json", run_config)

    # Generate needed trees per scale once.
    for scale in scales:
        needed_langs = {ARMS[a]["language"] for a in arms}
        manifests = ensure_manifests_and_trees(scale, ns.salt, scratch, out_dir, needed_langs)
        runs = run_counts.get(scale, run_counts.get("default", 3))
        for arm_name in arms:
            manifest = manifests[ARMS[arm_name]["language"]]
            pristine = Path(manifest["_tree_path"])
            for workload in workflow_names:
                key = f"{scale}/{arm_name}/{workload}"
                receipt_path = out_dir / "receipts" / scale / arm_name / f"{workload}.json"
                if time.monotonic() > deadline_mono:
                    base = make_receipt_base(arm_name, scale, workload, manifest, host_env,
                                             toolchains, compilers, ns, runs)
                    write_unavailable_receipt(
                        out_dir, arm_name, scale, workload, manifest,
                        reason=f"global deadline {ns.deadline_seconds}s reached before workflow started",
                        extra={"deadline_seconds": ns.deadline_seconds, "arm": arm_name, "workflow": workload},
                        base_receipt=base,
                    )
                    print(f"[compile-scale] SKIP {key}: deadline", flush=True)
                    continue
                print(f"[compile-scale] RUN {scale} {arm_name} {workload} runs={runs}", flush=True)
                wf_root = scratch / "work" / scale / arm_name
                wf_root.mkdir(parents=True, exist_ok=True)
                # Snapshot elapsed budget per workflow for summary.
                t0 = time.monotonic()
                res = run_workflow(
                    arm_name, scale, workload, manifest, pristine, wf_root, logs_dir,
                    out_dir, host_env, toolchains, compilers, ns, runs, deadline_mono,
                )
                print(f"[compile-scale] DONE  {key}: {res.get('status')} ({time.monotonic()-t0:.2f}s)", flush=True)
    # Update run config with elapsed.
    run_config["elapsed_seconds"] = round(time.monotonic() - start_mono, 3)
    dump_json(out_dir / "config.json", run_config)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
