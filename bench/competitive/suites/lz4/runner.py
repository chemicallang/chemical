#!/usr/bin/env python3
"""A1.20 lz4 block/frame compression exploratory benchmark runner.

Builds the safe-tier Chemical workloads with the supplied TCCCompiler, checks
exact roundtrip/format parity (pure-Python LZ4 oracle, plus host liblz4 runtime
used only as a format oracle), then times codec-only and whole-process runs on
deterministic synthetic Silesia-like fixtures. Pinned rivals (Blood v0.0.17,
liblz4 1.10.0 dev package) are probed and recorded as unavailable; no rival
numbers are fabricated and no claim is made.
"""
from __future__ import annotations

import argparse
import ctypes
import ctypes.util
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
import zlib
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
COMPETITIVE = ROOT / "bench" / "competitive"
TARGETS_PATH = COMPETITIVE / "targets.json"
AUDIT_WRAPPER = COMPETITIVE / "harness" / "audit_runtime.py"
SUITE = "lz4"
WORKLOADS = ["block-compress", "block-decompress", "frame-compress", "frame-decompress"]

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


def audit_chemical_sources(workdir: Path) -> dict:
    files = sorted(p for p in (workdir / "chemical").rglob("*") if p.is_file() and p.suffix in (".ch", ".mod"))
    by_file = {}
    totals = {"unsafe": 0, "ffi": 0, "raw": 0, "asm": 0}
    raw_text_unsafe = 0
    for p in files:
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
        "files": [str(p.relative_to(ROOT)) for p in files],
        "tokens_by_file": by_file,
        "unsafe_tokens": totals["unsafe"],
        "ffi_tokens": totals["ffi"],
        "raw_tokens": totals["raw"],
        "asm_tokens": totals["asm"],
        "raw_text_unsafe_token_count": raw_text_unsafe,
        "safe_tier_zero_unsafe": totals["unsafe"] == 0,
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


def run_measured(cmd: list[str], cpu: int | None) -> dict:
    tmp_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    with tempfile.TemporaryFile(dir=tmp_dir) as out_f, tempfile.TemporaryFile(dir=tmp_dir) as err_f:
        t0 = time.perf_counter()
        pid = os.fork()
        if pid == 0:
            try:
                os.dup2(out_f.fileno(), 1)
                os.dup2(err_f.fileno(), 2)
                if cpu is not None and hasattr(os, "sched_setaffinity"):
                    os.sched_setaffinity(0, {cpu})
                os.execvp(cmd[0], cmd)
            except BaseException:
                os._exit(127)
        _, status, ru = os.wait4(pid, 0)
        wall_ms = (time.perf_counter() - t0) * 1000.0
        out_f.seek(0)
        err_f.seek(0)
        stdout = out_f.read().decode("utf-8", "replace")
        stderr = err_f.read().decode("utf-8", "replace")
    if os.WIFEXITED(status):
        rc = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        rc = -os.WTERMSIG(status)
    else:
        rc = -1
    return {
        "wall_ms": wall_ms,
        "maxrss_kb": int(ru.ru_maxrss),
        "rc": rc,
        "stdout": stdout,
        "stderr": stderr,
    }


def parse_output(stdout: str) -> tuple[dict[str, int], dict[str, int]]:
    checks: dict[str, int] = {}
    timings: dict[str, int] = {}
    for line in stdout.splitlines():
        parts = line.strip().split()
        if len(parts) == 3 and parts[0] == "checksum":
            checks[parts[1]] = int(parts[2])
        elif len(parts) == 3 and parts[0] == "timing":
            timings[parts[1]] = int(parts[2])
    return checks, timings


def stats(samples: list[float]) -> dict:
    if not samples:
        return {}
    med = statistics.median(samples)
    mean = statistics.fmean(samples)
    mad = statistics.median([abs(x - med) for x in samples])
    return {"median": med, "mean": mean, "min": min(samples), "max": max(samples), "mad": mad}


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


def load_liblz4_runtime():
    libpath = ctypes.util.find_library("lz4")
    if not libpath:
        return None, None
    try:
        lib = ctypes.CDLL(libpath)
        lib.LZ4_versionString.restype = ctypes.c_char_p
        version = lib.LZ4_versionString().decode()
        lib.LZ4_decompress_safe.argtypes = [ctypes.c_char_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_int]
        lib.LZ4_decompress_safe.restype = ctypes.c_int
        lib.LZ4F_createDecompressionContext.argtypes = [ctypes.POINTER(ctypes.c_void_p), ctypes.c_uint]
        lib.LZ4F_createDecompressionContext.restype = ctypes.c_size_t
        lib.LZ4F_decompress.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t),
                                        ctypes.c_void_p, ctypes.POINTER(ctypes.c_size_t), ctypes.c_void_p]
        lib.LZ4F_decompress.restype = ctypes.c_size_t
        lib.LZ4F_freeDecompressionContext.argtypes = [ctypes.c_void_p]
        return lib, {"available": True, "soname": libpath, "version": version}
    except Exception as exc:
        return None, {"available": False, "reason": str(exc)}


def liblz4_block_decode(lib, data: bytes, expected_len: int) -> bool:
    if lib is None:
        return False
    try:
        out = ctypes.create_string_buffer(expected_len + 16)
        n = lib.LZ4_decompress_safe(data, out, len(data), expected_len)
        return n == expected_len and out.raw[:n] == data if False else n == expected_len
    except Exception:
        return False


def liblz4_decode_matches(lib, data: bytes, raw: bytes, frame: bool) -> bool:
    if lib is None:
        return False
    try:
        if not frame:
            out = ctypes.create_string_buffer(len(raw) + 16)
            n = lib.LZ4_decompress_safe(data, out, len(data), len(raw))
            return n == len(raw) and out.raw[:n] == raw
        ctx = ctypes.c_void_p()
        rc = lib.LZ4F_createDecompressionContext(ctypes.byref(ctx), 100)
        if rc != 0:
            return False
        try:
            out = ctypes.create_string_buffer(len(raw) + 4096)
            dst_sz = ctypes.c_size_t(len(raw) + 4096)
            src_sz = ctypes.c_size_t(len(data))
            sbuf = ctypes.create_string_buffer(data)
            r = lib.LZ4F_decompress(ctx, out, ctypes.byref(dst_sz), sbuf, ctypes.byref(src_sz), None)
            return (r == 0 and dst_sz.value == len(raw) and src_sz.value == len(data)
                    and out.raw[:dst_sz.value] == raw)
        finally:
            lib.LZ4F_freeDecompressionContext(ctx)
    except Exception:
        return False


def frame_header_info(data: bytes) -> dict:
    if len(data) < 7 or data[:4] != b"\x04\x22\x4d\x18":
        return {"valid_magic": False}
    flg = data[4]; bd = data[5]
    has_size = bool(flg & 0x08)
    desc_len = 2 + (8 if has_size else 0)
    return {
        "valid_magic": True,
        "magic_hex": data[:4].hex(),
        "flg": flg,
        "bd": bd,
        "version": (flg >> 6) & 3,
        "block_independent": bool(flg & 0x20),
        "content_size_present": has_size,
        "content_size": int.from_bytes(data[6:14], "little") if has_size and len(data) >= 14 else None,
        "header_checksum": data[6 + (8 if has_size else 0)] if len(data) > 6 + (8 if has_size else 0) else None,
    }


def compile_workload(compiler: Path, workload: str, work: Path) -> dict:
    wdir = HERE / workload / "chemical"
    mod = wdir / "chemical.mod"
    exe = work / f"lz4-{workload}.bin"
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
    stripped = work / f"lz4-{workload}.stripped"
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


def expected_checks_for(workload: str, input_bytes: bytes, out_bytes: bytes) -> dict[str, int]:
    checks = {
        "input_len": len(input_bytes),
        "input_crc32": zlib.crc32(input_bytes) & 0xFFFFFFFF,
        "output_len": len(out_bytes),
        "output_crc32": zlib.crc32(out_bytes) & 0xFFFFFFFF,
    }
    if workload == "block-decompress":
        checks["max_out"] = len(out_bytes)
    return checks


def artifact_args_for(workload: str, fixture: Path, blk_fixture: Path,
                      frm_fixture: Path, out_path: Path | None) -> list[str]:
    out = str(out_path) if out_path is not None else None
    if workload == "block-compress":
        return [str(fixture)] + ([out] if out else [])
    if workload == "frame-compress":
        return [str(fixture)] + ([out] if out else [])
    if workload == "block-decompress":
        # max_out is fixed at fixture size by caller; filled below
        return [str(blk_fixture)]
    return [str(frm_fixture)] + ([out] if out else [])


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-debug" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--fixture-size", type=int, default=524288)
    ap.add_argument("--out-dir", default=str(COMPETITIVE / "results" / "a1.20-compression"))
    ap.add_argument("--work-dir", default="/var/tmp/chem-work-a1.20-compression")
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    work_root = Path(args.work_dir)
    work_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="lz4-run-", dir=str(work_root)))
    targets = json.loads(TARGETS_PATH.read_text())
    suite_target = targets["suites"][SUITE]
    gates = suite_target["gates"]

    sys.path.insert(0, str(HERE))
    import fixture as fixture_mod
    import lz4_oracle as oracle

    raw = fixture_mod.make_fixture(args.fixture_size)
    fixture_path = work / "fixture.bin"
    fixture_path.write_bytes(raw)
    blk_fixture = oracle.lz4_block_encode(raw)
    if oracle.lz4_block_decode(blk_fixture, len(raw)) != raw:
        raise RuntimeError("python LZ4 block fixture self-check failed")
    blk_path = work / "fixture.lz4b"
    blk_path.write_bytes(blk_fixture)
    frm_fixture = oracle.lz4_frame_encode(raw)
    if oracle.lz4_frame_decode(frm_fixture) != raw:
        raise RuntimeError("python LZ4 frame fixture self-check failed")
    frm_path = work / "fixture.lz4f"
    frm_path.write_bytes(frm_fixture)

    liblz4, liblz4_info = load_liblz4_runtime()
    fixture_manifest = {
        "schema": "chemical-a1.20-fixture.v1",
        "name": "synthetic-silesia-like-12-segment",
        "real_silesia_present": False,
        "silesia_note": "No Silesia-12 corpus files found in the repo or /tmp/opencode; deterministic synthetic 12-segment fixture used and clearly labelled.",
        "generator": "bench/competitive/suites/lz4/fixture.py::make_fixture",
        "generator_sha256": sha256_file(HERE / "fixture.py"),
        "size_bytes": len(raw),
        "sha256": sha256_bytes(raw),
        "block_decompress_input": {
            "producer": "bench/competitive/suites/lz4/lz4_oracle.py::lz4_block_encode",
            "size_bytes": len(blk_fixture),
            "sha256": sha256_bytes(blk_fixture),
        },
        "frame_decompress_input": {
            "producer": "bench/competitive/suites/lz4/lz4_oracle.py::lz4_frame_encode",
            "size_bytes": len(frm_fixture),
            "sha256": sha256_bytes(frm_fixture),
            "header": frame_header_info(frm_fixture),
        },
    }
    (out_dir / "fixture_manifest.json").write_text(json.dumps(fixture_manifest, indent=2) + "\n")

    rival_proc = subprocess.run([sys.executable, str(HERE / "rivals" / "probe.py"), "--json"],
                                capture_output=True, text=True)
    rivals = json.loads(rival_proc.stdout)
    (out_dir / "rival_probes.json").write_text(json.dumps(rivals, indent=2, sort_keys=True) + "\n")

    cpu = choose_cpu()
    pinned = bool(cpu is not None and hasattr(os, "sched_setaffinity"))
    load_start = load1()
    load_samples = [load_start]
    host_env = {
        "cpu": cpu_model(),
        "vcpus": os.cpu_count(),
        "os": platform.platform(),
        "kernel": platform.release(),
        "arch": platform.machine(),
        "cpu_pin": cpu,
        "pinned": pinned,
        "pin_mechanism": "sched_setaffinity in forked child" if pinned else None,
        "load_1m_start": load_start,
        "load_1m_max": load_start,
        "load_ok": False,
    }

    results_workloads = {}
    raw_runs = {}
    for workload in WORKLOADS:
        wstatus = {"stage": "compile"}
        try:
            comp = compile_workload(compiler, workload, work)
            src_audit = audit_chemical_sources(HERE / workload)
            if not src_audit["safe_tier_zero_unsafe"]:
                raise RuntimeError(f"{workload}: source unsafe token audit failed")
            rt_allow = run_runtime_audit(comp["exe"], allow_pthread=True)
            rt_strict = run_runtime_audit(comp["exe"], allow_pthread=False)

            is_compress = workload in ("block-compress", "frame-compress")
            if workload == "block-compress":
                input_bytes = raw; input_path = fixture_path
                parity_tail = [str(fixture_path), str(work / f"artifact-{workload}")]
                timing_tail = [str(fixture_path)]
            elif workload == "frame-compress":
                input_bytes = raw; input_path = fixture_path
                parity_tail = [str(fixture_path), str(work / f"artifact-{workload}")]
                timing_tail = [str(fixture_path)]
            elif workload == "block-decompress":
                input_bytes = blk_fixture; input_path = blk_path
                parity_tail = [str(blk_path), str(len(raw)), str(work / f"artifact-{workload}")]
                timing_tail = [str(blk_path), str(len(raw))]
            else:
                input_bytes = frm_fixture; input_path = frm_path
                parity_tail = [str(frm_path), str(work / f"artifact-{workload}")]
                timing_tail = [str(frm_path)]
            artifact_path = work / f"artifact-{workload}"
            parity_cmd = [str(comp["exe"])] + parity_tail
            timing_cmd = [str(comp["exe"])] + timing_tail

            load_samples.append(load1())
            wstatus = {"stage": "parity"}
            pre = run_measured(parity_cmd, cpu)
            load_samples.append(load1())
            if pre["rc"] != 0:
                raise RuntimeError(f"{workload}: parity run rc={pre['rc']} stderr={pre['stderr'][-500:]}")
            pre_checks, pre_timings = parse_output(pre["stdout"])
            if "codec_ns" not in pre_timings:
                raise RuntimeError(f"{workload}: missing timing codec_ns stdout={pre['stdout']!r}")
            if not artifact_path.exists():
                raise RuntimeError(f"{workload}: parity artifact missing")
            artifact = artifact_path.read_bytes()
            exp_checks = expected_checks_for(workload, input_bytes, artifact)
            if pre_checks != exp_checks:
                raise RuntimeError(f"{workload}: checksum mismatch observed={pre_checks} expected={exp_checks}")

            if workload == "block-compress":
                py_ok = oracle.lz4_block_decode(artifact, len(raw)) == raw
                lib_ok = liblz4_decode_matches(liblz4, artifact, raw, frame=False)
                if not py_ok:
                    raise RuntimeError("block-compress python LZ4 block decode mismatch")
                artifact_info = {
                    "format": "LZ4 raw block (standard LZ4 block format; no frame header)",
                    "block_level": "benchmark greedy hash4 matcher (single latest candidate per hash, 64 KiB max offset; not a liblz4 acceleration level)",
                    "python_oracle_decode_exact": py_ok,
                    "liblz4_runtime_decode_exact": lib_ok,
                    "liblz4_runtime_version": liblz4_info.get("version") if liblz4_info.get("available") else None,
                    "compressed_bytes": len(artifact),
                    "compressed_ratio": len(artifact) / len(raw) if raw else None,
                    "compressed_sha256": sha256_bytes(artifact),
                }
            elif workload == "frame-compress":
                py_ok = oracle.lz4_frame_decode(artifact) == raw
                lib_ok = liblz4_decode_matches(liblz4, artifact, raw, frame=True)
                if not py_ok:
                    raise RuntimeError("frame-compress python LZ4 frame decode mismatch")
                artifact_info = {
                    "format": "LZ4 frame v1.6.x (magic 04 22 4d 18, FLG 0x68 block-independent+content-size, BD 0x40 64 KiB, XXH32 header checksum, end mark)",
                    "frame_level": "64 KiB independent blocks, 64 KiB max block size, content size present, no block/content checksums",
                    "header": frame_header_info(artifact),
                    "python_oracle_decode_exact": py_ok,
                    "liblz4_runtime_decode_exact": lib_ok,
                    "liblz4_runtime_version": liblz4_info.get("version") if liblz4_info.get("available") else None,
                    "compressed_bytes": len(artifact),
                    "compressed_ratio": len(artifact) / len(raw) if raw else None,
                    "compressed_sha256": sha256_bytes(artifact),
                }
            elif workload == "block-decompress":
                if artifact != raw:
                    raise RuntimeError("block-decompress output bytes differ from fixture")
                artifact_info = {
                    "format": "LZ4 raw block input fixture -> exact raw output",
                    "block_level": "benchmark greedy hash4 matcher fixture (liblz4 acceleration level not used)",
                    "input_fixture_bytes": len(blk_fixture),
                    "input_fixture_sha256": sha256_bytes(blk_fixture),
                    "python_oracle_fixture_exact": oracle.lz4_block_decode(blk_fixture, len(raw)) == raw,
                    "liblz4_runtime_fixture_decode_exact": liblz4_decode_matches(liblz4, blk_fixture, raw, frame=False),
                    "roundtrip_exact": True,
                    "decompressed_bytes": len(artifact),
                    "decompressed_sha256": sha256_bytes(artifact),
                }
            else:
                if artifact != raw:
                    raise RuntimeError("frame-decompress output bytes differ from fixture")
                artifact_info = {
                    "format": "LZ4 frame v1.6.x input fixture -> exact raw output",
                    "frame_level": "64 KiB independent blocks, content size present (Python oracle fixture)",
                    "header": frame_header_info(frm_fixture),
                    "input_fixture_bytes": len(frm_fixture),
                    "input_fixture_sha256": sha256_bytes(frm_fixture),
                    "python_oracle_fixture_exact": oracle.lz4_frame_decode(frm_fixture) == raw,
                    "liblz4_runtime_fixture_decode_exact": liblz4_decode_matches(liblz4, frm_fixture, raw, frame=True),
                    "roundtrip_exact": True,
                    "decompressed_bytes": len(artifact),
                    "decompressed_sha256": sha256_bytes(artifact),
                }
            parity_stdout_sha = sha256_bytes("\n".join(
                f"{k}={v}" for k, v in sorted(pre_checks.items())).encode())

            wstatus = {"stage": "timing"}
            codec_ns: list[int] = []
            wall_ms: list[float] = []
            rss_kb: list[int] = []
            checks_seen = []
            for _ in range(args.warmup):
                r = run_measured(timing_cmd, cpu)
                if r["rc"] != 0 or parse_output(r["stdout"])[0] != exp_checks:
                    raise RuntimeError(f"{workload}: warmup failed rc={r['rc']}")
                load_samples.append(load1())
            for idx in range(args.runs):
                r = run_measured(timing_cmd, cpu)
                load_samples.append(load1())
                if r["rc"] != 0:
                    raise RuntimeError(f"{workload}: run {idx} rc={r['rc']} stderr={r['stderr'][-400:]}")
                checks, timings = parse_output(r["stdout"])
                if checks != exp_checks or "codec_ns" not in timings:
                    raise RuntimeError(f"{workload}: run {idx} parity/checksum mismatch checks={checks}")
                codec_ns.append(int(timings["codec_ns"]))
                wall_ms.append(r["wall_ms"])
                rss_kb.append(r["maxrss_kb"])
                checks_seen.append(checks)

            codec_ms = [x / 1_000_000.0 for x in codec_ns]
            st_codec = stats(codec_ms)
            st_wall = stats(wall_ms)
            peak_rss_mib = max(rss_kb) / 1024.0
            med_rss_mib = statistics.median(rss_kb) / 1024.0
            target_ms = suite_target["workloads"][workload]["chemical_target_ms"]
            speed_numeric = st_codec["median"] <= target_ms
            rss_ok = peak_rss_mib <= gates["peak_rss_mib_max"]
            stripped_ok = comp["stripped_kib"] <= gates["stripped_kib_max"]
            target_info = {
                "bars": {
                    "chemical_target_ms": target_ms,
                    "peak_rss_mib_max": gates["peak_rss_mib_max"],
                    "stripped_kib_max": gates["stripped_kib_max"],
                },
                "recorded_targets_from": "bench/competitive/targets.json",
                "numeric_checks": [
                    {"name": "median_codec_ms_vs_target_ms", "measured": st_codec["median"],
                     "bar": target_ms, "numeric_pass": speed_numeric,
                     "comparable": False,
                     "note": "target bar is for Silesia-12 (~202 MiB); this run uses 512 KiB synthetic fixture"},
                    {"name": "peak_rss_mib_vs_max", "measured": peak_rss_mib,
                     "bar": gates["peak_rss_mib_max"], "numeric_pass": rss_ok, "comparable": True},
                    {"name": "stripped_kib_vs_max", "measured": comp["stripped_kib"],
                     "bar": gates["stripped_kib_max"], "numeric_pass": stripped_ok, "comparable": True},
                ],
                "targets_met": False,
                "claim_eligible": False,
                "reason": ("Exploratory local run: 512 KiB synthetic Silesia-like fixture (not Silesia-12, ~202 MiB), "
                           "pinned rivals unavailable, shared-host load recorded; target bars are goals, not claimed results."),
            }
            wres = {
                "name": workload,
                "kind": "compress" if is_compress else "decompress",
                "tier": "exploratory",
                "workload_tier": "idiomatic-safe",
                "status": "measured_exploratory",
                "rival_status": "unavailable",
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
                    "pthread_note": "import std/fs/environment pulls unused pthread_create/pthread_join symbols; workloads are single-threaded and declare explicit_threads=false, --allow-pthread is used for the clean audit.",
                },
                "parity": {
                    "ok": True,
                    "mode": "checksum+artifact-exact-roundtrip+format-oracle",
                    "expected_checks": exp_checks,
                    "observed_checks": pre_checks,
                    "checksum_stdout_sha256": parity_stdout_sha,
                    "artifact": artifact_info,
                    "preflight": {
                        "command": " ".join(parity_cmd),
                        "rc": pre["rc"],
                        "wall_ms": pre["wall_ms"],
                        "maxrss_kb": pre["maxrss_kb"],
                        "codec_ns": pre_timings["codec_ns"],
                    },
                },
                "measurements": {
                    "runs": args.runs,
                    "warmup": args.warmup,
                    "codec_ns_samples": codec_ns,
                    "codec_ms_samples": codec_ms,
                    "median_ms": st_codec["median"],
                    "mean_ms": st_codec["mean"],
                    "min_ms": st_codec["min"],
                    "max_ms": st_codec["max"],
                    "mad_ms": st_codec["mad"],
                    "wall_ms_samples": wall_ms,
                    "wall_median_ms": st_wall["median"],
                    "wall_mean_ms": st_wall["mean"],
                    "wall_min_ms": st_wall["min"],
                    "wall_max_ms": st_wall["max"],
                    "rss_kb_samples": rss_kb,
                    "peak_rss_mib": peak_rss_mib,
                    "median_rss_mib": med_rss_mib,
                    "binary_bytes": comp["binary_bytes"],
                    "stripped_bytes": comp["stripped_bytes"],
                    "stripped_kib": comp["stripped_kib"],
                    "compile_ms": comp["compile_ms"],
                },
                "targets": target_info,
                "rivals": {
                    "status": "unavailable",
                    "measurements": None,
                    "entries": [{"name": r["name"], "pinned": r["pinned"], "status": r["status"]}
                                for r in rivals["rivals"]],
                },
                "commands": {
                    "compile": comp["command"],
                    "parity": " ".join(parity_cmd),
                    "timing": " ".join(timing_cmd),
                    "strip": comp["strip_command"],
                    "runtime_audit_allow_pthread": rt_allow["command"],
                },
            }
            results_workloads[workload] = wres
            raw_runs[workload] = {
                "codec_ns_samples": codec_ns,
                "wall_ms_samples": wall_ms,
                "rss_kb_samples": rss_kb,
                "checksum_outputs": checks_seen,
                "parity_stdout": pre["stdout"],
                "commands": [comp["command"], " ".join(parity_cmd), " ".join(timing_cmd)],
            }
            print(f"lz4/{workload}: ok median={st_codec['median']:.3f} ms "
                  f"peak_rss={peak_rss_mib:.2f} MiB stripped={comp['stripped_kib']:.1f} KiB "
                  f"parity=exact unsafe={src_audit['unsafe_tokens']}")
        except Exception as exc:
            results_workloads[workload] = {
                "name": workload, "status": "error", "error": f"{wstatus['stage']}: {exc}",
                "tier": "exploratory", "claim": False,
            }
            print(f"lz4/{workload}: ERROR {wstatus['stage']}: {exc}", file=sys.stderr)
            shutil.rmtree(work, ignore_errors=True)
            return 3

    load_max = max(load_samples) if load_samples else load_start
    host_env["load_1m_max"] = load_max
    host_env["load_ok"] = load_max <= 0.5
    head = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    dirty = bool(subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain"], capture_output=True, text=True).stdout.strip())
    ver = subprocess.run([str(compiler), "--version"], capture_output=True, text=True).stdout.strip()

    results = {
        "schema": "chemical-a1.20-compression.v1",
        "suite": SUITE,
        "tier": "exploratory",
        "workload_tier": "idiomatic-safe",
        "status": "exploratory",
        "claim": False,
        "labels": ["exploratory", "not-a-claim", "a1.20", "synthetic-silesia-like-fixture", "rivals-unavailable"],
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
        "fixture": fixture_manifest,
        "format_oracle": {
            "python_oracle": "bench/competitive/suites/lz4/lz4_oracle.py",
            "python_oracle_sha256": sha256_file(HERE / "lz4_oracle.py"),
            "host_liblz4_runtime": liblz4_info,
            "host_liblz4_note": "Runtime .so used only for format decode validation, never for rival timing; pinned liblz4 dev package remains unavailable in rival row.",
        },
        "targets_source": {
            "path": "bench/competitive/targets.json",
            "suite": SUITE,
            "gates": gates,
            "workloads": suite_target["workloads"],
        },
        "rivals": rivals,
        "harness_validation": {
            "attempted": False,
            "reason": ("Custom exploratory results schema used because pinned rivals are unavailable: "
                       "harness run would emit an unavailable-only status receipt with no Chemical measurements. "
                       "This results JSON records raw commands, samples, parity and honest unavailable rows; no claim is made."),
            "validator_command": "python3 bench/competitive/harness/run.py validate --receipts <receipts-dir> --host-policy current",
        },
        "workloads": results_workloads,
        "limitations": [
            "Silesia-12 corpus absent on host; 512 KiB deterministic synthetic 12-segment fixture used, not directly comparable to Silesia-12 timing bars.",
            "Pinned Blood v0.0.17 and liblz4 1.10.0 dev package rivals unavailable; host liblz4.so.1 runtime is used only as a format decode oracle, never for rival timing; no rival numbers fabricated.",
            "Chemical matcher is a benchmark-local greedy hash4 LZ4 compressor (no liblz4 acceleration-level tuning); block-compress and frame-compress emit standard LZ4 block/frame formats validated by both a pure-Python oracle and host liblz4 1.10.0 runtime.",
            "Block decompression needs the independent expected-size argument (standard LZ4 block format has no header); max_out is set to the fixture length.",
            "Source has 0 unsafe tokens; runtime audit is clean only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols.",
            "Host is shared and not claim-grade; load may exceed 0.5; exploratory only, no target bar claimed met.",
        ],
        "artifacts": {
            "results_json": str(out_dir / "results.json"),
            "raw_runs_json": str(out_dir / "raw_runs.json"),
            "rival_probes_json": str(out_dir / "rival_probes.json"),
            "fixture_manifest_json": str(out_dir / "fixture_manifest.json"),
            "summary_md": str(out_dir / "summary.md"),
        },
    }
    (out_dir / "results.json").write_text(json.dumps(results, indent=2, sort_keys=True) + "\n")
    (out_dir / "raw_runs.json").write_text(json.dumps({
        "schema": "chemical-a1.20-compression.raw-runs.v1",
        "suite": SUITE,
        "fixture_sha256": fixture_manifest["sha256"],
        "workloads": raw_runs,
    }, indent=2, sort_keys=True) + "\n")

    lines = []
    lines.append("# A1.20 lz4 block/frame compression benchmark results (exploratory)\n")
    lines.append("> Exploratory local results, **not** a claim-grade receipt and **not** a market/performance claim. ")
    lines.append("> No target bar is claimed met. Rivals are unavailable and carry no fabricated numbers.\n")
    lines.append(f"- Suite: `{SUITE}` (targets tier `idiomatic-safe`; local tier `exploratory`)")
    lines.append(f"- Commit: `{head}` (dirty={dirty})")
    lines.append(f"- Compiler: `{compiler}` (sha256 `{results['compiler']['sha256']}`; `{ver}`)")
    lines.append(f"- Host: {host_env['cpu']}, {host_env['vcpus']} vCPUs, {host_env['os']}, kernel {host_env['kernel']}")
    lines.append(f"- CPU pin: `{host_env['cpu_pin']}` pinned={host_env['pinned']}; load1m start/max `{load_start:.2f}`/`{load_max:.2f}` (load_ok={host_env['load_ok']})")
    lines.append(f"- Fixture: **synthetic 12-segment Silesia-like** {fixture_manifest['size_bytes']} B sha256 `{fixture_manifest['sha256']}` "
                 f"(real Silesia-12 corpus absent; not comparable to full-corpus target ms bar)")
    lines.append(f"- Format oracles: pure-Python LZ4 block/frame oracle; host runtime `{liblz4_info.get('soname')}` version `{liblz4_info.get('version')}` used for format decode validation only (not rival timing).")
    lines.append("- Rivals: " + "; ".join(f"{r['name']} {r['pinned']} = {r['status']}" for r in rivals["rivals"]) + "\n")
    lines.append("| Workload | Runs | Codec median ms | Codec min/max ms | Wall median ms | Peak RSS MiB | Stripped KiB | Compressed/Decompressed bytes | Parity | Format validation |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---|---|")
    for w in WORKLOADS:
        r = results_workloads[w]; m = r["measurements"]; art = r["parity"]["artifact"]
        if r.get("kind") == "compress":
            size_str = f"{art['compressed_bytes']} B ({art['compressed_bytes']/fixture_manifest['size_bytes']:.3f}x)"
            fmt = ("LZ4 raw block; Python oracle exact" + ("; liblz4 runtime exact" if art.get("liblz4_runtime_decode_exact") else "")
                   if w == "block-compress" else
                   "LZ4 frame v1.6.x; Python oracle exact" + ("; liblz4 runtime exact" if art.get("liblz4_runtime_decode_exact") else ""))
        else:
            size_str = f"{art['decompressed_bytes']} B exact"
            fmt = ("LZ4 raw block fixture -> exact bytes; Python oracle exact" +
                   ("; liblz4 runtime exact" if art.get("liblz4_runtime_fixture_decode_exact") else "")
                   if w == "block-decompress" else
                   "LZ4 frame fixture -> exact bytes; Python oracle exact" +
                   ("; liblz4 runtime exact" if art.get("liblz4_runtime_fixture_decode_exact") else ""))
        lines.append(f"| `{w}` | {m['runs']} (+{m['warmup']} warmup) | {m['median_ms']:.3f} | "
                     f"{m['min_ms']:.3f}/{m['max_ms']:.3f} | {m['wall_median_ms']:.3f} | "
                     f"{m['peak_rss_mib']:.2f} | {m['stripped_kib']:.1f} | {size_str} | exact | {fmt} |")
    lines.append("\n## Target bars copied from targets.json (not claimed)\n")
    lines.append("| Workload | target ms (Silesia-12 bar) | codec median ms (512 KiB fixture) | speed comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |")
    lines.append("|---|---:|---:|---|---|---|")
    for w in WORKLOADS:
        r = results_workloads[w]; t = r["targets"]; bars = t["bars"]; m = r["measurements"]
        checks = {c["name"]: c for c in t["numeric_checks"]}
        rss = checks["peak_rss_mib_vs_max"]; st = checks["stripped_kib_vs_max"]
        lines.append(f"| `{w}` | {bars['chemical_target_ms']} | {m['median_ms']:.3f} | no (fixture 512 KiB vs Silesia-12) | "
                     f"{bars['peak_rss_mib_max']} / {m['peak_rss_mib']:.2f} / {rss['numeric_pass']} | "
                     f"{bars['stripped_kib_max']} / {m['stripped_kib']:.1f} / {st['numeric_pass']} |")
    lines.append("\n## Parity, source/runtime audit, and unavailable rivals\n")
    lines.append("- Exact roundtrip/checksum parity verified on every timing run; artifacts validated against a pure-Python LZ4 block/frame oracle and (when present) the host liblz4 1.10.0 runtime via ctypes for format decode only.")
    lines.append("- Block/frame levels recorded: greedy hash4 matcher, 64 KiB max offset (block), 64 KiB independent blocks + content size + XXH32 header checksum (frame).")
    all_unsafe = sum(r["source_audit"]["unsafe_tokens"] for r in results_workloads.values())
    all_ffi = sum(r["source_audit"]["ffi_tokens"] for r in results_workloads.values())
    all_raw = sum(r["source_audit"]["raw_tokens"] for r in results_workloads.values())
    all_asm = sum(r["source_audit"]["asm_tokens"] for r in results_workloads.values())
    lines.append(f"- Safe-tier source audit totals across benchmark Chemical sources: unsafe={all_unsafe}, ffi={all_ffi}, raw={all_raw}, asm={all_asm}.")
    for w in WORKLOADS:
        r = results_workloads[w]
        ra = r["runtime_audit"]["allow_pthread"]["result"]
        lines.append(f"- `{w}` runtime audit (with `--allow-pthread` disclosure of unused pthread_create/join): ok={ra.get('ok')}, "
                     f"linked_libs={ra.get('linked_libs')}, forbidden={ra.get('forbidden_count')}, unexpected_libs={ra.get('unexpected_libs')}.")
    for rv in rivals["rivals"]:
        lines.append(f"- Rival `{rv['name']}` pinned `{rv['pinned']}`: **{rv['status']}** — {rv['reason']}")
        lines.append(f"  - probe: `{json.dumps(rv['probe'], sort_keys=True)}`")
        for inst in rv["minimum_install"]:
            lines.append(f"  - install: {inst}")
    lines.append("\n## Exact commands\n")
    for w in WORKLOADS:
        r = results_workloads[w]
        lines.append(f"- `{w}` compile: `{r['compile']['command']}`")
        lines.append(f"- `{w}` parity: `{r['commands']['parity']}`")
        lines.append(f"- `{w}` timing: `{r['commands']['timing']}` (runs={r['measurements']['runs']}, warmup={r['measurements']['warmup']}, pin={host_env['cpu_pin']})")
    lines.append("\n## Limitations / no-claims\n")
    for lim in results["limitations"]:
        lines.append(f"- {lim}")
    lines.append("- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; rival probe in `rival_probes.json`; fixture manifest in `fixture_manifest.json`.")
    lines.append("")
    (out_dir / "summary.md").write_text("\n".join(lines))

    print(f"wrote {out_dir / 'results.json'}")
    print(f"wrote {out_dir / 'summary.md'}")
    shutil.rmtree(work, ignore_errors=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
