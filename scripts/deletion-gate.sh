#!/usr/bin/env bash
# Fail-closed deletion readiness gate (execution plan §2.4 / A1.24).
#
#   ./scripts/deletion-gate.sh --feature lifetimes --root .. --chemical . --dry-run
#   ./scripts/deletion-gate.sh --feature lifetimes --json [--report path]
#
# Checks (all must pass; no bypass/no skip):
#   a. explicit owner approval in docs/memory-safety-owner-decisions.md
#   b. fresh zero-legacy-usage audit of the current first-party tree
#   c. migration evidence bundle (report, compile matrix, golden corpus,
#      benchmark parity, probes/apps, usage audit, strict mode where applicable)
#
# Exit: 0 READY, 1 NOT READY, 2 usage/tool error.  --dry-run does not modify the
# checkout and still exits nonzero when NOT READY.  There is no
# --owner-decision / environment override: passing tests or silence never
# approve a deletion.  The Python implementation lives in deletion_gate.py.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$HERE/deletion_gate.py"

if [ ! -f "$PY" ]; then
    echo "deletion-gate: error: missing helper $PY" >&2
    exit 2
fi

exec python3 "$PY" "$@"
