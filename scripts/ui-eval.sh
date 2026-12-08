#!/usr/bin/env bash
# P5.8 agent eval harness: run 12 representative UI screens through the real
# `lang/tests/ui` module (ui_kit + ui_test) and write machine results.
#
#   scripts/ui-eval.sh              # build + run the `eval` filter
#   scripts/ui-eval.sh --no-build   # reuse the built test executable
#   scripts/ui-eval.sh --backend llvm
#
# The runner is the existing UI suite (`--filter eval`), not a second harness.
# Exit codes: 0 all prompts pass, 1 compile/run/prompt failure, 2 usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
OUT_DIR="$ROOT/lang/tests/ui_eval/results"
BACKEND="tcc"
NO_BUILD=0

usage() {
    cat <<'EOF'
Usage: scripts/ui-eval.sh [options]

  --backend tcc|llvm   Compiler backend (default: tcc)
  --no-build           Reuse the existing test executable
  --help               Show this help

Writes:
  lang/tests/ui_eval/results/results.json
  lang/tests/ui_eval/results/<prompt>.png   (real headless PNG per scene)
  lang/tests/ui_eval/results/run.log
Exit: 0 pass, 1 failure, 2 usage.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --backend) shift; [ $# -gt 0 ] || { echo "ui-eval: --backend needs a value" >&2; exit 2; }; BACKEND="$1" ;;
        --backend=*) BACKEND="${1#*=}" ;;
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

mkdir -p "$OUT_DIR"
RUN_LOG="$OUT_DIR/run.log"

TEST_ARGS=("--$BACKEND")
EXTRA=()
[ "$NO_BUILD" = "1" ] && EXTRA+=(--no-build)

set +e
"$ROOT/scripts/ui-test.sh" "${TEST_ARGS[@]}" --filter eval "${EXTRA[@]}" 2>&1 | tee "$RUN_LOG"
rc=${PIPESTATUS[0]}
set -e

python3 - "$ROOT/lang/tests/ui_eval/prompts.json" "$RUN_LOG" "$OUT_DIR/results.json" "$BACKEND" "$rc" <<'PY'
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
print(f"ui-eval: {passed}/{len(results)} prompts passed ({backend}); wrote {out_path}")
sys.exit(0 if passed == len(results) and int(rc) == 0 else 1)
PY
