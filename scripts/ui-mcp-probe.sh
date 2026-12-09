#!/usr/bin/env bash
# P5.4b end-to-end probe for the Chemical UI MCP stdio adapter.
#
# Builds ui_cli + the real debug app, starts scripts/ui-mcp.py as a subprocess,
# and performs a real MCP handshake/tools call flow over stdin/stdout. No mock
# MCP server or fake UI result is used.
#
# Exit: 0 pass, 1 failure, 3 blocked (no display), 2 usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
TIMEOUT=30
CLI=""
APP=""
NO_BUILD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --timeout) shift; TIMEOUT="${1:-30}" ;;
        --cli) shift; CLI="${1:-}" ;;
        --app) shift; APP="${1:-}" ;;
        --no-build) NO_BUILD=1 ;;
        --help|-h)
            echo "Usage: scripts/ui-mcp-probe.sh [--tcc|--llvm] [--timeout S] [--cli PATH] [--app PATH] [--no-build]"
            exit 0
            ;;
        *) echo "ui-mcp-probe: unknown argument '$1'" >&2; exit 2 ;;
    esac
    shift
done

if [ "${CHEMICAL_UI_TEST_HEADED:-0}" != "1" ]; then
    export CHEMICAL_UI_TEST_HIDDEN=1
fi

BUILD="$ROOT/lang/tests/ui/build/mcp-probe"
mkdir -p "$BUILD"
LOG="$BUILD/probe.log"

if [ "$NO_BUILD" = "0" ]; then
    # Build output must never reach the adapter's stdout; keep it in files.
    "$ROOT/scripts/ui-cli.sh" build >>"$BUILD/cli-build.log" 2>&1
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

python3 "$ROOT/scripts/ui-mcp-probe.py" \
    --adapter "$ROOT/scripts/ui-mcp.py" \
    --cli "$CLI" --app "$APP" --timeout "$TIMEOUT" 2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}
exit "$rc"
