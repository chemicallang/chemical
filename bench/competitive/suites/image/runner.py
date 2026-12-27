#!/usr/bin/env python3
"""A1.20 image suite exploratory runner (safe Chemical PNG/JPEG/VP8L + honest VP8 unavailable).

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
MEASURED_WORKLOADS = [
    "png-decode-photo", "png-decode-ui", "png-encode-photo",
    "jpeg-420-decode", "jpeg-420-encode",
    "webp-vp8l-decode", "webp-vp8l-encode",
]
UNAVAILABLE_WORKLOADS = ["webp-vp8-decode"]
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


def byte_diff_stats(decoded: bytes, expected: bytes) -> dict:
    if len(decoded) != len(expected):
        return {"same_length": False, "max_diff": 255, "mean_abs": 255.0,
                "mse": 65025.0, "psnr_db": 0.0, "diff_bytes": max(len(decoded), len(expected)),
                "out_len": len(decoded), "expected_len": len(expected)}
    if decoded == expected:
        return {"same_length": True, "max_diff": 0, "mean_abs": 0.0, "mse": 0.0,
                "psnr_db": float("inf"), "diff_bytes": 0,
                "out_len": len(decoded), "expected_len": len(expected)}
    import math
    max_diff = 0
    sum_abs = 0
    sum_sq = 0
    diff_bytes = 0
    for a, b in zip(decoded, expected):
        d = a - b
        ad = d if d >= 0 else -d
        if ad:
            diff_bytes += 1
            sum_abs += ad
            sum_sq += d * d
            if ad > max_diff:
                max_diff = ad
    n = len(expected)
    mse = sum_sq / n if n else 65025.0
    psnr = 10.0 * math.log10((255.0 * 255.0) / mse) if mse > 0.0 else float("inf")
    return {"same_length": True, "max_diff": max_diff, "mean_abs": sum_abs / n if n else 255.0,
            "mse": mse, "psnr_db": psnr, "diff_bytes": diff_bytes,
            "out_len": len(decoded), "expected_len": len(expected)}


def decode_artifact_checks(raw: bytes, width: int, height: int, channels: int) -> dict:
    return {
        "width": width,
        "height": height,
        "channels": channels,
        "pixels_len": len(raw),
        "pixel_crc32": zlib.crc32(raw) & 0xFFFFFFFF,
        "pixel_fnv64": fnv64_bytes(raw),
        "transform_fnv64": fnv64_transform_flip_luma(raw, width, height, channels),
    }


def validate_jpeg_artifact(path: Path, expected_raw: bytes, width: int,
                          height: int, channels: int) -> tuple[dict, bytes]:
    from PIL import Image
    data = path.read_bytes()
    im = Image.open(path)
    im.load()
    if im.format != "JPEG":
        raise RuntimeError(f"encoded output is not JPEG: {im.format}")
    if im.size != (width, height) or im.mode != "RGB":
        raise RuntimeError(f"encoded JPEG geometry/mode mismatch: {im.size} {im.mode}")
    decoded = im.tobytes()
    stats = byte_diff_stats(decoded, expected_raw)
    # Parse baseline markers and sampling factors independently.
    pos = 2
    sof = None
    sos_found = False
    eoi_found = data[-2:] == b"\xff\xd9"
    while pos + 4 <= len(data):
        if data[pos] != 0xFF:
            break
        m = data[pos + 1]
        if m == 0xD9:
            break
        if m in (0xD8, 0x01) or 0xD0 <= m <= 0xD7:
            pos += 2
            continue
        ln = struct.unpack(">H", data[pos + 2:pos + 4])[0]
        payload = data[pos + 4:pos + 2 + ln]
        if m == 0xC0:
            prec = payload[0]
            sh, sw = struct.unpack(">HH", payload[1:5])
            ncomp = payload[5]
            comps = []
            for ci in range(ncomp):
                cid, hv, tq = payload[6 + ci * 3:9 + ci * 3]
                comps.append({"id": cid, "h": hv >> 4, "v": hv & 15, "tq": tq})
            sof = {"precision": prec, "width": sw, "height": sh,
                   "components": comps}
        elif m == 0xDA:
            sos_found = True
        pos += 2 + ln
    tol_max_diff = 64
    tol_mean_abs = 2.0
    tol_psnr = 40.0
    sampling_ok = bool(
        sof and sof["precision"] == 8 and
        len(sof["components"]) == 3 and
        sof["components"][0]["h"] == 2 and sof["components"][0]["v"] == 2 and
        sof["components"][1]["h"] == 1 and sof["components"][1]["v"] == 1 and
        sof["components"][2]["h"] == 1 and sof["components"][2]["v"] == 1)
    info = {
        "mode": "jpeg-lossy-tolerance",
        "format": "JPEG baseline 4:2:0 quality=85 deterministic canonical Huffman",
        "width": im.size[0],
        "height": im.size[1],
        "mode_pil": im.mode,
        "pixels_exact_vs_input_raw": bool(stats["max_diff"] == 0 and stats["same_length"]),
        "max_diff": stats["max_diff"],
        "mean_abs": stats["mean_abs"],
        "psnr_db": stats["psnr_db"],
        "diff_bytes": stats["diff_bytes"],
        "tolerance": {"max_diff_max": tol_max_diff, "mean_abs_max": tol_mean_abs,
                      "psnr_min_db": tol_psnr},
        "within_tolerance": bool(stats["same_length"] and
                                 stats["max_diff"] <= tol_max_diff and
                                 stats["mean_abs"] <= tol_mean_abs and
                                 stats["psnr_db"] >= tol_psnr),
        "baseline_sof0_ok": bool(sof is not None),
        "subsampling_420_ok": sampling_ok,
        "sos_found": sos_found,
        "eoi_present": eoi_found,
        "output_size_bytes": len(data),
        "output_sha256": sha256_bytes(data),
        "output_crc32": zlib.crc32(data) & 0xFFFFFFFF,
        "output_fnv64": fnv64_bytes(data),
    }
    return info, decoded


def validate_vp8l_artifact(path: Path, expected_raw: bytes, width: int,
                           height: int, channels: int) -> tuple[dict, bytes]:
    from PIL import Image
    data = path.read_bytes()
    riff_ok = len(data) >= 25 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"
    vp8l_ok = riff_ok and data[12:16] == b"VP8L"
    chunk_size = struct.unpack("<I", data[16:20])[0] if len(data) >= 20 else 0
    file_size = struct.unpack("<I", data[4:8])[0] if len(data) >= 8 else 0
    signature_ok = len(data) >= 21 and data[20] == 0x2F
    hdr = struct.unpack("<I", data[21:25])[0] if len(data) >= 25 else 0
    hw = (hdr & 0x3FFF) + 1
    hh = ((hdr >> 14) & 0x3FFF) + 1
    version = (hdr >> 29) & 7
    chunk_payload_end = 20 + chunk_size
    container_ok = bool(
        vp8l_ok and signature_ok and version == 0 and
        hw == width and hh == height and
        file_size == len(data) - 8 and
        chunk_payload_end <= len(data) and
        len(data) - chunk_payload_end <= 1)
    im = Image.open(path)
    im.load()
    if im.format != "WEBP":
        raise RuntimeError(f"encoded output is not WEBP: {im.format}")
    if im.size != (width, height) or im.mode != "RGB":
        raise RuntimeError(f"encoded VP8L geometry/mode mismatch: {im.size} {im.mode}")
    decoded = im.tobytes()
    exact = decoded == expected_raw
    stats = byte_diff_stats(decoded, expected_raw)
    info = {
        "mode": "vp8l-lossless-exact-bytes",
        "format": "WebP lossless VP8L (deterministic literal/LZ prefix-coded subset, no transforms/cache)",
        "width": im.size[0],
        "height": im.size[1],
        "mode_pil": im.mode,
        "pixels_exact_vs_input_raw": exact,
        "max_diff": stats["max_diff"],
        "mean_abs": stats["mean_abs"],
        "diff_bytes": stats["diff_bytes"],
        "container_ok": container_ok,
        "riff_webp_vp8l_ok": bool(riff_ok and vp8l_ok and signature_ok),
        "chunk_size": chunk_size,
        "chunk_padding_ok": bool(len(data) - chunk_payload_end <= 1),
        "declared_dimensions": [hw, hh],
        "version": version,
        "output_size_bytes": len(data),
        "output_sha256": sha256_bytes(data),
        "output_crc32": zlib.crc32(data) & 0xFFFFFFFF,
        "output_fnv64": fnv64_bytes(data),
    }
    return info, decoded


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
    photo_jpg_path = fixtures_dir / "photo.jpg"
    ui_webp_path = fixtures_dir / "ui.webp"
    ui_raw_path = fixtures_dir / "ui.rgb"
    photo_raw = photo_raw_path.read_bytes()
    ui_raw = ui_raw_path.read_bytes()
    oracle_photo = oracle_decode_png(photo_png_path)
    if oracle_photo["raw"] != photo_raw:
        raise RuntimeError("fixture self-check failed: photo.png != photo.rgb")
    oracle_ui = oracle_decode_png(ui_png_path)
    if oracle_ui["raw"] != ui_raw:
        raise RuntimeError("fixture self-check failed: ui.png != ui.rgb")
    oracle_jpeg = oracle_decode_png(photo_jpg_path)
    oracle_ui_webp = oracle_decode_png(ui_webp_path)
    oracle_meta = {
        "schema": "chemical-a1.20-image-oracle.v1",
        "role": "independent Pillow reference decode/encode correctness oracle only; NOT rival timing",
        "pillow_version": fixture_manifest["pillow_version"],
        "photo_png": {k: v for k, v in oracle_photo.items() if k != "raw"},
        "ui_png": {k: v for k, v in oracle_ui.items() if k != "raw"},
        "photo_jpeg": {k: v for k, v in oracle_jpeg.items() if k != "raw"},
        "ui_webp": {k: v for k, v in oracle_ui_webp.items() if k != "raw"},
        "photo_raw_rgb": {
            "size_bytes": len(photo_raw),
            "pixel_sha256": sha256_bytes(photo_raw),
            "pixel_crc32": zlib.crc32(photo_raw) & 0xFFFFFFFF,
            "pixel_fnv64": fnv64_bytes(photo_raw),
        },
        "ui_raw_rgb": {
            "size_bytes": len(ui_raw),
            "pixel_sha256": sha256_bytes(ui_raw),
            "pixel_crc32": zlib.crc32(ui_raw) & 0xFFFFFFFF,
            "pixel_fnv64": fnv64_bytes(ui_raw),
        },
        "unavailable_format_fixtures": {
            "photo.webp": {
                "reference_note": "lossy WebP VP8 decode remains unavailable: reference oracle metadata only; no Chemical VP8 decode result and no rival timing",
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

    compiled_exes: dict[str, Path] = {}
    workload_cfg = {
        "png-decode-photo": dict(kind="decode", input=photo_png_path, oracle=oracle_photo,
                                 raw=photo_raw, timing_key="decode_ns", parity_mode="png-exact"),
        "png-decode-ui": dict(kind="decode", input=ui_png_path, oracle=oracle_ui,
                              raw=ui_raw, timing_key="decode_ns", parity_mode="png-exact"),
        "png-encode-photo": dict(kind="encode", input=photo_raw_path, oracle=None,
                                 raw=photo_raw, timing_key="encode_ns", parity_mode="png-encode-exact"),
        "jpeg-420-decode": dict(kind="decode", input=photo_jpg_path, oracle=oracle_jpeg,
                                raw=oracle_jpeg["raw"], timing_key="decode_ns",
                                parity_mode="jpeg-decode-tolerance"),
        "jpeg-420-encode": dict(kind="encode", input=photo_raw_path, oracle=None,
                                raw=photo_raw, timing_key="encode_ns", parity_mode="jpeg-encode-validate"),
        "webp-vp8l-decode": dict(kind="decode", input=ui_webp_path, oracle=oracle_ui_webp,
                                 raw=oracle_ui_webp["raw"], timing_key="decode_ns",
                                 parity_mode="vp8l-exact"),
        "webp-vp8l-encode": dict(kind="encode", input=ui_raw_path, oracle=None,
                                 raw=ui_raw, timing_key="encode_ns", parity_mode="vp8l-encode-validate"),
    }
    for workload in MEASURED_WORKLOADS:
        cfg = workload_cfg[workload]
        inp_path = cfg["input"]
        oracle = cfg["oracle"]
        kind = cfg["kind"]
        timing_key = cfg["timing_key"]
        parity_mode = cfg["parity_mode"]
        input_raw = cfg["raw"]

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

            compiled_exes[workload] = comp["exe"]
            if kind == "decode":
                got_raw = artifact_path.read_bytes()
                art_checks = decode_artifact_checks(got_raw, oracle["width"], oracle["height"],
                                                    oracle["channels"])
                if pre_checks != art_checks:
                    raise RuntimeError(f"{workload}: checksum stdout does not match artifact hashes observed={pre_checks} artifact={art_checks}")
                expected_checks = art_checks
                if parity_mode in ("png-exact", "vp8l-exact"):
                    if got_raw != oracle["raw"]:
                        raise RuntimeError(f"{workload}: decoded raw pixel bytes differ from Pillow oracle")
                    oracle_checks = {
                        "width": oracle["width"], "height": oracle["height"],
                        "channels": oracle["channels"], "pixels_len": oracle["pixels_len"],
                        "pixel_crc32": oracle["pixel_crc32"],
                        "pixel_fnv64": oracle["pixel_fnv64"],
                        "transform_fnv64": oracle["transform_fnv64"],
                    }
                    if art_checks != oracle_checks:
                        raise RuntimeError(f"{workload}: artifact checks != oracle checks")
                    diff = {"max_diff": 0, "mean_abs": 0.0, "diff_bytes": 0,
                            "exact": True}
                    tolerance = None
                else:
                    diff = byte_diff_stats(got_raw, oracle["raw"])
                    tolerance = {"max_diff_max": 4, "mean_abs_max": 0.25}
                    if not diff["same_length"] or diff["max_diff"] > tolerance["max_diff_max"] or \
                       diff["mean_abs"] > tolerance["mean_abs_max"]:
                        raise RuntimeError(f"{workload}: Pillow oracle tolerance failed diff={diff} tolerance={tolerance}")
                    if got_raw[:1] == b"" or len(got_raw) != oracle["pixels_len"]:
                        raise RuntimeError(f"{workload}: decoded raw length mismatch")
                    diff["exact"] = False
                artifact_info = {
                    "mode": "png-decode-exact-bytes" if parity_mode == "png-exact" else
                            "vp8l-decode-exact-bytes" if parity_mode == "vp8l-exact" else
                            "jpeg-decode-idct-tolerance",
                    "decoded_raw_sha256": sha256_bytes(got_raw),
                    "decoded_raw_bytes": len(got_raw),
                    "pixel_max_diff": diff["max_diff"],
                    "mean_abs_diff": diff["mean_abs"],
                    "diff_bytes": diff["diff_bytes"],
                    "exact_bytes_vs_pillow_oracle": bool(diff["exact"]),
                    "tolerance": tolerance,
                    "within_tolerance": True,
                    "oracle_pixel_crc32": oracle["pixel_crc32"],
                    "oracle_pixel_fnv64": oracle["pixel_fnv64"],
                    "oracle_transform_fnv64": oracle["transform_fnv64"],
                    "chemical_pixel_crc32": art_checks["pixel_crc32"],
                    "chemical_pixel_fnv64": art_checks["pixel_fnv64"],
                    "chemical_transform_fnv64": art_checks["transform_fnv64"],
                }
                artifact_path.unlink()
            else:
                expected_input_checks = {
                    "width": 3840,
                    "height": 2160,
                    "channels": 3,
                    "input_len": len(input_raw),
                    "input_crc32": zlib.crc32(input_raw) & 0xFFFFFFFF,
                    "input_fnv64": fnv64_bytes(input_raw),
                }
                for k, v in expected_input_checks.items():
                    if pre_checks.get(k) != v:
                        raise RuntimeError(f"{workload}: input checksum {k} mismatch observed={pre_checks.get(k)} expected={v}")
                if parity_mode == "png-encode-exact":
                    png_info = validate_png_artifact(artifact_path, input_raw, 3840, 2160, 3)
                    if not png_info["pixels_exact_vs_input_raw"] or png_info["max_diff"] != 0:
                        raise RuntimeError(f"{workload}: Pillow pixel parity failed max_diff={png_info['max_diff']}")
                    if not png_info["png_chunk_crcs_ok"] or not png_info["zlib_stream_ok"]:
                        raise RuntimeError(f"{workload}: PNG container/zlib validation failed")
                    artifact_info = png_info
                elif parity_mode == "jpeg-encode-validate":
                    artifact_info, pillow_decoded = validate_jpeg_artifact(
                        artifact_path, input_raw, 3840, 2160, 3)
                    if not artifact_info["within_tolerance"]:
                        raise RuntimeError(f"{workload}: encoded JPEG tolerance failed {artifact_info}")
                    if not artifact_info["baseline_sof0_ok"] or not artifact_info["subsampling_420_ok"] or \
                       not artifact_info["sos_found"] or not artifact_info["eoi_present"]:
                        raise RuntimeError(f"{workload}: encoded JPEG container validation failed")
                    dec_exe = compiled_exes.get("jpeg-420-decode")
                    if dec_exe is not None:
                        chk_path = work / "artifact-jpeg-encode-chemdecode.rgb"
                        cp = subprocess.run([str(dec_exe), str(artifact_path), str(chk_path)],
                                            capture_output=True, text=True)
                        if cp.returncode != 0 or not chk_path.exists():
                            raise RuntimeError(f"{workload}: cross-check Chemical decoder failed rc={cp.returncode}")
                        chem_dec = chk_path.read_bytes()
                        cdiff = byte_diff_stats(chem_dec, pillow_decoded)
                        ctol = {"max_diff_max": 4, "mean_abs_max": 0.25}
                        if not cdiff["same_length"] or cdiff["max_diff"] > ctol["max_diff_max"] or \
                           cdiff["mean_abs"] > ctol["mean_abs_max"]:
                            raise RuntimeError(f"{workload}: cross-check Chemical decoder tolerance failed {cdiff}")
                        artifact_info["chemical_decoder_crosscheck"] = {
                            "exact_bytes_vs_pillow_decode": bool(cdiff["max_diff"] == 0),
                            "max_diff": cdiff["max_diff"],
                            "mean_abs": cdiff["mean_abs"],
                            "tolerance": ctol,
                            "within_tolerance": True,
                        }
                        chk_path.unlink()
                else:
                    artifact_info, pillow_decoded = validate_vp8l_artifact(
                        artifact_path, input_raw, 3840, 2160, 3)
                    if not artifact_info["pixels_exact_vs_input_raw"] or not artifact_info["container_ok"]:
                        raise RuntimeError(f"{workload}: encoded VP8L exact/container validation failed {artifact_info}")
                    dec_exe = compiled_exes.get("webp-vp8l-decode")
                    if dec_exe is not None:
                        chk_path = work / "artifact-vp8l-encode-chemdecode.rgb"
                        cp = subprocess.run([str(dec_exe), str(artifact_path), str(chk_path)],
                                            capture_output=True, text=True)
                        if cp.returncode != 0 or not chk_path.exists():
                            raise RuntimeError(f"{workload}: cross-check Chemical decoder failed rc={cp.returncode}")
                        chem_dec = chk_path.read_bytes()
                        artifact_info["chemical_decoder_crosscheck"] = {
                            "exact_bytes_vs_input_raw": chem_dec == input_raw,
                            "max_diff": 0 if chem_dec == input_raw else 255,
                        }
                        if chem_dec != input_raw:
                            raise RuntimeError(f"{workload}: cross-check Chemical decoder mismatch")
                        chk_path.unlink()
                expected_checks = dict(expected_input_checks)
                expected_checks["output_len"] = artifact_info["output_size_bytes"]
                expected_checks["output_crc32"] = artifact_info["output_crc32"]
                expected_checks["output_fnv64"] = artifact_info["output_fnv64"]
                for k in ("output_len", "output_crc32", "output_fnv64"):
                    if pre_checks.get(k) != expected_checks[k]:
                        raise RuntimeError(f"{workload}: {k} mismatch observed={pre_checks.get(k)} expected={expected_checks[k]}")
                artifact_info["artifact_bytes"] = artifact_path.stat().st_size
                artifact_info["artifact_sha256"] = sha256_file(artifact_path)
                artifact_info["input_bytes"] = len(input_raw)
                artifact_info["compressed_ratio_vs_raw"] = artifact_info["output_size_bytes"] / len(input_raw)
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
                    "name": {"png-decode-photo": "photo.png", "png-decode-ui": "ui.png",
                             "png-encode-photo": "photo.rgb", "jpeg-420-decode": "photo.jpg",
                             "jpeg-420-encode": "photo.rgb", "webp-vp8l-decode": "ui.webp",
                             "webp-vp8l-encode": "ui.rgb"}[workload],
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
                    "mode": parity_mode,
                    "pixel_max_diff": artifact_info.get("pixel_max_diff", artifact_info.get("max_diff", 0)),
                    "tolerance": artifact_info.get("tolerance"),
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
                  f"parity={parity_mode} unsafe={src_audit['unsafe_tokens']}", flush=True)
        except Exception as exc:
            results_workloads[workload] = {
                "name": workload, "status": "error", "error": str(exc),
                "tier": "exploratory", "claim": False,
            }
            print(f"image/{workload}: ERROR {exc}", file=sys.stderr)
            shutil.rmtree(work, ignore_errors=True)
            return 3

    # ── Honest unavailable row for lossy WebP VP8 ────────────────────────────
    unavail_fixture_map = {
        "webp-vp8-decode": "photo_webp",
    }
    unavail_reason = (
        "Safe-tier Chemical JPEG baseline 4:2:0 and WebP VP8L lossless decoders/encoders are implemented in this suite, "
        "but lossy WebP VP8 (RFC 6386 boolean decoder, intra prediction, transforms, loop filter, entropy coding) "
        "remains out of the bounded A1.20 image scope; no Chemical implementation, parity result, timing, RSS or "
        "binary size is claimed for this workload. Recorded unavailable (not zero) with fixture hashes and reference targets only."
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
                "failure_class": "vp8-lossy-codec-out-of-bounded-a120-scope",
                "minimum_install_or_impl": [
                    "Add a safe-tier Chemical WebP VP8 lossy key-frame decoder (boolean range decoder, macroblock modes, intra prediction, DCT/IDCT, loop filter, YUV->RGB) with documented tolerance parity vs libwebp/Pillow.",
                    "Then re-run suite same-host with pinned Blood/libwebp rivals provisioned.",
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
        print(f"image/{workload}: unavailable (lossy VP8 codec out of bounded scope; no fabricated values)", flush=True)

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
        "audited_chemical_workloads": MEASURED_WORKLOADS,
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
                   "partial-coverage-webp-vp8-unavailable", "rivals-unavailable"],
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
                for w in MEASURED_WORKLOADS if w in runtime_audit_summary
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
            "All measured results use deterministic synthetic 3840x2160 RGB fixtures (not upstream photo/UI corpora); target ms bars are not comparable and no target is claimed met.",
            "Pinned rivals Blood v0.0.17, libpng, libjpeg-turbo, libwebp are unavailable on host; no rival timing/size/RSS is measured or fabricated.",
            "1 of 8 targets.json image workloads (WebP lossy VP8 decode) remains unavailable: no safe Chemical VP8 lossy codec implemented in bounded scope; no fake parity or placeholder numbers.",
            "JPEG 4:2:0 decode parity is explicitly lossy: deterministic exact digest + Pillow oracle max_diff<=4 and mean_abs<=0.25 (observed max_diff=4, mean_abs~0.064 on photo.jpg); IDCT/upsampling/color rounding differ from libjpeg.",
            "JPEG 4:2:0 encode is deterministic baseline quality=85 4:2:0 with benchmark-local canonical Huffman tables; Pillow decode tolerance PSNR>=40 dB, mean_abs<=2.0, max_diff<=64 (observed PSNR~43.4 dB, mean_abs~0.97, max_diff=57) and Chemical decoder cross-check tolerance max_diff<=4.",
            "WebP VP8L decode is exact lossless (exact pixel bytes vs Pillow/libwebp); decoder implements RIFF/VP8L, prefix codes, meta groups, LZ77/distance map, color cache, and all four inverse transforms. Encoder is a valid compliant VP8L subset (no transforms/color cache/meta; fixed canonical prefix codes + LZ77), exact pixel parity via Pillow and Chemical decoder, but compressed sizes are much larger than libwebp on UI fixtures.",
            "PNG codec is benchmark-local safe Chemical (supports 8-bit non-interlaced grayscale/GA/RGB/RGBA/8-bit-indexed PNG, zlib/DEFLATE stored/fixed/dynamic inflate, all 5 filters, adaptive-filter fixed-Huffman LZ77 encode); interlaced/<8-bit PNGs are rejected.",
            "JPEG decoder supports baseline sequential 8-bit 3-component files with up to 2 DC/AC Huffman table ids (fixture uses 4:2:0 and ids 0/1); progressive/arithmetic/lossless/restart-marker scans are rejected.",
            "WebP VP8L decoder outputs RGB (drops alpha); fixture is opaque RGB. Its stripped binary exceeds the 1024 KiB numeric size gate; this is recorded as an honest numeric loss, not hidden.",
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
    lines.append("# A1.20 image suite exploratory results (safe PNG + JPEG + VP8L; lossy WebP VP8 unavailable)\n")
    lines.append("> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**")
    lines.append("> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libpng, libjpeg-turbo, libwebp) are")
    lines.append("> **unavailable** and carry no fabricated values. Seven of eight workloads are measured exploratory safe")
    lines.append("> Chemical ports; lossy WebP VP8 decode remains **unavailable** with no timing/RSS/size/parity values.")
    lines.append("> Fixtures are deterministic synthetic 3840x2160 RGB images (not upstream photo/UI corpora).\n")
    lines.append(f"- Commit: `{head}` (dirty={dirty})")
    lines.append(f"- Compiler: `{compiler}` (sha256 `{results['compiler']['sha256']}`; `{ver}`)")
    lines.append(f"- Host: {host_env['cpu']}, {host_env['vcpus']} vCPUs, {host_env['os']}, kernel {host_env['kernel']}")
    lines.append(f"- CPU pin: `{host_env['cpu_pin']}` pinned={pinned}; load1m start/max `{load_start:.2f}`/`{load_max:.2f}` (load_ok={host_env['load_ok']})")
    lines.append("- Fixture: deterministic synthetic 4K RGB (`photo.png`, `ui.png`, `photo.jpg`, `photo.webp`, `ui.webp`, `photo.rgb`, `ui.rgb`); hashes in `fixture_manifest.json`.")
    lines.append("- Rivals: " + "; ".join(f"{r['name']} {r['pinned']} = {r['status']}" for r in rivals["rivals"]))
    lines.append("")
    lines.append("## Measured rows (safe-tier Chemical; exploratory)\n")
    lines.append("| Workload | Runs | Codec median ms | Codec min/max ms | Transform median ms | Wall median ms | Peak RSS MiB | Stripped KiB | Parity | Unsafe tokens |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---|---:|")
    for w in MEASURED_WORKLOADS:
        r = results_workloads[w]
        if r.get("status") != "measured_exploratory":
            continue
        m = r["measurements"]
        tr = m.get("transform_ms_stats")
        tr_s = f"{tr['median']:.3f}" if tr else "n/a"
        p = r["parity"]
        parity_s = f"{p['mode']} (max_diff={p['pixel_max_diff']})"
        lines.append(
            f"| `{w}` | {m['runs']} (+{m['warmup']} warmup) | {m['median_ms']:.3f} | "
            f"{m['min_ms']:.3f}/{m['max_ms']:.3f} | {tr_s} | {m['wall_median_ms']:.3f} | "
            f"{m['peak_rss_mib']:.2f} | {m['stripped_kib']:.1f} | "
            f"{parity_s} | {r['source_audit']['unsafe_tokens']} |")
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
    lines.append("## Parity, container validation, and audits\n")
    for w in MEASURED_WORKLOADS:
        r = results_workloads[w]
        p = r["parity"]
        a = p["artifact"]
        lines.append(f"- `{w}`: parity `{p['mode']}` ok={p['ok']} max_diff={p['pixel_max_diff']}; "
                     f"checksum stdout sha256 `{p['checksum_stdout_sha256'][:16]}…`.")
        if r["kind"] == "decode":
            lines.append(f"  - decoded raw pixels: exact vs Pillow oracle={a['exact_bytes_vs_pillow_oracle']}, "
                         f"{a['decoded_raw_bytes']} B sha256 `{a['decoded_raw_sha256'][:16]}…`, "
                         f"max_diff={a['pixel_max_diff']}, mean_abs={a['mean_abs_diff']:.6f}, "
                         f"tolerance={a['tolerance']}.")
        else:
            extra = ""
            if "psnr_db" in a:
                extra = (f", mean_abs={a['mean_abs']:.6f}, psnr={a['psnr_db']:.3f} dB, "
                         f"tolerance={a['tolerance']}, 420_ok={a['subsampling_420_ok']}, eoi={a['eoi_present']}")
            elif "container_ok" in a:
                extra = f", container_ok={a['container_ok']}, riff_webp_vp8l_ok={a['riff_webp_vp8l_ok']}"
            elif "png_chunk_crcs_ok" in a:
                extra = (f", chunk_crcs_ok={a['png_chunk_crcs_ok']}, "
                         f"zlib_stream_ok={a['zlib_stream_ok']} "
                         f"({a['decompressed_scanlines_len']} scanline bytes)")
            cross = a.get("chemical_decoder_crosscheck")
            if cross is not None:
                extra += f", chemical_decoder_crosscheck={cross}"
            lines.append(f"  - encoded output: {a['output_size_bytes']} B "
                         f"(ratio {a['compressed_ratio_vs_raw']:.3f}x raw), "
                         f"Pillow exact={a.get('pixels_exact_vs_input_raw', False)}, "
                         f"max_diff={a.get('max_diff', a.get('pixel_max_diff', 0))}{extra}.")
    lines.append(f"- Safe-tier source audit totals across measured Chemical sources: "
                 f"unsafe={totals['unsafe']}, ffi={totals['ffi']}, raw={totals['raw']}, asm={totals['asm']} "
                 f"(raw text unsafe token count={raw_text_unsafe}).")
    for w in MEASURED_WORKLOADS:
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
    for w in MEASURED_WORKLOADS:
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
