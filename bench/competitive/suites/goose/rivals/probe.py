#!/usr/bin/env python3
"""Probe pinned rivals for the A1.20 Goose suite.

Goose v2026.6 is the mandatory direct rival; missing/unprovisioned rivals are
recorded as `unavailable` with probe output and minimum install commands.
Never fabricates timing, RSS or binary-size numbers.  The Python oracle in
scripts/oracle.py is a correctness reference only, never a rival claim.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import shutil
import subprocess
from pathlib import Path

PINNED_SHA256 = "cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade"
PINNED_ARCHIVE_SHA256 = "76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b"
PINNED_BYTES = 11628064
CANDIDATES = [
    "/tmp/opencode/goose/goose-v2026.6-linux-x64/goose",
    "/tmp/opencode/goose/goose",
    "bench/competitive/.cache/toolchains/goose-v2026.6/goose",
]


def sha256_file(path: Path) -> str | None:
    try:
        h = hashlib.sha256()
        with path.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        return h.hexdigest()
    except OSError:
        return None


def probe_goose() -> dict:
    checks = []
    which = shutil.which("goose")
    checks.append({"probe": "which goose", "result": which})
    env_bin = os.environ.get("GOOSE_BIN")
    checks.append({"probe": "env GOOSE_BIN", "result": env_bin})
    found = None
    for cand in ([env_bin] if env_bin else []) + ([which] if which else []) + CANDIDATES:
        if not cand:
            continue
        p = Path(cand)
        exists = p.exists()
        checks.append({"probe": f"path {cand}", "exists": exists})
        if exists and found is None:
            found = p
    if found is not None:
        try:
            r = subprocess.run([str(found), "--version"], capture_output=True, text=True, timeout=10)
            version = (r.stdout or r.stderr).strip()[:300]
            rc = r.returncode
        except Exception as exc:  # pragma: no cover
            version = f"error: {exc}"
            rc = -1
        digest = sha256_file(found)
        size = found.stat().st_size
        status = "available" if digest == PINNED_SHA256 else "available-sha-mismatch"
        return {
            "name": "goose",
            "pinned": "v2026.6",
            "tier": "direct-rival-whole-process",
            "status": status,
            "reason": None if status == "available" else (
                f"Goose binary found at {found} but sha256 {digest} != pinned {PINNED_SHA256}"),
            "probe": {
                "checks": checks,
                "resolved_path": str(found),
                "version_command": f"{found} --version",
                "version_rc": rc,
                "version_output": version,
                "sha256": digest,
                "bytes": size,
                "pinned_sha256": PINNED_SHA256,
                "pinned_match": digest == PINNED_SHA256,
            },
            "minimum_install": [
                "Download the Goose v2026.6 Linux x64 archive from the pinned release URL "
                "https://github.com/aardappel/goose/releases/download/v2026.6/goose-v2026.6-linux-x64.tar.gz, "
                f"verify SHA-256 {PINNED_ARCHIVE_SHA256}.",
                "Extract into bench/competitive/.cache/toolchains/goose-v2026.6 and set GOOSE_BIN to the goose executable "
                f"(pinned binary sha256 {PINNED_SHA256}, {PINNED_BYTES} bytes).",
                "Re-run this probe and a same-host comparison on a pinned host; do not reuse recorded Goose timings.",
            ],
            "note": "If present, Goose would be run same-host with whole-process scope; no timing is fabricated here.",
        }
    return {
        "name": "goose",
        "pinned": "v2026.6",
        "tier": "direct-rival-whole-process",
        "status": "unavailable",
        "reason": ("Goose v2026.6 binary not found: `which goose` returned null, GOOSE_BIN unset/missing, "
                   "and local exploratory candidate paths are absent on this host."),
        "probe": {
            "checks": checks,
            "resolved_path": None,
            "pinned_sha256": PINNED_SHA256,
            "pinned_match": False,
        },
        "minimum_install": [
            "Download the Goose v2026.6 Linux x64 archive from the pinned release URL "
            "https://github.com/aardappel/goose/releases/download/v2026.6/goose-v2026.6-linux-x64.tar.gz, "
            f"verify SHA-256 {PINNED_ARCHIVE_SHA256}.",
            "Extract into bench/competitive/.cache/toolchains/goose-v2026.6 and set GOOSE_BIN to the goose executable "
            f"(pinned binary sha256 {PINNED_SHA256}, {PINNED_BYTES} bytes).",
            "Re-run this probe and a same-host comparison on a pinned host; no rival timing/RSS/size is fabricated.",
        ],
        "note": "Unavailable rivals carry no timing, RSS or binary-size values (never zero).",
    }


def probe() -> dict:
    goose = probe_goose()
    rustc = shutil.which("rustc")
    gpp = shutil.which("g++")
    reference = {
        "name": "python-oracle-and-host-toolchains",
        "label": "reference-oracle-not-rival",
        "claim_eligible": False,
        "probe": {
            "rustc_path": rustc,
            "gpp_path": gpp,
            "oracle": "bench/competitive/suites/goose/scripts/oracle.py",
        },
        "note": ("The Python oracle is a correctness reference only and is NOT a rival timing/RSS/size claim. "
                 "No Rust/C++ Goose port drivers are built in this exploratory suite; recorded host rustc/g++ "
                 "availability is informational only."),
    }
    return {
        "schema": "chemical-rival-probe.v1",
        "suite": "goose",
        "probed_at_utc": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "rivals": [goose],
        "reference_oracles_not_rivals": [reference],
        "note": "Unavailable rivals carry no zero/fabricated measurements. Targets in targets.json are goals, not results.",
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    data = probe()
    print(json.dumps(data, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
