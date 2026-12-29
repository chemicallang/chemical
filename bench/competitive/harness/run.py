#!/usr/bin/env python3
"""Chemical competitive benchmark-proof harness (P0.3/P0.4).

Python 3 stdlib only (>=3.11 for tomllib). Subcommands:

    run.py doctor         probe host/tools/pins, deterministic fingerprint
    run.py run            compile + parity + ABBA/random timing + A/A + audits
    run.py validate       schema + semantic + host + target/claim validation
    run.py report         render markdown from validated receipts (--check)
    run.py audit-runtime  zero-runtime symbol/library audit of a binary
    run.py self-test      positive smoke + negative validator/runtime tests

There are thin wrapper scripts validate.py/gen_report.py/audit_runtime.py/
probe_env.py in this directory for the planned CI layout. `scripts/bench-prove.sh`
is the agent-facing entry point.

No receipt is a market claim unless tier != exploratory, status == ok,
claim-grade gates pass, targets are met, and validation succeeds. Unavailable
rivals are recorded as unavailable, never as zero.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import math
import os
import platform
import random
import re
import shlex
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

try:
    import tomllib  # Python 3.11+
except ModuleNotFoundError as _exc:  # pragma: no cover - environment check
    tomllib = None
    _TOMLLIB_ERROR = _exc
else:
    _TOMLLIB_ERROR = None

HARNESS_DIR = Path(__file__).resolve().parent
BENCH_DIR = HARNESS_DIR.parent
REPO_ROOT = BENCH_DIR.parents[1]
SCHEMA_PATH = BENCH_DIR / "receipt.schema.json"
TARGETS_PATH = BENCH_DIR / "targets.json"
PINS_PATH = BENCH_DIR / "pins.toml"
SUITES_DIR = BENCH_DIR / "suites"

SCHEMA_ID = "chemical-bench.v1"
RAW_SCHEMA_ID = "chemical-bench.raw-runs.v1"
DEFAULT_TARGETS = TARGETS_PATH

# Audited zero-runtime forbidden token classes. Allowed: libc/libm and
# (only with explicit --allow-pthread / bench explicit_threads=true) pthread;
# compiler-emitted trap stubs matching __chc_* are allowed.
FORBIDDEN_RUNTIME_PATTERNS = [
    ("gc", r"(^|[^A-Za-z0-9_])(gc|GC)(_|$)|Boehm|GC_malloc|GC_init|garbage_collect"),
    ("scheduler", r"(?i)(scheduler|work_steal|worksteal|task_queue|event_loop|thread_pool)"),
    ("bendrt", r"(?i)bendrt|bend_runtime|bend-rt"),
    ("refcount", r"(?i)(refcount|rc_alloc|rc_retain|rc_release|rc_drop|objc_retain|swift_retain)"),
    ("unwind", r"(^|_)(__cxa_throw|_Unwind_|__gxx_personality|personality)"),
    ("runtime_vm", r"(?i)(Py_Initialize|JNI_CreateJavaVM|wasm_runtime|m3_NewRuntime|go\.runtime|runtime\.gc|runtime\.schedule|bytecode_vm)"),
]
FORBIDDEN_RUNTIME_STRING_MARKERS = [
    "BendRT", "bendrt", "GC_malloc", "libgc.so", "work_stealing_scheduler",
    "garbage collector", "refcount_runtime", "__gxx_personality_v0",
]
ALLOWED_DEFAULT_LIBS = [
    r"^libc\.so(\.[0-9]+)*$",
    r"^libm\.so(\.[0-9]+)*$",
    r"^ld-linux.*\.so(\.[0-9]+)*$",
    r"^linux-vdso\.so(\.[0-9]+)*$",
]
ALLOWED_PTHREAD_LIBS = [r"^libpthread\.so(\.[0-9]+)*$"]
UNSAFE_TOKEN_RE = re.compile(r"\bunsafe\b")
FFI_TOKEN_RE = re.compile(r"@extern\b|\bextern\s+(?:func|var)\b")
RAW_TOKEN_RE = re.compile(r"&\s*raw\b|\*\s*mut\b|\*\s*const\b")
ASM_TOKEN_RE = re.compile(r"\basm\s*\(")
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


# ---------------------------------------------------------------------------
# Small utilities
# ---------------------------------------------------------------------------
def now_iso() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def canonical_json(obj: Any) -> str:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str | None:
    try:
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        return h.hexdigest()
    except OSError:
        return None


def sha256_tree(root: Path, ignore_names: set[str] | None = None) -> str:
    """Deterministic content hash of a directory tree (relative paths + bytes)."""
    root = Path(root)
    ignore_names = ignore_names or {"build", "cmake-build-debug", "cmake-build-release", "__pycache__"}
    if not root.exists():
        return sha256_text("missing:" + str(root))
    entries = []
    files = [root] if root.is_file() else sorted(p for p in root.rglob("*") if p.is_file())
    for p in files:
        rel = p.name if root.is_file() else p.relative_to(root).as_posix()
        if any(part in ignore_names for part in Path(rel).parts):
            continue
        entries.append([rel, sha256_file(p)])
    return sha256_text(canonical_json(entries))


def load_json(path: Path | str) -> Any:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def dump_json(path: Path | str, obj: Any) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, sort_keys=True)
        f.write("\n")


def load_toml(path: Path | str) -> dict:
    if tomllib is None:
        raise RuntimeError(f"Python 3.11+ tomllib required for TOML files: {_TOMLLIB_ERROR}")
    with open(path, "rb") as f:
        return tomllib.load(f)


def run_cmd(cmd: list[str], timeout: float = 30.0, env: dict | None = None,
            cwd: str | Path | None = None) -> dict:
    merged = dict(os.environ)
    if env:
        merged.update({str(k): str(v) for k, v in env.items()})
    try:
        proc = subprocess.run(
            [str(c) for c in cmd], cwd=str(cwd) if cwd else None, env=merged,
            capture_output=True, text=True, timeout=timeout,
        )
        return {
            "cmd": [str(c) for c in cmd], "returncode": proc.returncode,
            "stdout": proc.stdout, "stderr": proc.stderr, "timeout": False,
        }
    except subprocess.TimeoutExpired as exc:
        return {
            "cmd": [str(c) for c in cmd], "returncode": -9,
            "stdout": exc.stdout or "", "stderr": exc.stderr or "", "timeout": True,
        }
    except (OSError, ValueError) as exc:
        return {
            "cmd": [str(c) for c in cmd], "returncode": 127,
            "stdout": "", "stderr": str(exc), "timeout": False,
        }


def read_text(path: Path | str, default: str = "") -> str:
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return default


# ---------------------------------------------------------------------------
# Host / environment probing
# ---------------------------------------------------------------------------
def _first_line(text: str) -> str:
    for line in text.splitlines():
        line = line.strip()
        if line:
            return line
    return ""


def _cpu_model() -> str:
    text = read_text("/proc/cpuinfo")
    for line in text.splitlines():
        if line.lower().startswith("model name"):
            parts = line.split(":", 1)
            if len(parts) == 2:
                return parts[1].strip()
    return platform.processor() or "unknown"


def _os_name() -> str:
    for line in read_text("/etc/os-release").splitlines():
        if line.startswith("PRETTY_NAME="):
            return line.split("=", 1)[1].strip().strip('"')
    return f"{platform.system()} {platform.release()}"


def _cpu_governor() -> str:
    for p in ("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor",
              "/sys/devices/system/cpu/cpufreq/policy0/scaling_governor"):
        val = read_text(p).strip()
        if val:
            return val
    return "unknown"


def _smt_state() -> str:
    val = read_text("/sys/devices/system/cpu/smt/active").strip()
    if val == "1":
        return "on"
    if val == "0":
        return "off"
    for line in read_text("/proc/cpuinfo").splitlines():
        if line.startswith("siblings"):
            break
    return "unknown"


def read_load1() -> float:
    try:
        return float(os.getloadavg()[0])
    except (OSError, AttributeError):
        return 0.0


def read_steal_jiffies() -> int:
    for line in read_text("/proc/stat").splitlines():
        if line.startswith("cpu "):
            parts = line.split()
            try:
                return int(parts[8])
            except (IndexError, ValueError):
                return 0
    return 0


def host_fields() -> dict:
    return {
        "cpu": _cpu_model(),
        "vcpus": os.cpu_count() or 1,
        "os": _os_name(),
        "kernel": platform.release(),
        "arch": platform.machine(),
        "cpu_governor": _cpu_governor(),
        "smt": _smt_state(),
    }


def compute_host_fingerprint(fields: dict) -> str:
    payload = {
        "arch": fields.get("arch", ""),
        "cpu": fields.get("cpu", ""),
        "kernel": fields.get("kernel", ""),
        "os": fields.get("os", ""),
        "vcpus": fields.get("vcpus", 0),
    }
    return sha256_text(canonical_json(payload))


def host_environment() -> dict:
    fields = host_fields()
    env = dict(fields)
    env["host_fingerprint_sha256"] = compute_host_fingerprint(fields)
    env["load_1m_start"] = round(read_load1(), 4)
    env["load_1m_max"] = env["load_1m_start"]
    env["steal_jiffies"] = read_steal_jiffies()
    return env


def tool_version(cmd_path: str, version_args: list[str]) -> str:
    name = Path(cmd_path).name.lower()
    if name.startswith("python"):
        return platform.python_version()
    res = run_cmd([cmd_path] + version_args, timeout=10)
    text = (res["stdout"] or res["stderr"] or "").strip()
    if name.startswith("node"):
        m = re.search(r"v?(\d+\.\d+\.\d+)", text)
        return m.group(1) if m else _first_line(text)
    if name in ("rustc", "cargo"):
        m = re.search(r"(\d+\.\d+\.\d+)", text)
        return m.group(1) if m else _first_line(text)
    if "clang" in name:
        m = re.search(r"(\d+\.\d+\.\d+)", text)
        return m.group(1) if m else _first_line(text)
    if name in ("gcc", "g++") or "gcc" in name:
        m = re.search(r"(\d+\.\d+\.\d+)", text)
        return m.group(1) if m else _first_line(text)
    m = re.search(r"(\d+\.\d+(?:\.\d+)?)", text)
    return m.group(1) if m else _first_line(text)


def probe_tool(name: str, version_args: list[str], binary: str | None = None) -> dict:
    path = binary or shutil.which(name)
    if path and not Path(path).exists():
        path = shutil.which(path) or None
    if not path or not Path(path).exists():
        reason = (f"pinned binary for `{name}` not found: {binary}" if binary
                  else f"`{name}` not found on PATH")
        return {"name": name, "available": False, "path": None, "version": None, "sha256": None,
                "reason": reason}
    version = tool_version(path, version_args)
    return {"name": name, "available": True, "path": path, "version": version,
            "sha256": sha256_file(Path(path)), "reason": None}


def probe_perf() -> dict:
    perf = shutil.which("perf")
    if not perf:
        return {"available": False, "path": None, "reason": "perf not found", "version": None}
    ver = tool_version(perf, ["--version"])
    true_bin = shutil.which("true") or "/bin/true"
    res = run_cmd([perf, "stat", "-x,", "-e", "instructions:u,cycles:u", "--", true_bin], timeout=8)
    permitted = res["returncode"] == 0 and not res["timeout"]
    return {
        "available": permitted,
        "path": perf,
        "version": ver,
        "reason": None if permitted else _first_line(res["stderr"]) or "perf stat permission denied",
    }


def probe_compiler_binaries() -> list[dict]:
    rels = [
        "cmake-build-release/TCCCompiler",
        "cmake-build-debug/TCCCompiler",
        "cmake-build-release/Compiler",
        "cmake-build-debug/Compiler",
    ]
    out = []
    for rel in rels:
        p = REPO_ROOT / rel
        if p.exists():
            ver = tool_version(str(p), ["--version"])
            out.append({"name": p.name, "build": rel, "path": str(p), "bytes": p.stat().st_size,
                        "sha256": sha256_file(p), "version_output": ver})
    return out


def probe_libraries() -> dict:
    pkg = shutil.which("pkg-config")
    result = {}
    if not pkg:
        return {"pkg-config": {"available": False, "reason": "pkg-config not found"}}
    for mod in ("libpng", "libjpeg", "libwebp", "liblz4", "libdeflate", "zlib"):
        res = run_cmd([pkg, "--modversion", mod], timeout=5)
        result[mod] = {"available": res["returncode"] == 0,
                       "version": res["stdout"].strip() if res["returncode"] == 0 else None}
    return result


def _pins_data() -> dict:
    try:
        return load_toml(PINS_PATH)
    except Exception:  # pragma: no cover - corrupt pins should be visible via pins_summary
        return {}


def _expand_pin_path(value: str) -> str:
    return str(Path(str(value)).expanduser())


def pins_summary() -> dict:
    try:
        pins = load_toml(PINS_PATH)
    except Exception as exc:  # pragma: no cover - corrupt pins should be visible
        return {"error": f"cannot parse pins.toml: {exc}"}
    summary = {
        "pins_file": str(PINS_PATH.relative_to(REPO_ROOT)) if PINS_PATH.is_relative_to(REPO_ROOT) else str(PINS_PATH),
        "pins_sha256": sha256_file(PINS_PATH),
        "blood": pins.get("rivals", {}).get("blood", {}).get("pinned_version", "unknown"),
        "goose": pins.get("rivals", {}).get("goose", {}).get("pinned_version", "unknown"),
        "go": pins.get("rivals", {}).get("go", {}).get("pinned_version", "unknown"),
        "clang_claim_grade": pins.get("compilers", {}).get("clang-23", {}).get("pinned_version", "unknown"),
        "clang_claim_grade_status": pins.get("compilers", {}).get("clang-23", {}).get("status", "unknown"),
        "rust_cargo_pinned": pins.get("compilers", {}).get("rust-cargo", {}).get("pinned_version", "unknown"),
        "rust_cargo_status": pins.get("compilers", {}).get("rust-cargo", {}).get("status", "unknown"),
        "liblz4": pins.get("libraries", {}).get("liblz4", {}).get("version", "unknown"),
        "bend": "excluded-design-only",
    }
    return summary


def resolve_pinned_clang23() -> dict:
    """Resolve and verify the pinned clang-23 from pins.toml (never PATH)."""
    pins = _pins_data()
    cfg = pins.get("compilers", {}).get("clang-23", {})
    expected_version = str(cfg.get("pinned_version", "23"))
    expected_sha = cfg.get("sha256")
    override = os.environ.get("CHEMICAL_BENCH_CLANG23")
    path = override or cfg.get("path")
    out = {
        "name": "clang-23",
        "available": False,
        "pinned": True,
        "pinned_match": False,
        "path": None,
        "version": None,
        "version_output": None,
        "sha256": None,
        "expected_version": expected_version,
        "expected_sha256": expected_sha,
        "binary_path": None,
        "binary_sha256": None,
        "status": cfg.get("status"),
        "reason": None,
    }
    if not path or path == "unavailable":
        out["reason"] = "no pinned clang-23 path in pins.toml [compilers.clang-23].path"
        return out
    p = Path(_expand_pin_path(str(path)))
    out["path"] = str(p)
    if not p.exists():
        out["reason"] = f"pinned clang-23 binary missing: {p}"
        return out
    sha = sha256_file(p)
    out["sha256"] = sha
    res = run_cmd([str(p), "--version"], timeout=10)
    full = _first_line((res["stdout"] or res["stderr"] or "").strip())
    out["version_output"] = full or None
    out["version"] = tool_version(str(p), ["--version"]) if res["returncode"] == 0 else None
    if expected_sha and expected_sha != "unavailable" and sha != expected_sha:
        out["reason"] = f"pinned clang-23 sha256 mismatch: {sha} != pinned {expected_sha}"
        return out
    if not full or "clang" not in full.lower() or not re.search(r"version\s+23\.", full):
        out["reason"] = f"pinned clang-23 version output does not match clang 23: {full!r}"
        return out
    if expected_version and expected_version not in full:
        out["reason"] = f"pinned clang-23 version output {full!r} missing pinned {expected_version}"
        return out
    bpath = cfg.get("binary_path")
    if bpath and not override:
        bp = Path(_expand_pin_path(str(bpath)))
        out["binary_path"] = str(bp)
        if not bp.exists():
            out["reason"] = f"pinned clang-23 ELF missing: {bp}"
            return out
        bsha = sha256_file(bp)
        out["binary_sha256"] = bsha
        want = cfg.get("binary_sha256")
        if want and want != "unavailable" and bsha != want:
            out["reason"] = f"pinned clang-23 ELF sha256 mismatch: {bsha} != pinned {want}"
            return out
    out["available"] = True
    out["pinned_match"] = True
    out["reason"] = None
    return out


def resolve_pinned_rust() -> dict:
    """Resolve and verify pinned rustc/cargo from pins.toml (never PATH/default stable)."""
    pins = _pins_data()
    cfg = pins.get("compilers", {}).get("rust-cargo", {})
    pinned_version = str(cfg.get("pinned_version", "1.100.1"))
    out = {
        "name": "rust-cargo",
        "available": False,
        "pinned": True,
        "pinned_match": False,
        "pinned_version": pinned_version,
        "rustc": {"available": False, "path": None, "version": None, "sha256": None,
                  "expected_sha256": None, "reason": None},
        "cargo": {"available": False, "path": None, "version": None, "sha256": None,
                  "expected_sha256": None, "reason": None},
        "reason": None,
    }
    for key, env_var in (("rustc", "CHEMICAL_BENCH_RUSTC"), ("cargo", "CHEMICAL_BENCH_CARGO")):
        sub = cfg.get(key) if isinstance(cfg.get(key), dict) else {}
        slot = out[key]
        path = os.environ.get(env_var) or sub.get("path")
        slot["expected_sha256"] = sub.get("sha256")
        if not path or path == "unavailable":
            slot["reason"] = f"no pinned {key} path in pins.toml [compilers.rust-cargo].{key}.path"
            continue
        p = Path(_expand_pin_path(str(path)))
        slot["path"] = str(p)
        if not p.exists():
            slot["reason"] = f"pinned {key} binary missing: {p}"
            continue
        sha = sha256_file(p)
        slot["sha256"] = sha
        res = run_cmd([str(p), "--version"], timeout=10)
        line = _first_line((res["stdout"] or res["stderr"] or "").strip())
        slot["version"] = line or None
        if res["returncode"] != 0 or not line:
            slot["reason"] = f"pinned {key} --version failed (rc={res['returncode']})"
            continue
        if sub.get("sha256") and sub.get("sha256") != "unavailable" and sha != sub.get("sha256"):
            slot["reason"] = f"pinned {key} sha256 mismatch: {sha} != pinned {sub.get('sha256')}"
            continue
        if not line.startswith(key) or pinned_version not in line:
            slot["reason"] = f"pinned {key} version output {line!r} does not match pinned {pinned_version}"
            continue
        if sub.get("version") and line != sub.get("version"):
            slot["reason"] = f"pinned {key} version output {line!r} != recorded {sub.get('version')!r}"
            continue
        slot["available"] = True
        slot["reason"] = None
    if out["rustc"]["available"] and out["cargo"]["available"]:
        out["available"] = True
        out["pinned_match"] = True
        out["reason"] = None
    else:
        reasons = [r for r in (out["rustc"]["reason"], out["cargo"]["reason"]) if r]
        out["reason"] = "; ".join(reasons) or "pinned rust/cargo unavailable"
    return out


def resolve_scope_toolchain(name: str) -> dict:
    if name == "clang-23":
        return resolve_pinned_clang23()
    if name in ("rust-cargo", "rust"):
        return resolve_pinned_rust()
    return {"name": name, "available": False, "pinned_match": False,
            "reason": f"unknown scope toolchain {name!r}"}


def release_a_scope(targets: dict | None = None) -> dict:
    if targets is None:
        try:
            targets = load_json(DEFAULT_TARGETS)
        except Exception:
            targets = {}
    scope = targets.get("release_a_scope", {}) if isinstance(targets, dict) else {}
    return scope if isinstance(scope, dict) else {}


def scope_claim_errors(scope: dict, suite: str, claim: dict, rivals: list | None) -> list[str]:
    """Explicit Release A claim-scope policy checks (fail closed for claims/out-of-scope)."""
    errors: list[str] = []
    if not scope:
        return errors
    claim_suites = list(scope.get("claim_suites", []))
    correctness_only = scope.get("correctness_only_suites", {})
    out_of_scope = set(scope.get("out_of_scope_suites", []))
    excluded = set(scope.get("excluded_suites", ["bend"]))
    if suite in excluded:
        errors.append(f"suite {suite} is excluded from Release A claims (excluded-design-only)")
    elif suite in out_of_scope:
        errors.append(f"suite {suite} is out-of-scope/unavailable for Release A claims")
    elif suite in correctness_only:
        if (claim or {}).get("kind") == "perf":
            errors.append(f"suite {suite} is correctness-only (C-reference synthetic fixture) and excluded from rival performance claims")
        elif suite not in claim_suites:
            errors.append(f"suite {suite} is not in Release A claim_suites {claim_suites}")
    elif claim_suites and suite not in claim_suites:
        errors.append(f"suite {suite} is not in Release A claim_suites {claim_suites}")
    rival_list = rivals if isinstance(rivals, list) else []
    if not any(isinstance(r, dict) and r.get("pinned_match") is True for r in rival_list):
        errors.append("no rival/self arm with pinned_match=true (pinned toolchain required)")
    return errors


def doctor_payload() -> dict:
    env = host_environment()
    pinned_clang = resolve_pinned_clang23()
    pinned_rust = resolve_pinned_rust()
    tools = {
        "clang": probe_tool("clang", ["--version"]),
        "clang-23": probe_tool("clang-23", ["--version"],
                               binary=(pinned_clang["path"] if pinned_clang.get("path") and Path(pinned_clang["path"]).exists() else "/nonexistent/pinned-clang-23")),
        "gcc": probe_tool("gcc", ["--version"]),
        "g++": probe_tool("g++", ["--version"]),
        "rustc": probe_tool("rustc", ["--version"]),
        "cargo": probe_tool("cargo", ["--version"]),
        "python3": probe_tool("python3", ["--version"]),
        "node": probe_tool("node", ["--version"]),
        "perf": probe_tool("perf", ["--version"]),
        "go": probe_tool("go", ["version"]),
        "hyperfine": probe_tool("hyperfine", ["--version"]),
        "tcc": probe_tool("tcc", ["-v"]),
        "taskset": probe_tool("taskset", ["--version"]),
        "readelf": probe_tool("readelf", ["--version"]),
        "strings": probe_tool("strings", ["--version"]),
        "ldd": probe_tool("ldd", ["--version"]),
        "nm": probe_tool("nm", ["--version"]),
        "strip": probe_tool("strip", ["--version"]),
        "objdump": probe_tool("objdump", ["--version"]),
        "cmake": probe_tool("cmake", ["--version"]),
    }
    goose_env = os.environ.get("GOOSE_BIN")
    goose_path = goose_env or "/tmp/opencode/goose/goose-v2026.6-linux-x64/goose"
    tools["goose"] = probe_tool("goose", ["--version"], binary=goose_path if Path(goose_path).exists() else None)
    tools["blood"] = probe_tool("blood", ["--version"])
    tools["bend"] = {"name": "bend", "available": False, "path": None, "version": None, "sha256": None,
                     "reason": "excluded-design-only: every native Bend binary ships BendRT; never provision for runtime comparison",
                     "excluded": True}
    # Pin checks: pinned toolchains are resolved from pins.toml / explicit env,
    # never by trusting a PATH default. Host fallbacks stay labelled claim-ineligible.
    clang = tools["clang"]
    clang_major = None
    if clang["available"] and clang["version"]:
        m = re.match(r"(\d+)", clang["version"])
        clang_major = int(m.group(1)) if m else None
    pin_checks = {
        "clang-23": {
            "available": bool(pinned_clang["available"]),
            "observed": pinned_clang.get("version"),
            "path": pinned_clang.get("path"),
            "sha256": pinned_clang.get("sha256"),
            "expected_sha256": pinned_clang.get("expected_sha256"),
            "pinned_match": bool(pinned_clang["pinned_match"]),
            "claim_eligible": bool(pinned_clang["available"] and pinned_clang["pinned_match"]),
            "label": "clang-23" if pinned_clang["available"] else (
                f"clang-{clang_major}-labelled-fallback" if clang_major else "unavailable"),
            "reason": pinned_clang.get("reason"),
            "minimum_install": [
                "Provision pinned clang-23 under pins.toml path (locally extracted apt.llvm.org debs + wrapper) and verify sha256; never claim clang-21 as clang-23."
            ],
        },
        "rust-cargo": {
            "available": bool(pinned_rust["available"]),
            "observed": (pinned_rust["rustc"].get("version"), pinned_rust["cargo"].get("version")),
            "pinned_version": pinned_rust.get("pinned_version"),
            "rustc": pinned_rust.get("rustc"),
            "cargo": pinned_rust.get("cargo"),
            "pinned_match": bool(pinned_rust["pinned_match"]),
            "claim_eligible": bool(pinned_rust["available"] and pinned_rust["pinned_match"]),
            "reason": pinned_rust.get("reason"),
            "minimum_install": [
                "Provision Rust/Cargo 1.100.1 into the rustup toolchain cache and point pins.toml at the exact binaries/sha256."
            ],
        },
        "go": {"available": tools["go"]["available"], "observed": tools["go"].get("version"),
               "minimum_install": ["Download Go 1.27.4 linux-amd64, verify SHA-256, extract and add bin to PATH."]},
        "blood": {"available": tools["blood"]["available"], "observed": tools["blood"].get("version"),
                  "minimum_install": ["Install pinned Blood v0.0.17 (or re-pinned latest) release and verify SHA-256."]},
        "goose": {"available": tools["goose"]["available"], "observed": tools["goose"].get("version"),
                  "sha256": tools["goose"].get("sha256"),
                  "minimum_install": ["Download Goose v2026.6 Linux x64 archive from the pinned release URL, verify sha256 76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b, extract, set GOOSE_BIN."]},
        "bend": {"available": False, "excluded": True, "observed": None,
                 "minimum_install": ["Do not install BendRT for runtime comparison (zero-runtime exclusion)."]},
    }
    compilers = probe_compiler_binaries()
    return {
        "schema": "chemical-bench-doctor.v1",
        "generated_at": now_iso(),
        "host": env,
        "interleaved_capable": True,
        "baseline_cpu_count": env["vcpus"],
        "tools": tools,
        "pinned_toolchains": {
            "clang-23": pinned_clang,
            "rust-cargo": pinned_rust,
        },
        "pin_checks": pin_checks,
        "compiler_binaries": compilers,
        "perf_stat": probe_perf(),
        "libraries": probe_libraries(),
        "pins": pins_summary(),
        "notes": [
            "Missing tools are unavailable, never zero.",
            "Pinned clang-23 and Rust/Cargo 1.100.1 are resolved from pins.toml (or explicit CHEMICAL_BENCH_* env) and verified by version+sha256; PATH defaults are never claim-grade.",
            "clang-21 and rustc/cargo 1.96.0 are labelled exploratory fallbacks; Blood/Go/Goose are unavailable/out-of-scope; Bend remains excluded.",
        ],
    }


# ---------------------------------------------------------------------------
# Statistics (shared by run + validator; deterministic)
# ---------------------------------------------------------------------------
def _percentile(sorted_vals: list[float], q: float) -> float:
    if not sorted_vals:
        return 0.0
    if len(sorted_vals) == 1:
        return float(sorted_vals[0])
    pos = (len(sorted_vals) - 1) * q
    lo = int(math.floor(pos))
    hi = int(math.ceil(pos))
    if lo == hi:
        return float(sorted_vals[lo])
    frac = pos - lo
    return float(sorted_vals[lo] * (1.0 - frac) + sorted_vals[hi] * frac)


def _seed_from(values: list[float]) -> int:
    rounded = [round(float(v), 6) for v in values]
    return int(sha256_text(canonical_json(rounded))[:12], 16)


def summarize_samples(samples: list[float], n_boot: int = 1200) -> dict:
    vals = [float(x) for x in samples]
    if not vals:
        return {"median_ms": 0.0, "ci95_ms": [0.0, 0.0], "mad_ms": 0.0}
    med = statistics.median(vals)
    mad = statistics.median([abs(v - med) for v in vals])
    rng = random.Random(_seed_from(vals))
    boots = []
    n = len(vals)
    for _ in range(n_boot):
        resample = [vals[rng.randrange(n)] for _ in range(n)]
        boots.append(statistics.median(resample))
    boots.sort()
    return {
        "median_ms": round(float(med), 6),
        "ci95_ms": [round(_percentile(boots, 0.025), 6), round(_percentile(boots, 0.975), 6)],
        "mad_ms": round(float(mad), 6),
    }


def ratio_stats(chem: list[float], rival: list[float], n_boot: int = 1200) -> dict:
    if not chem or not rival:
        return {"median": 0.0, "ci95": [0.0, 0.0]}
    med_c = statistics.median([float(x) for x in chem])
    med_r = statistics.median([float(x) for x in rival])
    point = (med_c / med_r) if med_r > 0 else 0.0
    # Deterministic paired bootstrap over index positions (recorded in raw runs).
    n = min(len(chem), len(rival))
    cvals = [float(x) for x in chem[:n]]
    rvals = [float(x) for x in rival[:n]]
    seed = int(sha256_text(canonical_json({"c": [round(x, 6) for x in cvals],
                                           "r": [round(x, 6) for x in rvals]}))[:12], 16)
    rng = random.Random(seed)
    boots = []
    for _ in range(n_boot):
        idx = [rng.randrange(n) for _ in range(n)]
        mc = statistics.median([cvals[i] for i in idx])
        mr = statistics.median([rvals[i] for i in idx])
        if mr > 0:
            boots.append(mc / mr)
    boots.sort()
    return {
        "median": round(float(point), 6),
        "ci95": [round(_percentile(boots, 0.025), 6), round(_percentile(boots, 0.975), 6)] if boots else [0.0, 0.0],
    }


def derive_verdict(ratio_ci: list[float], parity_ok: bool) -> str:
    if not parity_ok:
        return "inconclusive"
    lo, hi = ratio_ci
    if hi < 1.0:
        return "faster"
    if lo > 1.0:
        return "slower"
    return "inconclusive"


# ---------------------------------------------------------------------------
# Source token audit + zero-runtime audit
# ---------------------------------------------------------------------------
def strip_comments_and_strings(text: str) -> str:
    # Remove block/line comments and quoted literals so doc/comments do not
    # create misleading token counts; keeps line structure irrelevant.
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r"//[^\n]*", " ", text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    text = re.sub(r"'(?:\\.|[^'\\])*'", "''", text)
    text = re.sub(r"`(?:\\.|[^`\\])*`", "``", text, flags=re.S)
    return text


def audit_source_files(base_dir: Path, rel_files: list[str]) -> dict:
    by_file = {}
    totals = {"unsafe": 0, "ffi": 0, "raw": 0, "asm": 0}
    missing = []
    for rel in rel_files:
        p = base_dir / rel
        if not p.exists():
            missing.append(rel)
            continue
        code = strip_comments_and_strings(read_text(p))
        counts = {
            "unsafe": len(UNSAFE_TOKEN_RE.findall(code)),
            "ffi": len(FFI_TOKEN_RE.findall(code)),
            "raw": len(RAW_TOKEN_RE.findall(code)),
            "asm": len(ASM_TOKEN_RE.findall(code)),
            "sha256": sha256_file(p),
            "bytes": p.stat().st_size,
        }
        by_file[rel] = counts
        for k in totals:
            totals[k] += counts[k]
    return {
        "files": rel_files,
        "missing_files": missing,
        "unsafe_tokens": totals["unsafe"],
        "ffi_tokens": totals["ffi"],
        "raw_tokens": totals["raw"],
        "asm_tokens": totals["asm"],
        "tokens_by_file": by_file,
    }


def collect_source_files(root: Path, explicit: list[str] | None) -> list[str]:
    if explicit:
        return [str(x) for x in explicit]
    exts = {".ch", ".mod", ".c", ".h"}
    return sorted(p.relative_to(root).as_posix() for p in root.rglob("*")
                  if p.is_file() and p.suffix in exts)


def _unescape_symbol(raw: str) -> str:
    raw = raw.strip()
    name = raw.split("@", 1)[0]
    # readelf appends (2) or similar to duplicate/versioned names.
    name = re.sub(r"\(\d+\)$", "", name).strip()
    return name


def list_binary_symbols(binary: Path) -> list[str]:
    cmds = []
    if shutil.which("readelf"):
        cmds.append(["readelf", "-Ws", "--wide", str(binary)])
    if shutil.which("nm"):
        cmds.append(["nm", "-a", "--defined-only", str(binary)])
        cmds.append(["nm", "-D", "--undefined-only", str(binary)])
    if not cmds and shutil.which("objdump"):
        cmds.append(["objdump", "-t", str(binary)])
    symbols = set()
    for cmd in cmds:
        res = run_cmd(cmd, timeout=30)
        text = res["stdout"] if res["returncode"] == 0 else res["stdout"]
        for line in text.splitlines():
            if cmd[0] == "readelf":
                if "Symbol table" in line or "Num:" in line or not line.strip():
                    continue
                parts = line.split()
                if len(parts) < 8:
                    continue
                raw_sym = parts[-2] if parts[-1].startswith("(") else parts[-1]
                cand = _unescape_symbol(raw_sym)
                if cand and cand != "Name":
                    symbols.add(cand)
            else:
                parts = line.split()
                if not parts:
                    continue
                cand = _unescape_symbol(parts[-1])
                if cand:
                    symbols.add(cand)
    return sorted(symbols)


def linked_libraries(binary: Path) -> list[str]:
    if shutil.which("ldd"):
        res = run_cmd(["ldd", str(binary)], timeout=20)
        libs = []
        for line in (res["stdout"] + "\n" + res["stderr"]).splitlines():
            line = line.strip()
            if not line or ":" in line.split()[0] and "not found" in line:
                continue
            if "statically linked" in line or "not a dynamic executable" in line:
                continue
            m = re.match(r"^\s*(?:/[^ ]+/)?([A-Za-z0-9_.+\-]+\.so(?:\.[0-9]+)*)\s", line)
            if m:
                libs.append(m.group(1))
        return sorted(set(libs))
    # Fallback: readelf dynamic NEEDED entries.
    if shutil.which("readelf"):
        res = run_cmd(["readelf", "-d", str(binary)], timeout=20)
        libs = re.findall(r"NEEDED.*?\[([^\]]+)\]", res["stdout"])
        return sorted(set(libs))
    return []


def audit_runtime_binary(binary: Path, allow_pthread: bool = False) -> dict:
    binary = Path(binary)
    if not binary.exists():
        return {
            "ok": False, "forbidden_runtime_symbols": [], "forbidden_count": 0,
            "forbidden_strings": [], "linked_libs": [], "unexpected_libs": [],
            "allow_pthread": allow_pthread, "symbols_checked": 0,
            "audited_forbidden_patterns": [n for n, _ in FORBIDDEN_RUNTIME_PATTERNS],
            "reasons": [f"binary not found: {binary}"], "binary_sha256": None,
        }
    symbols = list_binary_symbols(binary)
    foreach = [(name, re.compile(pattern)) for name, pattern in FORBIDDEN_RUNTIME_PATTERNS]
    forbidden = []
    for sym in symbols:
        # Compiler-emitted abort trap stubs are explicitly allowed.
        if sym.startswith("__chc_"):
            continue
        for pat_name, pat in foreach:
            if pat.search(sym):
                forbidden.append(sym)
                break
    # Strings scan for runtime markers (bounded, skips the binary size issue).
    strings_hits = []
    if shutil.which("strings"):
        res = run_cmd(["strings", "-a", str(binary)], timeout=30)
        for marker in FORBIDDEN_RUNTIME_STRING_MARKERS:
            if marker in res["stdout"]:
                strings_hits.append(marker)
    libs = linked_libraries(binary)
    allowed_patterns = list(ALLOWED_DEFAULT_LIBS)
    if allow_pthread:
        allowed_patterns += ALLOWED_PTHREAD_LIBS
    unexpected = []
    for lib in libs:
        if not any(re.match(pat, lib) for pat in allowed_patterns):
            unexpected.append(lib)
    pthread_syms = [s for s in symbols if s in ("pthread_create", "pthread_join", "pthread_detach")]
    reasons = []
    if forbidden:
        reasons.append(f"forbidden runtime-like symbols: {', '.join(forbidden[:12])}")
    if strings_hits:
        reasons.append(f"forbidden runtime marker strings: {', '.join(strings_hits)}")
    if unexpected:
        reasons.append(f"unexpected linked libraries: {', '.join(unexpected)}")
    if pthread_syms and not allow_pthread:
        reasons.append(f"pthread symbols without explicit allow_pthread/threading flag: {', '.join(sorted(set(pthread_syms)))}")
    ok = not reasons
    return {
        "ok": ok,
        "forbidden_runtime_symbols": sorted(set(forbidden)),
        "forbidden_count": len(set(forbidden)),
        "forbidden_strings": sorted(set(strings_hits)),
        "linked_libs": libs,
        "unexpected_libs": sorted(set(unexpected)),
        "allow_pthread": allow_pthread,
        "symbols_checked": len(symbols),
        "pthread_symbols": sorted(set(pthread_syms)),
        "audited_forbidden_patterns": [n for n, _ in FORBIDDEN_RUNTIME_PATTERNS],
        "audited_allowed_libs": ALLOWED_DEFAULT_LIBS + (ALLOWED_PTHREAD_LIBS if allow_pthread else []),
        "reasons": reasons,
        "binary_sha256": sha256_file(binary),
        "binary_bytes": binary.stat().st_size,
    }


# ---------------------------------------------------------------------------
# Target evaluation
# ---------------------------------------------------------------------------
def find_target(targets: dict, suite: str, workload: str) -> dict | None:
    suites = targets.get("suites", {})
    s = suites.get(suite)
    if not s:
        return None
    return s.get("workloads", {}).get(workload)


def evaluate_targets(targets: dict, suite: str, workload: str, chem_meas: dict | None,
                     ratio: dict | None, tier: str, status: str) -> dict:
    target = find_target(targets, suite, workload)
    base = {
        "suite": suite, "workload": workload, "target_found": target is not None,
        "evaluated": False, "met": None, "claim_eligible": False, "checks": [],
        "reason": None,
    }
    if target is None:
        base["reason"] = "no target entry for suite/workload"
        return base
    if status != "ok" or not chem_meas or not ratio:
        base["evaluated"] = False
        base["met"] = None
        base["claim_eligible"] = False
        base["reason"] = f"status={status}; no measurements to evaluate"
        return base
    checks = []

    def add_check(name: str, actual, op: str, limit, unit: str = "ms") -> None:
        if actual is None or limit is None:
            met = False
        elif op == "<=":
            met = float(actual) <= float(limit)
        elif op == ">=":
            met = float(actual) >= float(limit)
        elif op == "<":
            met = float(actual) < float(limit)
        else:
            met = actual == limit
        checks.append({"name": name, "actual": actual, "op": op, "limit": limit,
                       "unit": unit, "met": bool(met)})

    if "chemical_target_ms" in target:
        add_check("chemical_median_ms", chem_meas.get("median_ms"), "<=",
                  target["chemical_target_ms"], "ms")
    if "chemical_target_sec" in target:
        add_check("chemical_median_ms", chem_meas.get("median_ms"), "<=",
                  float(target["chemical_target_sec"]) * 1000.0, "ms")
    if "peak_rss_mib_max" in target:
        add_check("peak_rss_mib", chem_meas.get("peak_rss_mib"), "<=",
                  target["peak_rss_mib_max"], "MiB")
    if "memory_target_mb" in target:
        add_check("peak_rss_mib", chem_meas.get("peak_rss_mib"), "<=",
                  target["memory_target_mb"], "MB")
    if "stripped_kib_max" in target:
        actual_kib = (chem_meas.get("stripped_bytes") or 0) / 1024.0
        add_check("stripped_kib", round(actual_kib, 3), "<=",
                  target["stripped_kib_max"], "KiB")
    if "stripped_bytes_max" in target:
        add_check("stripped_bytes", chem_meas.get("stripped_bytes"), "<=",
                  target["stripped_bytes_max"], "bytes")
    if "required_speedup_vs_c" in target:
        # ratio = chemical/rival; speedup vs C = 1/ratio.
        actual = round(1.0 / ratio["median"], 6) if ratio.get("median") else 0.0
        add_check("speedup_vs_c", actual, ">=", target["required_speedup_vs_c"], "x")
    if "ratio_vs_rival_max" in target:
        add_check("ratio_vs_rival", ratio.get("median"), "<=",
                  target["ratio_vs_rival_max"], "ratio")
    if target.get("placeholder") or target.get("status") == "unavailable":
        base["reason"] = target.get("reason", "placeholder/unavailable target")
        return base
    met = bool(checks) and all(c["met"] for c in checks)
    base.update({
        "evaluated": True,
        "met": met,
        "claim_eligible": False,  # never self-awarded; validator/gate decide claim eligibility
        "checks": checks,
        "reason": "all target checks met" if met else "target checks failed (publish loss)",
    })
    return base


# ---------------------------------------------------------------------------
# Minimal JSON Schema validator (enough for receipt.schema.json)
# ---------------------------------------------------------------------------
def _json_type_matches(value: Any, expected: str) -> bool:
    if expected == "object":
        return isinstance(value, dict)
    if expected == "array":
        return isinstance(value, list)
    if expected == "string":
        return isinstance(value, str)
    if expected == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if expected == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if expected == "boolean":
        return isinstance(value, bool)
    if expected == "null":
        return value is None
    return True


def validate_schema(value: Any, schema: dict, root: dict | None = None, path: str = "$") -> list[str]:
    root = root if root is not None else schema
    errors: list[str] = []
    if "$ref" in schema:
        ref = schema["$ref"]
        if not ref.startswith("#/"):
            return [f"{path}: unsupported $ref {ref}"]
        node: Any = root
        for part in ref[2:].split("/"):
            node = node[part]
        return validate_schema(value, node, root, path)
    if "anyOf" in schema:
        branch_errors = []
        ok = False
        for branch in schema["anyOf"]:
            errs = validate_schema(value, branch, root, path)
            if not errs:
                ok = True
                break
            branch_errors.extend(errs)
        if not ok:
            errors.append(f"{path}: does not match anyOf ({'; '.join(branch_errors[:4])})")
        return errors
    if "const" in schema and value != schema["const"]:
        errors.append(f"{path}: expected const {schema['const']!r}, got {value!r}")
    if "enum" in schema and value not in schema["enum"]:
        errors.append(f"{path}: value {value!r} not in enum {schema['enum']}")
    if "type" in schema:
        types = schema["type"] if isinstance(schema["type"], list) else [schema["type"]]
        if not any(_json_type_matches(value, t) for t in types):
            errors.append(f"{path}: expected type {types}, got {type(value).__name__}")
            return errors
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errors.append(f"{path}: string shorter than minLength {schema['minLength']}")
        if "pattern" in schema and re.search(schema["pattern"], value) is None:
            errors.append(f"{path}: string does not match pattern {schema['pattern']!r}")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            errors.append(f"{path}: {value} < minimum {schema['minimum']}")
        if "maximum" in schema and value > schema["maximum"]:
            errors.append(f"{path}: {value} > maximum {schema['maximum']}")
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errors.append(f"{path}: array shorter than minItems {schema['minItems']}")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            errors.append(f"{path}: array longer than maxItems {schema['maxItems']}")
        if "items" in schema:
            for i, item in enumerate(value):
                errors.extend(validate_schema(item, schema["items"], root, f"{path}[{i}]"))
    if isinstance(value, dict):
        for req in schema.get("required", []):
            if req not in value:
                errors.append(f"{path}: missing required property '{req}'")
        props = schema.get("properties", {})
        for key, subschema in props.items():
            if key in value:
                errors.extend(validate_schema(value[key], subschema, root, f"{path}.{key}"))
        if schema.get("additionalProperties", True) is False:
            extra = sorted(set(value.keys()) - set(props.keys()))
            if extra:
                errors.append(f"{path}: unexpected properties {extra}")
    return errors


# ---------------------------------------------------------------------------
# Validation (semantic + claim rules)
# ---------------------------------------------------------------------------
def validate_receipt(receipt_path: Path | str, targets_path: Path | str | None = None,
                     check_current_host: bool = True, schema_path: Path | str = SCHEMA_PATH,
                     raw_base: Path | None = None) -> dict:
    receipt_path = Path(receipt_path)
    errors: list[str] = []
    warnings: list[str] = []
    try:
        receipt = load_json(receipt_path)
    except Exception as exc:
        return {"valid": False, "errors": [f"cannot read receipt: {exc}"], "warnings": [],
                "receipt": None, "path": str(receipt_path)}
    try:
        schema = load_json(schema_path)
    except Exception as exc:
        return {"valid": False, "errors": [f"cannot read schema: {exc}"], "warnings": [],
                "receipt": receipt, "path": str(receipt_path)}
    errors.extend(validate_schema(receipt, schema))

    def err(msg: str) -> None:
        errors.append(msg)

    if not isinstance(receipt, dict):
        return {"valid": False, "errors": errors or ["receipt is not an object"], "warnings": [],
                "receipt": receipt, "path": str(receipt_path)}

    status = receipt.get("status")
    tier = receipt.get("tier")
    suite = receipt.get("suite")
    workload = receipt.get("workload")
    self_test = bool(receipt.get("self_test"))

    # Host fingerprint integrity: recompute from recorded environment fields.
    env = receipt.get("environment", {}) if isinstance(receipt.get("environment"), dict) else {}
    rec_fp = env.get("host_fingerprint_sha256")
    if not isinstance(rec_fp, str) or not HEX64_RE.match(rec_fp):
        err("environment.host_fingerprint_sha256 missing or not 64-hex")
    else:
        recomputed = compute_host_fingerprint(env)
        if recomputed != rec_fp:
            err(f"host fingerprint mismatch: recorded {rec_fp} != recomputed-from-fields {recomputed}")
        if check_current_host:
            current = host_environment()["host_fingerprint_sha256"]
            if current != rec_fp:
                err(f"host mismatch: receipt fingerprint {rec_fp} != current host {current} (use --host-policy receipt-only for historical/foreign validation)")

    # Unavailable receipts: valid only when they are honest and claim nothing.
    if status == "unavailable":
        unavail = receipt.get("unavailable")
        if not isinstance(unavail, dict) or not unavail.get("reason"):
            err("status=unavailable requires unavailable.reason")
        meas = receipt.get("measurements", {})
        if isinstance(meas, dict) and (meas.get("chemical") is not None or meas.get("rival") is not None):
            err("unavailable receipt must not contain fabricated measurements (partial measurements found)")
        if receipt.get("ratio") is not None or receipt.get("aa_control") is not None:
            err("unavailable receipt must not contain ratio/aa_control")
        claim = receipt.get("claim", {})
        if isinstance(claim, dict) and claim.get("claimed"):
            err("unavailable receipt cannot claim a result")
        # still validate safety source audit if present
        return {"valid": not errors, "errors": errors, "warnings": warnings,
                "receipt": receipt, "path": str(receipt_path)}

    if status != "ok":
        err(f"status={status!r} is not a valid evidence receipt; only status=ok can validate for a claim (error receipts fail closed)")

    if tier not in ("strict-1to1", "idiomatic-safe", "unchecked-internal", "exploratory"):
        err(f"invalid tier {tier!r}")
    if tier == "exploratory" and receipt.get("claim", {}).get("claimed"):
        err("exploratory receipt cannot claim a result")

    # Commit/version/compiler hashes presence.
    commit = receipt.get("commit", {})
    if not commit.get("head"):
        err("commit.head missing")
    if status == "ok" and not self_test:
        if not commit.get("head") or commit.get("head") == "self-test":
            err("real evidence requires commit head")
        if commit.get("head_dirty"):
            warnings.append("head_dirty=true: exploratory allowed, never claim-grade")
    comp = receipt.get("compiler", {})
    if status == "ok" and not self_test:
        bsha = comp.get("binary_sha256")
        if not (isinstance(bsha, str) and HEX64_RE.match(bsha)):
            err("compiler.binary_sha256 missing or invalid for status=ok")
    if not isinstance(receipt.get("rivals"), list):
        err("rivals must be a list")

    # Config/claim-grade gates.
    cfg = receipt.get("config", {})
    runs = cfg.get("runs", 0)
    if status == "ok":
        if runs < 1:
            err("config.runs must be >= 1")
        if len(cfg.get("executed_order", [])) != 2 * runs:
            err(f"executed_order length {len(cfg.get('executed_order', []))} != 2*runs ({2 * runs})")
        if cfg.get("order") not in ("ABBA", "random"):
            err("config.order must be ABBA or random")
    if status == "ok" and (runs < 10 or cfg.get("warmup", 0) < 3):
        warnings.append("runs<10 or warmup<3: exploratory only, never claim-grade")

    # Parity must exist and pass for ok receipts.
    parity = receipt.get("parity", {})
    if status == "ok":
        if not parity.get("ok"):
            err(f"parity not ok: {parity.get('reason')}")
        if parity.get("mode") not in ("stdout_sha256", "digest", "pixel_max_diff"):
            err(f"parity.mode invalid: {parity.get('mode')!r}")
        if not parity.get("stdout_sha256") or not parity.get("rival_stdout_sha256"):
            err("parity stdout digests missing")
        if parity.get("stdout_sha256") != parity.get("rival_stdout_sha256"):
            err("parity stdout digests differ between chemical and rival")
        if parity.get("expected_sha256") and parity.get("stdout_sha256") != parity.get("expected_sha256"):
            err("parity digest does not match declared expected_sha256")

    # Measurements + raw runs recomputation.
    meas = receipt.get("measurements", {})
    chem = meas.get("chemical") if isinstance(meas, dict) else None
    rival = meas.get("rival") if isinstance(meas, dict) else None
    raw_path = None
    raw = None
    artifacts = receipt.get("artifacts", {})
    if status == "ok":
        if not isinstance(chem, dict) or not isinstance(rival, dict):
            err("measurements.chemical/rival required for status=ok")
        else:
            for arm_name, arm in (("chemical", chem), ("rival", rival)):
                samples = arm.get("samples_ms", [])
                if not isinstance(samples, list) or not samples:
                    err(f"{arm_name}.samples_ms missing/empty")
                    continue
                expected_stats = summarize_samples(samples)
                if abs(float(arm.get("median_ms", -1)) - expected_stats["median_ms"]) > max(0.001, abs(expected_stats["median_ms"]) * 0.01):
                    err(f"{arm_name}.median_ms inconsistent with samples")
                ci = arm.get("ci95_ms", [0, 0])
                if len(ci) != 2 or abs(ci[0] - expected_stats["ci95_ms"][0]) > max(0.01, abs(expected_stats["ci95_ms"][0]) * 0.05) \
                        or abs(ci[1] - expected_stats["ci95_ms"][1]) > max(0.01, abs(expected_stats["ci95_ms"][1]) * 0.05):
                    err(f"{arm_name}.ci95_ms inconsistent with recomputed bootstrap CI")
                if abs(float(arm.get("mad_ms", -1)) - expected_stats["mad_ms"]) > max(0.001, abs(expected_stats["mad_ms"]) * 0.01):
                    err(f"{arm_name}.mad_ms inconsistent with samples")
            raw_rel = artifacts.get("raw_runs")
            if not raw_rel:
                err("artifacts.raw_runs missing: all raw runs must be retained")
            else:
                base = raw_base if raw_base is not None else receipt_path.parent
                raw_path = (base / raw_rel).resolve() if not os.path.isabs(str(raw_rel)) else Path(raw_rel)
                if not raw_path.exists():
                    err(f"raw runs artifact missing: {raw_rel}")
                else:
                    rsha = sha256_file(raw_path)
                    if rsha != artifacts.get("raw_runs_sha256"):
                        err("raw runs sha256 mismatch")
                    try:
                        raw = load_json(raw_path)
                    except Exception as exc:
                        err(f"raw runs not valid JSON: {exc}")
                    if isinstance(raw, dict) and raw.get("schema") != RAW_SCHEMA_ID:
                        warnings.append(f"raw runs schema is {raw.get('schema')!r}, expected {RAW_SCHEMA_ID}")
                    if isinstance(raw, dict) and isinstance(chem, dict) and isinstance(rival, dict):
                        r_chem = raw.get("chemical", {}).get("samples_ms")
                        r_rival = raw.get("rival", {}).get("samples_ms")
                        if r_chem != chem.get("samples_ms"):
                            err("raw chemical samples do not match receipt samples_ms")
                        if r_rival != rival.get("samples_ms"):
                            err("raw rival samples do not match receipt samples_ms")
                        if len(r_chem or []) != runs or len(r_rival or []) != runs:
                            err("raw runs sample count does not match config.runs")
            if chem and rival:
                chem_samples = chem.get("samples_ms", [])
                rival_samples = rival.get("samples_ms", [])
                expected_ratio = ratio_stats(chem_samples, rival_samples)
                ratio = receipt.get("ratio") or {}
                med_r = ratio.get("median")
                if not isinstance(med_r, (int, float)) or abs(float(med_r) - expected_ratio["median"]) > max(0.002, abs(expected_ratio["median"]) * 0.02):
                    err("ratio.median inconsistent with samples")
                rci = ratio.get("ci95", [0, 0])
                if len(rci) != 2 or abs(rci[0] - expected_ratio["ci95"][0]) > max(0.02, abs(expected_ratio["ci95"][0]) * 0.08) \
                        or abs(rci[1] - expected_ratio["ci95"][1]) > max(0.02, abs(expected_ratio["ci95"][1]) * 0.08):
                    err("ratio.ci95 inconsistent with recomputed bootstrap CI")
                expected_verdict = derive_verdict(expected_ratio["ci95"], bool(parity.get("ok")))
                if ratio.get("verdict") != expected_verdict:
                    err(f"ratio.verdict {ratio.get('verdict')!r} inconsistent with CI/parity (expected {expected_verdict!r})")
    # A/A control must exist and pass on ok receipts.
    aa = receipt.get("aa_control")
    if status == "ok":
        if not isinstance(aa, dict):
            err("aa_control missing for status=ok")
        else:
            if not aa.get("ok"):
                err("aa_control.ok is false: noisy/invalid batch cannot support a claim")
            if not aa.get("ci95") or len(aa.get("ci95", [])) != 2:
                err("aa_control.ci95 missing")
            else:
                lo, hi = aa["ci95"]
                if not (lo <= 1.0 <= hi):
                    err(f"aa_control CI [{lo}, {hi}] does not include 1.0")
            if aa.get("runs", 0) < 1:
                err("aa_control.runs < 1")

    # Safety source token audit and runtime audit.
    safety = receipt.get("safety", {})
    if not isinstance(safety, dict):
        err("safety object missing")
        safety = {}
    tier_unsafe = safety.get("tier_unsafe_tokens")
    if tier_unsafe != 0:
        err(f"safe-tier source unsafe token audit failed: tier_unsafe_tokens={tier_unsafe}")
    source_audit = safety.get("source_audit", {})
    if isinstance(source_audit, dict):
        if source_audit.get("unsafe_tokens") != tier_unsafe:
            err("safety.source_audit.unsafe_tokens inconsistent with tier_unsafe_tokens")
        if safety.get("unsafe_tokens") not in (None, tier_unsafe):
            err("safety.unsafe_tokens inconsistent with tier_unsafe_tokens")
        if tier in ("strict-1to1", "idiomatic-safe") and source_audit.get("ffi_tokens", 0) > 0:
            err(f"safe-tier benchmark source contains FFI tokens ({source_audit.get('ffi_tokens')}); declare via std/native library")
        if source_audit.get("ffi_tokens") not in (None, safety.get("ffi_tokens")):
            err("safety.ffi_tokens inconsistent with source_audit")
        if safety.get("ffi_tokens") != source_audit.get("ffi_tokens"):
            err("safety.ffi_tokens mismatch")
    else:
        err("safety.source_audit missing")
    if status == "ok":
        rta = safety.get("runtime_audit")
        if not isinstance(rta, dict):
            err("safety.runtime_audit missing for status=ok")
        else:
            if not rta.get("ok"):
                err(f"zero-runtime audit failed: {rta.get('reasons')}")
            if rta.get("forbidden_count", 0) != 0 or rta.get("forbidden_runtime_symbols"):
                err(f"forbidden runtime symbols detected: {rta.get('forbidden_runtime_symbols')}")
            if rta.get("forbidden_strings"):
                err(f"forbidden runtime marker strings detected: {rta.get('forbidden_strings')}")
            if rta.get("unexpected_libs"):
                err(f"unexpected linked libraries: {rta.get('unexpected_libs')}")
            if rta.get("pthread_symbols") and not rta.get("allow_pthread"):
                err("pthread symbols require explicit allow_pthread/threading declaration")
            if not rta.get("linked_libs"):
                warnings.append("runtime audit found no dynamic libs (static binary?) — verify ldd/readelf manually")

    # Target evaluation recomputation + false-claim checks.
    targets = None
    if targets_path and Path(targets_path).exists():
        try:
            targets = load_json(targets_path)
        except Exception as exc:
            err(f"cannot load targets.json: {exc}")
    scope = release_a_scope(targets) if targets is not None else {}
    if targets is not None and status == "ok":
        expected_te = evaluate_targets(targets, suite, workload, chem, receipt.get("ratio"), tier, status)
        te = receipt.get("target_evaluation", {})
        if not isinstance(te, dict):
            err("target_evaluation missing")
        else:
            if te.get("target_found") != expected_te["target_found"]:
                err("target_evaluation.target_found inconsistent with targets.json")
            if expected_te["evaluated"]:
                if te.get("met") != expected_te["met"]:
                    err(f"target_evaluation.met inconsistent: receipt={te.get('met')} recomputed={expected_te['met']} (false claim or stale receipt)")
                if te.get("evaluated") is not True:
                    err("target_evaluation.evaluated should be true when target exists and status=ok")
            else:
                if te.get("met") not in (None, expected_te.get("met")):
                    err("target_evaluation.met inconsistent with unavailable/unmet target")
    claim = receipt.get("claim", {})
    if not isinstance(claim, dict):
        err("claim object missing")
        claim = {}
    if claim.get("claimed"):
        # A claim assertion must clear every claim-grade gate.
        claim_errors = []
        if tier == "exploratory":
            claim_errors.append("tier=exploratory")
        if self_test or claim.get("kind") == "self-test":
            claim_errors.append("self-test receipt")
        if commit.get("head_dirty"):
            claim_errors.append("dirty tree")
        if runs < 10:
            claim_errors.append("runs<10")
        if cfg.get("warmup", 0) < 3:
            claim_errors.append("warmup<3")
        if not cfg.get("pinned"):
            claim_errors.append("CPU not pinned")
        if not cfg.get("load_ok"):
            claim_errors.append("load gate failed")
        if not parity.get("ok"):
            claim_errors.append("parity failed")
        if not (isinstance(aa, dict) and aa.get("ok")):
            claim_errors.append("A/A failed")
        if tier_unsafe != 0:
            claim_errors.append("unsafe tokens in safe tier")
        rta = safety.get("runtime_audit") if isinstance(safety, dict) else None
        if not (isinstance(rta, dict) and rta.get("ok")):
            claim_errors.append("runtime audit failed")
        if targets is None:
            claim_errors.append("targets missing")
        else:
            expected_te = evaluate_targets(targets, suite, workload, chem, receipt.get("ratio"), tier, status)
            if not expected_te.get("evaluated") or not expected_te.get("met"):
                claim_errors.append("target bar not met")
        if claim.get("kind") == "perf":
            ratio = receipt.get("ratio") or {}
            if ratio.get("verdict") != "faster":
                claim_errors.append("perf claim requires verdict=faster (CI excludes 1.0)")
        if scope:
            claim_errors.extend(scope_claim_errors(scope, str(suite), claim, receipt.get("rivals")))
        if claim_errors:
            err("false claim: claimed=true but claim-grade gates failed: " + ", ".join(claim_errors))
    if isinstance(claim, dict):
        if claim.get("targets_met") is True and (tier == "exploratory" or self_test):
            err("false claim: claim.targets_met=true on an exploratory/self-test receipt (never a market claim)")
        if claim.get("targets_met") is True and targets is not None and status == "ok":
            expected_te = evaluate_targets(targets, suite, workload, chem, receipt.get("ratio"), tier, status)
            if not expected_te.get("evaluated") or not expected_te.get("met"):
                err("false claim: claim.targets_met=true but targets.json evaluation is not met")
        if claim.get("targets_met") is True and status != "ok":
            err("claim.targets_met=true on a non-ok receipt")

    return {
        "valid": not errors,
        "errors": errors,
        "warnings": warnings,
        "receipt": receipt,
        "path": str(receipt_path),
        "raw_loaded": raw is not None,
    }


# ---------------------------------------------------------------------------
# Run helpers: fork/wait4 timing, compilation, audits
# ---------------------------------------------------------------------------
def _set_affinity_in_child(cpu: int | None) -> None:
    if cpu is None:
        return
    try:
        os.sched_setaffinity(0, {cpu})
    except Exception:
        pass


_WAIT4_HELPER_CACHE: dict = {"checked": False, "path": None}


def ensure_wait4_helper() -> Path | None:
    """Compile the tiny wait4 launcher once per process (fallback: None)."""
    if _WAIT4_HELPER_CACHE["checked"]:
        return _WAIT4_HELPER_CACHE["path"]
    _WAIT4_HELPER_CACHE["checked"] = True
    src = HARNESS_DIR / "wait4_runner.c"
    if not src.exists():
        return None
    cc = shutil.which("cc") or shutil.which("gcc") or shutil.which("clang")
    if not cc:
        return None
    src_sha = (sha256_file(src) or "unknown")[:16]
    cache_base = Path(os.environ.get("CHEMICAL_BENCH_CACHE") or (Path.home() / ".cache" / "chemical-bench"))
    try:
        cache_dir = cache_base / "bin"
        cache_dir.mkdir(parents=True, exist_ok=True)
    except OSError:
        cache_dir = Path(tempfile.gettempdir())
    helper = cache_dir / f"wait4_runner-{src_sha}"
    if helper.exists() and os.access(helper, os.X_OK):
        _WAIT4_HELPER_CACHE["path"] = helper
        return helper
    tmp = cache_dir / f".wait4_runner-{os.getpid()}-{src_sha}"
    res = run_cmd([cc, "-O2", "-o", str(tmp), str(src)], timeout=60)
    if res["returncode"] == 0 and tmp.exists():
        try:
            os.chmod(tmp, 0o755)
            os.replace(tmp, helper)
            _WAIT4_HELPER_CACHE["path"] = helper
            return helper
        except OSError:
            return tmp if tmp.exists() else None
    try:
        tmp.unlink()
    except OSError:
        pass
    return None


def measure_once(binary: Path, args: list[str], env: dict | None = None,
                 cpu: int | None = None, timeout: float = 120.0) -> dict:
    """Run one process, measure spawn-to-exit wall time + wait4 peak RSS."""
    merged = dict(os.environ)
    if env:
        merged.update({str(k): str(v) for k, v in env.items()})
    helper = ensure_wait4_helper()
    out_f = tempfile.TemporaryFile()
    err_f = tempfile.TemporaryFile()
    if helper is not None:
        result_file = tempfile.NamedTemporaryFile(prefix="wait4-", suffix=".txt", delete=False)
        result_path = result_file.name
        result_file.close()
        cmd = [str(helper), "--cpu", str(cpu if cpu is not None else -1),
               "--timeout-ms", str(int(timeout * 1000)),
               "--result", result_path, "--", str(binary)] + [str(a) for a in args]
        try:
            with open(os.devnull, "rb") as devnull:
                proc = subprocess.run(cmd, stdin=devnull, stdout=out_f, stderr=err_f,
                                      env=merged, timeout=timeout + 10)
            data = {}
            try:
                for line in Path(result_path).read_text(encoding="utf-8").splitlines():
                    if "=" in line:
                        k, v = line.split("=", 1)
                        data[k.strip()] = v.strip()
            except OSError:
                data = {}
            if proc.returncode == 0 and "maxrss_kb" in data:
                out_f.seek(0)
                err_f.seek(0)
                stdout = out_f.read()
                stderr = err_f.read(1024 * 1024)
                out_f.close()
                err_f.close()
                try:
                    os.unlink(result_path)
                except OSError:
                    pass
                return {
                    "wall_ms": round(float(data["wall_ms"]), 6),
                    "maxrss_kb": int(float(data["maxrss_kb"])),
                    "exit_code": int(data["exit_code"]),
                    "timed_out": bool(int(data["timed_out"])),
                    "stdout_sha256": sha256_bytes(stdout),
                    "stdout_bytes": len(stdout),
                    "stderr_tail": stderr.decode("utf-8", "replace")[-2000:],
                    "rss_method": "wait4-c-launcher",
                }
        except subprocess.TimeoutExpired:
            pass
        finally:
            try:
                os.unlink(result_path)
            except OSError:
                pass
        # fall back to Python fork below
    devnull = open(os.devnull, "rb")
    start = time.perf_counter_ns()
    pid = os.fork()
    if pid == 0:  # child
        try:
            os.dup2(devnull.fileno(), 0)
            os.dup2(out_f.fileno(), 1)
            os.dup2(err_f.fileno(), 2)
            _set_affinity_in_child(cpu)
            os.execvpe(str(binary), [str(binary)] + [str(a) for a in args], merged)
        except BaseException:
            os._exit(127)
    # parent
    timed_out = False
    status = 0
    rusage = None
    while True:
        done_pid, status, rusage = os.wait4(pid, os.WNOHANG)
        if done_pid == pid:
            break
        if (time.perf_counter_ns() - start) / 1e9 > timeout:
            timed_out = True
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
            _, status, rusage = os.wait4(pid, 0)
            break
        time.sleep(0.0005)
    elapsed_ms = (time.perf_counter_ns() - start) / 1e6
    maxrss_kb = int(rusage.ru_maxrss) if rusage is not None else 0
    if os.WIFEXITED(status):
        exit_code = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        exit_code = -os.WTERMSIG(status)
    else:
        exit_code = 255
    out_f.seek(0)
    err_f.seek(0)
    stdout = out_f.read()
    stderr = err_f.read(1024 * 1024)
    out_f.close()
    err_f.close()
    devnull.close()
    return {
        "wall_ms": round(elapsed_ms, 6),
        "maxrss_kb": maxrss_kb,
        "exit_code": exit_code,
        "timed_out": timed_out,
        "stdout_sha256": sha256_bytes(stdout),
        "stdout_bytes": len(stdout),
        "stderr_tail": stderr.decode("utf-8", "replace")[-2000:],
        "rss_method": "python-fork-wait4-inherited-parent-upper-bound",
    }


def parse_perf_output(text: str) -> tuple[int | None, int | None, str | None]:
    instructions = None
    cycles = None
    for line in text.splitlines():
        parts = [p.strip() for p in line.split(",")]
        if len(parts) < 3:
            continue
        val = parts[0].replace(" ", "")
        event = parts[2]
        if not re.match(r"^\d+$", val):
            continue
        try:
            num = int(val)
        except ValueError:
            continue
        if event.startswith("instructions"):
            instructions = num
        elif event.startswith("cycles"):
            cycles = num
    return instructions, cycles, None


def perf_count(binary: Path, args: list[str], env: dict | None = None) -> dict:
    perf = shutil.which("perf")
    if not perf:
        return {"instructions": None, "cycles": None, "note": "perf not available"}
    cmd = [perf, "stat", "-x,", "-e", "instructions:u,cycles:u", "--", str(binary)] + [str(a) for a in args]
    res = run_cmd(cmd, timeout=60, env=env)
    if res["returncode"] != 0:
        return {"instructions": None, "cycles": None,
                "note": "perf stat failed/permission denied: " + (_first_line(res["stderr"]) or f"rc={res['returncode']}")}
    ins, cyc, _ = parse_perf_output(res["stderr"] + "\n" + res["stdout"])
    if ins is None and cyc is None:
        return {"instructions": None, "cycles": None, "note": "perf stat produced no counters (permission/unsupported)"}
    return {"instructions": ins, "cycles": cyc, "note": None}


def copy_source_tree(src: Path, dst: Path) -> None:
    def ignore(directory: str, names: list[str]) -> set[str]:
        return {n for n in names if n in {"build", "__pycache__", ".git"} or n.endswith((".o", ".exe", ".obj"))}
    shutil.copytree(src, dst, ignore=ignore)


def compile_chemical_arm(bench: dict, bench_dir: Path, work: Path, compiler: str | None,
                         extra_flags: list[str], self_test: bool) -> dict:
    cfg = bench.get("chemical", {})
    language = cfg.get("language", "chemical")
    src_dir_name = cfg.get("source_dir", "chemical")
    src_dir = bench_dir / src_dir_name
    dst_dir = work / "chem_src"
    copy_source_tree(src_dir, dst_dir)
    entry_rel = str(cfg.get("entry", f"{src_dir_name}/chemical.mod"))
    prefix = src_dir_name.rstrip("/") + "/"
    if entry_rel.startswith(prefix):
        entry_rel = entry_rel[len(prefix):]
    entry = dst_dir / entry_rel
    binary = work / "chemical.bin"
    flags = list(cfg.get("flags", [])) + list(extra_flags)
    if language == "c":
        cc = compiler
        if not cc:
            return {"ok": False, "error": "no C compiler for self-test chemical arm"}
        source_rel = cfg.get("source", f"{src_dir_name}/main.c")
        if source_rel.startswith(prefix):
            source_rel = source_rel[len(prefix):]
        cmd = [cc, str(dst_dir / source_rel), "-o", str(binary)] + flags
    else:
        if not compiler:
            return {"ok": False, "error": "chemical compiler not found"}
        mode = cfg.get("mode", "release_fast")
        cmd = [compiler, str(entry), "-o", str(binary), "--mode", mode] + flags
    t0 = time.perf_counter()
    res = run_cmd(cmd, timeout=180, cwd=work)
    compile_ms = round((time.perf_counter() - t0) * 1000.0, 3)
    if res["returncode"] != 0 or not binary.exists():
        return {
            "ok": False, "error": f"compile failed rc={res['returncode']}: {_first_line(res['stderr']) or _first_line(res['stdout'])}",
            "command": shlex.join([str(x) for x in cmd]), "compile_ms": compile_ms,
            "log_tail": (res["stdout"] + "\n" + res["stderr"])[-4000:],
        }
    return {"ok": True, "binary": binary, "command": shlex.join([str(x) for x in cmd]),
            "compile_ms": compile_ms, "compiler": cmd[0], "log_tail": (res["stdout"] + "\n" + res["stderr"])[-1000:]}


def compile_rival_arm(bench: dict, bench_dir: Path, work: Path, compiler: str | None,
                      extra_flags: list[str]) -> dict:
    cfg = bench.get("rival", {})
    if not compiler:
        return {"ok": False, "error": "rival compiler not found (missing rival = unavailable, never zero)"}
    src_dir_name = cfg.get("source_dir", "c")
    src_dir = bench_dir / src_dir_name
    dst_dir = work / "rival_src"
    copy_source_tree(src_dir, dst_dir)
    source_rel = str(cfg.get("source", f"{src_dir_name}/main.c"))
    prefix = src_dir_name.rstrip("/") + "/"
    if source_rel.startswith(prefix):
        source_rel = source_rel[len(prefix):]
    source = dst_dir / source_rel
    binary = work / "rival.bin"
    flags = list(cfg.get("flags", [])) + list(extra_flags)
    cmd = [compiler, str(source), "-o", str(binary)] + flags
    t0 = time.perf_counter()
    res = run_cmd(cmd, timeout=180, cwd=work)
    compile_ms = round((time.perf_counter() - t0) * 1000.0, 3)
    if res["returncode"] != 0 or not binary.exists():
        return {
            "ok": False, "error": f"rival compile failed rc={res['returncode']}: {_first_line(res['stderr']) or _first_line(res['stdout'])}",
            "command": shlex.join([str(x) for x in cmd]), "compile_ms": compile_ms,
            "log_tail": (res["stdout"] + "\n" + res["stderr"])[-4000:],
        }
    return {"ok": True, "binary": binary, "command": shlex.join([str(x) for x in cmd]),
            "compile_ms": compile_ms, "compiler": cmd[0], "log_tail": (res["stdout"] + "\n" + res["stderr"])[-1000:]}


def strip_size(binary: Path, work: Path) -> tuple[int, int]:
    original = binary.stat().st_size
    strip_bin = shutil.which("strip")
    if not strip_bin:
        return original, original
    dst = work / (binary.name + ".stripped")
    shutil.copy2(binary, dst)
    res = run_cmd([strip_bin, "--strip-all", str(dst)], timeout=30)
    if res["returncode"] == 0 and dst.exists():
        return dst.stat().st_size, original
    return original, original


def generate_order(runs: int, order: str, seed: int) -> list[str]:
    """Return a balanced sequence of 2*runs arm labels."""
    total = 2 * runs
    if order == "random":
        seq = ["chemical"] * runs + ["rival"] * runs
        rng = random.Random(seed)
        rng.shuffle(seq)
        return seq
    # ABBA/BAAB alternating blocks; balanced for odd runs too.
    patterns = ["ABBA", "BAAB"]
    seq: list[str] = []
    idx = 0
    while len(seq) < total:
        pat = patterns[idx % 2]
        for tok in pat:
            if len(seq) < total:
                seq.append("chemical" if tok == "A" else "rival")
        idx += 1
    # If an odd trailing block caused imbalance, swap the final token if needed.
    if seq.count("chemical") != seq.count("rival"):
        # total is even; with balanced 4-blocks the only imbalance is in a
        # 2-token tail. Ensure the tail has one of each.
        if seq[-1] == seq[-2]:
            seq[-1] = "rival" if seq[-1] == "chemical" else "chemical"
    return seq


def git_commit_info(base_arg: str | None) -> dict:
    git = shutil.which("git")
    head = "unknown"
    dirty = False
    if git and (REPO_ROOT / ".git").exists():
        res = run_cmd([git, "rev-parse", "HEAD"], cwd=REPO_ROOT, timeout=10)
        if res["returncode"] == 0:
            head = res["stdout"].strip()
        st = run_cmd([git, "status", "--porcelain"], cwd=REPO_ROOT, timeout=10)
        dirty = bool(st["stdout"].strip()) if st["returncode"] == 0 else False
    base = base_arg if base_arg is not None else head
    return {"base": base, "head": head, "head_dirty": dirty}


def resolve_default_chemical_compiler() -> str | None:
    env = os.environ.get("CHEMICAL_COMPILER")
    if env and Path(env).exists():
        return env
    candidates = [
        REPO_ROOT / "cmake-build-debug" / "TCCCompiler",
        REPO_ROOT / "cmake-build-release" / "TCCCompiler",
        REPO_ROOT / "cmake-build-debug" / "Compiler",
    ]
    for c in candidates:
        if c.exists():
            return str(c)
    for name in ("TCCCompiler", "chemical"):
        w = shutil.which(name)
        if w:
            return w
    return None


def resolve_rival_compiler(requested: str | None, bench: dict) -> dict:
    name = requested or bench.get("rival", {}).get("compiler", "clang")
    base = Path(name).name
    if base in ("clang", "clang-23", "clang-21"):
        pinned = resolve_pinned_clang23()
        if pinned.get("available") and pinned.get("pinned_match"):
            return {"name": "clang-23", "path": pinned["path"], "version": pinned["version"],
                    "sha256": pinned["sha256"], "available": True, "pinned_match": True,
                    "pinned": "clang-23", "pinned_version": pinned.get("expected_version"),
                    "version_output": pinned.get("version_output")}
        if base == "clang-23":
            return {"name": "clang-23", "path": None, "version": None, "sha256": None,
                    "available": False, "pinned_match": False, "pinned": "clang-23",
                    "reason": pinned.get("reason") or "pinned clang-23 unavailable"}
        candidates = ["clang-21", "clang"] if base == "clang" else [name, "clang"]
    elif base == "gcc":
        candidates = [name, "gcc", "cc"]
    else:
        candidates = [name]
    if requested and Path(requested).exists() and base not in ("clang", "clang-23", "clang-21"):
        candidates.insert(0, requested)
    for cand in candidates:
        path = cand if Path(cand).exists() else shutil.which(cand)
        if path:
            ver = tool_version(path, ["--version"])
            sha = sha256_file(Path(path))
            pinned = resolve_pinned_clang23()
            pinned_match = bool(
                pinned.get("available") and pinned.get("sha256") == sha and "clang-23" in base
            )
            return {"name": base, "path": path, "version": ver,
                    "sha256": sha, "available": True, "pinned_match": pinned_match,
                    "pinned": "clang-23" if pinned_match else "unpinned-host-fallback",
                    "version_output": _first_line(run_cmd([path, "--version"], timeout=10).get("stdout", ""))}
    return {"name": base, "path": None, "version": None, "sha256": None,
            "available": False, "pinned_match": False,
            "reason": f"rival compiler {name!r} not found"}


def make_pins_receipt_dict() -> dict:
    """Relevant pinned versions recorded in every receipt (unknown = unavailable)."""
    try:
        pins = load_toml(PINS_PATH)
    except Exception:
        return {"pins_file": "bench/competitive/pins.toml", "pins_sha256": None}
    return {
        "pins_file": str(PINS_PATH),
        "pins_sha256": sha256_file(PINS_PATH),
        "blood_pinned": pins.get("rivals", {}).get("blood", {}).get("pinned_version"),
        "goose_pinned": pins.get("rivals", {}).get("goose", {}).get("pinned_version"),
        "go_pinned": pins.get("rivals", {}).get("go", {}).get("pinned_version"),
        "clang_claim_grade": pins.get("compilers", {}).get("clang-23", {}).get("pinned_version"),
        "clang_claim_grade_path": pins.get("compilers", {}).get("clang-23", {}).get("path"),
        "clang_claim_grade_sha256": pins.get("compilers", {}).get("clang-23", {}).get("sha256"),
        "rust_cargo_pinned": pins.get("compilers", {}).get("rust-cargo", {}).get("pinned_version"),
        "rustc_pinned_path": (pins.get("compilers", {}).get("rust-cargo", {}).get("rustc") or {}).get("path"),
        "cargo_pinned_path": (pins.get("compilers", {}).get("rust-cargo", {}).get("cargo") or {}).get("path"),
        "bend": "excluded-design-only",
    }


def make_scope(bench: dict) -> dict:
    cfg = bench.get("scope", {})
    return {
        "process_included": bool(cfg.get("process_included", True)),
        "single_threaded": bool(cfg.get("single_threaded", True)),
        "allocator": cfg.get("allocator", "glibc"),
        "linker": cfg.get("linker", "system"),
        "fma": cfg.get("fma", "off"),
        "notes": cfg.get("notes"),
    }


def make_safety_source(base_dir: Path, bench: dict, bench_dir: Path) -> dict:
    chem_cfg = bench.get("chemical", {})
    src_dir = bench_dir / chem_cfg.get("source_dir", "chemical")
    explicit = chem_cfg.get("source_files")
    files = collect_source_files(src_dir, explicit) if src_dir.exists() else []
    audit = audit_source_files(bench_dir, files)
    # Rival source audit is recorded separately (C is not the safe tier).
    rival_cfg = bench.get("rival", {})
    r_src_dir = bench_dir / rival_cfg.get("source_dir", "c")
    r_files = collect_source_files(r_src_dir, rival_cfg.get("source_files")) if r_src_dir.exists() else []
    rival_audit = audit_source_files(bench_dir, r_files)
    return {
        "tier_unsafe_tokens": audit["unsafe_tokens"],
        "unsafe_tokens": audit["unsafe_tokens"],
        "ffi_tokens": audit["ffi_tokens"],
        "raw_tokens": audit["raw_tokens"],
        "asm_tokens": audit["asm_tokens"],
        "source_audit": audit,
        "rival_source_audit": rival_audit,
    }


def write_receipt(out_dir: Path, suite: str, workload: str, receipt: dict) -> Path:
    filename = f"{suite}-{workload}.json"
    receipt.setdefault("artifacts", {})["receipt_path"] = filename
    path = out_dir / filename
    dump_json(path, receipt)
    return path


def make_base_receipt(args, bench: dict, bench_dir: Path, suite: str, workload: str,
                      tier: str, self_test: bool, status: str) -> dict:
    env = host_environment()
    commit = git_commit_info(args.base)
    chem_cfg = bench.get("chemical", {})
    rival_cfg = bench.get("rival", {})
    flags = {
        "chemical": ([] if not chem_cfg else
                     ([f"--mode {chem_cfg.get('mode', 'release_fast')}"] + list(chem_cfg.get("flags", [])))),
        "rival": list(rival_cfg.get("flags", [])),
        "overflow_policy": chem_cfg.get("overflow_policy", "legacy-release-wrap (release_fast default unchecked; opt-in checked profile not wired)"),
        "runtime": "none",
    }
    scope = make_scope(bench)
    safety = make_safety_source(bench_dir, bench, bench_dir)
    safety.update({
        "compiler_safety_audit": {
            "available": False, "unsafe_ops": None, "raw_ptr_ops": None,
            "ffi_in_bench_source": None,
            "note": "source token scan executed; compiler --safety-report JSON hook not enabled for this run",
        },
        "negative_tests": {"suite": "negative", "passed": None, "count": None,
                           "note": "paired negative/safety suites are correctness gates; record suite run in release/PR evidence"},
        "sanitizers": [],
        "runtime_audit": None,
    })
    labels = [tier]
    if tier == "exploratory":
        labels.append("exploratory")
    if self_test:
        labels.append("self-test")
    labels.append("not-a-claim")
    target_preview = evaluate_targets(load_json(args.targets or DEFAULT_TARGETS), suite, workload, None, None, tier, status)
    return {
        "schema": SCHEMA_ID,
        "suite": suite,
        "workload": workload,
        "variant": getattr(args, "variant", None),
        "tier": tier,
        "status": status,
        "labels": sorted(set(labels)),
        "self_test": self_test,
        "chemical_version": "self-test" if self_test else "unknown",
        "commit": commit,
        "compiler": {
            "binary_sha256": None, "tcc_sha256": None, "llvm_sha256": None,
            "path": None, "version": None, "kind": "self-test-c" if self_test else "unknown",
        },
        "rivals": [],
        "pins": make_pins_receipt_dict(),
        "flags": flags,
        "scope": scope,
        "source_sha256": {
            "chemical": sha256_tree(bench_dir / chem_cfg.get("source_dir", "chemical")) if (bench_dir / chem_cfg.get("source_dir", "chemical")).exists() else sha256_text("unavailable"),
            "rival": sha256_tree(bench_dir / rival_cfg.get("source_dir", "c")) if (bench_dir / rival_cfg.get("source_dir", "c")).exists() else sha256_text("unavailable"),
            "workload_inputs": sha256_tree(bench_dir, ignore_names={"build"}) if bench_dir.exists() else sha256_text("unavailable"),
        },
        "environment": env,
        "config": {
            "runs": int(bench.get("runs", 0)),
            "warmup": int(bench.get("warmup", 0)),
            "order": str(bench.get("order", "ABBA")),
            "executed_order": [],
            "pinned": False,
            "cpu_pin": None,
            "pin_mechanism": None,
            "max_load_1m": float(args.max_load if getattr(args, "max_load", None) is not None else bench.get("max_load_1m", 0.5)),
            "load_1m_observed_max": env["load_1m_max"],
            "load_ok": env["load_1m_max"] <= float(args.max_load if getattr(args, "max_load", None) is not None else bench.get("max_load_1m", 0.5)),
            "random_seed": None,
            "aa_runs": 0,
        },
        "parity": {
            "ok": False, "mode": str(bench.get("parity", {}).get("mode", "stdout_sha256")),
            "stdout_sha256": None, "rival_stdout_sha256": None,
            "expected_sha256": bench.get("parity", {}).get("expected_sha256"),
            "size_bytes": None, "max_diff": None, "scrub": {}, "reason": None,
        },
        "measurements": {"chemical": None, "rival": None},
        "ratio": None,
        "aa_control": None,
        "safety": safety,
        "target_evaluation": target_preview,
        "claim": {
            "kind": "self-test" if self_test else (getattr(args, "claim", None) or bench.get("claim_kind") or "perf"),
            "targets_met": None, "claimed": False, "losses": [],
        },
        "artifacts": {
            "raw_runs": None, "raw_runs_sha256": None, "commands": [],
            "receipt_path": f"{suite}-{workload}.json", "generated_at": now_iso(),
            "schema_sha256": sha256_file(SCHEMA_PATH),
            "harness_sha256": sha256_file(Path(__file__)),
        },
        "unavailable": None,
    }


def _compiler_info_for_receipt(compiler_path: str | None, self_test: bool) -> dict:
    if not compiler_path:
        return {"binary_sha256": None, "tcc_sha256": None, "llvm_sha256": None,
                "path": None, "version": None, "kind": "unknown"}
    p = Path(compiler_path)
    sha = sha256_file(p)
    ver = tool_version(str(p), ["--version"]) if p.exists() else None
    return {
        "binary_sha256": sha,
        "tcc_sha256": sha if "TCCCompiler" in p.name else None,
        "llvm_sha256": sha if p.name == "Compiler" else None,
        "path": str(p),
        "version": ver,
        "kind": "self-test-c" if self_test else ("tcc" if "TCCCompiler" in p.name else "llvm"),
    }


def _rival_entry(rival: dict, bench: dict, extra_flags: list[str]) -> dict:
    pinned = str(bench.get("rival", {}).get("pinned", "clang-23"))
    if "pinned_match" in rival:
        pinned_match = bool(rival.get("pinned_match"))
    else:
        pinned_match = bool(
            rival.get("version") and pinned and pinned not in ("not-a-rival-reference",)
            and pinned.replace("clang-", "") in str(rival.get("version"))
        )
    return {
        "name": rival.get("name") or "rival",
        "version": rival.get("version") or "unavailable",
        "version_output": rival.get("version_output"),
        "pinned": pinned,
        "pinned_match": pinned_match,
        "compiler_sha256": rival.get("sha256"),
        "path": rival.get("path"),
        "flags": list(bench.get("rival", {}).get("flags", [])) + list(extra_flags),
    }


# ---------------------------------------------------------------------------
# Command: run
# ---------------------------------------------------------------------------
def cmd_run(args) -> int:
    bench_dir = Path(args.bench_dir) if getattr(args, "bench_dir", None) else (SUITES_DIR / args.suite / args.workload)
    bench_toml = bench_dir / "bench.toml"
    if not bench_toml.exists():
        print(f"bench-prove run: missing bench config: {bench_toml}", file=sys.stderr)
        return 2
    bench = load_toml(bench_toml)
    bench_dir = bench_dir.resolve()
    suite = str(bench.get("suite", args.suite))
    workload = str(bench.get("workload", args.workload))
    tier = args.tier or str(bench.get("tier", "exploratory"))
    self_test = bool(args.self_test or bench.get("self_test", False))
    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    targets_path = Path(args.targets).resolve() if getattr(args, "targets", None) else DEFAULT_TARGETS
    args.targets = str(targets_path)
    extra_chem_flags = list(args.chemical_flag or [])
    extra_rival_flags = list(args.rival_flag or [])

    base = make_base_receipt(args, bench, bench_dir, suite, workload, tier, self_test,
                             "unavailable" if (bench.get("placeholder") or bench.get("unavailable_reason")) else "ok")

    # Placeholder/unavailable bench config (e.g., checked-overflow before P0.5).
    if bench.get("placeholder") or bench.get("unavailable_reason") or args.placeholder:
        reason = str(bench.get("unavailable_reason") or args.placeholder_reason or "placeholder benchmark config; not implemented yet")
        base["status"] = "unavailable"
        base["parity"]["reason"] = reason
        base["unavailable"] = {
            "reason": reason,
            "probe": bench.get("probe", None),
            "minimum_install": list(bench.get("minimum_install", bench.get("prerequisites", []))),
            "placeholder": True,
        }
        base["claim"]["losses"] = [f"unavailable: {reason}"]
        base["labels"] = sorted(set(base["labels"] + ["unavailable"]))
        base["target_evaluation"] = evaluate_targets(load_json(targets_path), suite, workload, None, None, tier, "unavailable")
        path = write_receipt(out_dir, suite, workload, base)
        print(f"bench-prove run: UNAVAILABLE ({reason}) -> {path}")
        return 0

    # Resolve compilers.
    rival_req = args.rival_cc or bench.get("rival", {}).get("compiler", "clang")
    rival = resolve_rival_compiler(rival_req, bench)
    if self_test:
        chem_compiler = rival.get("path") or shutil.which("gcc") or shutil.which("clang")
    else:
        chem_compiler = args.chemical_compiler or resolve_default_chemical_compiler()
    if not chem_compiler or not Path(chem_compiler).exists():
        reason = "chemical compiler not found (build with ./scripts/build.sh --tcc or pass --chemical-compiler)"
        base["status"] = "unavailable"
        base["parity"]["reason"] = reason
        base["unavailable"] = {"reason": reason, "probe": "TCCCompiler/Compiler lookup",
                               "minimum_install": ["./scripts/build.sh --tcc"], "placeholder": False}
        base["claim"]["losses"] = [reason]
        base["labels"] = sorted(set(base["labels"] + ["unavailable"]))
        base["compiler"] = _compiler_info_for_receipt(None, self_test)
        path = write_receipt(out_dir, suite, workload, base)
        print(f"bench-prove run: UNAVAILABLE ({reason}) -> {path}", file=sys.stderr)
        return 0
    if not rival.get("available"):
        reason = f"rival compiler '{rival_req}' unavailable: missing rival is unavailable, never zero"
        base["status"] = "unavailable"
        base["parity"]["reason"] = reason
        base["unavailable"] = {"reason": reason, "probe": f"which {rival_req}",
                               "minimum_install": ["Install pinned rival compiler (see bench/competitive/pins.toml) and re-run."],
                               "placeholder": False}
        base["claim"]["losses"] = [reason]
        base["labels"] = sorted(set(base["labels"] + ["unavailable"]))
        base["compiler"] = _compiler_info_for_receipt(chem_compiler, self_test)
        path = write_receipt(out_dir, suite, workload, base)
        print(f"bench-prove run: UNAVAILABLE ({reason}) -> {path}", file=sys.stderr)
        return 0

    base["compiler"] = _compiler_info_for_receipt(chem_compiler, self_test)
    if self_test:
        base["chemical_version"] = "self-test"
    else:
        ver = base["compiler"].get("version") or "unknown"
        base["chemical_version"] = ver if ver != "unknown" else "unknown"
    base["rivals"] = [_rival_entry(rival, bench, extra_rival_flags)]

    work = Path(tempfile.mkdtemp(prefix=f"chemical-bench-{suite}-{workload}-"))
    try:
        chem_build = compile_chemical_arm(bench, bench_dir, work, chem_compiler, extra_chem_flags, self_test)
        rival_build = compile_rival_arm(bench, bench_dir, work, rival["path"], extra_rival_flags)
        if not chem_build["ok"] or not rival_build["ok"]:
            reasons = []
            if not chem_build["ok"]:
                reasons.append("chemical: " + chem_build.get("error", "compile failed"))
            if not rival_build["ok"]:
                reasons.append("rival: " + rival_build.get("error", "compile failed"))
            reason = "; ".join(reasons)
            base["status"] = "error"
            base["parity"]["reason"] = reason
            base["error"] = {"stage": "compile", "detail": reason,
                             "chemical_log_tail": chem_build.get("log_tail"),
                             "rival_log_tail": rival_build.get("log_tail")}
            base["claim"]["losses"] = [reason]
            base["artifacts"]["commands"] = [c for c in (chem_build.get("command"), rival_build.get("command")) if c]
            base["labels"] = sorted(set(base["labels"] + ["error"]))
            path = write_receipt(out_dir, suite, workload, base)
            print(f"bench-prove run: ERROR compile failed: {reason} -> {path}", file=sys.stderr)
            return 3

        chem_bin: Path = chem_build["binary"]
        rival_bin: Path = rival_build["binary"]
        chem_stripped, chem_orig = strip_size(chem_bin, work)
        rival_stripped, rival_orig = strip_size(rival_bin, work)
        base["artifacts"]["commands"] = [chem_build["command"], rival_build["command"]]

        # Source token audit + zero-runtime audit.
        safety = base["safety"]
        allow_pthread = bool(args.allow_pthread or bench.get("explicit_threads", False))
        base["flags"]["allow_pthread"] = allow_pthread
        base["flags"]["explicit_threads_declared"] = bool(bench.get("explicit_threads", False))
        if allow_pthread:
            base["scope"]["pthread_policy"] = "allowed-explicitly (--allow-pthread or bench explicit_threads=true)"
        rta = audit_runtime_binary(chem_bin, allow_pthread=allow_pthread)
        safety["runtime_audit"] = rta
        safety["rival_runtime_audit"] = audit_runtime_binary(rival_bin, allow_pthread=True)

        # Parity preflight + scrub hook BEFORE timing.
        parity_cfg = bench.get("parity", {})
        scrub_pairs = list(parity_cfg.get("scrub_env", []) or []) + list(args.scrub_env or [])
        scrub_env = {}
        for item in scrub_pairs:
            if "=" in str(item):
                k, v = str(item).split("=", 1)
                scrub_env[k] = v
        expected = parity_cfg.get("expected_sha256")
        expected_file = parity_cfg.get("expected_stdout_file")
        if not expected and expected_file:
            ef = bench_dir / expected_file
            if ef.exists():
                expected = sha256_file(ef)
        parity_mode = parity_cfg.get("mode", "stdout_sha256")
        if scrub_env:
            pre_chem = measure_once(chem_bin, [], env=scrub_env, cpu=None, timeout=120)
            pre_rival = measure_once(rival_bin, [], env=scrub_env, cpu=None, timeout=120)
            scrub_info = {
                "applied": True, "env": scrub_env,
                "chemical_exit_code": pre_chem["exit_code"],
                "rival_exit_code": pre_rival["exit_code"],
                "chemical_stdout_sha256": pre_chem["stdout_sha256"],
                "rival_stdout_sha256": pre_rival["stdout_sha256"],
            }
        else:
            pre_chem = measure_once(chem_bin, [], env=None, cpu=None, timeout=120)
            pre_rival = measure_once(rival_bin, [], env=None, cpu=None, timeout=120)
            scrub_info = {"applied": False, "env": {},
                          "chemical_exit_code": pre_chem["exit_code"],
                          "rival_exit_code": pre_rival["exit_code"],
                          "chemical_stdout_sha256": pre_chem["stdout_sha256"],
                          "rival_stdout_sha256": pre_rival["stdout_sha256"]}
        parity_ok = (
            pre_chem["exit_code"] == 0 and pre_rival["exit_code"] == 0
            and pre_chem["stdout_sha256"] == pre_rival["stdout_sha256"]
            and (not expected or pre_chem["stdout_sha256"] == expected)
            and not pre_chem["timed_out"] and not pre_rival["timed_out"]
        )
        parity_reason = None
        if not parity_ok:
            if pre_chem["exit_code"] != 0 or pre_rival["exit_code"] != 0:
                parity_reason = f"nonzero exit code chemical={pre_chem['exit_code']} rival={pre_rival['exit_code']}"
            elif pre_chem["stdout_sha256"] != pre_rival["stdout_sha256"]:
                parity_reason = "stdout digest differs between chemical and rival"
            elif expected and pre_chem["stdout_sha256"] != expected:
                parity_reason = "stdout digest does not match bench.toml expected_sha256"
            else:
                parity_reason = "timeout during parity preflight"
        base["parity"] = {
            "ok": parity_ok,
            "mode": parity_mode,
            "stdout_sha256": pre_chem["stdout_sha256"],
            "rival_stdout_sha256": pre_rival["stdout_sha256"],
            "expected_sha256": expected,
            "size_bytes": pre_chem["stdout_bytes"],
            "max_diff": None,
            "scrub": scrub_info,
            "reason": parity_reason,
        }
        if not parity_ok:
            base["status"] = "error"
            base["error"] = {"stage": "parity", "detail": parity_reason}
            base["claim"]["losses"] = [f"parity failed: {parity_reason}"]
            base["labels"] = sorted(set(base["labels"] + ["error"]))
            base["artifacts"]["raw_runs"] = None
            # Do NOT time on parity mismatch.
            path = write_receipt(out_dir, suite, workload, base)
            print(f"bench-prove run: ERROR parity failed: {parity_reason} -> {path}", file=sys.stderr)
            return 3

        # Timing configuration.
        runs = args.runs if args.runs is not None else int(bench.get("runs", 10))
        warmup = args.warmup if args.warmup is not None else int(bench.get("warmup", 3))
        order = args.order or str(bench.get("order", "ABBA"))
        if order not in ("ABBA", "random"):
            print(f"bench-prove run: invalid --order {order}", file=sys.stderr)
            return 2
        seed = args.seed if args.seed is not None else int.from_bytes(os.urandom(4), "big")
        max_load = float(args.max_load if args.max_load is not None else bench.get("max_load_1m", 0.5))
        allowed_cpus = sorted(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else list(range(os.cpu_count() or 1))
        if args.no_pin or not allowed_cpus:
            cpu_pin = None
            pin_mechanism = None
        elif args.cpu is not None:
            cpu_pin = int(args.cpu)
            pin_mechanism = "sched_setaffinity" if hasattr(os, "sched_setaffinity") else None
        else:
            cpu_pin = allowed_cpus[-1]
            pin_mechanism = "sched_setaffinity" if hasattr(os, "sched_setaffinity") else None
        load_start = read_load1()
        load_samples = [load_start]
        executed_order = generate_order(runs, order, seed)

        # Warmup (not timed into samples).
        warmup_runs = 0
        for _ in range(max(0, warmup)):
            measure_once(chem_bin, [], env=None, cpu=cpu_pin, timeout=120)
            measure_once(rival_bin, [], env=None, cpu=cpu_pin, timeout=120)
            warmup_runs += 2

        chem_samples: list[float] = []
        rival_samples: list[float] = []
        chem_runs: list[dict] = []
        rival_runs: list[dict] = []
        run_error = None
        for idx, arm in enumerate(executed_order):
            target_bin = chem_bin if arm == "chemical" else rival_bin
            r = measure_once(target_bin, [], env=None, cpu=cpu_pin, timeout=120)
            expected_hash = base["parity"]["stdout_sha256"]
            if r["exit_code"] != 0 or r["stdout_sha256"] != expected_hash or r["timed_out"]:
                run_error = (f"measured run {idx} ({arm}) diverged: exit={r['exit_code']} "
                             f"digest_match={r['stdout_sha256'] == expected_hash} timed_out={r['timed_out']}")
                break
            entry = {"order_index": idx, "arm": arm, "wall_ms": r["wall_ms"],
                     "maxrss_kb": r["maxrss_kb"], "exit_code": r["exit_code"],
                     "rss_method": r.get("rss_method")}
            if arm == "chemical":
                chem_samples.append(r["wall_ms"])
                chem_runs.append(entry)
            else:
                rival_samples.append(r["wall_ms"])
                rival_runs.append(entry)
            load_samples.append(read_load1())
        load_end = read_load1()
        load_samples.append(load_end)
        if run_error:
            base["status"] = "error"
            base["error"] = {"stage": "timing", "detail": run_error}
            base["claim"]["losses"] = [run_error]
            base["labels"] = sorted(set(base["labels"] + ["error"]))
            path = write_receipt(out_dir, suite, workload, base)
            print(f"bench-prove run: ERROR {run_error} -> {path}", file=sys.stderr)
            return 3

        # A/A control (two copies of the same chemical binary, interleaved).
        aa_runs = args.aa_runs if args.aa_runs is not None else runs
        aa_ok = False
        aa_ratio = None
        aa_ci = None
        aa_median_a = None
        aa_median_b = None
        aa_samples_a: list[float] = []
        aa_samples_b: list[float] = []
        if not args.skip_aa and aa_runs >= 2:
            aa_a = work / "aa_a.bin"
            aa_b = work / "aa_b.bin"
            shutil.copy2(chem_bin, aa_a)
            shutil.copy2(chem_bin, aa_b)
            aa_order = generate_order(aa_runs, order, seed ^ 0x5A5A5A5A)
            for _ in range(min(max(0, warmup), 3)):
                measure_once(aa_a, [], env=None, cpu=cpu_pin, timeout=120)
                measure_once(aa_b, [], env=None, cpu=cpu_pin, timeout=120)
            aa_details = []
            for idx, arm in enumerate(aa_order):
                b = aa_a if arm == "chemical" else aa_b
                r = measure_once(b, [], env=None, cpu=cpu_pin, timeout=120)
                entry = {"order_index": idx, "arm": "A1" if arm == "chemical" else "A2",
                         "wall_ms": r["wall_ms"], "maxrss_kb": r["maxrss_kb"], "exit_code": r["exit_code"]}
                aa_details.append(entry)
                if arm == "chemical":
                    aa_samples_a.append(r["wall_ms"])
                else:
                    aa_samples_b.append(r["wall_ms"])
            aa_stats = ratio_stats(aa_samples_a, aa_samples_b)
            aa_ratio = aa_stats["median"]
            aa_ci = aa_stats["ci95"]
            aa_median_a = statistics.median(aa_samples_a) if aa_samples_a else 0.0
            aa_median_b = statistics.median(aa_samples_b) if aa_samples_b else 0.0
            aa_ok = (bool(aa_samples_a) and bool(aa_samples_b)
                     and aa_ci[0] <= 1.0 <= aa_ci[1]
                     and 0.9 <= (aa_ratio or 0.0) <= 1.1)
        base["aa_control"] = {
            "ok": bool(aa_ok),
            "ratio": aa_ratio,
            "ci95": aa_ci,
            "runs": aa_runs,
            "median_a_ms": round(aa_median_a, 6) if aa_median_a is not None else None,
            "median_b_ms": round(aa_median_b, 6) if aa_median_b is not None else None,
            "samples_a_ms": aa_samples_a,
            "samples_b_ms": aa_samples_b,
            "order": "ABBA" if order == "ABBA" else "random",
            "note": None if aa_ok else "A/A control did not pass; receipt cannot support a claim",
        }

        # Perf counters (optional; null if unavailable/denied).
        perf_requested = args.perf != "off"
        perf_chem = {"instructions": None, "cycles": None, "note": "perf disabled"}
        perf_rival = {"instructions": None, "cycles": None, "note": "perf disabled"}
        if perf_requested:
            if args.perf == "on" or probe_perf().get("available"):
                perf_chem = perf_count(chem_bin, [])
                perf_rival = perf_count(rival_bin, [])
            else:
                probe = probe_perf()
                perf_chem = {"instructions": None, "cycles": None, "note": probe.get("reason") or "perf unavailable"}
                perf_rival = {"instructions": None, "cycles": None, "note": probe.get("reason") or "perf unavailable"}

        chem_stats = summarize_samples(chem_samples)
        rival_stats = summarize_samples(rival_samples)
        ratio_est = ratio_stats(chem_samples, rival_samples)
        verdict = derive_verdict(ratio_est["ci95"], True)

        def measurement_obj(samples: list[float], runs_detail: list[dict], stats: dict,
                            stripped_bytes: int, binary_bytes: int, compile_ms: float | None,
                            perf: dict) -> dict:
            rss_kb = [r["maxrss_kb"] for r in runs_detail if r.get("maxrss_kb", 0) > 0]
            peak_rss = max(rss_kb) / 1024.0 if rss_kb else 0.0
            med_rss = statistics.median(rss_kb) / 1024.0 if rss_kb else 0.0
            return {
                "samples_ms": samples,
                "median_ms": stats["median_ms"],
                "ci95_ms": stats["ci95_ms"],
                "mad_ms": stats["mad_ms"],
                "instructions": perf.get("instructions"),
                "cycles": perf.get("cycles"),
                "perf_note": perf.get("note"),
                "peak_rss_mib": round(peak_rss, 4),
                "median_rss_mib": round(med_rss, 4),
                "rss_method": next((r.get("rss_method") for r in runs_detail if r.get("rss_method")), None),
                "stripped_bytes": int(stripped_bytes),
                "binary_bytes": int(binary_bytes),
                "compile_ms": compile_ms,
                "sample_details": runs_detail,
            }

        chem_meas = measurement_obj(chem_samples, chem_runs, chem_stats, chem_stripped, chem_orig,
                                    chem_build["compile_ms"], perf_chem)
        rival_meas = measurement_obj(rival_samples, rival_runs, rival_stats, rival_stripped, rival_orig,
                                     rival_build["compile_ms"], perf_rival)
        base["measurements"] = {"chemical": chem_meas, "rival": rival_meas}
        base["ratio"] = {
            "median": ratio_est["median"],
            "ci95": ratio_est["ci95"],
            "verdict": verdict,
            "definition": "chemical_median_ms / rival_median_ms (lower is faster)",
        }
        load_obs_max = max(load_samples) if load_samples else load_start
        base["environment"]["load_1m_max"] = round(load_obs_max, 4)
        base["environment"]["steal_jiffies_end"] = read_steal_jiffies()
        base["config"] = {
            "runs": runs,
            "warmup": warmup,
            "warmup_processes": warmup_runs,
            "order": order,
            "executed_order": executed_order,
            "pinned": cpu_pin is not None,
            "cpu_pin": cpu_pin,
            "pin_mechanism": pin_mechanism,
            "allowed_cpus": allowed_cpus,
            "max_load_1m": max_load,
            "load_1m_observed_max": round(load_obs_max, 4),
            "load_ok": load_obs_max <= max_load + 1e-9,
            "random_seed": seed,
            "aa_runs": aa_runs,
        }
        # Recompute target evaluation with real measurements.
        targets = load_json(targets_path)
        te = evaluate_targets(targets, suite, workload, chem_meas, base["ratio"], tier, "ok")
        base["target_evaluation"] = te
        claim = base["claim"]
        claim["targets_met"] = (te["met"] if (te["evaluated"] and tier != "exploratory" and not self_test) else None)
        losses = []
        for c in te.get("checks", []):
            if not c["met"]:
                losses.append(f"{c['name']} actual={c['actual']} {c['op']} limit={c['limit']} {c.get('unit','')}".strip())
        if not base["aa_control"]["ok"]:
            losses.append("A/A control did not pass")
        if not base["config"]["load_ok"]:
            losses.append(f"load_1m {load_obs_max:.3f} > max_load_1m {max_load}")
        if not base["config"]["pinned"]:
            losses.append("CPU not pinned")
        if base["safety"]["tier_unsafe_tokens"] != 0:
            losses.append(f"unsafe token count {base['safety']['tier_unsafe_tokens']} in safe-tier source")
        if not rta["ok"]:
            losses.append("zero-runtime audit failed: " + "; ".join(rta.get("reasons", [])))
        if tier == "exploratory":
            losses.append("exploratory tier: never a market claim")
        if self_test:
            losses.append("self-test artifact: not a market claim")
        claim["losses"] = losses
        # Success receipt labels.
        labels = [tier]
        if tier == "exploratory":
            labels.append("exploratory")
        if self_test:
            labels.append("self-test")
        labels.append("not-a-claim" if (tier == "exploratory" or self_test) else "claim-candidate")
        base["labels"] = sorted(set(labels))
        base["status"] = "ok"

        # Raw runs retention + hash.
        raw_path = out_dir / "raw" / f"{suite}-{workload}.runs.json"
        raw_doc = {
            "schema": RAW_SCHEMA_ID,
            "suite": suite,
            "workload": workload,
            "generated_at": now_iso(),
            "config": {
                "runs": runs, "warmup": warmup, "order": order,
                "executed_order": executed_order, "random_seed": seed,
                "pinned": cpu_pin is not None, "cpu_pin": cpu_pin,
                "max_load_1m": max_load, "load_1m_observed_max": round(load_obs_max, 4),
                "load_samples": load_samples,
            },
            "parity": base["parity"],
            "chemical": {"samples_ms": chem_samples, "runs": chem_runs},
            "rival": {"samples_ms": rival_samples, "runs": rival_runs},
            "aa_control": {
                "ok": base["aa_control"]["ok"], "samples_a_ms": aa_samples_a,
                "samples_b_ms": aa_samples_b, "ratio": aa_ratio, "ci95": aa_ci,
            },
        }
        dump_json(raw_path, raw_doc)
        base["artifacts"]["raw_runs"] = raw_path.relative_to(out_dir).as_posix()
        base["artifacts"]["raw_runs_sha256"] = sha256_file(raw_path)
        path = write_receipt(out_dir, suite, workload, base)
        summary = {
            "receipt": str(path), "status": "ok", "tier": tier, "self_test": self_test,
            "verdict": verdict, "ratio_median": base["ratio"]["median"],
            "chemical_median_ms": chem_meas["median_ms"], "rival_median_ms": rival_meas["median_ms"],
            "aa_ok": base["aa_control"]["ok"], "target_met": te["met"],
            "unsafe_tokens": base["safety"]["tier_unsafe_tokens"],
            "runtime_audit_ok": rta["ok"],
        }
        print(json.dumps(summary, sort_keys=True))
        return 0
    finally:
        if getattr(args, "keep_work", False):
            print(f"bench-prove run: kept work dir {work}", file=sys.stderr)
        else:
            shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# Command: report
# ---------------------------------------------------------------------------
def load_receipts(receipt_paths: list[str], receipts_dir: str | None) -> list[Path]:
    paths: list[Path] = []
    for p in receipt_paths:
        paths.append(Path(p))
    if receipts_dir:
        d = Path(receipts_dir)
        if d.is_file():
            paths.append(d)
        elif d.exists():
            paths.extend(sorted(d.rglob("*.json")))
    # Skip raw files and schema/targets/bench configs that happen to sit nearby.
    out = []
    for p in paths:
        try:
            data = load_json(p)
        except Exception:
            continue
        if isinstance(data, dict) and data.get("schema") == SCHEMA_ID:
            out.append(p)
    return sorted(set(out))


def render_report(receipts: list[tuple[Path, dict]], targets_path: Path | None,
                  check_current_host: bool = False) -> tuple[str, list[str]]:
    lines = []
    errors = []
    lines.append("# Chemical competitive benchmark report")
    lines.append("")
    lines.append(f"Generated: {now_iso()}  ")
    lines.append("")
    lines.append("> **Evidence policy:** rows are rendered only from validated receipts. "
                 "Exploratory/self-test rows are diagnostic only and are **not** market claims. "
                 "Losses and unavailable rivals are included; unavailable is never zero. "
                 "Bend is excluded from runtime/RSS/binary-size comparisons (zero-runtime rule).")
    lines.append("")
    if not receipts:
        errors.append("no receipts found; refusing to generate an empty report table")
        lines.append("**BLOCKED:** no receipts found.")
        return "\n".join(lines) + "\n", errors
    rows = []
    for path, rec in receipts:
        validation = validate_receipt(path, targets_path=targets_path, check_current_host=check_current_host)
        if not validation["valid"]:
            errors.append(f"{path}: invalid receipt: {'; '.join(validation['errors'])}")
            continue
        suite = rec.get("suite", "?")
        workload = rec.get("workload", "?")
        if str(suite).lower() == "bend":
            errors.append(f"{path}: Bend receipts are excluded from runtime report tables")
            continue
        tier = rec.get("tier")
        status = rec.get("status")
        labels = ",".join(rec.get("labels", []))
        if status != "ok":
            unavail = rec.get("unavailable") or {}
            rows.append([
                suite, workload, tier, status, "-", "-", "-", "-", "-", "-", "-",
                unavail.get("reason", rec.get("error", {}).get("detail", "")),
                path.as_posix(),
            ])
            continue
        chem = rec.get("measurements", {}).get("chemical") or {}
        rival = rec.get("measurements", {}).get("rival") or {}
        ratio = rec.get("ratio") or {}
        te = rec.get("target_evaluation") or {}
        safety = rec.get("safety") or {}
        rta = safety.get("runtime_audit") or {}
        met = te.get("met")
        met_txt = "target met" if met is True else ("target missed (loss)" if met is False else "n/a")
        lines_extra = [
            labels,
        ]
        rows.append([
            suite,
            workload,
            tier,
            "ok",
            f"{chem.get('median_ms')} ms (CI {chem.get('ci95_ms')})",
            f"{rival.get('median_ms')} ms (CI {rival.get('ci95_ms')})",
            f"{ratio.get('median')} ({ratio.get('verdict')})",
            f"RSS {chem.get('peak_rss_mib')} / {rival.get('peak_rss_mib')} MiB",
            f"bin {chem.get('stripped_bytes')} / {rival.get('stripped_bytes')} B",
            f"parity={'ok' if rec.get('parity', {}).get('ok') else 'FAIL'}; AA={'ok' if (rec.get('aa_control') or {}).get('ok') else 'FAIL'}; unsafe={safety.get('tier_unsafe_tokens')}; runtime={'ok' if rta.get('ok') else 'FAIL'}",
            met_txt,
            ",".join(rec.get("claim", {}).get("losses", [])),
            path.as_posix(),
        ])
    header = ["Suite", "Workload", "Tier", "Status", "Chemical median", "Rival median",
              "Ratio (verdict)", "Peak RSS C/R", "Stripped bytes C/R",
              "Gates", "Targets", "Losses / unavailable reason", "Receipt"]
    lines.append("| " + " | ".join(header) + " |")
    lines.append("|" + "|".join(["---"] * len(header)) + "|")
    for r in rows:
        cells = [str(c).replace("|", "\\|").replace("\n", " ") for c in r]
        lines.append("| " + " | ".join(cells) + " |")
    lines.append("")
    lines.append("**What this does and does not claim.** Rows validate to the recorded host/commit/source/flags/scope only. "
                 "Exploratory/self-test/unavailable/error rows award no claim; losses are published, not hidden. "
                 "No universal language-wide speed claim is made. Re-pin and re-measure same-host for any release claim.")
    if errors:
        lines.append("")
        lines.append("## Errors")
        for e in errors:
            lines.append(f"- {e}")
    return "\n".join(lines) + "\n", errors


def cmd_report(args) -> int:
    receipts = load_receipts(args.receipt or [], args.receipts)
    pairs = [(p, load_json(p)) for p in receipts]
    targets_path = Path(args.targets).resolve() if args.targets else DEFAULT_TARGETS
    text, errors = render_report(pairs, targets_path, check_current_host=False)
    out = Path(args.out) if args.out else None
    if args.check:
        if out is None:
            print("bench-prove report --check requires --out <summary.md>", file=sys.stderr)
            return 2
        if errors:
            for e in errors:
                print(f"report error: {e}", file=sys.stderr)
            return 1
        if not out.exists():
            print(f"report --check: missing report file {out}", file=sys.stderr)
            return 1
        existing = out.read_text(encoding="utf-8")
        # The generated timestamp changes every run; compare body without the timestamp line.
        def normalize(s: str) -> str:
            return re.sub(r"^Generated: .*$", "Generated: <timestamp>", s, flags=re.M)
        if normalize(existing) != normalize(text):
            print(f"report --check: {out} is stale; regenerate with run.py report", file=sys.stderr)
            return 1
        print(f"report --check: OK ({len(pairs)} receipt(s), {out})")
        return 0
    if errors:
        for e in errors:
            print(f"report error: {e}", file=sys.stderr)
        print("report: refusing to write a report with invalid/missing evidence", file=sys.stderr)
        return 1
    if out:
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding="utf-8")
        print(f"report: wrote {out} ({len(pairs)} receipt(s))")
    else:
        print(text)
    return 0


# ---------------------------------------------------------------------------
# Command: validate
# ---------------------------------------------------------------------------
def cmd_validate(args) -> int:
    paths = []
    if args.receipt:
        paths = [Path(p) for p in args.receipt]
    elif args.receipts:
        p = Path(args.receipts)
        if p.is_file():
            paths = [p]
        elif p.exists():
            paths = sorted(p.rglob("*.json"))
        else:
            print(f"validate: receipts path not found: {p}", file=sys.stderr)
            return 2
    else:
        print("validate: pass --receipt <file> or --receipts <dir>", file=sys.stderr)
        return 2
    targets_path = Path(args.targets).resolve() if args.targets else DEFAULT_TARGETS
    check_current = args.host_policy == "current"
    any_receipts = 0
    failures = 0
    for p in paths:
        try:
            data = load_json(p)
        except Exception:
            continue
        if not isinstance(data, dict) or data.get("schema") != SCHEMA_ID:
            continue
        any_receipts += 1
        res = validate_receipt(p, targets_path=targets_path, check_current_host=check_current)
        if res["valid"]:
            status = "VALID" if not res["warnings"] else "VALID(warnings)"
            print(f"{status}: {p}")
            for w in res["warnings"]:
                print(f"  warning: {w}")
        else:
            failures += 1
            print(f"INVALID: {p}", file=sys.stderr)
            for e in res["errors"]:
                print(f"  error: {e}", file=sys.stderr)
    if any_receipts == 0:
        print("validate: no receipts found", file=sys.stderr)
        return 1
    if failures:
        print(f"validate: FAILED ({failures}/{any_receipts} invalid)", file=sys.stderr)
        return 1
    print(f"validate: PASSED ({any_receipts} receipt(s))")
    return 0


# ---------------------------------------------------------------------------
# Command: audit-runtime
# ---------------------------------------------------------------------------
def cmd_audit_runtime(args) -> int:
    res = audit_runtime_binary(Path(args.binary), allow_pthread=bool(args.allow_pthread))
    if args.json:
        print(json.dumps(res, indent=2, sort_keys=True))
    else:
        print(f"runtime audit: {args.binary}: {'OK' if res['ok'] else 'FAIL'}")
        print(f"  linked libs: {res['linked_libs']}")
        print(f"  symbols checked: {res['symbols_checked']}")
        print(f"  forbidden symbols: {res['forbidden_runtime_symbols']} (count={res['forbidden_count']})")
        print(f"  forbidden strings: {res['forbidden_strings']}")
        print(f"  unexpected libs: {res['unexpected_libs']}")
        print(f"  allow_pthread: {res['allow_pthread']}")
        for r in res["reasons"]:
            print(f"  reason: {r}")
    return 0 if res["ok"] else 1


# ---------------------------------------------------------------------------
# Command: gate
# ---------------------------------------------------------------------------
def cmd_gate(args) -> int:
    targets_path = Path(args.targets).resolve() if args.targets else DEFAULT_TARGETS
    if not targets_path.exists():
        print(f"gate: targets missing: {targets_path}", file=sys.stderr)
        return 2
    targets = load_json(targets_path)
    scope_requested = getattr(args, "scope", None)
    scope: dict = {}
    if scope_requested:
        if args.all:
            print(f"gate: --scope {scope_requested} cannot be combined with --all (default --all stays the unweakened core-12 gate)", file=sys.stderr)
            return 2
        scope = release_a_scope(targets)
        scope_id = str(scope.get("scope_id", "release-a"))
        if not scope or scope_requested not in (scope_id, scope_id.replace("-", "_")):
            print(f"gate: unknown scope {scope_requested!r} (available: {scope_id if scope else 'none'})", file=sys.stderr)
            return 2
    requested: list[str] = []
    if scope:
        requested.extend(scope.get("gate_suites", []))
        for s in (args.suite or []):
            if s not in requested:
                if s in scope.get("correctness_only_suites", {}):
                    print(f"gate: suite {s!r} is correctness-only in Release A scope (C-reference synthetic fixture); excluded from rival performance claims and the scoped claim gate", file=sys.stderr)
                    return 1
                if s in set(scope.get("out_of_scope_suites", [])) | set(scope.get("excluded_suites", [])):
                    print(f"gate: suite {s!r} is excluded/out-of-scope in Release A scope and can never be claimed", file=sys.stderr)
                    return 1
                if s in scope.get("suite_local_documented_separately", []):
                    print(f"gate: suite {s!r} is suite-local/documented separately and not validated by the shared chemical-bench.v1 gate", file=sys.stderr)
                    return 1
                print(f"gate: suite {s!r} is not a Release A claim suite ({scope.get('claim_suites', [])})", file=sys.stderr)
                return 1
    else:
        if args.all:
            requested.extend(targets.get("core_12_release_gate_suites", []))
        requested.extend(args.suite or [])
    # de-dupe preserving order
    requested = list(dict.fromkeys(requested))
    if not requested:
        print("gate: specify --suite <name> (repeatable) and/or --all; refusing to pass without evidence", file=sys.stderr)
        return 2
    scope_tool_fail = False
    if scope:
        print(f"gate: Release A scope '{scope.get('scope_id', 'release-a')}' (OD-10/OD-11):")
        print(f"  claim suites: {', '.join(scope.get('claim_suites', []))}")
        print(f"  correctness-only (no rival perf claim): {', '.join((scope.get('correctness_only_suites') or {}).keys()) or 'none'}")
        print(f"  out-of-scope/unavailable: {', '.join(scope.get('out_of_scope_suites', [])) or 'none'}")
        print(f"  excluded-design-only: {', '.join(scope.get('excluded_suites', [])) or 'none'}")
        print(f"  suite-local documented separately: {', '.join(scope.get('suite_local_documented_separately', [])) or 'none'}")
        print(f"  unavailable rivals (never zero/never claimed): {', '.join(scope.get('unavailable_rivals', [])) or 'none'}")
        for tool in scope.get("required_toolchains", []):
            res = resolve_scope_toolchain(str(tool))
            ok = bool(res.get("available") and res.get("pinned_match"))
            if ok:
                if tool == "clang-23":
                    print(f"  toolchain {tool}: PASS {res.get('version_output')} sha256={res.get('sha256')} path={res.get('path')}")
                else:
                    print(f"  toolchain {tool}: PASS pinned {res.get('pinned_version')} rustc={((res.get('rustc') or {}).get('version'))} cargo={((res.get('cargo') or {}).get('version'))}")
            else:
                print(f"  toolchain {tool}: FAIL {res.get('reason')}")
                scope_tool_fail = True
    results_dir = Path(args.results).resolve() if args.results else (BENCH_DIR / "results")
    receipt_paths = load_receipts([], str(results_dir) if results_dir.exists() else None)
    # Also accept explicit --receipts dir/file.
    if args.receipts:
        receipt_paths = sorted(set(receipt_paths + load_receipts([], args.receipts)))
    claim_kinds = [c.strip() for c in (args.claim or "").split(",") if c.strip()]
    check_current = args.host_policy == "current"
    by_suite: dict[str, list[tuple[Path, dict]]] = {}
    for p in receipt_paths:
        try:
            data = load_json(p)
        except Exception:
            continue
        if isinstance(data, dict) and data.get("schema") == SCHEMA_ID:
            by_suite.setdefault(str(data.get("suite")), []).append((p, data))

    overall_failures = 0
    print(f"gate: requested suites: {', '.join(requested)}")
    print(f"gate: results dir: {results_dir}; allow_exploratory={args.allow_exploratory}; host_policy={args.host_policy}; claim={claim_kinds or 'any'}")
    for suite in requested:
        entries = by_suite.get(suite, [])
        if not entries:
            print(f"GATE FAIL [{suite}]: no receipts found (missing evidence is never a silent pass)")
            overall_failures += 1
            continue
        accepted_claim = []
        accepted_exploratory = []
        suite_errors = []
        unavailable_only = True
        for p, rec in entries:
            val = validate_receipt(p, targets_path=targets_path, check_current_host=check_current)
            if not val["valid"]:
                suite_errors.append(f"{p}: invalid: {'; '.join(val['errors'][:4])}")
                continue
            if rec.get("status") == "unavailable":
                print(f"GATE NOTE [{suite}]: unavailable receipt {p.name}: {(rec.get('unavailable') or {}).get('reason')}")
                continue
            unavailable_only = False
            # explicit claim-kind filter (only when requested; allow-exploratory still must match if given)
            if claim_kinds and rec.get("claim", {}).get("kind") not in claim_kinds:
                suite_errors.append(f"{p}: claim kind {rec.get('claim', {}).get('kind')!r} not in requested {claim_kinds}")
                continue
            cfg = rec.get("config", {})
            te = rec.get("target_evaluation", {})
            rivals_list = rec.get("rivals") if isinstance(rec.get("rivals"), list) else []
            rival_pinned = any(isinstance(r, dict) and r.get("pinned_match") is True for r in rivals_list)
            scope_errors = []
            if scope:
                if suite not in scope.get("claim_suites", []):
                    scope_errors.append(f"suite {suite} not in Release A claim scope")
                scope_errors.extend(scope_claim_errors(scope, str(suite), rec.get("claim", {}), rivals_list))
                # scope_claim_errors also checks pinned_match; de-dupe below
                scope_errors = list(dict.fromkeys(scope_errors))
            if scope_errors:
                suite_errors.append(f"{p}: out-of-scope/invalid claim: {'; '.join(scope_errors)}")
                continue
            claim_grade_candidate = (
                rec.get("tier") != "exploratory"
                and not rec.get("self_test")
                and not rec.get("commit", {}).get("head_dirty")
                and cfg.get("runs", 0) >= 10
                and cfg.get("warmup", 0) >= 3
                and cfg.get("pinned") is True
                and cfg.get("load_ok") is True
                and rec.get("parity", {}).get("ok") is True
                and bool((rec.get("aa_control") or {}).get("ok"))
                and rec.get("safety", {}).get("tier_unsafe_tokens") == 0
                and bool((rec.get("safety", {}).get("runtime_audit") or {}).get("ok"))
                and rival_pinned
                and te.get("evaluated") is True
                and te.get("met") is True
            )
            if claim_grade_candidate:
                if claim_kinds and claim_kinds == ["perf"] and (rec.get("ratio") or {}).get("verdict") != "faster":
                    suite_errors.append(f"{p}: perf claim requires verdict=faster, got {(rec.get('ratio') or {}).get('verdict')}")
                else:
                    accepted_claim.append(str(p))
            elif args.allow_exploratory:
                accepted_exploratory.append(str(p))
            else:
                reasons = []
                if rec.get("tier") == "exploratory":
                    reasons.append("tier=exploratory")
                if rec.get("self_test"):
                    reasons.append("self_test=true")
                if rec.get("commit", {}).get("head_dirty"):
                    reasons.append("dirty tree")
                if cfg.get("runs", 0) < 10 or cfg.get("warmup", 0) < 3:
                    reasons.append("runs/warmup below claim minimum")
                if not cfg.get("pinned"):
                    reasons.append("CPU not pinned")
                if not cfg.get("load_ok"):
                    reasons.append("load gate failed")
                if not bool((rec.get("aa_control") or {}).get("ok")):
                    reasons.append("A/A failed")
                if not rival_pinned:
                    reasons.append("rival/self arm pinned_match=false")
                if te.get("met") is not True:
                    reasons.append(f"target bar not met/evaluated (met={te.get('met')})")
                suite_errors.append(f"{p}: not claim-grade ({', '.join(reasons) or 'gates unmet'})")
        if accepted_claim:
            print(f"GATE PASS [{suite}]: claim-grade receipt(s): {', '.join(Path(x).name for x in accepted_claim)}")
        elif accepted_exploratory:
            if args.allow_exploratory:
                print(f"GATE PASS-EXPLORATORY [{suite}]: valid exploratory evidence only (--allow-exploratory); NO CLAIM AWARDED: {', '.join(Path(x).name for x in accepted_exploratory)}")
            else:
                print(f"GATE FAIL [{suite}]: exploratory evidence only; no claim-grade receipt and --allow-exploratory not set")
                overall_failures += 1
        else:
            if unavailable_only:
                print(f"GATE FAIL [{suite}]: only unavailable receipts; no measured evidence")
            else:
                print(f"GATE FAIL [{suite}]: no accepted receipt")
            for e in suite_errors:
                print(f"  - {e}")
            overall_failures += 1
            continue
        if suite_errors:
            # Invalid receipts attached to a requested suite fail closed.
            print(f"GATE FAIL [{suite}]: attached receipt(s) invalid or non-claim-grade:")
            for e in suite_errors:
                print(f"  - {e}")
            overall_failures += 1
    if scope_tool_fail:
        print("gate: scope FAILED: required pinned toolchain(s) unavailable or sha/version mismatch (missing tools fail closed)")
        overall_failures += 1
    if overall_failures:
        print(f"gate: FAILED ({overall_failures} requested suite(s)/check(s) without acceptable evidence)")
        return 1
    if scope:
        print("gate: PASSED Release A scoped claim gate (excluded/out-of-scope suites and rivals are NOT claimed)")
    else:
        print("gate: PASSED")
    return 0


# ---------------------------------------------------------------------------
# Command: self-test
# ---------------------------------------------------------------------------
def _self_test_make_bench(root: Path, suite: str, workload: str, c_source: str,
                          extra_toml: str = "", expected_sha: str | None = None,
                          self_test: bool = True) -> Path:
    bench_dir = root / suite / workload
    (bench_dir / "c").mkdir(parents=True, exist_ok=True)
    (bench_dir / "chemical" / "src").mkdir(parents=True, exist_ok=True)
    (bench_dir / "c" / "main.c").write_text(c_source, encoding="utf-8")
    (bench_dir / "chemical" / "main.c").write_text(c_source, encoding="utf-8")
    exp = expected_sha or sha256_text("self-test parity\n")
    bench = f'''schema = "bench-suite.v1"
suite = "{suite}"
workload = "{workload}"
tier = "exploratory"
claim_kind = "self-test"
self_test = {str(self_test).lower()}
runs = 10
warmup = 3
order = "ABBA"
max_load_1m = 1000.0

[scope]
process_included = true
single_threaded = true
allocator = "glibc"
linker = "system"
fma = "off"

[parity]
mode = "stdout_sha256"
expected_sha256 = "{exp}"

[chemical]
language = "c"
source_dir = "chemical"
entry = "chemical/main.c"
source = "chemical/main.c"
compiler = "gcc"
flags = ["-O2"]

[rival]
name = "gcc-selftest"
language = "c"
source_dir = "c"
source = "c/main.c"
compiler = "gcc"
flags = ["-O2"]
pinned = "gcc-selftest"
{extra_toml}
'''
    (bench_dir / "bench.toml").write_text(bench, encoding="utf-8")
    return bench_dir


def cmd_self_test(args) -> int:
    """Positive smoke + negative validator/runtime tests. Writes smoke receipt if --out."""
    import copy

    out_dir = Path(args.out).resolve() if args.out else (BENCH_DIR / "results" / "harness-smoke")
    out_dir.mkdir(parents=True, exist_ok=True)
    negatives: list[tuple[str, bool, str]] = []
    failures: list[str] = []

    def check(name: str, condition: bool, detail: str = "") -> None:
        negatives.append((name, bool(condition), detail))
        print(f"  {'PASS' if condition else 'FAIL'}: {name}" + (f" — {detail}" if detail else ""))
        if not condition:
            failures.append(f"{name}: {detail}")

    print("self-test: 1) schema + stats + audit unit checks")
    schema = load_json(SCHEMA_PATH)
    check("receipt schema loads and declares chemical-bench.v1",
          schema.get("properties", {}).get("schema", {}).get("const") == SCHEMA_ID,
          str(SCHEMA_PATH))
    check("targets.json covers 12 suites + Bend exclusion",
          len(load_json(TARGETS_PATH).get("suites", {})) >= 12
          and load_json(TARGETS_PATH).get("excluded", {}).get("bend", {}).get("runtime_comparison") is False)
    check("pins.toml has Bend excluded and Goose archive sha256",
          load_toml(PINS_PATH).get("rivals", {}).get("bend", {}).get("runtime_comparison") is False
          and len(load_toml(PINS_PATH).get("rivals", {}).get("goose", {}).get("archive", {}).get("sha256", "")) == 64)
    ra_scope = release_a_scope(load_json(TARGETS_PATH))
    ok_scope_errs = scope_claim_errors(ra_scope, "self-build", {"kind": "compile"}, [{"pinned_match": True}])
    json_perf_errs = scope_claim_errors(ra_scope, "json", {"kind": "perf"}, [{"pinned_match": True}])
    goose_errs = scope_claim_errors(ra_scope, "goose", {"kind": "perf"}, [{"pinned_match": True}])
    unpinned_errs = scope_claim_errors(ra_scope, "clbg-kernels", {"kind": "perf"}, [{"pinned_match": False}])
    check("Release A scope policy: self claim ok; JSON/Goose/unpinned rejected",
          bool(ra_scope) and ra_scope.get("claim_suites") and not ok_scope_errs
          and bool(json_perf_errs) and bool(goose_errs) and bool(unpinned_errs),
          f"scope={ra_scope.get('scope_id')} json={json_perf_errs[:1]} goose={goose_errs[:1]} unpinned={unpinned_errs[:1]}")
    check("pinned toolchain resolver is explicit (no silent PATH fallback; missing path fails closed)",
          resolve_scope_toolchain("unknown-tool").get("available") is False
          and ("path" in resolve_pinned_clang23()) and ("rustc" in resolve_pinned_rust()))
    check("A/A order balanced ABBA/random",
          generate_order(10, "ABBA", 1).count("chemical") == 10
          and generate_order(11, "ABBA", 1).count("chemical") == 11
          and generate_order(10, "random", 42).count("chemical") == 10)
    check("token audit catches unsafe / passes clean",
          audit_source_files  # noqa: B018
          and len(UNSAFE_TOKEN_RE.findall("unsafe { x }")) == 1
          and len(UNSAFE_TOKEN_RE.findall(strip_comments_and_strings('// unsafe doc\nvar x = 1'))) == 0)

    print("self-test: 2) positive end-to-end smoke run (C self-test, exploratory/self-test)")
    gcc = shutil.which("gcc") or shutil.which("clang")
    if not gcc:
        check("C compiler available for self-test", False, "gcc/clang missing")
        return 1
    # ~60ms deterministic compute so A/A control is stable, exact parity line.
    smoke_c = r'''
#include <stdint.h>
#include <stdio.h>
int main(void) {
    uint64_t x = 0x123456789abcdefULL;
    for (uint64_t i = 0; i < 40000000ULL; i++) {
        x ^= (x << 7) | (x >> 57);
        x += i * 0x9e3779b97f4a7c15ULL;
    }
    printf("self-test parity %llu\n", (unsigned long long)(x & 0xffffULL));
    return 0;
}
'''
    # Derive expected hash from the actual program by running a reference compile.
    tmp_root = Path(tempfile.mkdtemp(prefix="chemical-bench-selftest-"))
    try:
        tmp_src = tmp_root / "ref.c"
        tmp_bin = tmp_root / "ref.bin"
        tmp_src.write_text(smoke_c, encoding="utf-8")
        cre = run_cmd([gcc, str(tmp_src), "-O2", "-o", str(tmp_bin)], timeout=60)
        if cre["returncode"] != 0:
            check("self-test reference compile", False, cre["stderr"][-300:])
            return 1
        ref = measure_once(tmp_bin, [])
        expected = ref["stdout_sha256"]
        # A second compile of the same source is the chemical arm in self-test mode.
        bench_dir = _self_test_make_bench(tmp_root, "harness-smoke", "aa-smoke", smoke_c, expected_sha=expected)
        main_targets = load_json(DEFAULT_TARGETS)
        if "harness-smoke" not in main_targets.get("suites", {}):
            check("targets.json has self-test smoke target entry", False,
                  "add suites.harness-smoke to targets.json (synthetic self-test target, never a market claim)")
            return 1
        run_args = argparse.Namespace(
            bench_dir=str(bench_dir), suite="harness-smoke", workload="aa-smoke",
            out=str(out_dir), tier="exploratory", claim="self-test", self_test=True,
            base=None, targets=str(DEFAULT_TARGETS), chemical_flag=[], rival_flag=[],
            chemical_compiler=None, rival_cc=gcc, runs=10, warmup=3, order="ABBA",
            seed=20261224, max_load=1000.0, cpu=None, no_pin=False, aa_runs=10,
            skip_aa=False, perf="off", allow_pthread=False, placeholder=False,
            placeholder_reason=None, variant=None, keep_work=False, scrub_env=[],
        )
        rc = cmd_run(run_args)
        check("self-test smoke run exits 0", rc == 0, f"rc={rc}")
        receipt_path = out_dir / "harness-smoke-aa-smoke.json"
        check("smoke receipt written", receipt_path.exists(), str(receipt_path))
        if not receipt_path.exists():
            return 1
        val = validate_receipt(receipt_path, targets_path=DEFAULT_TARGETS, check_current_host=True)
        check("smoke receipt validates (schema/host/parity/stats/AA/safety/runtime/targets)",
              val["valid"], "; ".join(val["errors"])[:600])
        rec = load_json(receipt_path)
        check("smoke receipt is ok, exploratory, self-test, not claimed",
              rec.get("status") == "ok" and rec.get("tier") == "exploratory"
              and rec.get("self_test") is True and rec.get("claim", {}).get("claimed") is False)
        check("smoke receipt has raw runs artifact",
              (out_dir / (rec.get("artifacts", {}).get("raw_runs") or "")).exists())

        print("self-test: 3) negative validator cases (must all fail)")

        def mutate_and_expect_fail(name: str, mutator, use_targets=DEFAULT_TARGETS,
                                   check_current=True) -> None:
            bad = copy.deepcopy(rec)
            mutator(bad)
            bad_path = tmp_root / f"negative-{name}.json"
            dump_json(bad_path, bad)
            result = validate_receipt(bad_path, targets_path=use_targets, check_current_host=check_current,
                                      raw_base=out_dir)
            check(f"negative[{name}] rejected", not result["valid"],
                  "; ".join(result["errors"])[:300])

        mutate_and_expect_fail("missing-parity", lambda r: r["parity"].update({"ok": False, "reason": None}))
        mutate_and_expect_fail("parity-digest-mismatch",
                               lambda r: r["parity"].update({"stdout_sha256": "0" * 64}))
        mutate_and_expect_fail("host-mismatch",
                               lambda r: r["environment"].update({"host_fingerprint_sha256": "f" * 64}))
        mutate_and_expect_fail("unsafe-token",
                               lambda r: (r["safety"].update({"tier_unsafe_tokens": 1, "unsafe_tokens": 1}),
                                          r["safety"]["source_audit"].update({"unsafe_tokens": 1})))
        mutate_and_expect_fail("hidden-runtime",
                               lambda r: (r["safety"]["runtime_audit"].update(
                                   {"ok": False, "forbidden_count": 1,
                                    "forbidden_runtime_symbols": ["gc_alloc_runtime"]})))
        mutate_and_expect_fail("missing-raw-runs",
                               lambda r: r["artifacts"].update({"raw_runs": "raw/does-not-exist.json"}))
        mutate_and_expect_fail("false-claim-exploratory",
                               lambda r: (r["claim"].update({"claimed": True}),
                                          r["claim"].update({"kind": "perf"})))
        mutate_and_expect_fail("verdict-inconsistent",
                               lambda r: r["ratio"].update({"verdict": "faster" if r["ratio"]["verdict"] != "faster" else "slower"}))
        mutate_and_expect_fail("targets-met-false-claim",
                               lambda r: (r["claim"].update({"targets_met": True}),
                                          r["target_evaluation"].update({"met": True})),
                               use_targets=DEFAULT_TARGETS)
        mutate_and_expect_fail("bad-aa-control",
                               lambda r: r["aa_control"].update({"ok": False}))
        mutate_and_expect_fail("error-status-fails-closed",
                               lambda r: r.update({"status": "error"}))
        mutate_and_expect_fail("schema-missing-required-field",
                               lambda r: r.pop("environment", None))
        # Scope negative: a perf claim on the JSON correctness-only C-reference
        # synthetic fixture must be rejected explicitly by Release A scope policy.
        scope_bad = copy.deepcopy(rec)
        scope_bad.update({"suite": "json", "workload": "stream-gsoc", "tier": "idiomatic-safe", "self_test": False})
        scope_bad["claim"].update({"kind": "perf", "claimed": True})
        if scope_bad.get("rivals"):
            scope_bad["rivals"][0]["pinned_match"] = False
        scope_bad_path = tmp_root / "negative-json-perf-scope.json"
        dump_json(scope_bad_path, scope_bad)
        scope_res = validate_receipt(scope_bad_path, targets_path=DEFAULT_TARGETS,
                                     check_current_host=True, raw_base=out_dir)
        err_text = "; ".join(scope_res["errors"])
        check("negative[json-perf-scope-claim] rejected", (not scope_res["valid"]) and "correctness-only" in err_text,
              err_text[:300])

        print("self-test: 4) hidden runtime binary audit (must fail)")
        hidden_src = tmp_root / "hidden_runtime.c"
        hidden_bin = tmp_root / "hidden_runtime.bin"
        hidden_src.write_text(
            '#include <stdio.h>\n'
            '__attribute__((noinline)) int gc_alloc_runtime(int x) { return x + 1; }\n'
            'int main(void) { printf("%d\\n", gc_alloc_runtime(1)); return 0; }\n',
            encoding="utf-8")
        hres = run_cmd([gcc, str(hidden_src), "-O0", "-o", str(hidden_bin)], timeout=60)
        check("hidden-runtime fixture compiles", hres["returncode"] == 0, hres["stderr"][-300:])
        if hres["returncode"] == 0:
            hidden_audit = audit_runtime_binary(hidden_bin)
            check("hidden runtime symbol detected and rejected",
                  hidden_audit["ok"] is False and hidden_audit["forbidden_count"] >= 1,
                  str(hidden_audit["forbidden_runtime_symbols"]))
        clean_audit = audit_runtime_binary(tmp_bin)
        check("clean C binary passes runtime audit", clean_audit["ok"], "; ".join(clean_audit["reasons"]))

        print("self-test: 5) report stays honest for exploratory row (losses + no claim)")
        # Render with the main targets so the committed smoke artifact can be re-checked anywhere.
        text, rerrors = render_report([(receipt_path, rec)], DEFAULT_TARGETS, check_current_host=False)
        check("report renders exploratory row without errors", not rerrors, "; ".join(rerrors))
        check("report marks exploratory/self-test and no-claim",
              "exploratory" in text and "self-test" in text and "No universal" in text)
        (out_dir / "summary.md").write_text(text, encoding="utf-8")
        # Report --check should pass against the generated file.
        chk = cmd_report(argparse.Namespace(receipt=[str(receipt_path)], receipts=None,
                                            targets=str(DEFAULT_TARGETS), out=str(out_dir / "summary.md"),
                                            check=True))
        check("report --check passes on generated summary", chk == 0)
        # Refuse invalid receipt.
        bad_report_path = tmp_root / "bad-report.json"
        bad_rec = copy.deepcopy(rec)
        bad_rec["parity"]["ok"] = False
        dump_json(bad_report_path, bad_rec)
        bad_text, bad_errors = render_report([(bad_report_path, bad_rec)], DEFAULT_TARGETS, False)
        check("report refuses invalid receipt evidence", bool(bad_errors))

        passed = sum(1 for _, ok, _ in negatives if ok)
        print(f"self-test: {passed}/{len(negatives)} checks passed; artifacts in {out_dir}")
        if failures:
            print("SELF-TEST FAILED:", file=sys.stderr)
            for f in failures:
                print(f"  - {f}", file=sys.stderr)
            return 1
        return 0
    finally:
        shutil.rmtree(tmp_root, ignore_errors=True)


# ---------------------------------------------------------------------------
# Command: doctor
# ---------------------------------------------------------------------------
def cmd_doctor(args) -> int:
    payload = doctor_payload()
    if args.out:
        dump_json(args.out, payload)
        print(f"doctor: wrote {args.out} (host fingerprint {payload['host']['host_fingerprint_sha256']})")
    else:
        print(json.dumps(payload, indent=2, sort_keys=True))
    # Doctor is informational (missing tools/pins are unavailable, not a crash);
    # callers that need a claim gate must use validate/gate (which fail closed).
    return 0


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="run.py", description="Chemical competitive benchmark-proof harness")
    sub = p.add_subparsers(dest="cmd", required=True)

    d = sub.add_parser("doctor", help="probe host/tools/pins")
    d.add_argument("--out", help="write doctor JSON to this path")
    d.add_argument("--json", action="store_true", help="JSON output (default)")
    d.set_defaults(func=cmd_doctor)

    r = sub.add_parser("run", help="run one workload (ABBA/random + parity + A/A + audits)")
    r.add_argument("--suite", default="micro")
    r.add_argument("--workload", default="hello")
    r.add_argument("--bench-dir", help="explicit bench workload directory (contains bench.toml)")
    r.add_argument("--out", default=str(BENCH_DIR / "results" / "local"))
    r.add_argument("--runs", type=int, default=None)
    r.add_argument("--warmup", type=int, default=None)
    r.add_argument("--order", choices=["ABBA", "random"], default=None)
    r.add_argument("--seed", type=int, default=None)
    r.add_argument("--tier", choices=["strict-1to1", "idiomatic-safe", "unchecked-internal", "exploratory"], default=None)
    r.add_argument("--claim", choices=["feature", "perf", "size", "compile", "safety", "self-test"], default=None)
    r.add_argument("--base", default=None)
    r.add_argument("--targets", default=None)
    r.add_argument("--chemical-compiler", default=None)
    r.add_argument("--rival-cc", default=None)
    r.add_argument("--chemical-flag", action="append", default=[])
    r.add_argument("--rival-flag", action="append", default=[])
    r.add_argument("--scrub-env", action="append", default=[], help="KEY=VALUE env for scrub pre-pass (repeatable)")
    r.add_argument("--cpu", type=int, default=None)
    r.add_argument("--no-pin", action="store_true")
    r.add_argument("--max-load", type=float, default=None)
    r.add_argument("--aa-runs", type=int, default=None)
    r.add_argument("--skip-aa", action="store_true")
    r.add_argument("--perf", choices=["auto", "on", "off"], default="auto")
    r.add_argument("--allow-pthread", action="store_true")
    r.add_argument("--placeholder", action="store_true")
    r.add_argument("--placeholder-reason", default=None)
    r.add_argument("--variant", default=None)
    r.add_argument("--self-test", action="store_true")
    r.add_argument("--keep-work", action="store_true")
    r.set_defaults(func=cmd_run)

    v = sub.add_parser("validate", help="validate receipts against schema/targets/claim rules")
    v.add_argument("--receipt", action="append", default=[])
    v.add_argument("--receipts", help="directory or receipt path")
    v.add_argument("--targets", default=None)
    v.add_argument("--host-policy", choices=["current", "receipt-only"], default="current")
    v.set_defaults(func=cmd_validate)

    rep = sub.add_parser("report", help="render markdown from validated receipts")
    rep.add_argument("--receipt", action="append", default=[])
    rep.add_argument("--receipts", help="directory (recursively finds receipt JSON)")
    rep.add_argument("--targets", default=None)
    rep.add_argument("--out", default=None)
    rep.add_argument("--check", action="store_true", help="verify out file matches generated report")
    rep.set_defaults(func=cmd_report)

    a = sub.add_parser("audit-runtime", help="zero-runtime symbol/library audit of a binary")
    a.add_argument("binary")
    a.add_argument("--allow-pthread", action="store_true")
    a.add_argument("--json", action="store_true")
    a.set_defaults(func=cmd_audit_runtime)

    st = sub.add_parser("self-test", help="positive smoke + negative tests")
    st.add_argument("--out", default=str(BENCH_DIR / "results" / "harness-smoke"))
    st.set_defaults(func=cmd_self_test)

    g = sub.add_parser("gate", help="fail-closed evidence gate for requested suites")
    g.add_argument("--suite", action="append", default=[])
    g.add_argument("--all", action="store_true", help="require the core 12 release-gate suites")
    g.add_argument("--scope", default=None,
                   help="explicit Release A claim scope from targets.json (e.g. release-a): C/clang-23, Rust 1.100.1, self; fail-closed")
    g.add_argument("--claim", default=None, help="comma-separated claim kinds filter, e.g. perf or feature,perf")
    g.add_argument("--allow-exploratory", action="store_true",
                   help="explicitly accept valid exploratory/self-test receipts as non-claim evidence")
    g.add_argument("--results", default=None, help="results root (default bench/competitive/results)")
    g.add_argument("--receipts", default=None, help="additional receipts dir/file")
    g.add_argument("--targets", default=None)
    g.add_argument("--host-policy", choices=["current", "receipt-only"], default="current")
    g.set_defaults(func=cmd_gate)
    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except KeyboardInterrupt:
        return 130
    except BrokenPipeError:
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
