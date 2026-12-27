#!/usr/bin/env python3
"""Probe A1.20 image rivals; record honest unavailable rows.

Rivals are Blood v0.0.17 and the native libraries libpng, libjpeg-turbo and
libwebp (pinned at release). Missing tools/libraries are recorded as
`unavailable` with probe output and minimum install commands; no rival
timing/RSS/size numbers are ever fabricated.
"""
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path


def run_cmd(cmd: list[str]) -> dict:
    exe = shutil.which(cmd[0])
    if exe is None:
        return {"command": " ".join(cmd), "found": False, "returncode": None,
                "stdout": "", "stderr": "not found"}
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        return {"command": " ".join(cmd), "found": True, "returncode": p.returncode,
                "stdout": p.stdout.strip()[:2000], "stderr": p.stderr.strip()[:1000]}
    except Exception as exc:  # pragma: no cover - defensive probe
        return {"command": " ".join(cmd), "found": True, "returncode": None,
                "stdout": "", "stderr": str(exc)}


def ldconfig_lines(pattern: str) -> list[str]:
    if shutil.which("ldconfig") is None:
        return []
    try:
        out = subprocess.run(["ldconfig", "-p"], capture_output=True, text=True, timeout=10).stdout
        return [ln.strip() for ln in out.splitlines() if pattern in ln.lower()]
    except Exception:
        return []


def probe_blood() -> dict:
    res = run_cmd(["blood", "--version"])
    if res["found"] and res["returncode"] == 0:
        return {
            "name": "blood",
            "pinned": "v0.0.17",
            "tier": "safe-tuned / release thin",
            "status": "available",
            "probe": res,
            "used_for_timing": True,
        }
    return {
        "name": "blood",
        "pinned": "v0.0.17",
        "tier": "safe-tuned / release thin",
        "status": "unavailable",
        "reason": "Blood v0.0.17 compiler/runtime not installed on host",
        "probe": res,
        "used_for_timing": False,
        "minimum_install": [
            "Install anomalous/blood v0.0.17 (or latest re-pinned release) into bench/competitive/.cache/toolchains/blood.",
            "Verify the upstream release artifact SHA-256 and record binary_sha256 in the receipt.",
            "Run `blood --version` and re-run the image suite same-host on the pinned host.",
        ],
    }


def _probe_native(name: str, header: str, pkg: str, runtime_pattern: str,
                  ld_pattern: str, pinned: str, min_install: list[str]) -> dict:
    header_path = Path(header)
    pc_exists = run_cmd(["pkg-config", "--exists", pkg])
    pc_version = run_cmd(["pkg-config", "--modversion", pkg])
    ld_lines = ldconfig_lines(ld_pattern)
    header_present = header_path.exists()
    pkg_present = pc_exists.get("returncode") == 0
    if header_present and pkg_present:
        return {
            "name": name,
            "pinned": pinned,
            "tier": "native library (unsafe-inside; label)",
            "status": "available",
            "probe": {
                "header": {header: True},
                "pkg_config_exists": pc_exists,
                "pkg_config_version": pc_version,
                "ldconfig_runtime_lines": ld_lines,
            },
            "used_for_timing": True,
        }
    return {
        "name": name,
        "pinned": pinned,
        "tier": "native library (unsafe-inside; label)",
        "status": "unavailable",
        "reason": (
            f"pinned {name} development package/headers/link artifact not provisioned "
            f"(header {header} present={header_present}, pkg-config {pkg} present={pkg_present}); "
            "host runtime .so presence is recorded for environment context only and is not a pinned rival"
        ),
        "probe": {
            "header": {header: header_present},
            "pkg_config_exists": pc_exists,
            "pkg_config_version": pc_version,
            "ldconfig_runtime_lines": ld_lines,
        },
        "used_for_timing": False,
        "minimum_install": min_install,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    rivals = [
        probe_blood(),
        _probe_native(
            "libpng", "/usr/include/png.h", "libpng", "libpng", "libpng",
            "re-pin at release",
            [
                "Select and record an exact libpng release tag/archive SHA-256 at release provisioning (pins.toml).",
                "Build/install with CFLAGS='-O3 -march=x86-64-v3' (or install matching distro libpng-dev) so /usr/include/png.h, libpng.so and libpng.pc exist.",
                "Write a pinned same-host C reference driver and record library SHA-256; re-run image suite same-host.",
            ],
        ),
        _probe_native(
            "libjpeg-turbo", "/usr/include/jpeglib.h", "libjpeg", "libjpeg", "libjpeg",
            "re-pin at release",
            [
                "Select and record an exact libjpeg-turbo release tag/archive SHA-256 at release provisioning.",
                "Build/install with -O3 -march=x86-64-v3 (or install matching distro libjpeg-turbo-dev) so /usr/include/jpeglib.h, libjpeg.so and libjpeg.pc exist.",
                "Write a pinned same-host C reference driver (4:2:0 decode/encode) and record library SHA-256; re-run same-host.",
            ],
        ),
        _probe_native(
            "libwebp", "/usr/include/webp/decode.h", "libwebp", "libwebp", "libwebp",
            "re-pin at release",
            [
                "Select and record an exact libwebp release tag/archive SHA-256 at release provisioning.",
                "Build/install with -O3 -march=x86-64-v3 (or install matching distro libwebp-dev) so /usr/include/webp/decode.h, libwebp.so and libwebp.pc exist.",
                "Write a pinned same-host C reference driver (VP8 decode, VP8L decode/encode) and record library SHA-256; re-run same-host.",
            ],
        ),
    ]

    helper_probes = {
        "cwebp": run_cmd(["cwebp", "-version"]),
        "dwebp": run_cmd(["dwebp", "-version"]),
        "cjpeg": run_cmd(["cjpeg", "-version"]),
        "djpeg": run_cmd(["djpeg", "-version"]),
        "pngcheck": run_cmd(["pngcheck", "-v"]),
    }

    payload = {
        "schema": "chemical-a1.20-image-rival-probes.v1",
        "suite": "image",
        "note": (
            "Rivals are probed before any run. Unavailable rivals carry probe output and "
            "minimum install commands only; no timing/RSS/size values are fabricated or zeroed. "
            "Host runtime .so files (if present) are environment context and are not used for rival timing."
        ),
        "rivals": rivals,
        "helper_probes": helper_probes,
        "reference_oracle": {
            "name": "python-pillow",
            "role": "fixture generation + independent decode/encode correctness oracle only; NOT rival timing",
            "used_for_timing": False,
        },
    }
    text = json.dumps(payload, indent=2, sort_keys=True)
    if args.json:
        print(text)
    else:
        for r in rivals:
            print(f"{r['name']}: {r['status']} (pinned {r['pinned']})")
            for cmd in r.get("minimum_install", []):
                print(f"  install: {cmd}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
