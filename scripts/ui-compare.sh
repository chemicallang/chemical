#!/usr/bin/env bash
# P6.7 same-scenario UI comparison harness.
#
#   scripts/ui-compare.sh --detect      # probe installed toolchains; exit 0 even when blocked
#   scripts/ui-compare.sh --check       # detect + run available + report; exit 3 when blocked
#   scripts/ui-compare.sh --run         # run available toolkits; exit 3 when none produced data
#   scripts/ui-compare.sh --report      # render the report from existing records
#   scripts/ui-compare.sh --validate    # validate contracts/detection/raw records
#   scripts/ui-compare.sh --self-test   # prove the blocked/comparison report paths
#
# Exit codes: 0 data produced/report generated, 1 execution error,
# 2 usage/validation, 3 blocked (explicit, never a silent pass).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="$ROOT/bench/ui-compare/tools/ui_compare.py"
BUILD_DIR="$ROOT/bench/ui-compare/build"
DETECT_FILE="$BUILD_DIR/detection.json"
REPORT_DIR="$BUILD_DIR/report"

MODE=""
JSON=0
STRICT=0
NO_BUILD=0
TOOLKITS=()
SCENARIOS=()
OUT_DIR=""
CHEMICAL_RESULTS=""

usage() {
    cat <<'EOF'
Usage: scripts/ui-compare.sh [options]

  --detect           Probe egui/iced/Qt/GTK/Flutter; write detection JSON.
  --check            Detect, run every available toolkit/scenario, render the
                     report, and exit 3 if no same-scenario comparison pair
                     (the default; a blocked run is never a green pass).
  --run              Run available toolkits and write raw JSON per toolkit.
  --report           Render report.md/report.html/report.json.
  --validate         Validate scenario contracts, detection and raw records.
  --self-test        Run the harness self-test (blocked and comparison paths).
  --toolkit <name>   Repeatable: egui, iced, qt, gtk, flutter.
  --scenario <name>  Repeatable: static-1k, list-100k, chart-10k, chat-10k.
  --chemical-results <dir>
                     P6.4 result directory (default: lang/tests/ui_bench/build/results).
  --no-build         Reuse adapter executables; never compile.
  --out <dir>        Build/artifact directory (default: bench/ui-compare/build).
  --json             Emit machine-readable summary where the mode supports it.
  --strict           For --detect/--report, exit 3 when no comparison dataset.
  --help             Show this help.

The comparison contract is in bench/ui-compare/scenarios/; the claims policy is
in bench/ui-compare/README.md. Absent toolkits are recorded as `unavailable`
with failed probes and exact install commands; no numbers are invented.
EOF
}

die() { echo "ui-compare: $*" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --detect) MODE="detect" ;;
        --check|--all) MODE="check" ;;
        --run) MODE="run" ;;
        --report) MODE="report" ;;
        --validate) MODE="validate" ;;
        --self-test) MODE="self-test" ;;
        --toolkit) shift; [ $# -gt 0 ] || die "--toolkit needs a name"; TOOLKITS+=("$1") ;;
        --toolkit=*) TOOLKITS+=("${1#*=}") ;;
        --scenario) shift; [ $# -gt 0 ] || die "--scenario needs a name"; SCENARIOS+=("$1") ;;
        --scenario=*) SCENARIOS+=("${1#*=}") ;;
        --chemical-results) shift; [ $# -gt 0 ] || die "--chemical-results needs a path"; CHEMICAL_RESULTS="$1" ;;
        --chemical-results=*) CHEMICAL_RESULTS="${1#*=}" ;;
        --out) shift; [ $# -gt 0 ] || die "--out needs a path"; OUT_DIR="$1" ;;
        --out=*) OUT_DIR="${1#*=}" ;;
        --no-build) NO_BUILD=1 ;;
        --json) JSON=1 ;;
        --strict) STRICT=1 ;;
        --help|-h) usage; exit 0 ;;
        *) die "unknown argument '$1'" ;;
    esac
    shift
done

[ -n "$MODE" ] || MODE="check"
[ -z "$OUT_DIR" ] || BUILD_DIR="$OUT_DIR"
[ -z "$OUT_DIR" ] || DETECT_FILE="$BUILD_DIR/detection.json"
[ -z "$OUT_DIR" ] || REPORT_DIR="$BUILD_DIR/report"
mkdir -p "$BUILD_DIR"

PY_ARGS=(--out "$BUILD_DIR")
if [ ${#TOOLKITS[@]} -gt 0 ]; then
    for t in "${TOOLKITS[@]}"; do PY_ARGS+=(--toolkit "$t"); done
fi
if [ ${#SCENARIOS[@]} -gt 0 ]; then
    for s in "${SCENARIOS[@]}"; do PY_ARGS+=(--scenario "$s"); done
fi
[ -z "$CHEMICAL_RESULTS" ] || PY_ARGS+=(--chemical-results "$CHEMICAL_RESULTS")
[ "$NO_BUILD" = "1" ] && PY_ARGS+=(--no-build)

report_state() {
    python3 - "$REPORT_DIR/report.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("missing")
    raise SystemExit(0)
print(d.get("state", "missing"))
PY
}

# --detect is informational: a blocked host is a correct detection result.
if [ "$MODE" = "detect" ]; then
    set +e
    if [ "$JSON" = "1" ]; then
        python3 "$PY" detect --out "$DETECT_FILE" --json
    else
        python3 "$PY" detect --out "$DETECT_FILE"
    fi
    rc=$?
    set -e
    if [ "$rc" -eq 3 ]; then
        echo "ui-compare: BLOCKED: no comparison toolkit passed all required probes" >&2
        if [ "$STRICT" = "1" ]; then exit 3; fi
        exit 0
    fi
    exit "$rc"
fi

if [ "$MODE" = "self-test" ]; then
    exec python3 "$PY" self-test
fi

if [ "$MODE" = "validate" ]; then
    # Ensure detection exists so validate can check its schema, but do not fail
    # the validate command merely because no toolkit is installed.
    set +e
    python3 "$PY" detect --out "$DETECT_FILE" >/dev/null 2>&1
    set -e
    exec python3 "$PY" validate
fi

if [ "$MODE" = "run" ]; then
    set +e
    python3 "$PY" run "${PY_ARGS[@]}"
    rc=$?
    set -e
    exit "$rc"
fi

if [ "$MODE" = "report" ]; then
    python3 "$PY" report --detect "$DETECT_FILE" --raw-dir "$BUILD_DIR/raw" --out "$REPORT_DIR" \
        ${CHEMICAL_RESULTS:+--chemical-results "$CHEMICAL_RESULTS"}
    state="$(report_state)"
    if [ "$state" != "comparison" ]; then
        echo "ui-compare: BLOCKED: report state=$state (no same-scenario comparison pair)" >&2
        if [ "$STRICT" = "1" ]; then exit 3; fi
    fi
    exit 0
fi

# --check: detect, run every available toolkit, report, and gate on a real pair.
set +e
python3 "$PY" detect --out "$DETECT_FILE"
detect_rc=$?
set -e
if [ "$detect_rc" -eq 3 ]; then
    echo "ui-compare: BLOCKED: no comparison toolkit passed all required probes" >&2
fi

set +e
python3 "$PY" run "${PY_ARGS[@]}"
run_rc=$?
set -e
if [ "$run_rc" -eq 1 ]; then
    echo "ui-compare: adapter execution error (exit 1)" >&2
    exit 1
fi

python3 "$PY" report --detect "$DETECT_FILE" --raw-dir "$BUILD_DIR/raw" --out "$REPORT_DIR" \
    ${CHEMICAL_RESULTS:+--chemical-results "$CHEMICAL_RESULTS"}
state="$(report_state)"
if [ "$state" = "comparison" ]; then
    echo "ui-compare: PASS: real same-scenario comparison dataset exists (see $REPORT_DIR/report.md)" >&2
    exit 0
fi

echo "ui-compare: BLOCKED: report state=$state; no same-scenario comparison pair was produced." >&2
echo "ui-compare: see $REPORT_DIR/report.md for failed probes and minimum install commands." >&2
exit 3
