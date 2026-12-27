#!/usr/bin/env python3
"""Probe for the pinned lz4 suite rivals (Blood v0.0.17, liblz4 1.10.0).

Missing/unprovisioned rivals are recorded as unavailable with probe output and
minimum install commands; host runtime liblz4.so.1 is used only as a format
oracle in the suite runner, never as a rival timing measurement.
"""
from __future__ import annotations
import argparse, ctypes, ctypes.util, json, os, shutil, subprocess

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
            "Run `blood --version` and re-run the lz4 suite same-host on the pinned host."
        ],
    }
    pkg = run_probe(["pkg-config", "--exists", "liblz4"])
    h1 = os.path.exists("/usr/include/lz4.h"); h2 = os.path.exists("/usr/include/lz4frame.h")
    devlink = any(os.path.exists(p) for p in ("/usr/lib/x86_64-linux-gnu/liblz4.so", "/usr/lib/liblz4.so"))
    so1 = any(os.path.exists(p) for p in ("/usr/lib/x86_64-linux-gnu/liblz4.so.1", "/usr/lib/liblz4.so.1"))
    rt_version = None
    libpath = ctypes.util.find_library("lz4")
    if libpath:
        try:
            lib = ctypes.CDLL(libpath)
            lib.LZ4_versionString.restype = ctypes.c_char_p
            rt_version = lib.LZ4_versionString().decode()
        except Exception:
            rt_version = None
    lz4 = {
        "name": "liblz4", "pinned": "1.10.0", "tier": "native-library",
        "status": "unavailable",
        "reason": ("pinned liblz4 1.10.0 development package/headers/link artifact not provisioned; "
                   "host runtime liblz4.so.1 is used only for format validation, not rival timing"),
        "probe": {
            "pkg_config_exists_liblz4": pkg,
            "header_/usr/include/lz4.h": h1,
            "header_/usr/include/lz4frame.h": h2,
            "dev_link_liblz4.so": devlink,
            "runtime_liblz4.so.1": so1,
            "ctypes_find_library": libpath,
            "runtime_version_string": rt_version,
        },
        "minimum_install": [
            "Provision pinned lz4 v1.10.0 source/tarball with verified SHA-256 (or distro liblz4-dev matching 1.10.0).",
            "Build/install headers lz4.h/lz4frame.h, liblz4.so and pkg-config liblz4.pc; verify `pkg-config --exists liblz4`.",
            "Record the library SHA-256 and re-run same-host on the pinned host."
        ],
    }
    return {"schema": "chemical-rival-probe.v1", "suite": "lz4",
            "probed_at_utc": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "rivals": [blood, lz4],
            "note": "Unavailable rivals carry no zero/fabricated measurements. Host runtime .so is a format oracle only."}

if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("--json", action="store_true")
    args = ap.parse_args(); data = probe()
    print(json.dumps(data, indent=2, sort_keys=True) if args.json else json.dumps(data, indent=2))
