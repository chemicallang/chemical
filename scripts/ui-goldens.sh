#!/usr/bin/env bash
# Golden corpus checks, update/review workflow, report and reference gallery.
#
#   scripts/ui-goldens.sh --check                 # verify corpus + run golden filters
#   scripts/ui-goldens.sh --report                # rebuild report + gallery (no tests)
#   scripts/ui-goldens.sh --thumbnails            # rebuild gallery index + thumbnails only
#   CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1 scripts/ui-goldens.sh --update
#   CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1 scripts/ui-goldens.sh --optimize
#
# --update is the ONLY mode that rewrites committed goldens. It refuses unless
# CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1 is set; --check never writes goldens and
# fails on pixel drift (tours keep a <golden>.actual.png for review).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
MODE=""
RUN_TESTS=1
JSON=0
LOGDIR="$ROOT/lang/tests/ui_goldens/logs"

usage() {
    cat <<'EOF'
Usage: scripts/ui-goldens.sh [options]

  --check             Verify corpus.json + hashes, run every golden-bearing
                      filter, verify again, and fail on drift.
  --update            Rewrite committed goldens. Requires
                      CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1.
  --report            Build corpus.json, corpus_report.md, coverage.json and
                      the reference gallery (no tests).
  --thumbnails        Rebuild lang/docs/ui/goldens/index.html + bounded thumbs.
  --optimize          Losslessly re-encode generated PNGs (pixel-identical).
                      Requires CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1.
  --tcc | --llvm      Backend for the golden run (default: --tcc).
  --no-run            With --check/--update, skip executing tests.
  --json              Print one JSON result object.
  --help              Show this help.

Golden filters: golden design kit patterns pickers forms table effects icons
images shaping edit animation complex_text text_pipeline glyph headless input
display settings_tour dashboard_tour chat_tour media_tour.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --check) MODE=check ;;
        --update) MODE=update ;;
        --report) MODE=report ;;
        --thumbnails) MODE=thumbnails ;;
        --optimize) MODE=optimize ;;
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --no-run) RUN_TESTS=0 ;;
        --json) JSON=1 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-goldens: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ -z "$MODE" ]; then
    echo "ui-goldens: one of --check/--update/--report/--thumbnails/--optimize is required" >&2
    usage >&2
    exit 2
fi

if [ "$MODE" = "update" ] || [ "$MODE" = "optimize" ]; then
    if [ "${CHEMICAL_UI_APPROVE_GOLDEN_UPDATE:-0}" != "1" ]; then
        echo "ui-goldens: refusing --$MODE without CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1" >&2
        echo "ui-goldens: this is an explicit approval gate; no golden was written." >&2
        exit 2
    fi
fi

mkdir -p "$LOGDIR"
PY="$ROOT/scripts/ui_goldens.py"
GOLDEN_FILTERS=(
    golden design kit patterns pickers forms table effects icons images
    shaping edit animation complex_text text_pipeline glyph headless input display
    settings_tour dashboard_tour chat_tour media_tour
)
BACKEND_FLAG="--tcc"
[ "$BACKEND" = "llvm" ] && BACKEND_FLAG="--llvm"

run_filter() {
    local filter="$1"
    local nobuild="$2"
    local log="$LOGDIR/${filter}.log"
    echo "== ui-goldens: $filter =="
    local args=("$ROOT/scripts/ui-test.sh" "$BACKEND_FLAG" "--filter" "$filter")
    [ "$nobuild" = "1" ] && args+=("--no-build")
    if ! "${args[@]}" >"$log" 2>&1; then
        echo "ui-goldens: FAIL filter=$filter (log: $log)" >&2
        tail -40 "$log" >&2 || true
        return 1
    fi
    return 0
}

run_golden_suite() {
    local first=1
    local filter
    for filter in "${GOLDEN_FILTERS[@]}"; do
        if [ "$first" = "1" ]; then
            run_filter "$filter" 0 || return 1
            first=0
        else
            run_filter "$filter" 1 || return 1
        fi
    done
    return 0
}

verify_corpus() {
    if ! python3 "$PY" check >"$LOGDIR/corpus-check.log" 2>&1; then
        echo "ui-goldens: corpus verification FAIL (log: $LOGDIR/corpus-check.log)" >&2
        cat "$LOGDIR/corpus-check.log" >&2 || true
        return 1
    fi
    return 0
}

build_corpus() {
    python3 "$PY" build
}

write_report() {
    python3 "$PY" report
}

write_gallery() {
    python3 "$PY" gallery
}

case "$MODE" in
    report)
        build_corpus
        write_report
        write_gallery
        ;;
    thumbnails)
        write_gallery
        ;;
    optimize)
        python3 "$PY" optimize
        build_corpus
        write_report
        write_gallery
        ;;
    update)
        # Verify the committed corpus first so a bad tree cannot be blessed
        # silently, then update and re-normalize with pixel-identical encoding.
        verify_corpus || exit 1
        export CHEMICAL_UI_UPDATE_GOLDENS=1
        if [ "$RUN_TESTS" = "1" ]; then
            run_golden_suite || exit 1
        fi
        unset CHEMICAL_UI_UPDATE_GOLDENS
        python3 "$PY" optimize
        build_corpus
        write_report
        write_gallery
        verify_corpus
        ;;
    check)
        verify_corpus || exit 1
        if [ "$RUN_TESTS" = "1" ]; then
            run_golden_suite || exit 1
        fi
        verify_corpus || exit 1
        # Keep the checked report/gallery fresh but never rewrite goldens.
        write_report
        write_gallery
        verify_corpus || exit 1
        ;;
esac

if [ "$JSON" = "1" ]; then
    python3 - "$ROOT" "$MODE" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
corpus = json.loads((root / "lang/tests/ui_goldens/corpus.json").read_text())
cov = json.loads((root / "lang/tests/ui_goldens/coverage.json").read_text())
print(json.dumps({
    "suite": "ui-goldens",
    "mode": sys.argv[2],
    "scenes": len(corpus["entries"]),
    "components": cov["summary"]["components"],
    "state_complete": cov["summary"]["state_complete"],
    "dark_covered": cov["summary"]["dark_covered"],
    "high_contrast_covered": cov["summary"]["high_contrast_covered"],
    "gallery": "lang/docs/ui/goldens/index.html",
    "corpus": "lang/tests/ui_goldens/corpus.json",
    "report": "lang/tests/ui_goldens/corpus_report.md",
}, sort_keys=True))
PY
elif [ "$MODE" = "check" ]; then
    echo "ui-goldens: PASS (corpus, $BACKEND golden filters, report, gallery)"
elif [ "$MODE" = "update" ]; then
    echo "ui-goldens: UPDATED (approved; corpus normalized and report/gallery regenerated)"
else
    echo "ui-goldens: PASS ($MODE)"
fi
