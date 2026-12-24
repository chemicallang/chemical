#!/usr/bin/env bash
# Extract public declarations from API.md code fences into a stable JSON index.
#
# P0.3a is a scaffold: P0.2 refines the schema and gates removals/renames.
# Identical repeated declarations are recorded under `identical_duplicates`
# (API.md currently repeats UiCtx.set_text_scale); conflicting duplicates are
# fatal.
#
# The implementation lives in the cross-platform scripts/ui_api_index.py (also
# used by Windows CI); this wrapper preserves the bash entry and CLI.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="${PYTHON:-}"
if [ -z "$PY" ]; then
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    PY=python3
  elif command -v python >/dev/null 2>&1 && python -c 'import sys' >/dev/null 2>&1; then
    PY=python
  else
    echo "ui-api-index: python3 (or python) is required" >&2
    exit 127
  fi
fi
exec "$PY" "$ROOT/scripts/ui_api_index.py" "$@"
