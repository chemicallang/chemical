#!/usr/bin/env bash
# Build/run the A1.20 image suite with an isolated TCCCompiler copy.
# Exploratory only: rivals unavailable, JPEG/WebP unavailable, synthetic 4K
# fixtures. Never awards or prints a claim.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SUITE_DIR/../../../.." && pwd)"
OUT="${OUT:-$REPO_ROOT/bench/competitive/results/a1.20-image}"
COMPILER="${CHEMICAL_COMPILER:-/var/tmp/chem-bin-a1.20-image/TCCCompiler}"
WORK_DIR="${CHEM_WORK_DIR:-/var/tmp/chem-work-a1.20-image}"
RUNS="${RUNS:-5}"
WARMUP="${WARMUP:-2}"

if [ ! -x "$COMPILER" ]; then
  echo "run_suite.sh: chemical compiler copy not found/executable: $COMPILER" >&2
  echo "copy cmake-build-debug/TCCCompiler (and libtcc.so beside it) into /var/tmp/chem-bin-a1.20-image first" >&2
  exit 2
fi

python3 "$SUITE_DIR/rivals/probe.py" --json > "$OUT/rival_probes.json.tmp" 2>/dev/null || true
rm -f "$OUT/rival_probes.json.tmp"

python3 "$SUITE_DIR/runner.py" \
  --compiler "$COMPILER" \
  --runs "$RUNS" --warmup "$WARMUP" \
  --out-dir "$OUT" --work-dir "$WORK_DIR"
