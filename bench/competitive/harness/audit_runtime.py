#!/usr/bin/env python3
"""Thin wrapper: python3 bench/competitive/harness/audit_runtime.py <binary> ..."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run as _run  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(_run.main(["audit-runtime"] + sys.argv[1:]))
