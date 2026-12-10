#!/usr/bin/env bash
# P7.6 bounded UI safety campaign.
#
# This is a reproducible, bounded run — NOT the 24h fuzz campaign P6.3/P7.6
# ultimately require. It performs:
#   * ui-lint + lint fixtures + JSON (UI-PANIC-001/002/003)
#   * deterministic safety fuzz (layout/style/hit/events/font/image/long-run)
#     on TCC and LLVM
#   * the same core/kit/host/app/debug-state filters under LLVM ASAN+UBSAN
#   * the real debug-server protocol/state fuzz + capture paths (if display)
#   * the M6 thread data-race smoke test under TSAN when a runtime exists
#   * lint/API/catalog/verify static checks
#
# Every log is written under lang/docs/ui/evidence/P7.6/logs by default.
#
# Usage: scripts/ui-safety.sh [--out DIR] [--tcc-only|--llvm-only]
#                             [--no-debug] [--no-tsan] [--no-static]
#                             [--no-build] [--fuzz]
#   --fuzz delegates to the P6.3 bounded fuzz/sanitizer campaign
#          (scripts/ui-fuzz.sh), writing evidence/P6.3/logs.
# Exit: 0 when all executed checks pass (blocked display/TSAN are reported as
# BLOCKED, not green); 1 on a real failure.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/lang/docs/ui/evidence/P7.6/logs"
RUN_TCC=1
RUN_LLVM=1
RUN_DEBUG=1
RUN_TSAN=1
RUN_STATIC=1
NO_BUILD=0
RUN_FUZZ=0
while [ $# -gt 0 ]; do
    case "$1" in
        --out) shift; [ $# -gt 0 ] || { echo "ui-safety: --out needs DIR" >&2; exit 2; }; OUT="$1" ;;
        --out=*) OUT="${1#*=}" ;;
        --tcc-only) RUN_LLVM=0 ;;
        --llvm-only) RUN_TCC=0 ;;
        --no-debug) RUN_DEBUG=0 ;;
        --no-tsan) RUN_TSAN=0 ;;
        --no-static) RUN_STATIC=0 ;;
        --no-build) NO_BUILD=1 ;;
        --fuzz) RUN_FUZZ=1 ;;
        --help|-h)
            sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "ui-safety: unknown argument '$1'" >&2; exit 2 ;;
    esac
    shift
done

# P6.3 mode: delegate to the dedicated bounded fuzz/sanitizer campaign.
if [ "$RUN_FUZZ" = "1" ]; then
    exec "$ROOT/scripts/ui-fuzz.sh" --out "$ROOT/lang/docs/ui/evidence/P6.3/logs"
fi

mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"
START=$(date +%s)
FAIL=0
BLOCKED=0

log() { printf '%s\n' "$*" | tee -a "$SUMMARY"; }
now_ms() { date +%s%3N; }

run_check() {
    local name="$1"; shift
    local logf="$OUT/$name.log"
    local t0 t1 rc
    t0=$(now_ms)
    set +e
    "$@" >"$logf" 2>&1
    rc=$?
    set -e
    t1=$(now_ms)
    if [ "$rc" -eq 0 ]; then
        log "PASS  $name  ${t0}..${t1}  $((t1 - t0))ms  ($logf)"
    elif [ "$rc" -eq 3 ]; then
        BLOCKED=$((BLOCKED + 1))
        log "BLOCKED $name  $((t1 - t0))ms  rc=3  ($logf)"
    else
        FAIL=$((FAIL + 1))
        log "FAIL  $name  $((t1 - t0))ms  rc=$rc  ($logf)"
    fi
    return 0
}

ASAN_ENV=(env ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1)

log "P7.6 ui-safety bounded campaign"
log "root=$ROOT out=$OUT backend_tcc=$RUN_TCC backend_llvm=$RUN_LLVM debug=$RUN_DEBUG tsan=$RUN_TSAN static=$RUN_STATIC no_build=$NO_BUILD"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ) head=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"

# ── static no-panic policy ─────────────────────────────────────────────────
if [ "$RUN_STATIC" = "1" ]; then
    run_check lint "$ROOT/scripts/ui-lint.sh"
    run_check lint-fixtures "$ROOT/scripts/ui-lint.sh" --fixtures
    run_check lint-json "$ROOT/scripts/ui-lint.sh" --json
    run_check api-index "$ROOT/scripts/ui-api-index.sh" --check
    run_check catalog "$ROOT/scripts/ui-catalog.sh" --check
    run_check verify "$ROOT/scripts/ui-verify.sh" --self-test
fi

# ── deterministic safety fuzz, both backends ───────────────────────────────
if [ "$RUN_TCC" = "1" ]; then
    if [ "$NO_BUILD" = "1" ]; then
        run_check safety-tcc "$ROOT/scripts/ui-test.sh" --tcc --no-build --filter safety
    else
        run_check safety-tcc "$ROOT/scripts/ui-test.sh" --tcc --filter safety
    fi
fi
if [ "$RUN_LLVM" = "1" ]; then
    if [ "$NO_BUILD" = "1" ]; then
        run_check safety-llvm "$ROOT/scripts/ui-test.sh" --llvm --no-build --filter safety
    else
        run_check safety-llvm "$ROOT/scripts/ui-test.sh" --llvm --filter safety
    fi
fi

# ── ASAN+UBSAN core/kit/host/app/state ─────────────────────────────────────
if [ "$RUN_LLVM" = "1" ]; then
    ASAN_FILTERS=(core kit host settings dashboard chat media state errors raster layout safety)
    first=1
    for f in "${ASAN_FILTERS[@]}"; do
        if [ "$NO_BUILD" = "1" ]; then
            run_check "asan-$f" "${ASAN_ENV[@]}" "$ROOT/scripts/ui-test.sh" --llvm --no-build --filter "$f"
        elif [ "$first" = "1" ]; then
            # Build once with sanitizers; later filters reuse the artifact.
            run_check "asan-$f" "${ASAN_ENV[@]}" "$ROOT/scripts/ui-test.sh" --llvm --sanitize=address,undefined --filter "$f"
            first=0
        else
            run_check "asan-$f" "${ASAN_ENV[@]}" "$ROOT/scripts/ui-test.sh" --llvm --no-build --filter "$f"
        fi
    done
fi

# ── real debug server: protocol/state/capture fault injection ──────────────
if [ "$RUN_DEBUG" = "1" ] && [ "$RUN_LLVM" = "1" ]; then
    if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        log "BLOCKED debug-probe-asan  no DISPLAY/WAYLAND_DISPLAY (real GTK probe cannot start)"
        BLOCKED=$((BLOCKED + 1))
    else
        run_check debug-probe-asan "${ASAN_ENV[@]}" "$ROOT/scripts/ui-test.sh" --llvm --sanitize=address,undefined --filter debug
    fi
fi

# ── thread data-race smoke test (TSAN) ─────────────────────────────────────
if [ "$RUN_TSAN" = "1" ] && [ "$RUN_LLVM" = "1" ]; then
    TSAN_DIR=""
    for candidate in /usr/lib/llvm-*/lib/clang/*; do
        if [ -f "$candidate/lib/linux/libclang_rt.tsan-x86_64.a" ]; then TSAN_DIR="$candidate"; break; fi
    done
    if [ -z "$TSAN_DIR" ]; then
        log "BLOCKED thread-tsan  no libclang_rt.tsan runtime (set CHEMICAL_TSAN_RESOURCES)"
        BLOCKED=$((BLOCKED + 1))
    else
        run_check thread-tsan env CHEMICAL_TSAN_RESOURCES="$TSAN_DIR" "$ROOT/scripts/test.sh" --llvm --thread-tsan --no-build
    fi
fi

END=$(date +%s)
log "elapsed_s=$((END - START)) failures=$FAIL blocked=$BLOCKED"
if [ "$FAIL" -ne 0 ]; then
    log "RESULT FAIL"
    exit 1
fi
if [ "$BLOCKED" -ne 0 ]; then
    log "RESULT PASS_WITH_BLOCKED (see BLOCKED rows; not a 24h campaign)"
else
    log "RESULT PASS (bounded run only; not a 24h campaign)"
fi
