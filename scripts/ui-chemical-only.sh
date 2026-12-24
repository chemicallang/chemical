#!/usr/bin/env bash
# Chemical-only UI audit gate (P9.8 / P9.8b).
#
#   scripts/ui-chemical-only.sh              # scan this repository
#   scripts/ui-chemical-only.sh --self-test  # bad C/link-c/shader fixture must fail
#   scripts/ui-chemical-only.sh --help
#
# First-party UI libraries, tests and examples must be Chemical only. No
# non-Chemical implementation source remains: C/C++/Rust/JS/TS shims,
# shader-language sources (.glsl/.vert/.frag/.hlsl/.wgsl/.msl/.metal, ...), and
# `link c` entries in UI modules are rejected. Generated `.spv` GPU binaries
# are explicitly allowed (the ui_gpu shaders are built by the Chemical SPIR-V
# generator in lang/tools/ui_shader_gen). Research probes under
# lang/tests/ui_probe are explicitly excluded.
#
# The implementation lives in the cross-platform scripts/ui_chemical_only.py
# (also used by Windows CI); this wrapper preserves the bash entry and CLI.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="${PYTHON:-}"
if [ -z "$PY" ]; then
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    PY=python3
  elif command -v python >/dev/null 2>&1 && python -c 'import sys' >/dev/null 2>&1; then
    PY=python
  else
    echo "ui-chemical-only: python3 (or python) is required" >&2
    exit 127
  fi
fi
exec "$PY" "$ROOT/scripts/ui_chemical_only.py" "$@"
