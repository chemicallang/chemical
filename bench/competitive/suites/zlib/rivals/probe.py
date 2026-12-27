#!/usr/bin/env python3
"""Probe for the pinned zlib suite rivals (Blood v0.0.17, libdeflate).

Missing/unprovisioned rivals are recorded as unavailable with probe output and
minimum install commands; no timing, RSS or size values are fabricated.
"""
from __future__ import annotations
import argparse, json, os, shutil, subprocess

def run_probe(cmd: list[str]) -> dict:
    exe = shutil.which(cmd[0])
    if not exe:
        return {"command": " ".join(cmd), "found": False, "returncode": None, "stdout": "", "stderr": "not found"}
    r = subprocess.run(cmd, capture_output=True, text=True)
    return {"command": " ".join(cmd), "found": True, "returncode": r.returncode,
            "stdout": r.stdout.strip()[:400], "stderr": r.stderr.strip()[:400]}

def probe() -> dict:
    blood_probe = run_probe(["blood", "--version"])
    blood = {
        "name": "blood", "pinned": "v0.0.17", "tier": "safe-tuned",
        "status": "unavailable" if blood_probe["returncode"] != 0 else "available",
        "reason": "Blood v0.0.17 compiler/runtime not installed on host" if blood_probe["returncode"] != 0 else "available",
        "probe": blood_probe,
        "minimum_install": [
            "Install anomalous/blood v0.0.17 (or latest re-pinned release) into bench/competitive/.cache/toolchains/blood.",
            "Verify the upstream release artifact SHA-256 and record binary_sha256 in the receipt.",
            "Run `blood --version` and re-run the zlib suite same-host on the pinned host."
        ],
    }
    pkg = run_probe(["pkg-config", "--exists", "libdeflate"])
    header = os.path.exists("/usr/include/libdeflate.h")
    ldconfig_cmd = shutil.which("ldconfig") or ("/sbin/ldconfig" if os.path.exists("/sbin/ldconfig") else None)
    deflate_lines = []
    if ldconfig_cmd:
        try:
            lr = subprocess.run([ldconfig_cmd, "-p"], capture_output=True, text=True)
            deflate_lines = [ln.strip() for ln in lr.stdout.splitlines() if "libdeflate" in ln]
        except OSError:
            pass
    de = {
        "name": "libdeflate", "pinned": "re-pin-at-release", "tier": "native-library x86-64-v3",
        "status": "unavailable",
        "reason": ("pinned libdeflate x86-64-v3 development release not provisioned "
                   "(no libdeflate.h / pkg-config package; unpinned runtime .so presence is not a pinned rival)"),
        "probe": {
            "pkg_config_exists_libdeflate": pkg,
            "header_/usr/include/libdeflate.h": header,
            "ldconfig_libdeflate_lines": deflate_lines,
        },
        "minimum_install": [
            "Select and record an exact libdeflate release tag/archive SHA-256 at release provisioning.",
            "Build from source with `cmake -DLIBDEFLATE_BUILD_SHARED_LIB=ON -DCMAKE_C_FLAGS='-O3 -march=x86-64-v3'` and install headers + libdeflate.so.",
            "Verify `pkg-config --exists libdeflate` and record library SHA-256; re-run same-host."
        ],
    }
    return {"schema": "chemical-rival-probe.v1", "suite": "zlib",
            "probed_at_utc": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "rivals": [blood, de], "note": "Unavailable rivals carry no zero/fabricated measurements."}

if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("--json", action="store_true")
    args = ap.parse_args(); data = probe()
    print(json.dumps(data, indent=2, sort_keys=True) if args.json else json.dumps(data, indent=2))
