#!/usr/bin/env bash
# P5.8 agent eval harness.
#
# Two real suites share this driver:
#   * scenes — 12 representative single-screen scenes in `lang/tests/ui`
#     (`--filter eval`), rendered through ui_kit/ui_test.
#   * apps   — 12 multi-screen scenarios over the four production example apps
#     (`lang/examples/ui_{settings,dashboard,chat,media}`) in
#     `lang/tests/ui_eval_apps`, driven through `ui_test::UiHarness`.
#
#   scripts/ui-eval.sh              # build + run both suites
#   scripts/ui-eval.sh --scenes     # existing 12 single-screen scenes only
#   scripts/ui-eval.sh --apps       # 12 multi-screen app scenarios only
#   scripts/ui-eval.sh --backend llvm
#   scripts/ui-eval.sh --no-build   # reuse the last built executables
#
# Exit codes: 0 all selected suites pass, 1 compile/run/scenario failure, 2 usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
SCENES_OUT="$ROOT/lang/tests/ui_eval/results"
APPS_MOD="$ROOT/lang/tests/ui_eval_apps/chemical.mod"
BACKEND="tcc"
NO_BUILD=0
RUN_SCENES=1
RUN_APPS=1

usage() {
    cat <<'EOF'
Usage: scripts/ui-eval.sh [options]

  --scenes             Run only the 12 single-screen `eval` scenes
  --apps               Run only the 12 multi-screen example-app scenarios
  --backend tcc|llvm   Compiler backend (default: tcc)
  --no-build           Reuse existing test/app executables
  --help               Show this help

Writes:
  lang/tests/ui_eval/results/results.json       scenes (TCC baseline)
  lang/tests/ui_eval/results/<prompt>.png
  lang/tests/ui_eval/results/run.log

  lang/tests/ui_eval_apps/results/results.json  apps (TCC baseline)
  lang/tests/ui_eval_apps/results/<scenario>.png
  lang/tests/ui_eval_apps/results/run.log
  lang/tests/ui_eval_apps/build/app-eval-console.log

LLVM app runs write under lang/tests/ui_eval_apps/build/llvm/results/ so the
committed TCC baseline is not overwritten. Exit: 0 pass, 1 failure, 2 usage.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --backend) shift; [ $# -gt 0 ] || { echo "ui-eval: --backend needs a value" >&2; exit 2; }; BACKEND="$1" ;;
        --backend=*) BACKEND="${1#*=}" ;;
        --scenes) RUN_APPS=0 ;;
        --apps) RUN_SCENES=0 ;;
        --no-build) NO_BUILD=1 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-eval: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

case "$BACKEND" in
    tcc|llvm) ;;
    *) echo "ui-eval: unknown backend '$BACKEND' (tcc|llvm)" >&2; exit 2 ;;
esac
if [ "$RUN_SCENES" = "0" ] && [ "$RUN_APPS" = "0" ]; then
    echo "ui-eval: --scenes and --apps are mutually exclusive" >&2
    exit 2
fi

mkdir -p "$SCENES_OUT"
if [ "$BACKEND" = "tcc" ]; then
    SCENES_LOG="$SCENES_OUT/run.log"
    SCENES_RESULTS="$SCENES_OUT/results.json"
else
    SCENES_LOG="$SCENES_OUT/run-llvm.log"
    SCENES_RESULTS="$SCENES_OUT/results-llvm.json"
fi
SCENES_PASSED=-1
APPS_PASSED=-1
APPS_TOTAL=-1

run_scenes() {
    local test_args=("--$BACKEND")
    local extra=()
    [ "$NO_BUILD" = "1" ] && extra+=(--no-build)

    set +e
    "$ROOT/scripts/ui-test.sh" "${test_args[@]}" --filter eval "${extra[@]}" 2>&1 | tee "$SCENES_LOG"
    local rc=${PIPESTATUS[0]}
    set -e
    set +e
    python3 - "$ROOT/lang/tests/ui_eval/prompts.json" "$SCENES_LOG" "$SCENES_RESULTS" "$BACKEND" "$rc" <<'PY'
import json, re, sys, datetime
prompts_path, log_path, out_path, backend, rc = sys.argv[1:6]
spec = json.load(open(prompts_path, encoding="utf-8"))
log = open(log_path, encoding="utf-8", errors="replace").read().splitlines()
passing = {}
for line in log:
    m = re.match(r"eval PASS (\S+) nodes=(\d+) commands=(\d+) width=(\d+) height=(\d+) hash=(\d+) warnings=(\d+)", line)
    if m:
        passing[m.group(1)] = {
            "nodes": int(m.group(2)), "commands": int(m.group(3)),
            "width": int(m.group(4)), "height": int(m.group(5)),
            "hash": int(m.group(6)), "warnings": int(m.group(7)),
        }
results = []
for p in spec["prompts"]:
    r = passing.get(p["id"])
    results.append({
        "id": p["id"], "title": p["title"], "status": "pass" if r else "fail",
        "checks": r or {}, "rubric": p["rubric"],
        "components": p["components"],
    })
passed = sum(1 for r in results if r["status"] == "pass")
summary = {
    "schema": "chemical.ui.eval.results.v1",
    "backend": backend,
    "runner_exit": int(rc),
    "generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "prompt_count": len(results),
    "passed": passed,
    "failed": len(results) - passed,
    "results": results,
}
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(summary, f, indent=2)
    f.write("\n")
print(f"ui-eval scenes: {passed}/{len(results)} prompts passed ({backend}); wrote {out_path}")
sys.exit(0 if passed == len(results) and int(rc) == 0 else 1)
PY
    local prc=$?
    set -e
    SCENES_PASSED=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["passed"])' "$SCENES_RESULTS")
    return "$prc"
}

run_apps() {
    local build_dir app_out app_exe compiler build_log
    if [ "$BACKEND" = "tcc" ]; then
        build_dir="$ROOT/lang/tests/ui_eval_apps/build"
        app_out="$ROOT/lang/tests/ui_eval_apps/results"
        app_exe="$build_dir/ui_eval_apps_tcc.exe"
        compiler="$ROOT/cmake-build-debug/TCCCompiler"
    else
        build_dir="$ROOT/lang/tests/ui_eval_apps/build/llvm"
        app_out="$build_dir/results"
        app_exe="$build_dir/ui_eval_apps_llvm.exe"
        compiler="$ROOT/cmake-build-debug/Compiler"
    fi
    mkdir -p "$build_dir" "$app_out"
    build_log="$build_dir/app-eval-build.log"

    if [ "$NO_BUILD" = "0" ]; then
        rm -f "$app_exe"
        if ! "$compiler" "$APPS_MOD" -o "$app_exe" --build-dir "$build_dir" \
                --mode debug_quick --no-cache >"$build_log" 2>&1; then
            cat "$build_log" >&2
            echo "ui-eval apps: build failed ($BACKEND)" >&2
            return 1
        fi
    fi
    if [ ! -x "$app_exe" ]; then
        echo "ui-eval apps: missing executable '$app_exe' (omit --no-build)" >&2
        return 1
    fi

    set +e
    CHEMICAL_UI_ASSETS_DEV=1 CHEMICAL_UI_EVAL_BACKEND="$BACKEND" \
        CHEMICAL_UI_EVAL_OUT="$app_out" "$app_exe" 2>&1 | tee "$build_dir/app-eval-console.log"
    local rc=${PIPESTATUS[0]}
    set -e
    if [ "$rc" -ne 0 ]; then
        echo "ui-eval apps: runner FAIL (exit $rc)" >&2
        return 1
    fi
    set +e
    python3 - "$app_out/results.json" "$BACKEND" <<'PY'
import json, sys
path, backend = sys.argv[1:3]
d = json.load(open(path, encoding="utf-8"))
passed, total = int(d.get("passed", 0)), int(d.get("scenario_count", 0))
print(f"ui-eval apps: {passed}/{total} scenarios passed ({backend}); wrote {path}")
if passed != total or total == 0 or d.get("backend") != backend:
    sys.exit(1)
PY
    local check_rc=$?
    set -e
    if [ "$check_rc" -ne 0 ]; then
        return 1
    fi
    APPS_PASSED=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["passed"])' "$app_out/results.json")
    APPS_TOTAL=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["scenario_count"])' "$app_out/results.json")

    # The in-tree PNG writer favours simple deterministic output; losslessly
    # re-encode the committed-baseline PNGs when Pillow is available (pixels and
    # the recorded FNV hashes are unchanged). The suite does not require Pillow.
    if python3 -c 'import PIL' >/dev/null 2>&1; then
        python3 - "$app_out" <<'PY'
import glob, os, sys
from PIL import Image
root = sys.argv[1]
for path in glob.glob(os.path.join(root, "*.png")):
    im = Image.open(path).convert("RGBA")
    im.save(path, optimize=True)
PY
    fi
}

status=0
if [ "$RUN_SCENES" = "1" ]; then
    if ! run_scenes; then
        status=1
    fi
fi
if [ "$RUN_APPS" = "1" ]; then
    if ! run_apps; then
        status=1
    fi
fi

if [ "$RUN_SCENES" = "1" ] && [ "$RUN_APPS" = "1" ]; then
    echo "ui-eval: summary (${BACKEND}) scenes=$SCENES_PASSED/12 apps=$APPS_PASSED/$APPS_TOTAL"
fi
exit "$status"
