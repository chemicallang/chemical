#!/usr/bin/env bash
# Build and run the standalone UI test suite (P0.3a scaffold).
#
#   scripts/ui-test.sh --tcc --filter scaffold
#   scripts/ui-test.sh --llvm --sanitize=address,undefined
#   scripts/ui-test.sh --tcc --emit-c --cc-sanitize
#
# Exit codes: 0 pass, 1 test/build failure, 2 usage error.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
FILTER=""
NO_BUILD=0
SANITIZE=""
EMIT_C=0
CC_SANITIZE=0
CONTRACT_CHECK_ONLY=0
JSON=0
RELEASE=0
REQUIRE_SYSTEM_IME=0
MODE=debug_quick
BUILD_DIR="$ROOT/lang/tests/ui/build"
MOD="$ROOT/lang/tests/ui/chemical.mod"
EXE=""

usage() {
    cat <<'EOF'
Usage: scripts/ui-test.sh [options]

  --tcc | --llvm           Backend (default: --tcc)
  --filter <tag|glob>      scaffold | core | design | ... | headless | uitest | semantics | audit | gtk | gpu | window | a11y | p82b | update | diagnostics | lint | contract (default: scaffold)
  --no-build               Use an existing build artifact
  --sanitize=<list>        LLVM only: address,undefined (rejected on TCC)
  --emit-c                 TCC: emit C and compile it with the system cc
  --cc-sanitize            With --emit-c: add -fsanitize=address,undefined
  --require-system-ime     With --filter system_ime: BLOCKED exits nonzero
  --update-goldens         Export CHEMICAL_UI_UPDATE_GOLDENS=1 for the run
  --contract-check-only    Only run the front-end contract check (no build/run)
  --release                Build with --mode release_fast (view gate)
  --json                   Print one JSON result object
  --help                   Show this help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --filter) shift; [ $# -gt 0 ] || { echo "ui-test: --filter needs a value" >&2; exit 2; }; FILTER="$1" ;;
        --filter=*) FILTER="${1#*=}" ;;
        --no-build) NO_BUILD=1 ;;
        --sanitize=*) SANITIZE="${1#*=}" ;;
        --sanitize) shift; [ $# -gt 0 ] || { echo "ui-test: --sanitize needs a value" >&2; exit 2; }; SANITIZE="$1" ;;
        --emit-c) EMIT_C=1 ;;
        --cc-sanitize) CC_SANITIZE=1; EMIT_C=1 ;;
        --require-system-ime) REQUIRE_SYSTEM_IME=1 ;;
        --update-goldens) export CHEMICAL_UI_UPDATE_GOLDENS=1 ;;
        --contract-check-only) CONTRACT_CHECK_ONLY=1 ;;
        --json) JSON=1 ;;
        --release) RELEASE=1; MODE=release_fast ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-test: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ "$REQUIRE_SYSTEM_IME" = "1" ]; then
    export CHEMICAL_UI_REQUIRE_SYSTEM_IME=1
fi
if [ "$BACKEND" = "tcc" ] && [ -n "$SANITIZE" ]; then
    echo "ui-test: --sanitize is LLVM-only; TCC has no sanitizer instrumentation" >&2
    exit 2
fi
if [ "$BACKEND" = "llvm" ] && [ "$EMIT_C" = "1" ]; then
    echo "ui-test: --emit-c/--cc-sanitize use the TCC C emitter; run with --tcc" >&2
    exit 2
fi
if [ "$BACKEND" = "llvm" ] && [ -n "$SANITIZE" ]; then
    if ! find "$ROOT/out/host/lib/clang" -name 'libclang_rt.asan*.a' -print -quit 2>/dev/null | grep -q .; then
        echo "ui-test: BLOCKED: LLVM sanitizer runtime is not installed under out/host/lib/clang (use --tcc --emit-c --cc-sanitize)" >&2
        exit 3
    fi
fi
case "$FILTER" in
    ""|scaffold|scaffold*|"*"|core|core*|design|design*|geometry|geometry*|error|error*|arena|arena*|keys|keys*|view|view*|reconcile|reconcile*|style|style*|theme|theme*|text_metrics|text_metrics*|font_metrics|font_metrics*|layout|layout*|layout_v2|layout_v2*|wrap|wrap*|grid|grid*|scroll|scroll*|layers|layers*|clip|clip*|display|display*|raster|raster*|damage|damage*|headless|headless*|input|input*|inputs|inputs*|pickers|pickers*|forms|forms*|overlays|overlays*|dialogs|dialogs*|navigation|navigation*|table|table*|virtual|virtual*|tree|tree*|feedback|feedback*|patterns|patterns*|charts|charts*|chart|chart*|settings|settings*|settings_tour|settings_tour*|dashboard|dashboard*|dashboard_tour|dashboard_tour*|chat|chat*|chat_tour|chat_tour*|media|media*|media_tour|media_tour*|semantics|semantics*|audit|audit*|state|state*|watch|watch*|uitest|uitest*|harness|harness*|eval|eval*|errors|errors*|fault|fault*|safety|safety*|fuzz|fuzz*|gtk|gtk*|native|native*|fonts|fonts*|font_cache|font_cache*|fallback|fallback*|glyph|glyph*|atlas|atlas*|text|text*|text_pipeline|text_pipeline*|shaping|shaping*|linebreak|linebreak*|rich_text|rich_text*|edit|edit*|text_edit|text_edit*|edit_display|edit_display*|ime|ime*|system_ime|system_ime*|windows|windows*|multiwindow|multiwindow*|kit|kit*|catalog|catalog*|primitives|primitives*|controls|controls*|shaper|shaper*|bidi|bidi*|complex_text|complex_text*|icons|icons*|path|path*|images|images*|image_scale|image_scale*|effects|effects*|gradient|gradient*|animation|animation*|anim|anim*|gpu|gpu*|pipeline|pipeline*|gpu_pipeline|gpu_pipeline*|texture|texture*|ui_frame|ui_frame*|quad|quad*|rect_batch|rect_batch*|gpu_rect|gpu_rect*|gpu_glyph|gpu_glyph*|glyph_batch|glyph_batch*|text_gpu|text_gpu*|gpu_image|gpu_image*|image_batch|image_batch*|scene|scene*|gpu_scene|gpu_scene*|offscreen|offscreen*|swapchain|swapchain*|window|window*|wsi|wsi*|host|host*|present|present*|golden|golden*|a11y|a11y*|debug|debug*|cli|cli*|mcp|mcp*|p82b|p82b*|update|update*|diagnostics|diagnostics*|lint|lint*) FILTER="${FILTER:-scaffold}" ;;
    contract|contract*) FILTER=contract ;;
    *) echo "ui-test: no test matches filter '$FILTER' (P1.9 has scaffold|core|design|geometry|error|arena|keys|view|reconcile|style|theme|text_metrics|font_metrics|layout|layout_v2|wrap|grid|scroll|layers|display|raster|headless|input|semantics|audit|errors|fault|gtk|fonts|font_cache|fallback|glyph|atlas|text|text_pipeline|shaping|linebreak|rich_text|edit|text_edit|edit_display|shaper|bidi|complex_text|icons|path|golden|contract)" >&2; exit 2 ;;
esac

if [ "$RELEASE" = "1" ]; then
    export CHEMICAL_UI_RELEASE=1
fi
export CHEMICAL_UI_TEST_BACKEND="$BACKEND"
# Golden/fixture checks must work from a copied checkout. The test binary also
# falls back to the current directory, but exporting the resolved repo root here
# keeps it correct even when a caller runs the binary from another directory.
export CHEMICAL_UI_REPO_ROOT="$ROOT"
# Tests run from the repository root; allow the explicit dev asset fallback so
# the Media example can find its committed covers. Packaged apps use the
# launcher-provided CHEMICAL_UI_ASSETS root instead.
export CHEMICAL_UI_ASSETS_DEV=1
# Keep the real GTK/WebKit test surfaces off the desktop. Set
# CHEMICAL_UI_TEST_HEADED=1 only when debugging a test interactively.
if [ "${CHEMICAL_UI_TEST_HEADED:-0}" != "1" ]; then
    export CHEMICAL_UI_TEST_HIDDEN=1
fi
mkdir -p "$BUILD_DIR"
BUILD_LOG="$BUILD_DIR/ui-test-build.log"
RUN_LOG="$BUILD_DIR/ui-test-run.log"
EXE="$BUILD_DIR/ui_tests_${BACKEND}.exe"

# Lint needs no compiler build; it runs the source-level rules + fixtures.
if [ "$FILTER" = "lint" ]; then
    LINT_LOG="$BUILD_DIR/lint.log"
    LINT_JSON="$BUILD_DIR/lint.json"
    LINT_FIX_LOG="$BUILD_DIR/lint-fixtures.log"
    set +e
    "$ROOT/scripts/ui-lint.sh" >"$LINT_LOG" 2>&1
    lint_rc=$?
    "$ROOT/scripts/ui-lint.sh" --fixtures >"$LINT_FIX_LOG" 2>&1
    fix_rc=$?
    "$ROOT/scripts/ui-lint.sh" --json >"$LINT_JSON" 2>/dev/null
    json_rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$LINT_LOG" >&2
        cat "$LINT_FIX_LOG" >&2
    else
        cat "$LINT_LOG"
        cat "$LINT_FIX_LOG"
    fi
    if [ "$lint_rc" -ne 0 ] || [ "$fix_rc" -ne 0 ] || [ "$json_rc" -ne 0 ]; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"lint","status":"fail","exit_code":1,"clean":%d,"fixtures":%d,"json":%d}\n' "$BACKEND" "$lint_rc" "$fix_rc" "$json_rc"
        else
            echo "ui-test: lint FAIL (clean=$lint_rc fixtures=$fix_rc json=$json_rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        python3 - "$LINT_JSON" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
print(json.dumps({"suite": "ui", "filter": "lint", "status": "pass", "exit_code": 0,
                  "findings": len(d.get("findings", [])),
                  "counts": d.get("counts", {}),
                  "whitelist": d.get("whitelist", {})}, sort_keys=True))
PY
    else
        echo "ui-test: PASS ($BACKEND, filter=lint)"
    fi
    exit 0
fi

if [ "$FILTER" = "contract" ]; then
    CONTRACT_MOD="$ROOT/lang/tests/ui/contracts/chemical.mod"
    CONTRACT_EXE="$BUILD_DIR/ui_contracts_${BACKEND}.exe"
    CONTRACT_CHECK_BUILD="$BUILD_DIR/contract_check_${BACKEND}"
    CONTRACT_BUILD="$BUILD_DIR/contract_build_${BACKEND}"
    if [ "$BACKEND" = "tcc" ]; then
        CHECKER="$ROOT/cmake-build-debug/TCCCompiler"
    else
        CHECKER="$ROOT/cmake-build-debug/Compiler"
    fi
    rm -rf "$CONTRACT_CHECK_BUILD"
    if ! "$CHECKER" "$CONTRACT_MOD" --check --build-dir "$CONTRACT_CHECK_BUILD" \
            --mode "$MODE" >"$BUILD_LOG" 2>&1; then
        cat "$BUILD_LOG" >&2
        echo "ui-test: contract check failed ($BACKEND)" >&2
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"contract","status":"fail","exit_code":1}\n' "$BACKEND"
        fi
        exit 1
    fi
    if [ "$CONTRACT_CHECK_ONLY" = "1" ]; then
        echo "ui contract CHECK PASS"
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"contract","mode":"check-only","status":"pass","exit_code":0}\n' "$BACKEND"
        fi
        exit 0
    fi
    if [ "$NO_BUILD" = "0" ]; then
        if [ "$BACKEND" = "tcc" ]; then
            rm -rf "$CONTRACT_BUILD"
            if ! "$CHECKER" "$CONTRACT_MOD" -o "$CONTRACT_EXE" --build-dir "$CONTRACT_BUILD" \
                    --mode "$MODE" --no-cache >"$BUILD_LOG" 2>&1; then
                cat "$BUILD_LOG" >&2
                echo "ui-test: contract build failed ($BACKEND)" >&2
                if [ "$JSON" = "1" ]; then
                    printf '{"suite":"ui","backend":"%s","filter":"contract","status":"fail","exit_code":1}\n' "$BACKEND"
                fi
                exit 1
            fi
        else
            SAN_FLAG=()
            [ -n "$SANITIZE" ] && SAN_FLAG=("--sanitize=$SANITIZE")
            rm -rf "$CONTRACT_BUILD"
            if ! "$CHECKER" "$CONTRACT_MOD" -o "$CONTRACT_EXE" --build-dir "$CONTRACT_BUILD" \
                    --mode "$MODE" --no-cache "${SAN_FLAG[@]}" >"$BUILD_LOG" 2>&1; then
                cat "$BUILD_LOG" >&2
                echo "ui-test: contract build failed ($BACKEND)" >&2
                if [ "$JSON" = "1" ]; then
                    printf '{"suite":"ui","backend":"%s","filter":"contract","status":"fail","exit_code":1}\n' "$BACKEND"
                fi
                exit 1
            fi
        fi
    fi
    if [ ! -x "$CONTRACT_EXE" ]; then
        echo "ui-test: missing contract executable '$CONTRACT_EXE' (omit --no-build)" >&2
        exit 1
    fi
    set +e
    "$CONTRACT_EXE" >"$RUN_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$RUN_LOG" >&2
    else
        cat "$RUN_LOG"
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "ui contract PASS" "$RUN_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"contract","status":"fail","exit_code":%d}\n' "$BACKEND" "$rc"
        else
            echo "ui-test: contract FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"contract","status":"pass","tests":1,"exit_code":0}\n' "$BACKEND"
    else
        echo "ui-test: PASS ($BACKEND, filter=contract)"
    fi
    exit 0
fi

if [ "$FILTER" = "cli" ]; then
    CLI_DIR="$BUILD_DIR/cli-probe"
    CLI_LOG="$CLI_DIR/ui-test.log"
    mkdir -p "$CLI_DIR"
    BACKEND_FLAG="--tcc"
    [ "$BACKEND" = "llvm" ] && BACKEND_FLAG="--llvm"
    NOBUILD_FLAG=()
    [ "$NO_BUILD" = "1" ] && NOBUILD_FLAG=("--no-build")
    set +e
    "$ROOT/scripts/ui-cli-probe.sh" "$BACKEND_FLAG" "${NOBUILD_FLAG[@]}" --timeout 30 >"$CLI_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$CLI_LOG" >&2
    else
        cat "$CLI_LOG"
    fi
    if [ "$rc" -eq 3 ]; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"cli","status":"blocked","exit_code":3}\n' "$BACKEND"
        else
            echo "ui-test: BLOCKED (CLI probe has no display/session)"
        fi
        exit 3
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "ui-cli PASS" "$CLI_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"cli","status":"fail","exit_code":%d}\n' "$BACKEND" "$rc"
        else
            echo "ui-test: cli FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"cli","status":"pass","tests":1,"exit_code":0}\n' "$BACKEND"
    else
        echo "ui-test: PASS ($BACKEND, filter=cli)"
    fi
    exit 0
fi

if [ "$FILTER" = "mcp" ]; then
    MCP_DIR="$BUILD_DIR/mcp-probe"
    MCP_LOG="$MCP_DIR/ui-test.log"
    mkdir -p "$MCP_DIR"
    BACKEND_FLAG="--tcc"
    [ "$BACKEND" = "llvm" ] && BACKEND_FLAG="--llvm"
    NOBUILD_FLAG=()
    [ "$NO_BUILD" = "1" ] && NOBUILD_FLAG=("--no-build")
    set +e
    "$ROOT/scripts/ui-mcp-probe.sh" "$BACKEND_FLAG" "${NOBUILD_FLAG[@]}" --timeout 30 >"$MCP_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$MCP_LOG" >&2
    else
        cat "$MCP_LOG"
    fi
    if [ "$rc" -eq 3 ]; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"mcp","status":"blocked","exit_code":3}\n' "$BACKEND"
        else
            echo "ui-test: BLOCKED (MCP probe has no display/session)"
        fi
        exit 3
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "ui-mcp PASS" "$MCP_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"mcp","status":"fail","exit_code":%d}\n' "$BACKEND" "$rc"
        else
            echo "ui-test: mcp FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"mcp","status":"pass","tests":1,"exit_code":0}\n' "$BACKEND"
    else
        echo "ui-test: PASS ($BACKEND, filter=mcp)"
    fi
    exit 0
fi

if [ "$FILTER" = "p82b" ] || [ "$FILTER" = "update" ] || [ "$FILTER" = "diagnostics" ]; then
    P82B_DIR="$BUILD_DIR/p82b"
    P82B_LOG="$P82B_DIR/ui-test.log"
    mkdir -p "$P82B_DIR"
    BACKEND_FLAG="--tcc"
    [ "$BACKEND" = "llvm" ] && BACKEND_FLAG="--llvm"
    set +e
    "$ROOT/scripts/ui-p82b-test.sh" "$BACKEND_FLAG" ${SANITIZE:+--asan} >"$P82B_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$P82B_LOG" >&2
    else
        cat "$P82B_LOG"
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "P8.2b PASS=" "$P82B_LOG" || ! grep -q "FAIL=0" "$P82B_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"p82b","status":"fail","exit_code":%d}\n' "$BACKEND" "$rc"
        else
            echo "ui-test: p82b FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"p82b","status":"pass","tests":1,"exit_code":0}\n' "$BACKEND"
    else
        echo "ui-test: PASS ($BACKEND, filter=p82b)"
    fi
    exit 0
fi

if [ "$FILTER" = "debug" ]; then
    DEBUG_DIR="$BUILD_DIR/debug"
    DEBUG_MOD="$ROOT/lang/tests/ui/debug_app/chemical.mod"
    DEBUG_EXE="$DEBUG_DIR/ui_debug_app_${BACKEND}"
    BUILD_LOG="$DEBUG_DIR/build.log"
    RUN_LOG="$DEBUG_DIR/probe.log"
    mkdir -p "$DEBUG_DIR"
    if [ "$NO_BUILD" = "0" ]; then
        rm -f "$DEBUG_EXE"
        if [ "$BACKEND" = "tcc" ]; then
            if ! "$ROOT/cmake-build-debug/TCCCompiler" "$DEBUG_MOD" -o "$DEBUG_EXE" \
                    --mode "$MODE" --no-cache >"$BUILD_LOG" 2>&1; then
                cat "$BUILD_LOG" >&2
                echo "ui-test: debug app build failed" >&2
                if [ "$JSON" = "1" ]; then
                    printf '{"suite":"ui","backend":"%s","filter":"debug","status":"fail","exit_code":1}\n' "$BACKEND"
                fi
                exit 1
            fi
        else
            SAN_FLAG=()
            [ -n "$SANITIZE" ] && SAN_FLAG=("--sanitize=$SANITIZE")
            if ! "$ROOT/cmake-build-debug/Compiler" "$DEBUG_MOD" -o "$DEBUG_EXE" \
                    --mode "$MODE" --no-cache "${SAN_FLAG[@]}" >"$BUILD_LOG" 2>&1; then
                cat "$BUILD_LOG" >&2
                echo "ui-test: debug app build failed" >&2
                if [ "$JSON" = "1" ]; then
                    printf '{"suite":"ui","backend":"%s","filter":"debug","status":"fail","exit_code":1}\n' "$BACKEND"
                fi
                exit 1
            fi
        fi
    fi
    if [ ! -x "$DEBUG_EXE" ]; then
        echo "ui-test: missing debug executable '$DEBUG_EXE' (omit --no-build)" >&2
        exit 1
    fi
    set +e
    python3 "$ROOT/scripts/ui_debug_probe.py" --exe "$DEBUG_EXE" --timeout 25 >"$RUN_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$RUN_LOG" >&2
    else
        cat "$RUN_LOG"
    fi
    if [ "$rc" -eq 3 ]; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"debug","status":"blocked","exit_code":3}\n' "$BACKEND"
        else
            echo "ui-test: BLOCKED (debug probe has no display/session)"
        fi
        exit 3
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "debug PASS" "$RUN_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"debug","status":"fail","exit_code":%d}\n' "$BACKEND" "$rc"
        else
            echo "ui-test: debug FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"debug","status":"pass","tests":1,"exit_code":0}\n' "$BACKEND"
    else
        echo "ui-test: PASS ($BACKEND, filter=debug)"
    fi
    exit 0
fi


if [ "$FILTER" = "watch" ]; then
    WATCH_DIR="$BUILD_DIR/watch-probe"
    WATCH_LOG="$WATCH_DIR/ui-test.log"
    mkdir -p "$WATCH_DIR"
    set +e
    python3 "$ROOT/scripts/ui_watch_probe.py" >"$WATCH_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$WATCH_LOG" >&2
    else
        cat "$WATCH_LOG"
    fi
    if [ "$rc" -eq 3 ]; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"tcc","filter":"watch","status":"blocked","exit_code":3}\n'
        else
            echo "ui-test: BLOCKED (watch probe has no display/session)"
        fi
        exit 3
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "watch PASS" "$WATCH_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"tcc","filter":"watch","status":"fail","exit_code":%d}\n' "$rc"
        else
            echo "ui-test: watch FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"tcc","filter":"watch","status":"pass","tests":1,"exit_code":0}\n'
    else
        echo "ui-test: PASS (tcc, filter=watch)"
    fi
    exit 0
fi

if [ "$FILTER" = "a11y" ]; then
    A11Y_DIR="$BUILD_DIR/a11y"
    A11Y_MOD="$ROOT/lang/tests/ui/a11y_app/chemical.mod"
    A11Y_EXE="$A11Y_DIR/ui_a11y_app"
    BUILD_LOG="$A11Y_DIR/build.log"
    RUN_LOG="$A11Y_DIR/probe.log"
    mkdir -p "$A11Y_DIR"
    if [ "$NO_BUILD" = "0" ]; then
        rm -f "$A11Y_EXE"
        if ! "$ROOT/cmake-build-debug/TCCCompiler" "$A11Y_MOD" -o "$A11Y_EXE" \
                --mode "$MODE" --no-cache >"$BUILD_LOG" 2>&1; then
            cat "$BUILD_LOG" >&2
            echo "ui-test: a11y app build failed" >&2
            if [ "$JSON" = "1" ]; then
                printf '{"suite":"ui","backend":"tcc","filter":"a11y","status":"fail","exit_code":1}\n'
            fi
            exit 1
        fi
    fi
    if [ ! -x "$A11Y_EXE" ]; then
        echo "ui-test: missing a11y executable '$A11Y_EXE' (omit --no-build)" >&2
        exit 1
    fi
    set +e
    python3 "$ROOT/scripts/ui_a11y_probe.py" --exe "$A11Y_EXE" --timeout 25 >"$RUN_LOG" 2>&1
    rc=$?
    set -e
    if [ "$JSON" = "1" ]; then
        cat "$RUN_LOG" >&2
    else
        cat "$RUN_LOG"
    fi
    if [ "$rc" -eq 3 ]; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"tcc","filter":"a11y","status":"blocked","exit_code":3}\n'
        else
            echo "ui-test: BLOCKED (a11y probe has no display/AT-SPI)"
        fi
        exit 3
    fi
    if [ "$rc" -ne 0 ] || ! grep -q "a11y PASS" "$RUN_LOG"; then
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"tcc","filter":"a11y","status":"fail","exit_code":%d}\n' "$rc"
        else
            echo "ui-test: a11y FAIL (exit $rc)" >&2
        fi
        exit 1
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"tcc","filter":"a11y","status":"pass","tests":1,"exit_code":0}\n'
    else
        echo "ui-test: PASS (tcc, filter=a11y)"
    fi
    exit 0
fi

if [ "$NO_BUILD" = "0" ]; then
    rm -f "$EXE"
    if [ "$EMIT_C" = "1" ]; then
        EMIT_DIR="$BUILD_DIR/emit-c"
        C_FILE="$EMIT_DIR/Translated.c"
        mkdir -p "$EMIT_DIR"
        if ! "$ROOT/cmake-build-debug/TCCCompiler" "$MOD" --emit-c \
                -o "$EMIT_DIR/ui_emitc.exe" --build-dir "$EMIT_DIR" \
                --mode "$MODE" >"$BUILD_LOG" 2>&1; then
            cat "$BUILD_LOG" >&2
            echo "ui-test: C emission failed" >&2
            exit 1
        fi
        if [ ! -s "$C_FILE" ]; then
            echo "ui-test: no translated C at $C_FILE" >&2
            exit 1
        fi
        CC_FLAGS=(-std=c11 -O0 -g -o "$EXE" "$C_FILE" -lm -pthread)
        if [ "$CC_SANITIZE" = "1" ]; then
            CC_FLAGS=(-fsanitize=address,undefined -fno-omit-frame-pointer "${CC_FLAGS[@]}")
        fi
        if ! cc "${CC_FLAGS[@]}" >"$BUILD_LOG" 2>&1; then
            cat "$BUILD_LOG" >&2
            echo "ui-test: system cc failed" >&2
            exit 1
        fi
    elif [ "$BACKEND" = "tcc" ]; then
        if ! "$ROOT/cmake-build-debug/TCCCompiler" "$MOD" -o "$EXE" \
                --mode "$MODE" --no-cache >"$BUILD_LOG" 2>&1; then
            cat "$BUILD_LOG" >&2
            echo "ui-test: TCCCompiler build failed" >&2
            exit 1
        fi
    else
        SAN_FLAG=()
        [ -n "$SANITIZE" ] && SAN_FLAG=("--sanitize=$SANITIZE")
        if ! "$ROOT/cmake-build-debug/Compiler" "$MOD" -o "$EXE" \
                --mode "$MODE" --no-cache "${SAN_FLAG[@]}" >"$BUILD_LOG" 2>&1; then
            cat "$BUILD_LOG" >&2
            echo "ui-test: Compiler build failed" >&2
            exit 1
        fi
    fi
fi

if [ ! -x "$EXE" ]; then
    echo "ui-test: missing executable '$EXE' (omit --no-build)" >&2
    exit 1
fi

set +e
"$EXE" --filter "$FILTER" >"$RUN_LOG" 2>&1
rc=$?
set -e
if [ "$JSON" = "1" ]; then
    cat "$RUN_LOG" >&2
else
    cat "$RUN_LOG"
fi
if [ "$FILTER" = "system_ime" ] && grep -q "ui system_ime BLOCKED" "$RUN_LOG"; then
    if [ "${CHEMICAL_UI_REQUIRE_SYSTEM_IME:-0}" = "1" ]; then
        echo "ui-test: system_ime BLOCKED (required)" >&2
        if [ "$JSON" = "1" ]; then
            printf '{"suite":"ui","backend":"%s","filter":"system_ime","status":"blocked","exit_code":3}\n' "$BACKEND"
        fi
        exit 3
    fi
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"system_ime","status":"blocked","exit_code":0}\n' "$BACKEND"
    else
        echo "ui-test: BLOCKED (system IME unavailable; $BACKEND, filter=system_ime)"
    fi
    exit 0
fi
EXPECT="ui scaffold PASS"
if [ "$FILTER" = "core" ]; then EXPECT="ui core PASS"; fi
if [ "$FILTER" = "design" ]; then EXPECT="ui design PASS"; fi
if [ "$FILTER" = "geometry" ]; then EXPECT="ui geometry PASS"; fi
if [ "$FILTER" = "error" ]; then EXPECT="ui error PASS"; fi
if [ "$FILTER" = "arena" ]; then EXPECT="ui arena PASS"; fi
if [ "$FILTER" = "keys" ]; then EXPECT="ui keys PASS"; fi
if [ "$FILTER" = "view" ]; then EXPECT="ui view PASS"; fi
if [ "$FILTER" = "reconcile" ]; then EXPECT="ui reconcile PASS"; fi
if [ "$FILTER" = "style" ]; then EXPECT="ui style PASS"; fi
if [ "$FILTER" = "theme" ]; then EXPECT="ui theme PASS"; fi
if [ "$FILTER" = "text_metrics" ]; then EXPECT="ui text_metrics PASS"; fi
if [ "$FILTER" = "font_metrics" ]; then EXPECT="ui text_metrics PASS"; fi
if [ "$FILTER" = "layout" ]; then EXPECT="ui layout PASS"; fi
if [ "$FILTER" = "layout_v2" ]; then EXPECT="ui layout_v2 PASS"; fi
if [ "$FILTER" = "wrap" ]; then EXPECT="ui layout_v2 PASS"; fi
if [ "$FILTER" = "grid" ]; then EXPECT="ui layout_v2 PASS"; fi
if [ "$FILTER" = "scroll" ]; then EXPECT="ui layout_v2 PASS"; fi
if [ "$FILTER" = "layers" ]; then EXPECT="ui layout_v2 PASS"; fi
if [ "$FILTER" = "display" ]; then EXPECT="ui display PASS"; fi
if [ "$FILTER" = "raster" ]; then EXPECT="ui raster PASS"; fi
if [ "$FILTER" = "damage" ]; then EXPECT="ui damage PASS"; fi
if [ "$FILTER" = "headless" ]; then EXPECT="ui headless PASS"; fi
if [ "$FILTER" = "input" ]; then EXPECT="ui input PASS"; fi
if [ "$FILTER" = "state" ]; then EXPECT="ui state PASS"; fi
if [ "$FILTER" = "watch" ]; then EXPECT="watch PASS"; fi
if [ "$FILTER" = "inputs" ]; then EXPECT="ui inputs PASS"; fi
if [ "$FILTER" = "pickers" ]; then EXPECT="ui pickers PASS"; fi
if [ "$FILTER" = "forms" ]; then EXPECT="ui forms PASS"; fi
if [ "$FILTER" = "overlays" ]; then EXPECT="ui overlays PASS"; fi
if [ "$FILTER" = "dialogs" ]; then EXPECT="ui dialogs PASS"; fi
if [ "$FILTER" = "navigation" ]; then EXPECT="ui navigation PASS"; fi
if [ "$FILTER" = "table" ] || [ "$FILTER" = "virtual" ] || [ "$FILTER" = "tree" ]; then EXPECT="ui table PASS"; fi
if [ "$FILTER" = "feedback" ]; then EXPECT="ui feedback PASS"; fi
if [ "$FILTER" = "patterns" ]; then EXPECT="ui patterns PASS"; fi
if [ "$FILTER" = "charts" ] || [ "$FILTER" = "chart" ]; then EXPECT="ui charts PASS"; fi
if [ "$FILTER" = "settings" ] || [ "$FILTER" = "settings_tour" ]; then EXPECT="ui settings PASS"; fi
if [ "$FILTER" = "dashboard" ] || [ "$FILTER" = "dashboard_tour" ]; then EXPECT="ui dashboard PASS"; fi
if [ "$FILTER" = "chat" ] || [ "$FILTER" = "chat_tour" ]; then EXPECT="ui chat PASS"; fi
if [ "$FILTER" = "media" ] || [ "$FILTER" = "media_tour" ]; then EXPECT="ui media PASS"; fi
if [ "$FILTER" = "a11y_text" ]; then EXPECT="ui a11y_text PASS"; fi
if [ "$FILTER" = "chat_native" ]; then EXPECT="ui chat_native PASS"; fi
if [ "$FILTER" = "media_native" ]; then EXPECT="ui media_native PASS"; fi
if [ "$FILTER" = "uitest" ] || [ "$FILTER" = "harness" ]; then EXPECT="ui uitest PASS"; fi
if [ "$FILTER" = "eval" ]; then EXPECT="ui eval PASS"; fi
if [ "$FILTER" = "errors" ] || [ "$FILTER" = "fault" ]; then EXPECT="ui errors PASS"; fi
if [ "$FILTER" = "safety" ]; then EXPECT="ui safety PASS"; fi
if [ "$FILTER" = "fuzz" ]; then EXPECT="ui fuzz PASS"; fi
if [ "$FILTER" = "gtk" ]; then EXPECT="ui gtk PASS"; fi
if [ "$FILTER" = "native" ]; then EXPECT="ui native PASS"; fi
if [ "$FILTER" = "fonts" ]; then EXPECT="ui fonts PASS"; fi
if [ "$FILTER" = "font_cache" ]; then EXPECT="ui font_cache PASS"; fi
if [ "$FILTER" = "fallback" ]; then EXPECT="ui fallback PASS"; fi
if [ "$FILTER" = "glyph" ]; then EXPECT="ui glyph PASS"; fi
if [ "$FILTER" = "atlas" ]; then EXPECT="ui atlas PASS"; fi
if [ "$FILTER" = "text_pipeline" ] || [ "$FILTER" = "text" ]; then EXPECT="ui text_pipeline PASS"; fi
if [ "$FILTER" = "shaping" ] || [ "$FILTER" = "linebreak" ] || [ "$FILTER" = "rich_text" ]; then EXPECT="ui shaping PASS"; fi
if [ "$FILTER" = "edit" ] || [ "$FILTER" = "text_edit" ] || [ "$FILTER" = "edit_display" ]; then EXPECT="ui edit PASS"; fi
if [ "$FILTER" = "ime" ]; then EXPECT="ui ime PASS"; fi
if [ "$FILTER" = "system_ime" ]; then EXPECT="ui system_ime PASS"; fi
if [ "$FILTER" = "windows" ]; then EXPECT="ui windows PASS"; fi
if [ "$FILTER" = "multiwindow" ]; then EXPECT="ui multiwindow PASS"; fi
if [ "$FILTER" = "kit" ] || [ "$FILTER" = "catalog" ] || [ "$FILTER" = "primitives" ] || [ "$FILTER" = "controls" ]; then EXPECT="ui kit PASS"; fi
if [ "$FILTER" = "shaper" ]; then EXPECT="ui shaper PASS"; fi
if [ "$FILTER" = "bidi" ] || [ "$FILTER" = "complex_text" ]; then EXPECT="ui complex_text PASS"; fi
if [ "$FILTER" = "icons" ]; then EXPECT="ui icons PASS"; fi
if [ "$FILTER" = "path" ]; then EXPECT="ui path PASS"; fi
if [ "$FILTER" = "images" ] || [ "$FILTER" = "image_scale" ]; then EXPECT="ui images PASS"; fi
if [ "$FILTER" = "effects" ] || [ "$FILTER" = "gradient" ]; then EXPECT="ui effects PASS"; fi
if [ "$FILTER" = "animation" ] || [ "$FILTER" = "anim" ]; then EXPECT="ui animation PASS"; fi
if [ "$FILTER" = "gpu" ]; then EXPECT="ui gpu PASS"; fi
if [ "$FILTER" = "pipeline" ] || [ "$FILTER" = "gpu_pipeline" ]; then EXPECT="ui pipeline PASS"; fi
if [ "$FILTER" = "texture" ] || [ "$FILTER" = "ui_frame" ]; then EXPECT="ui texture PASS"; fi
if [ "$FILTER" = "quad" ] || [ "$FILTER" = "rect_batch" ] || [ "$FILTER" = "gpu_rect" ]; then EXPECT="ui quad PASS"; fi
if [ "$FILTER" = "gpu_glyph" ] || [ "$FILTER" = "glyph_batch" ] || [ "$FILTER" = "text_gpu" ]; then EXPECT="ui glyph_batch PASS"; fi
if [ "$FILTER" = "gpu_image" ] || [ "$FILTER" = "image_batch" ]; then EXPECT="ui image_batch PASS"; fi
if [ "$FILTER" = "scene" ] || [ "$FILTER" = "gpu_scene" ]; then EXPECT="ui scene PASS"; fi
if [ "$FILTER" = "offscreen" ]; then EXPECT="ui offscreen PASS"; fi
if [ "$FILTER" = "swapchain" ]; then EXPECT="ui swapchain PASS"; fi
if [ "$FILTER" = "window" ] || [ "$FILTER" = "wsi" ]; then EXPECT="ui window PASS"; fi
if [ "$FILTER" = "host" ] || [ "$FILTER" = "present" ]; then EXPECT="ui host PASS"; fi
if [ "$FILTER" = "semantics" ] || [ "$FILTER" = "audit" ]; then EXPECT="ui semantics PASS"; fi
if [ "$FILTER" = "golden" ]; then EXPECT="ui golden PASS"; fi
if [ "$rc" -ne 0 ] || ! grep -q "$EXPECT" "$RUN_LOG"; then
    if [ "$JSON" = "1" ]; then
        printf '{"suite":"ui","backend":"%s","filter":"%s","status":"fail","exit_code":%d}\n' "$BACKEND" "$FILTER" "$rc"
    else
        echo "ui-test: FAIL (exit $rc)" >&2
    fi
    exit 1
fi
if [ "$JSON" = "1" ]; then
    printf '{"suite":"ui","backend":"%s","filter":"%s","status":"pass","tests":1,"exit_code":0}\n' "$BACKEND" "$FILTER"
else
    echo "ui-test: PASS ($BACKEND, filter=$FILTER)"
fi
