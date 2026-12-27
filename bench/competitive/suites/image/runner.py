#!/usr/bin/env python3
"""A1.20 image suite exploratory runner (PNG safe Chemical + honest unavailable).

Generates deterministic synthetic 4K fixtures, compiles the three safe-tier
Chemical PNG workloads with one isolated TCCCompiler copy, verifies exact
pixel parity (max_diff=0 / exact digests) against an independent Pillow
reference oracle, then times codec-only + whole-process runs with CPU pinning
and wait4 peak RSS. JPEG/WebP workloads are recorded `unavailable` with no
fabricated measurements. Rivals are probed and recorded unavailable; no
target bar or market claim is made.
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
import struct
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
SUITE = "image"

PNG_WORKLOADS = ["png-decode-photo", "png-decode-ui", "png-encode-photo"]
UNAVAILABLE_WORKLOADS = [
    "jpeg-420-decode", "jpeg-420-encode",
    "webp-vp8-decode", "webp-vp8l-decode", "webp-vp8l-encode",
]
WORKLOADS = [
    "png-decode-photo", "png-decode-ui", "png-encode-photo",
    "jpeg-420-decode", "jpeg-420-encode", "webp-vp8-decode",
    "webp-vp8l-decode", "webp-vp8l-encode",
]

UNSAFE_TOKEN_RE = re.compile(r"\bunsafe\b")
FFI_TOKEN_RE = re.compile(r"@extern\b|\bextern\s+(?:func|var)\b")
RAW_TOKEN_RE = re.compile(r"&\s*raw\b|\*\s*mut\b|\*\s*const\b")
ASM_TOKEN_RE = re.compile(r"\basm\s*\(")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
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
    files = sorted(p for p in (workdir / "chemical").rglob("*")
                   if p.is_file() and p.suffix in (".ch", ".mod"))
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
    """Run command pinned to one CPU and capture wait4-equivalent peak RSS.

    Uses /usr/bin/time (a tiny C wrapper) around the child rather than
    forking directly from this Python process: on this host a fork from a
    large Python parent inherits the parent's high-water RSS into the child
    ru_maxrss, which would inflate measured benchmark RSS by ~150 MiB.
    """
    tmp_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    time_bin = shutil.which("time") or "/usr/bin/time"
    taskset_bin = shutil.which("taskset")
    with tempfile.NamedTemporaryFile(dir=tmp_dir, delete=False, prefix="rss-") as tf:
        time_path = Path(tf.name)
    with tempfile.TemporaryFile(dir=tmp_dir) as out_f, tempfile.TemporaryFile(dir=tmp_dir) as err_f:
        full = [time_bin, "-f", "MAXRSS_KB %M", "-o", str(time_path)]
        if cpu is not None and taskset_bin:
            full += [taskset_bin, "-c", str(cpu)]
        full += cmd
        t0 = time.perf_counter()
        proc = subprocess.run(full, stdout=out_f, stderr=err_f)
        wall_ms = (time.perf_counter() - t0) * 1000.0
        out_f.seek(0)
        err_f.seek(0)
        stdout = out_f.read().decode("utf-8", "replace")
        stderr = err_f.read().decode("utf-8", "replace")
    maxrss_kb = 0
    try:
        for ln in time_path.read_text().splitlines():
            if ln.startswith("MAXRSS_KB "):
                maxrss_kb = int(ln.split()[1])
    except OSError:
        maxrss_kb = 0
    try:
        time_path.unlink()
    except OSError:
        pass
    return {
        "wall_ms": wall_ms,
        "maxrss_kb": maxrss_kb,
        "rc": proc.returncode,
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


def fnv64_bytes(data: bytes) -> int:
    h = 14695981039346656037
    prime = 1099511628211
    mask = 0xFFFFFFFFFFFFFFFF
    for b in data:
        h = ((h ^ b) * prime) & mask
    return h


def fnv64_transform_flip_luma(raw: bytes, width: int, height: int, channels: int) -> int:
    h = 14695981039346656037
    prime = 1099511628211
    mask = 0xFFFFFFFFFFFFFFFF
    for y in range(height):
        base = y * width * channels
        for xi in range(width):
            off = base + (width - 1 - xi) * channels
            if channels <= 2:
                luma = raw[off]
            else:
                luma = (raw[off] * 77 + raw[off + 1] * 150 + raw[off + 2] * 29) >> 8
            h = ((h ^ luma) * prime) & mask
    return h


def oracle_decode_png(path: Path) -> dict:
    from PIL import Image
    im = Image.open(path)
    im.load()
    raw = im.tobytes()
    w, h = im.size
    ch = len(im.getbands())
    return {
        "format": im.format,
        "width": w,
        "height": h,
        "channels": ch,
        "pixels_len": len(raw),
        "pixel_crc32": zlib.crc32(raw) & 0xFFFFFFFF,
        "pixel_fnv64": fnv64_bytes(raw),
        "transform_fnv64": fnv64_transform_flip_luma(raw, w, h, ch),
        "raw": raw,
    }


def validate_png_artifact(png_path: Path, expected_raw: bytes, width: int,
                          height: int, channels: int) -> dict:
    from PIL import Image
    data = png_path.read_bytes()
    im = Image.open(png_path)
    im.load()
    decoded = im.tobytes()
    pixel_exact = decoded == expected_raw
    max_diff = 0
    if not pixel_exact:
        diffs = [abs(a - b) for a, b in zip(decoded, expected_raw)]
        max_diff = max(diffs) if diffs else 255
        if len(decoded) != len(expected_raw):
            max_diff = 255

    # Independent container/zlib stream verification
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise RuntimeError("encoded output lacks PNG signature")
    pos = 8
    idat = bytearray()
    chunks = []
    crcs_ok = True
    while pos + 12 <= len(data):
        ln = struct.unpack(">I", data[pos:pos + 4])[0]
        typ = data[pos + 4:pos + 8]
        payload = data[pos + 8:pos + 8 + ln]
        stored = struct.unpack(">I", data[pos + 8 + ln:pos + 12 + ln])[0]
        computed = zlib.crc32(typ + payload) & 0xFFFFFFFF
        if stored != computed:
            crcs_ok = False
        chunks.append({"type": typ.decode("ascii", "replace"), "len": ln})
        if typ == b"IDAT":
            idat += payload
        pos += 12 + ln
    freed_scan = zlib.decompress(bytes(idat))
    expected_scan_len = (width * channels + 1) * height
    return {
        "format": "PNG (8-bit RGB, non-interlaced)",
        "width": im.size[0],
        "height": im.size[1],
        "mode": im.mode,
        "pixels_exact_vs_input_raw": pixel_exact,
        "max_diff": max_diff,
        "output_size_bytes": len(data),
        "output_sha256": sha256_bytes(data),
        "output_crc32": zlib.crc32(data) & 0xFFFFFFFF,
        "output_fnv64": fnv64_bytes(data),
        "png_chunk_crcs_ok": crcs_ok,
        "chunks": chunks,
        "decompressed_scanlines_len": len(freed_scan),
        "expected_scanlines_len": expected_scan_len,
        "zlib_stream_ok": len(freed_scan) == expected_scan_len,
    }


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
    exe = work / f"image-{workload}.bin"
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
    stripped = work / f"image-{workload}.stripped"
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


def checksum_stdout_digest(checks: dict[str, int]) -> str:
    return sha256_bytes("\n".join(f"{k}={v}" for k, v in sorted(checks.items())).encode())


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-debug" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(COMPETITIVE / "results" / "a1.20-image"))
    ap.add_argument("--work-dir", default="/var/tmp/chem-work-a1.20-image")
    ap.add_argument("--cpu", type=int, default=None)
    args = ap.parse_args()

    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    work_root = Path(args.work_dir)
    work_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="image-run-", dir=str(work_root)))

    targets = json.loads(TARGETS_PATH.read_text())
    suite_target = targets["suites"][SUITE]
    gates = suite_target["gates"]
    target_workloads = suite_target["workloads"]

    sys.path.insert(0, str(HERE))
    import fixture as fixture_mod

    fixtures_dir = work / "fixtures"
    fixture_manifest = fixture_mod.make_fixtures(fixtures_dir)
    (out_dir / "fixture_manifest.json").write_text(
        json.dumps(fixture_manifest, indent=2, sort_keys=True) + "\n")

    # ── Independent reference oracle (Pillow; not rival timing) ──────────────
    photo_png_path = fixtures_dir / "photo.png"
    ui_png_path = fixtures_dir / "ui.png"
    photo_raw_path = fixtures_dir / "photo.rgb"
    photo_raw = photo_raw_path.read_bytes()
    oracle_photo = oracle_decode_png(photo_png_path)
    if oracle_photo["raw"] != photo_raw:
        raise RuntimeError("fixture self-check failed: photo.png != photo.rgb")
    oracle_ui = oracle_decode_png(ui_png_path)
    oracle_meta = {
        "schema": "chemical-a1.20-image-oracle.v1",
        "role": "independent Pillow reference decode/encode correctness oracle only; NOT rival timing",
        "pillow_version": fixture_manifest["pillow_version"],
        "photo_png": {k: v for k, v in oracle_photo.items() if k != "raw"},
        "ui_png": {k: v for k, v in oracle_ui.items() if k != "raw"},
        "photo_raw_rgb": {
            "size_bytes": len(photo_raw),
            "pixel_sha256": sha256_bytes(photo_raw),
            "pixel_crc32": zlib.crc32(photo_raw) & 0xFFFFFFFF,
            "pixel_fnv64": fnv64_bytes(photo_raw),
        },
        "unavailable_format_fixtures": {
            "photo.jpg": {
                "reference_note": "reference oracle metadata only; no Chemical decode/encode result and no rival timing",
            },
            "photo.webp": {
                "reference_note": "reference oracle metadata only; no Chemical decode/encode result and no rival timing",
            },
            "ui.webp": {
                "reference_note": "reference oracle metadata only; no Chemical decode/encode result and no rival timing",
            },
        },
    }
    (out_dir / "oracle_manifest.json").write_text(
        json.dumps(oracle_meta, indent=2, sort_keys=True) + "\n")

    rival_proc = subprocess.run([sys.executable, str(HERE / "rivals" / "probe.py"), "--json"],
                                capture_output=True, text=True)
    rivals = json.loads(rival_proc.stdout)
    (out_dir / "rival_probes.json").write_text(json.dumps(rivals, indent=2, sort_keys=True) + "\n")

    if args.cpu is not None:
        cpu = args.cpu
        if hasattr(os, "sched_getaffinity") and cpu not in os.sched_getaffinity(0):
            print(f"cpu {cpu} not in allowed affinity set", file=sys.stderr)
            return 2
    else:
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
        "pin_mechanism": "taskset -c <cpu> around /usr/bin/time child" if pinned else None,
        "load_1m_start": load_start,
        "load_1m_max": load_start,
        "load_ok": False,
    }

    results_workloads = {}
    raw_runs = {}
    runtime_audit_summary = {}
    source_audit_all = {}

    for workload in PNG_WORKLOADS:
        if workload == "png-decode-photo":
            inp_path = photo_png_path
            oracle = oracle_photo
            kind = "decode"
            timing_key = "decode_ns"
        elif workload == "png-decode-ui":
            inp_path = ui_png_path
            oracle = oracle_ui
            kind = "decode"
            timing_key = "decode_ns"
        else:
            inp_path = photo_raw_path
            oracle = None
            kind = "encode"
            timing_key = "encode_ns"

        try:
            comp = compile_workload(compiler, workload, work)
            src_audit = audit_chemical_sources(HERE / workload)
            if not src_audit["safe_tier_zero_unsafe"]:
                raise RuntimeError(f"{workload}: source token audit failed")
            source_audit_all[workload] = src_audit
            rt_allow = run_runtime_audit(comp["exe"], allow_pthread=True)
            rt_strict = run_runtime_audit(comp["exe"], allow_pthread=False)
            runtime_audit_summary[workload] = {
                "allow_pthread": rt_allow,
                "strict": rt_strict,
            }
            if rt_allow["rc"] != 0 or not rt_allow["result"].get("ok", False):
                raise RuntimeError(f"{workload}: runtime audit with --allow-pthread failed")

            artifact_path = work / f"artifact-{workload}"
            if kind == "decode":
                parity_cmd = [str(comp["exe"]), str(inp_path), str(artifact_path)]
            else:
                parity_cmd = [str(comp["exe"]), str(inp_path), "3840", "2160", "3",
                              str(artifact_path)]

            load_samples.append(load1())
            pre = run_measured(parity_cmd, cpu)
            load_samples.append(load1())
            if pre["rc"] != 0:
                raise RuntimeError(f"{workload}: parity run rc={pre['rc']} stderr={pre['stderr'][-500:]}")
            pre_checks, pre_timings = parse_output(pre["stdout"])
            if timing_key not in pre_timings:
                raise RuntimeError(f"{workload}: missing {timing_key} in stdout: {pre['stdout']!r}")
            if not artifact_path.exists():
                raise RuntimeError(f"{workload}: parity artifact missing")

            if kind == "decode":
                expected_checks = {
                    "width": oracle["width"],
                    "height": oracle["height"],
                    "channels": oracle["channels"],
                    "pixels_len": oracle["pixels_len"],
                    "pixel_crc32": oracle["pixel_crc32"],
                    "pixel_fnv64": oracle["pixel_fnv64"],
                    "transform_fnv64": oracle["transform_fnv64"],
                }
                got_raw = artifact_path.read_bytes()
                raw_exact = got_raw == oracle["raw"]
                if not raw_exact:
                    raise RuntimeError(f"{workload}: decoded raw pixel bytes differ from Pillow oracle")
                if pre_checks != expected_checks:
                    raise RuntimeError(f"{workload}: checksum mismatch observed={pre_checks} expected={expected_checks}")
                artifact_info = {
                    "mode": "png-decode-exact-bytes",
                    "decoded_raw_sha256": sha256_bytes(got_raw),
                    "decoded_raw_bytes": len(got_raw),
                    "pixel_max_diff": 0,
                    "exact_bytes_vs_pillow_oracle": True,
                }
                artifact_path.unlink()
            else:
                expected_input_checks = {
                    "width": 3840,
                    "height": 2160,
                    "channels": 3,
                    "input_len": len(photo_raw),
                    "input_crc32": zlib.crc32(photo_raw) & 0xFFFFFFFF,
                    "input_fnv64": fnv64_bytes(photo_raw),
                }
                for k, v in expected_input_checks.items():
                    if pre_checks.get(k) != v:
                        raise RuntimeError(f"{workload}: input checksum {k} mismatch observed={pre_checks.get(k)} expected={v}")
                png_info = validate_png_artifact(artifact_path, photo_raw, 3840, 2160, 3)
                if not png_info["pixels_exact_vs_input_raw"] or png_info["max_diff"] != 0:
                    raise RuntimeError(f"{workload}: Pillow pixel parity failed max_diff={png_info['max_diff']}")
                if not png_info["png_chunk_crcs_ok"] or not png_info["zlib_stream_ok"]:
                    raise RuntimeError(f"{workload}: PNG container/zlib validation failed")
                expected_checks = dict(expected_input_checks)
                expected_checks["output_len"] = png_info["output_size_bytes"]
                expected_checks["output_crc32"] = png_info["output_crc32"]
                expected_checks["output_fnv64"] = png_info["output_fnv64"]
                for k in ("output_len", "output_crc32", "output_fnv64"):
                    if pre_checks.get(k) != expected_checks[k]:
                        raise RuntimeError(f"{workload}: {k} mismatch observed={pre_checks.get(k)} expected={expected_checks[k]}")
                artifact_info = png_info
                artifact_info["artifact_bytes"] = artifact_path.stat().st_size
                artifact_info["artifact_sha256"] = sha256_file(artifact_path)
                artifact_info["input_bytes"] = len(photo_raw)
                artifact_info["compressed_ratio_vs_raw"] = png_info["output_size_bytes"] / len(photo_raw)
                artifact_path.unlink()

            parity_stdout_sha = checksum_stdout_digest(pre_checks)

            # Timing runs without output artifact; stdout checksums checked every run.
            timing_cmd = [str(comp["exe"]), str(inp_path)]
            if kind == "encode":
                timing_cmd += ["3840", "2160", "3"]

            for _ in range(args.warmup):
                r = run_measured(timing_cmd, cpu)
                load_samples.append(load1())
                if r["rc"] != 0:
                    raise RuntimeError(f"{workload}: warmup failed rc={r['rc']}")
                c, t = parse_output(r["stdout"])
                if c != expected_checks or timing_key not in t:
                    raise RuntimeError(f"{workload}: warmup parity mismatch checks={c}")
            codec_ns: list[int] = []
            transform_ns: list[int] = []
            wall_ms: list[float] = []
            rss_kb: list[int] = []
            checks_seen = []
            for idx in range(args.runs):
                r = run_measured(timing_cmd, cpu)
                load_samples.append(load1())
                if r["rc"] != 0:
                    raise RuntimeError(f"{workload}: run {idx} rc={r['rc']} stderr={r['stderr'][-400:]}")
                c, t = parse_output(r["stdout"])
                if c != expected_checks or timing_key not in t:
                    raise RuntimeError(f"{workload}: run {idx} parity mismatch checks={c}")
                codec_ns.append(int(t[timing_key]))
                if "transform_ns" in t:
                    transform_ns.append(int(t["transform_ns"]))
                wall_ms.append(r["wall_ms"])
                rss_kb.append(r["maxrss_kb"])
                checks_seen.append(c)

            codec_ms = [x / 1_000_000.0 for x in codec_ns]
            st_codec = stats(codec_ms)
            st_wall = stats(wall_ms)
            peak_rss_mib = max(rss_kb) / 1024.0
            med_rss_mib = statistics.median(rss_kb) / 1024.0
            target_ms = target_workloads[workload]["chemical_target_ms"]
            speed_numeric = st_codec["median"] <= target_ms
            rss_ok = peak_rss_mib <= gates["peak_rss_mib_max"]
            stripped_ok = comp["stripped_kib"] <= gates["stripped_kib_max"]
            target_info = {
                "bars": {
                    "chemical_target_ms": target_ms,
                    "peak_rss_mib_max": gates["peak_rss_mib_max"],
                    "stripped_kib_max": gates["stripped_kib_max"],
                },
                "recorded_from": "bench/competitive/targets.json suites.image",
                "numeric_checks": [
                    {"name": "median_codec_ms_vs_target_ms", "measured": st_codec["median"],
                     "bar": target_ms, "numeric_pass": speed_numeric,
                     "comparable": False,
                     "note": "target bar comes from upstream image fixtures; this run uses deterministic synthetic 4K fixtures and an exploratory TCC build"},
                    {"name": "peak_rss_mib_vs_max", "measured": peak_rss_mib,
                     "bar": gates["peak_rss_mib_max"], "numeric_pass": rss_ok, "comparable": True},
                    {"name": "stripped_kib_vs_max", "measured": comp["stripped_kib"],
                     "bar": gates["stripped_kib_max"], "numeric_pass": stripped_ok, "comparable": True},
                ],
                "targets_met": False,
                "claim_eligible": False,
                "reason": ("Exploratory local run: deterministic synthetic 4K fixtures (not the upstream fixture corpus), "
                           "pinned rivals unavailable, shared-host load recorded; target bars are goals, not claimed results."),
            }
            transform_stats = stats([x / 1_000_000.0 for x in transform_ns]) if transform_ns else None
            wres = {
                "name": workload,
                "kind": kind,
                "tier": "exploratory",
                "workload_tier": "idiomatic-safe",
                "status": "measured_exploratory",
                "labels": ["exploratory", "not-a-claim", "synthetic-4k-fixture", "rivals-unavailable"],
                "rival_status": "unavailable",
                "fixture": {
                    "name": "photo.png" if workload == "png-decode-photo" else
                            "ui.png" if workload == "png-decode-ui" else "photo.rgb",
                    "synthetic": True,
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
                    "pthread_note": "import std/fs/environment pulls unused pthread_create/pthread_join symbols; workloads are single-threaded and declare explicit_threads=false, --allow-pthread is used for the clean audit.",
                },
                "parity": {
                    "ok": True,
                    "mode": "png-pixel-max_diff=0+exact-digest",
                    "pixel_max_diff": 0,
                    "expected_checks": expected_checks,
                    "observed_checks": pre_checks,
                    "checksum_stdout_sha256": parity_stdout_sha,
                    "artifact": artifact_info,
                    "preflight": {
                        "command": " ".join(parity_cmd),
                        "rc": pre["rc"],
                        "wall_ms": pre["wall_ms"],
                        "maxrss_kb": pre["maxrss_kb"],
                        "timing_ns": pre_timings[timing_key],
                    },
                },
                "measurements": {
                    "runs": args.runs,
                    "warmup": args.warmup,
                    "timing_key": timing_key,
                    "timing_ns_samples": codec_ns,
                    "codec_ms_samples": codec_ms,
                    "median_ms": st_codec["median"],
                    "mean_ms": st_codec["mean"],
                    "min_ms": st_codec["min"],
                    "max_ms": st_codec["max"],
                    "mad_ms": st_codec["mad"],
                    "transform_ms_stats": transform_stats,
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
                "timing_ns_samples": codec_ns,
                "transform_ns_samples": transform_ns,
                "wall_ms_samples": wall_ms,
                "rss_kb_samples": rss_kb,
                "checksum_outputs": checks_seen,
                "parity_stdout": pre["stdout"],
                "commands": [comp["command"], " ".join(parity_cmd), " ".join(timing_cmd)],
            }
            print(f"image/{workload}: ok median={st_codec['median']:.3f} ms "
                  f"peak_rss={peak_rss_mib:.2f} MiB stripped={comp['stripped_kib']:.1f} KiB "
                  f"parity=exact unsafe={src_audit['unsafe_tokens']}", flush=True)
        except Exception as exc:
            results_workloads[workload] = {
                "name": workload, "status": "error", "error": str(exc),
                "tier": "exploratory", "claim": False,
            }
            print(f"image/{workload}: ERROR {exc}", file=sys.stderr)
            shutil.rmtree(work, ignore_errors=True)
            return 3

    # ── Honest unavailable rows for JPEG/WebP workloads ──────────────────────
    unavail_fixture_map = {
        "jpeg-420-decode": "photo_jpeg",
        "jpeg-420-encode": "photo_raw_rgb",
        "webp-vp8-decode": "photo_webp",
        "webp-vp8l-decode": "ui_webp",
        "webp-vp8l-encode": "ui_webp",
    }
    unavail_reason = (
        "No safe-tier Chemical JPEG/WebP codec exists in the repository or this bounded A1.20 image track; "
        "no Chemical implementation, parity result, timing, RSS or binary size is claimed for this workload. "
        "Recorded unavailable (not zero) with fixture hashes and reference targets only."
    )
    for workload in UNAVAILABLE_WORKLOADS:
        target_ms = target_workloads[workload]["chemical_target_ms"]
        fx = unavail_fixture_map[workload]
        fx_info = fixture_manifest["fixtures"][fx]
        results_workloads[workload] = {
            "name": workload,
            "kind": "decode" if workload.endswith("decode") else "encode",
            "tier": "exploratory",
            "workload_tier": "idiomatic-safe",
            "status": "unavailable",
            "labels": ["exploratory", "not-a-claim", "a1.20", "synthetic-4k-fixture",
                       "unavailable-codec", "rivals-unavailable"],
            "rival_status": "unavailable",
            "reason": unavail_reason,
            "unavailable": {
                "reason": unavail_reason,
                "failure_class": "format-codec-out-of-bounded-a120-scope",
                "minimum_install_or_impl": [
                    "Add a safe-tier Chemical JPEG baseline 4:2:0 decoder/encoder (in lang/libs or benchmark-local safe code) with exact pixel-oracle parity.",
                    "Add a safe-tier Chemical WebP VP8 lossy / VP8L lossless decoder and VP8L encoder with exact parity and no raw/FFI constructs.",
                    "Then re-run suite same-host with pinned Blood/libjpeg-turbo/libwebp rivals provisioned.",
                ],
            },
            "fixture": {
                "name": fx_info["path"],
                "kind": fx_info["kind"],
                "synthetic": True,
                "width": fx_info["width"],
                "height": fx_info["height"],
                "size_bytes": fx_info["size_bytes"],
                "sha256": fx_info["sha256"],
            },
            "source_audit": None,
            "runtime_audit": None,
            "compute": None,
            "parity": {
                "ok": False,
                "mode": "not-run-unavailable-codec",
                "pixel_max_diff": None,
                "reason": "workload not implemented; no parity claimed",
            },
            "measurements": None,
            "targets": {
                "bars": {
                    "chemical_target_ms": target_ms,
                    "peak_rss_mib_max": gates["peak_rss_mib_max"],
                    "stripped_kib_max": gates["stripped_kib_max"],
                },
                "recorded_from": "bench/competitive/targets.json suites.image",
                "numeric_checks": [],
                "targets_met": False,
                "claim_eligible": False,
                "reason": "Workload unavailable: no safe chemical codec implemented; bars are goals only.",
            },
            "rivals": {
                "status": "unavailable",
                "measurements": None,
                "entries": [{"name": r["name"], "pinned": r["pinned"], "status": r["status"]}
                            for r in rivals["rivals"]],
            },
            "commands": {"compile": None, "parity": None, "timing": None},
            "claim": {"kind": "perf", "targets_met": False, "claimed": False, "losses": []},
        }
        raw_runs[workload] = {
            "status": "unavailable",
            "reason": unavail_reason,
            "measurements": None,
        }
        print(f"image/{workload}: unavailable (no safe chemical codec; no fabricated values)", flush=True)

    load_max = max(load_samples) if load_samples else load_start
    host_env["load_1m_max"] = load_max
    host_env["load_ok"] = load_max <= 0.5
    head = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"],
                          capture_output=True, text=True).stdout.strip()
    dirty = bool(subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain"],
                                capture_output=True, text=True).stdout.strip())
    ver = subprocess.run([str(compiler), "--version"], capture_output=True, text=True).stdout.strip()

    # Aggregate safe-tier audit
    all_files = {}
    totals = {"unsafe": 0, "ffi": 0, "raw": 0, "asm": 0}
    raw_text_unsafe = 0
    for w, audit in source_audit_all.items():
        for path, info in audit["tokens_by_file"].items():
            all_files[path] = info
            totals["unsafe"] += info["unsafe_tokens"]
            totals["ffi"] += info["ffi_tokens"]
            totals["raw"] += info["raw_tokens"]
            totals["asm"] += info["asm_tokens"]
        raw_text_unsafe += audit["raw_text_unsafe_token_count"]
    safe_audit = {
        "schema": "chemical-a1.20-image-safe-audit.v1",
        "suite": "image",
        "audited_chemical_workloads": PNG_WORKLOADS,
        "unavailable_workloads_no_chemical_source": UNAVAILABLE_WORKLOADS,
        "tokens_by_file": all_files,
        "totals": {
            "unsafe_tokens": totals["unsafe"],
            "ffi_tokens": totals["ffi"],
            "raw_tokens": totals["raw"],
            "asm_tokens": totals["asm"],
            "raw_text_unsafe_token_count": raw_text_unsafe,
        },
        "safe_tier_zero_unsafe": (
            totals["unsafe"] == 0 and totals["ffi"] == 0 and
            totals["raw"] == 0 and totals["asm"] == 0
        ),
        "runtime_audits": runtime_audit_summary,
        "runtime_audit_note": (
            "All measured binaries are audited with harness/audit_runtime.py --allow-pthread "
            "(explicit disclosure of unused std/fs/environment pthread symbols); strict audit "
            "without --allow-pthread is also recorded. Single-threaded workloads."
        ),
    }
    (out_dir / "safe-audit.json").write_text(json.dumps(safe_audit, indent=2, sort_keys=True) + "\n")

    results = {
        "schema": "chemical-a1.20-image.v1",
        "suite": SUITE,
        "tier": "exploratory",
        "workload_tier": "idiomatic-safe",
        "status": "exploratory",
        "claim": False,
        "labels": ["exploratory", "not-a-claim", "a1.20", "synthetic-4k-fixture",
                   "partial-coverage-png-only", "rivals-unavailable"],
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "commit": {"head": head, "head_dirty": dirty},
        "compiler": {
            "path": str(compiler),
            "sha256": sha256_file(compiler),
            "version": ver,
            "flags": ["--mode", "release_fast", "--no-cache"],
            "kind": "tcc",
            "note": "A single copied TCCCompiler (+ required libtcc.so beside it) was used sequentially for all runs; worktree was not rebuilt.",
        },
        "environment": host_env,
        "fixture": fixture_manifest,
        "oracle": oracle_meta,
        "targets_source": {
            "path": "bench/competitive/targets.json",
            "suite": SUITE,
            "gates": gates,
            "workloads": target_workloads,
        },
        "rivals": rivals,
        "workloads": results_workloads,
        "safe_audit": {
            "summary_file": "safe-audit.json",
            "unsafe_tokens": totals["unsafe"],
            "ffi_tokens": totals["ffi"],
            "raw_tokens": totals["raw"],
            "asm_tokens": totals["asm"],
            "safe_tier_zero_unsafe": safe_audit["safe_tier_zero_unsafe"],
            "measured_workloads_runtime_audit_ok": all(
                runtime_audit_summary[w]["allow_pthread"]["result"].get("ok", False)
                for w in PNG_WORKLOADS if w in runtime_audit_summary
            ),
        },
        "harness_validation": {
            "attempted": False,
            "reason": (
                "Suite-local exploratory results schema used because pinned rivals (Blood, libpng, "
                "libjpeg-turbo, libwebp) are unavailable on this host; harness run would emit "
                "unavailable-only rival receipts without a Chemical measurement. No claim-grade receipt exists and none is claimed."
            ),
            "harness_tools_used": [
                "bench/competitive/harness/audit_runtime.py --json --allow-pthread <binary> (zero-runtime audit)",
            ],
        },
        "limitations": [
            "Exploratory/not-a-claim: shared host, load may exceed max_load_1m=0.5; TCCCompiler copied debug binary; no pinned release host.",
            "All PNG results use deterministic synthetic 3840x2160 RGB fixtures (not upstream photo/UI corpora); target ms bars are not comparable and no target is claimed met.",
            "Pinned rivals Blood v0.0.17, libpng, libjpeg-turbo, libwebp are unavailable on host; no rival timing/size/RSS is measured or fabricated.",
            "5 of 8 targets.json image workloads (JPEG 4:2:0 decode/encode, WebP VP8 decode, WebP VP8L decode/encode) are unavailable: no safe Chemical codec implemented in this bounded track; no fake parity or placeholder numbers.",
            "PNG codec is benchmark-local safe Chemical (supports 8-bit non-interlaced grayscale/GA/RGB/RGBA/8-bit-indexed PNG, zlib/DEFLATE stored/fixed/dynamic inflate, all 5 filters, adaptive-filter fixed-Huffman LZ77 encode); interlaced/<8-bit PNGs are rejected.",
            "Safe-tier Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audit passes only with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols; single-threaded.",
            "Pillow used only as independent fixture generator/correctness oracle, never rival timing.",
        ],
    }

    (out_dir / "results.json").write_text(json.dumps(results, indent=2, sort_keys=True) + "\n")
    (out_dir / "raw_runs.json").write_text(json.dumps({
        "schema": "chemical-a1.20-image-raw-runs.v1",
        "suite": SUITE,
        "compiler_sha256": sha256_file(compiler),
        "workloads": raw_runs,
    }, indent=2, sort_keys=True) + "\n")

    # Markdown summary
    lines = []
    lines.append("# A1.20 image suite exploratory results (PNG safe codec; JPEG/WebP unavailable)\n")
    lines.append("> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**")
    lines.append("> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libpng, libjpeg-turbo, libwebp) are")
    lines.append("> **unavailable** and carry no fabricated values. Five of eight workloads (JPEG/WebP) are")
    lines.append("> **unavailable** (no safe Chemical codec implemented in bounded scope) and carry no timing/RSS/size.")
    lines.append("> Fixtures are deterministic synthetic 3840x2160 RGB images (not upstream photo/UI corpora).\n")
    lines.append(f"- Commit: `{head}` (dirty={dirty})")
    lines.append(f"- Compiler: `{compiler}` (sha256 `{results['compiler']['sha256']}`; `{ver}`)")
    lines.append(f"- Host: {host_env['cpu']}, {host_env['vcpus']} vCPUs, {host_env['os']}, kernel {host_env['kernel']}")
    lines.append(f"- CPU pin: `{host_env['cpu_pin']}` pinned={pinned}; load1m start/max `{load_start:.2f}`/`{load_max:.2f}` (load_ok={host_env['load_ok']})")
    lines.append("- Fixture: deterministic synthetic 4K RGB (`photo.png`, `ui.png`, `photo.jpg`, `photo.webp`, `ui.webp`, `photo.rgb`); hashes in `fixture_manifest.json`.")
    lines.append("- Rivals: " + "; ".join(f"{r['name']} {r['pinned']} = {r['status']}" for r in rivals["rivals"]))
    lines.append("")
    lines.append("## Measured rows (safe-tier Chemical PNG; exploratory)\n")
    lines.append("| Workload | Runs | Codec median ms | Codec min/max ms | Transform median ms | Wall median ms | Peak RSS MiB | Stripped KiB | Parity | Unsafe tokens |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---|---:|")
    for w in PNG_WORKLOADS:
        r = results_workloads[w]
        if r.get("status") != "measured_exploratory":
            continue
        m = r["measurements"]
        tr = m.get("transform_ms_stats")
        tr_s = f"{tr['median']:.3f}" if tr else "n/a"
        lines.append(
            f"| `{w}` | {m['runs']} (+{m['warmup']} warmup) | {m['median_ms']:.3f} | "
            f"{m['min_ms']:.3f}/{m['max_ms']:.3f} | {tr_s} | {m['wall_median_ms']:.3f} | "
            f"{m['peak_rss_mib']:.2f} | {m['stripped_kib']:.1f} | "
            f"exact max_diff=0 (Pillow oracle + digest) | {r['source_audit']['unsafe_tokens']} |")
    lines.append("")
    lines.append("## Target bars copied from targets.json (not claimed)\n")
    lines.append("| Workload | target ms | measured codec median ms | ms comparable? | RSS max MiB (bar/measured/pass) | stripped KiB max (bar/measured/pass) |")
    lines.append("|---|---:|---:|---|---|---|")
    for w in WORKLOADS:
        r = results_workloads[w]
        bars = r["targets"]["bars"]
        if r.get("status") == "measured_exploratory":
            m = r["measurements"]
            checks = {c["name"]: c for c in r["targets"]["numeric_checks"]}
            rss = checks["peak_rss_mib_vs_max"]
            sz = checks["stripped_kib_vs_max"]
            lines.append(
                f"| `{w}` | {bars['chemical_target_ms']} | {m['median_ms']:.3f} | no (synthetic 4K fixture vs upstream) | "
                f"{bars['peak_rss_mib_max']} / {rss['measured']:.2f} / {rss['numeric_pass']} | "
                f"{bars['stripped_kib_max']} / {sz['measured']:.1f} / {sz['numeric_pass']} |")
        else:
            lines.append(
                f"| `{w}` | {bars['chemical_target_ms']} | unavailable | n/a | "
                f"{bars['peak_rss_mib_max']} / n/a / n/a | {bars['stripped_kib_max']} / n/a / n/a |")
    lines.append("")
    lines.append("## PNG parity, container validation, and audits\n")
    for w in PNG_WORKLOADS:
        r = results_workloads[w]
        p = r["parity"]
        a = p["artifact"]
        lines.append(f"- `{w}`: parity `{p['mode']}` ok={p['ok']} max_diff={p['pixel_max_diff']}; "
                     f"checksum stdout sha256 `{p['checksum_stdout_sha256'][:16]}…`.")
        if r["kind"] == "decode":
            lines.append(f"  - decoded raw pixels exact vs Pillow oracle: {a['exact_bytes_vs_pillow_oracle']}, "
                         f"{a['decoded_raw_bytes']} B sha256 `{a['decoded_raw_sha256'][:16]}…`; transform luma+flip digest matches oracle.")
        else:
            lines.append(f"  - encoded PNG: {a['output_size_bytes']} B (ratio {a['compressed_ratio_vs_raw']:.3f}x raw), "
                         f"Pillow RGB exact={a['pixels_exact_vs_input_raw']}, max_diff={a['max_diff']}, "
                         f"chunk CRCs ok={a['png_chunk_crcs_ok']}, zlib stream ok={a['zlib_stream_ok']} "
                         f"({a['decompressed_scanlines_len']} scanline bytes).")
    lines.append(f"- Safe-tier source audit totals across measured PNG Chemical sources: "
                 f"unsafe={totals['unsafe']}, ffi={totals['ffi']}, raw={totals['raw']}, asm={totals['asm']} "
                 f"(raw text unsafe token count={raw_text_unsafe}).")
    for w in PNG_WORKLOADS:
        ra = runtime_audit_summary[w]["allow_pthread"]["result"]
        lines.append(f"- `{w}` runtime audit (with `--allow-pthread` disclosure of unused pthread symbols): "
                     f"ok={ra.get('ok')}, linked_libs={ra.get('linked_libs')}, forbidden={ra.get('forbidden_count')}, "
                     f"unexpected_libs={ra.get('unexpected_libs')}.")
    lines.append("")
    lines.append("## Unavailable workloads (honest; no fabricated values)\n")
    for w in UNAVAILABLE_WORKLOADS:
        r = results_workloads[w]
        bars = r["targets"]["bars"]
        lines.append(f"- `{w}`: **unavailable** — {r['reason']} "
                     f"(fixture `{r['fixture']['name']}` {r['fixture']['size_bytes']} B sha256 `{r['fixture']['sha256'][:16]}…`; "
                     f"target {bars['chemical_target_ms']} ms recorded from targets.json as goal only)")
    lines.append("")
    lines.append("## Rival unavailable status\n")
    for rv in rivals["rivals"]:
        lines.append(f"- **{rv['name']}** (pinned `{rv['pinned']}`): **{rv['status']}** — {rv.get('reason','')}")
        for inst in rv.get("minimum_install", []):
            lines.append(f"  - install: {inst}")
    lines.append("")
    lines.append("## Exact commands\n")
    for w in PNG_WORKLOADS:
        r = results_workloads[w]
        c = r["commands"]
        lines.append(f"- `{w}` compile: `{c['compile']}`")
        lines.append(f"- `{w}` parity: `{c['parity']}`")
        lines.append(f"- `{w}` timing: `{c['timing']}`")
    lines.append("")
    lines.append("## Limitations / no-claims\n")
    for lim in results["limitations"]:
        lines.append(f"- {lim}")
    lines.append("- Raw samples and commands are in `raw_runs.json`; full structured record in `results.json`; "
                 "rival probe in `rival_probes.json`; fixture hashes in `fixture_manifest.json`; oracle metadata in `oracle_manifest.json`; "
                 "audit in `safe-audit.json`.")
    lines.append("")
    (out_dir / "summary.md").write_text("\n".join(lines) + "\n")

    shutil.rmtree(work, ignore_errors=True)
    print(f"wrote results to {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
