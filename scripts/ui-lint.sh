#!/usr/bin/env bash
# UI lint (P0.3b minimal rules + P5.9 hardening).
#
#   scripts/ui-lint.sh                 # scan the repo targets
#   scripts/ui-lint.sh --fixtures      # clean fixture passes, each bad fixture fails
#   scripts/ui-lint.sh --path DIR      # scan a path
#   scripts/ui-lint.sh --json          # machine-readable findings + per-rule counts
#   scripts/ui-lint.sh --ui-lint=off   # explicit migration opt-out (typed skipped status)
#
# The rule engine lives in the cross-platform scripts/ui_lint.py (also used by
# scripts/ui-test.ps1 and Windows CI); this wrapper preserves the bash entry.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="${PYTHON:-}"
if [ -z "$PY" ]; then
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    PY=python3
  elif command -v python >/dev/null 2>&1 && python -c 'import sys' >/dev/null 2>&1; then
    PY=python
  else
    echo "ui-lint: python3 (or python) is required" >&2
    exit 127
  fi
fi
exec "$PY" "$ROOT/scripts/ui_lint.py" "$@"
