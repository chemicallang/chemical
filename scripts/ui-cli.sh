#!/usr/bin/env bash
# Build (cached) and run the self-built Chemical UI debug CLI.
#
#   scripts/ui-cli.sh build
#   scripts/ui-cli.sh --rebuild hello --pid 1234
#   scripts/ui-cli.sh run path/to/app --audit-fixture
#
# Exit codes are the CLI's own (PROTOCOL.md §3), plus 1 for a build failure and
# 2 for a usage error in this wrapper.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TCC="$ROOT/cmake-build-debug/TCCCompiler"
MOD="$ROOT/lang/tests/ui_cli/chemical.mod"
OUT_DIR="$ROOT/lang/tests/ui/build/cli"
EXE="${CHEMICAL_UI_CLI_EXE:-$OUT_DIR/ui_cli}"
FORCE=0

usage() {
    cat <<'EOF'
Usage: scripts/ui-cli.sh [--rebuild] <command> [...]
       scripts/ui-cli.sh build

Builds lang/tests/ui_cli (cached TCCCompiler build) and executes the ui_cli
binary with the remaining arguments. Set CHEMICAL_UI_CLI_EXE to override the
output path.
EOF
}

build() {
    if [ ! -x "$TCC" ]; then
        echo "ui-cli: missing $TCC (run ./scripts/build.sh --tcc)" >&2
        exit 1
    fi
    if [ "$FORCE" = "0" ] && [ -x "$EXE" ]; then
        # Reuse the cached binary when no CLI/library source is newer.
        if ! find "$ROOT/lang/libs/ui_cli/src" "$ROOT/lang/tests/ui_cli/src" \
                "$ROOT/lang/libs/ui_cli/chemical.mod" "$ROOT/lang/tests/ui_cli/chemical.mod" \
                -newer "$EXE" -print -quit 2>/dev/null | grep -q .; then
            return 0
        fi
    fi
    mkdir -p "$OUT_DIR"
    "$TCC" "$MOD" -o "$EXE" --mode debug_quick
}

if [ $# -eq 0 ]; then
    usage
    exit 2
fi
if [ "$1" = "--help" ] || [ "$1" = "-h" ]; then
    usage
    exit 0
fi
if [ "$1" = "--rebuild" ]; then
    FORCE=1
    shift
    if [ $# -eq 0 ]; then
        build
        exit 0
    fi
fi
if [ "$1" = "build" ] && [ $# -eq 1 ]; then
    build
    echo "ui-cli: built $EXE"
    exit 0
fi

build
exec "$EXE" "$@"
