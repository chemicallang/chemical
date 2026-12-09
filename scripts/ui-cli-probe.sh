#!/usr/bin/env bash
# P5.4a end-to-end probe for the self-built ui_cli.
#
# Builds the debug app + CLI, launches the app through the CLI, then exercises
# hello/snapshot/find/inspect/action/screenshot/audit/perf/wait/capture/log/
# events/shutdown over a real TCP NDJSON connection. No mock server is used.
#
# Exit: 0 pass, 1 failure, 3 blocked (no display), 2 usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
TIMEOUT=25
CLI=""
APP=""
NO_BUILD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --timeout) shift; TIMEOUT="${1:-25}" ;;
        --cli) shift; CLI="${1:-}" ;;
        --app) shift; APP="${1:-}" ;;
        --no-build) NO_BUILD=1 ;;
        --help|-h)
            echo "Usage: scripts/ui-cli-probe.sh [--tcc|--llvm] [--timeout S] [--cli PATH] [--app PATH] [--no-build]"
            exit 0
            ;;
        *) echo "ui-cli-probe: unknown argument '$1'" >&2; exit 2 ;;
    esac
    shift
done

if [ "${CHEMICAL_UI_TEST_HEADED:-0}" != "1" ]; then
    export CHEMICAL_UI_TEST_HIDDEN=1
fi

BUILD="$ROOT/lang/tests/ui/build/cli-probe"
mkdir -p "$BUILD"
LOG="$BUILD/probe.log"

if [ "$NO_BUILD" = "0" ]; then
    "$ROOT/scripts/ui-cli.sh" build >"$BUILD/cli-build.log" 2>&1
    if [ "$BACKEND" = "tcc" ]; then
        "$ROOT/cmake-build-debug/TCCCompiler" "$ROOT/lang/tests/ui/debug_app/chemical.mod" \
            -o "$BUILD/ui_debug_app" --mode debug_quick >>"$BUILD/debug-build.log" 2>&1
    else
        "$ROOT/cmake-build-debug/Compiler" "$ROOT/lang/tests/ui/debug_app/chemical.mod" \
            -o "$BUILD/ui_debug_app" --mode debug_quick >>"$BUILD/debug-build.log" 2>&1
    fi
fi

if [ -z "$CLI" ]; then CLI="$ROOT/lang/tests/ui/build/cli/ui_cli"; fi
if [ -z "$APP" ]; then APP="$BUILD/ui_debug_app"; fi

python3 "$ROOT/scripts/ui_cli_probe.py" --cli "$CLI" --app "$APP" \
    --diff-cli "$ROOT/scripts/ui-cli.sh" --timeout "$TIMEOUT" 2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}
exit "$rc"
