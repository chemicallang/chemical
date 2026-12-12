#!/usr/bin/env bash
# P3.5 system IME gate: drive a real non-Latin ibus engine through the
# production GTK multicontext and assert the committed Chinese text reaches the
# app edit model.
#
#   scripts/ui-system-ime.sh --tcc
#   scripts/ui-system-ime.sh --llvm --require-system-ime
#   ASAN_OPTIONS=detect_leaks=0 scripts/ui-system-ime.sh --llvm --sanitize=address,undefined
#
# The test itself switches the engine AFTER the IM context is focused. This
# wrapper also switches before launch and restores the user's prior engine on
# every exit path. A missing ibus/cangjie5 setup prints a typed BLOCKED line;
# only --require-system-ime turns that into a nonzero exit.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
REQUIRE=0
NO_BUILD=0
SANITIZE=""
EXTRA=()

usage() {
    cat <<'EOF'
Usage: scripts/ui-system-ime.sh [options]

  --tcc | --llvm              Backend (default: --tcc)
  --require-system-ime        Exit nonzero when the system engine is BLOCKED
  --no-build                  Reuse an existing test binary
  --sanitize=<list>           Passed through to ui-test.sh (LLVM only)
  --help                      Show this help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND="tcc" ;;
        --llvm) BACKEND="llvm" ;;
        --require-system-ime) REQUIRE=1 ;;
        --no-build) NO_BUILD=1 ;;
        --sanitize=*) SANITIZE="${1#*=}" ;;
        --sanitize) shift; [ $# -gt 0 ] || { echo "ui-system-ime: --sanitize needs a value" >&2; exit 2; }; SANITIZE="$1" ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-system-ime: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

blocked() {
    local reason="$1"
    echo "system-ime BLOCKED reason=$reason"
    if [ "$REQUIRE" = "1" ]; then
        exit 3
    fi
    exit 0
}

if ! command -v ibus >/dev/null 2>&1; then
    blocked "ibus-not-installed"
fi
if ! ibus list-engine 2>/dev/null | grep -q "table:cangjie5"; then
    blocked "cangjie5-engine-not-installed"
fi

PRIOR_ENGINE="$(ibus engine 2>/dev/null || true)"
restore_engine() {
    if [ -n "$PRIOR_ENGINE" ]; then
        ibus engine "$PRIOR_ENGINE" >/dev/null 2>&1 || true
    fi
}
trap restore_engine EXIT INT TERM HUP

# "Before focus": set the engine ahead of the app. The binary re-issues the
# switch after gtk_im_context_focus_in(), proving the late-switch path too.
if ! ibus engine table:cangjie5 >/dev/null 2>&1; then
    blocked "engine-switch-failed"
fi

export GTK_IM_MODULE=ibus
export XMODIFIERS=@im=ibus
export CHEMICAL_UI_SYSTEM_IME=1
if [ "$REQUIRE" = "1" ]; then
    EXTRA+=("--require-system-ime")
fi
if [ "$NO_BUILD" = "1" ]; then
    EXTRA+=("--no-build")
fi
if [ -n "$SANITIZE" ]; then
    EXTRA+=("--sanitize=$SANITIZE")
fi

set +e
"$ROOT/scripts/ui-test.sh" "--$BACKEND" --filter system_ime "${EXTRA[@]}"
rc=$?
set -e
restore_engine
trap - EXIT INT TERM HUP

if [ "$rc" -ne 0 ]; then
    if [ "$rc" -eq 3 ]; then
        if [ "$REQUIRE" = "1" ]; then
            echo "system-ime BLOCKED reason=engine-did-not-compose (required)"
            exit 3
        fi
        echo "system-ime BLOCKED reason=engine-did-not-compose"
        exit 0
    fi
    echo "system-ime FAIL (exit $rc)"
    exit "$rc"
fi
echo "system-ime PASS engine=ibus requested-engine=table:cangjie5"
