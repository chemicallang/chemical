#!/usr/bin/env bash
# Run all A1.20 JSON suite workloads sequentially through the real harness,
# validate the generated receipts, and regenerate honest summary artifacts.
# Exploratory only: rivals Blood/yyjson/simdjson must be provisioned before any
# claim run; this script never awards or prints a claim.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SUITE_DIR/../../../.." && pwd)"
OUT="${OUT:-$REPO_ROOT/bench/competitive/results/a1.20-json}"
COMPILER="${CHEMICAL_COMPILER:-$REPO_ROOT/cmake-build-debug/TCCCompiler}"

WORKLOADS=(
  stream-gsoc stream-canada stream-citm stream-twitter
  dom-twitter dom-canada dom-citm dom-gsoc
  typed-canada typed-citm typed-twitter
)

if [ ! -x "$COMPILER" ]; then
  echo "run_suite.sh: chemical compiler not found/executable: $COMPILER" >&2
  exit 2
fi

for w in "${WORKLOADS[@]}"; do
  echo "== json/$w"
  python3 "$REPO_ROOT/bench/competitive/harness/run.py" run \
    --suite json --workload "$w" --out "$OUT" \
    --chemical-compiler "$COMPILER" --allow-pthread
done

python3 "$REPO_ROOT/bench/competitive/harness/run.py" validate \
  --receipts "$OUT" --host-policy current
python3 "$SUITE_DIR/scripts/summarize_results.py" --results "$OUT"
