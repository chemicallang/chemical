#!/usr/bin/env bash
# P6.4 real UI benchmark runner and counter gate.
#
#   scripts/ui-bench.sh --scenario static-1k --tcc
#   scripts/ui-bench.sh --all --both --compare
#   scripts/ui-bench.sh --all --both --mode release_fast --compare --report
#   CHEMICAL_UI_UPDATE_BASELINE=1 scripts/ui-bench.sh --all --tcc --update-baseline
#
# Every scenario runs through the real headless view -> reconcile -> layout ->
# display -> paint -> raster pipeline. `--compare` gates deterministic counters
# against the per-profile baseline; wall-clock samples are reported but not the
# shared-CI gate. Exit codes: 0 pass, 1 regression/failure, 2 usage/validation,
# 3 no baseline.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="$ROOT/scripts/ui_bench.py"
BUILD_DIR="$ROOT/lang/tests/ui_bench/build"
MOD="$ROOT/lang/tests/ui_bench/chemical.mod"
SCENES="$ROOT/lang/tests/ui_bench/scenes"
BASELINES="$ROOT/lang/tests/ui_bench/baselines"
RESULTS_DIR="$BUILD_DIR/results"
REPORT_DIR="$BUILD_DIR/report"
FONT="$ROOT/lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"

MODE="debug_quick"
BACKENDS=()
SCENARIOS=()
COMPARE=0
UPDATE=0
REPORT=0
JSON=0
NO_BUILD=0
LIST=0
EXPLICIT_PROFILE=""
FRAME_OVERRIDE=""
TITLE="Chemical UI benchmark report (P6.4)"

usage() {
    cat <<'EOF'
Usage: scripts/ui-bench.sh [options]

  --scenario <name>        Scene to run (repeatable). See --list.
  --all                    Run every scene in lang/tests/ui_bench/scenes/
  --tcc | --llvm | --both  Compiler backend(s) (default: --tcc)
  --mode <mode>            debug_quick | release_fast (default: debug_quick)
  --profile <name>         Override the baseline profile (single backend only)
  --frames <n>             Override every scene's measured frame count (nightly)
  --compare                Gate counters against baselines/<profile>.json
  --update-baseline        Rewrite the profile baseline (requires
                           CHEMICAL_UI_UPDATE_BASELINE=1, parent approval)
  --report                 Generate report.md/report.html/report.json
  --results-dir <dir>      Result directory (default: lang/tests/ui_bench/build/results)
  --report-dir <dir>       Report directory (default: lang/tests/ui_bench/build/report)
  --no-build               Reuse the existing benchmark executable
  --json                   Machine-readable verdict (human table goes to stderr)
  --list                   List scene names and exit
  --self-test              Run the gate/schema/report self-test and exit
  --help                   Show this help

Result JSON schema: lang/tests/ui_bench/results.schema.json
Scene JSON schema:  lang/tests/ui_bench/scenes/schema.json
EOF
}

die() { echo "ui-bench: $*" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --scenario) shift; [ $# -gt 0 ] || die "--scenario needs a name"; SCENARIOS+=("$1") ;;
        --scenario=*) SCENARIOS+=("${1#*=}") ;;
        --all) SCENARIOS=()
               while IFS= read -r _s; do SCENARIOS+=("$_s"); done < <(python3 - "$SCENES" <<'PY'
import sys
from pathlib import Path
d=Path(sys.argv[1])
for p in sorted(d.glob('*.json')):
    if p.name!='schema.json': print(p.stem)
PY
) ;;
        --tcc) BACKENDS+=(tcc) ;;
        --llvm) BACKENDS+=(llvm) ;;
        --both) BACKENDS+=(tcc llvm) ;;
        --mode) shift; [ $# -gt 0 ] || die "--mode needs a value"; MODE="$1" ;;
        --mode=*) MODE="${1#*=}" ;;
        --profile) shift; [ $# -gt 0 ] || die "--profile needs a value"; EXPLICIT_PROFILE="$1" ;;
        --profile=*) EXPLICIT_PROFILE="${1#*=}" ;;
        --frames) shift; [ $# -gt 0 ] || die "--frames needs a value"; FRAME_OVERRIDE="$1" ;;
        --frames=*) FRAME_OVERRIDE="${1#*=}" ;;
        --compare) COMPARE=1 ;;
        --update-baseline) UPDATE=1 ;;
        --report) REPORT=1 ;;
        --results-dir) shift; [ $# -gt 0 ] || die "--results-dir needs a path"; RESULTS_DIR="$1" ;;
        --results-dir=*) RESULTS_DIR="${1#*=}" ;;
        --report-dir) shift; [ $# -gt 0 ] || die "--report-dir needs a path"; REPORT_DIR="$1" ;;
        --report-dir=*) REPORT_DIR="${1#*=}" ;;
        --no-build) NO_BUILD=1 ;;
        --json) JSON=1 ;;
        --list) LIST=1 ;;
        --self-test) exec python3 "$PY" self-test ;;
        --help|-h) usage; exit 0 ;;
        *) die "unknown argument '$1'" ;;
    esac
    shift
done

case "$MODE" in
    debug_quick|release_fast) ;;
    *) die "--mode must be debug_quick or release_fast" ;;
esac
if [ ${#BACKENDS[@]} -eq 0 ]; then BACKENDS=(tcc); fi
if [ "$LIST" = "1" ]; then
    python3 - "$SCENES" <<'PY'
import sys
from pathlib import Path
d=Path(sys.argv[1])
for p in sorted(d.glob('*.json')):
    if p.name!='schema.json': print(p.stem)
PY
    exit 0
fi
if [ "$UPDATE" = "1" ] && [ "$COMPARE" = "1" ]; then die "--update-baseline and --compare are mutually exclusive"; fi
if [ -n "$EXPLICIT_PROFILE" ] && [ ${#BACKENDS[@]} -ne 1 ]; then die "--profile needs exactly one backend"; fi
if [ ${#SCENARIOS[@]} -eq 0 ]; then
    if [ "$REPORT" = "1" ]; then
        python3 "$PY" report --results-dir "$RESULTS_DIR" --baseline-dir "$BASELINES" \
            --out-dir "$REPORT_DIR" --title "$TITLE"
        exit $?
    fi
    die "no scenario selected (use --scenario or --all)"
fi

# Validate scenes and hashes before doing any build work.
python3 "$PY" validate-scene || exit 2

mkdir -p "$BUILD_DIR" "$RESULTS_DIR" "$REPORT_DIR"
RUN_LOG="$BUILD_DIR/ui-bench-run.log"
: > "$RUN_LOG"
cd "$ROOT"

build_backend() {
    local backend="$1"
    local exe="$BUILD_DIR/ui_bench_${MODE}_${backend}.exe"
    local log="$BUILD_DIR/ui-bench-build-${MODE}-${backend}.log"
    if [ "$NO_BUILD" = "1" ]; then
        [ -x "$exe" ] || die "--no-build but $exe is missing"
        echo "$exe"
        return 0
    fi
    local compiler
    if [ "$backend" = "tcc" ]; then compiler="$ROOT/cmake-build-debug/TCCCompiler"; else compiler="$ROOT/cmake-build-debug/Compiler"; fi
    [ -x "$compiler" ] || die "missing compiler $compiler"
    if ! "$compiler" "$MOD" -o "$exe" --mode "$MODE" --no-cache >"$log" 2>&1; then
        cat "$log" >&2
        echo "ui-bench: $backend build failed" >&2
        exit 1
    fi
    [ -x "$exe" ] || die "missing $exe after build"
    echo "$exe"
}

RESULTS=()
for backend in "${BACKENDS[@]}"; do
    EXE="$(build_backend "$backend")"
    if [ -n "$EXPLICIT_PROFILE" ]; then
        PROFILE="$EXPLICIT_PROFILE"
    else
        PROFILE="${MODE}-${backend}-linux-x86_64"
    fi
    for scenario in "${SCENARIOS[@]}"; do
        scene="$SCENES/$scenario.json"
        [ -f "$scene" ] || die "unknown scenario '$scenario' (no $scene)"
        mapfile -t SCENE_ARGS < <(python3 "$PY" scene-args --scene "$scene")
        if [ -n "$FRAME_OVERRIDE" ]; then SCENE_ARGS+=(--frames "$FRAME_OVERRIDE"); fi
        outdir="$RESULTS_DIR/$PROFILE"
        mkdir -p "$outdir"
        raw="$BUILD_DIR/raw_${PROFILE}_${scenario}.json"
        result="$outdir/$scenario.json"
        if ! "$EXE" --scenario "$scenario" --json --profile "$PROFILE" --build "$MODE" \
                --font "$FONT" "${SCENE_ARGS[@]}" >"$raw"; then
            echo "ui-bench: scenario '$scenario' ($backend) failed to run" >&2
            exit 1
        fi
        if ! python3 "$PY" finalize --raw "$raw" --out "$result" --profile "$PROFILE" \
                --backend "$backend" --build "$MODE" --exe "$EXE" --font "$FONT"; then
            echo "ui-bench: scenario '$scenario' ($backend) produced an invalid result" >&2
            exit 1
        fi
        RESULTS+=("$result")
        echo "scenario=$scenario profile=$PROFILE backend=$backend mode=$MODE result=$result" >> "$RUN_LOG"
        if [ "$JSON" != "1" ]; then
            python3 - "$result" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
f=d.get("frame_us",{})
print(f"ui-bench: {d['scenario']:<14} {d['profile']:<40} p50={f.get('p50')}us p95={f.get('p95')}us p99={f.get('p99')}us")
PY
        fi
    done
done

if [ "$UPDATE" = "1" ]; then
    if [ "${CHEMICAL_UI_UPDATE_BASELINE:-0}" != "1" ]; then
        echo "ui-bench: --update-baseline requires CHEMICAL_UI_UPDATE_BASELINE=1 (parent approval)" >&2
        exit 2
    fi
    # Group result files by profile and update each baseline once.
    for profile in $(python3 - "${RESULTS[@]}" <<'PY'
import json,sys
print("\n".join(sorted({json.load(open(p))["profile"] for p in sys.argv[1:]})))
PY
    ); do
        mapfile -t PROFILE_RESULTS < <(python3 - "${RESULTS[@]}" "$profile" <<'PY'
import json,sys
profile=sys.argv[-1]
for p in sys.argv[1:-1]:
    if json.load(open(p))["profile"]==profile: print(p)
PY
)
        python3 "$PY" update-baseline --approved --baseline-dir "$BASELINES" "${PROFILE_RESULTS[@]}" || exit 1
    done
    echo "ui-bench: baseline updated (parent-approved data change)" >&2
fi

RC=0
if [ "$COMPARE" = "1" ]; then
    set +e
    if [ "$JSON" = "1" ]; then
        python3 "$PY" compare --json --baseline-dir "$BASELINES" "${RESULTS[@]}"
        RC=$?
    else
        python3 "$PY" compare --baseline-dir "$BASELINES" "${RESULTS[@]}"
        RC=$?
    fi
    set -e
    if [ "$RC" -ne 0 ]; then
        exit "$RC"
    fi
elif [ "$JSON" = "1" ]; then
    python3 - "${RESULTS[@]}" <<'PY'
import json,sys
print(json.dumps({"status":"pass","results":sys.argv[1:],"exit_code":0}, sort_keys=True))
PY
fi

if [ "$REPORT" = "1" ]; then
    python3 "$PY" report --results-dir "$RESULTS_DIR" --baseline-dir "$BASELINES" \
        --out-dir "$REPORT_DIR" --title "$TITLE"
fi

exit "$RC"
