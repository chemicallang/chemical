#!/usr/bin/env bash
# P6.3 bounded fuzz/sanitizer campaign.
#
# This is a reproducible, bounded campaign — NOT a 24h run. It adds the P6.3
# harnesses that P7.6 left open:
#   * window/timer lifecycle and the 16-window limit
#   * NodeId/Key generation, collision, arena reuse and stale/forged ids
#   * text editing / IME (preedit/commit/cancel, UTF-8, caret bounds, secure)
#   * glyph-atlas eviction/cache churn
#   * image-cache churn/release/dedup
#   * protocol/transport malformed requests (real debug server)
#   * state.restore malformed/corpus fuzz (real debug server)
#   * capture-root traversal/symlink path fuzz (real debug server)
#   * bounded child-process OOM/fatal containment probes
#
# Fixed seeds and on-disk corpora live in lang/tests/ui/fuzz/corpus/.
#
# Usage: scripts/ui-fuzz.sh [--out DIR] [--tcc-only|--llvm-only]
#                           [--no-build] [--no-debug] [--no-tsan] [--no-static]
#                           [--json]
# Exit: 0 when all executed checks pass, 1 on a real failure. A child OOM
# probe that exits nonzero is recorded as an INFO finding (containment is what
# is asserted; the allocation-failure panic itself is documented in the report).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/lang/docs/ui/evidence/P6.3/logs"
RUN_TCC=1
RUN_LLVM=1
RUN_DEBUG=1
RUN_TSAN=1
RUN_STATIC=1
NO_BUILD=0
JSON=0

while [ $# -gt 0 ]; do
    case "$1" in
        --out) shift; [ $# -gt 0 ] || { echo "ui-fuzz: --out needs DIR" >&2; exit 2; }; OUT="$1" ;;
        --out=*) OUT="${1#*=}" ;;
        --tcc-only) RUN_LLVM=0 ;;
        --llvm-only) RUN_TCC=0 ;;
        --no-build) NO_BUILD=1 ;;
        --no-debug) RUN_DEBUG=0 ;;
        --no-tsan) RUN_TSAN=0 ;;
        --no-static) RUN_STATIC=0 ;;
        --json) JSON=1 ;;
        --help|-h) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "ui-fuzz: unknown argument '$1'" >&2; exit 2 ;;
    esac
    shift
done

mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"
START=$(date +%s)
FAIL=0
BLOCKED=0
FINDINGS=0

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
        log "PASS  $name  $((t1 - t0))ms  ($logf)"
    elif [ "$rc" -eq 3 ]; then
        BLOCKED=$((BLOCKED + 1))
        log "BLOCKED $name  $((t1 - t0))ms  rc=3  ($logf)"
    else
        FAIL=$((FAIL + 1))
        log "FAIL  $name  $((t1 - t0))ms  rc=$rc  ($logf)"
    fi
    return 0
}

fuzz_run() {
    local backend="$1"
    local flag="--$backend"
    if [ "$NO_BUILD" = "1" ]; then
        run_check "fuzz-$backend" "$ROOT/scripts/ui-test.sh" "$flag" --no-build --filter fuzz
    else
        run_check "fuzz-$backend" "$ROOT/scripts/ui-test.sh" "$flag" --filter fuzz
    fi
}

regression_run() {
    local backend="$1"
    local flag="--$backend"
    local filter
    for filter in windows edit ime atlas state safety; do
        run_check "regress-$backend-$filter" "$ROOT/scripts/ui-test.sh" "$flag" --no-build --filter "$filter"
    done
}

log "P6.3 ui-fuzz bounded campaign (NOT 24h)"
log "root=$ROOT out=$OUT backend_tcc=$RUN_TCC backend_llvm=$RUN_LLVM debug=$RUN_DEBUG tsan=$RUN_TSAN static=$RUN_STATIC no_build=$NO_BUILD"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ) head=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
log "seeds windows=0x8e5f1d2c4b3a6978 keys=0xc2b2ae3d27d4eb4f text=0x9e3779b97f4a7c15 atlas=0x51b54a32d192ed03 image=0x14d049bb133111eb protocol=0x5eed state=0xf00d path=0xa11ce"
log "corpora=lang/tests/ui/fuzz/corpus/{keys.txt,text_ime.txt,protocol.txt,state.jsonl,paths.txt}"

if [ "$RUN_STATIC" = "1" ]; then
    run_check lint "$ROOT/scripts/ui-lint.sh"
    run_check lint-fixtures "$ROOT/scripts/ui-lint.sh" --fixtures
    run_check lint-json "$ROOT/scripts/ui-lint.sh" --json
    run_check api-index "$ROOT/scripts/ui-api-index.sh" --check
    run_check catalog "$ROOT/scripts/ui-catalog.sh" --check
    run_check verify "$ROOT/scripts/ui-verify.sh" --self-test
fi

# Chemical fuzz (TCC then LLVM) plus the affected regression filters.
if [ "$RUN_TCC" = "1" ]; then
    fuzz_run tcc
    regression_run tcc
fi
if [ "$RUN_LLVM" = "1" ]; then
    fuzz_run llvm
    regression_run llvm
fi

# LLVM ASAN+UBSAN on the new fuzz target.
if [ "$RUN_LLVM" = "1" ]; then
    if [ "$NO_BUILD" = "1" ]; then
        run_check asan-fuzz env ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 \
            UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$ROOT/scripts/ui-test.sh" --llvm --no-build --filter fuzz
    else
        run_check asan-fuzz env ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 \
            UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$ROOT/scripts/ui-test.sh" --llvm --sanitize=address,undefined --filter fuzz
    fi
fi

# Real debug server: protocol/transport/state/path fuzz + capture/replay.
if [ "$RUN_DEBUG" = "1" ] && [ "$RUN_LLVM" = "1" ]; then
    if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        log "BLOCKED debug-probe-asan  no DISPLAY/WAYLAND_DISPLAY (real GTK probe cannot start)"
        BLOCKED=$((BLOCKED + 1))
    elif [ "$NO_BUILD" = "1" ]; then
        run_check debug-probe-asan env ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 \
            UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$ROOT/scripts/ui-test.sh" --llvm --no-build --filter debug
    else
        run_check debug-probe-asan env ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 \
            UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$ROOT/scripts/ui-test.sh" --llvm --sanitize=address,undefined --filter debug
    fi
fi

# TSAN smoke where the runtime is available (existing M6 module).
if [ "$RUN_TSAN" = "1" ] && [ "$RUN_LLVM" = "1" ]; then
    TSAN_DIR=""
    for candidate in /usr/lib/llvm-*/lib/clang/*; do
        if [ -f "$candidate/lib/linux/libclang_rt.tsan-x86_64.a" ]; then TSAN_DIR="$candidate"; break; fi
    done
    if [ -z "$TSAN_DIR" ]; then
        log "BLOCKED thread-tsan  no libclang_rt.tsan runtime"
        BLOCKED=$((BLOCKED + 1))
    else
        run_check thread-tsan env CHEMICAL_TSAN_RESOURCES="$TSAN_DIR" "$ROOT/scripts/test.sh" --llvm --thread-tsan --no-build
    fi
fi

# Child-process OOM/fatal containment. A high cap must pass; a low cap is
# allowed to fail (allocation-failure panic) but must terminate without
# hanging and without taking down this parent. RLIMIT_AS bounds the child.
if [ "$RUN_TCC" = "1" ] && command -v prlimit >/dev/null 2>&1; then
    TCC_EXE="$ROOT/lang/tests/ui/build/ui_tests_tcc.exe"
    if [ -x "$TCC_EXE" ]; then
        run_check oom-high-cap prlimit --as=$((256 * 1024 * 1024)) --core=0 "$TCC_EXE" --filter fuzz
        LOW_LOG="$OUT/oom-low-cap.log"
        set +e
        prlimit --as=$((96 * 1024 * 1024)) --core=0 timeout 240 "$TCC_EXE" --filter fuzz >"$LOW_LOG" 2>&1
        low_rc=$?
        set -e
        if [ "$low_rc" -eq 0 ]; then
            log "PASS  oom-low-cap  completed under 96 MiB RLIMIT_AS (no host OOM) ($LOW_LOG)"
        elif [ "$low_rc" -eq 124 ] || [ "$low_rc" -eq 137 ]; then
            FAIL=$((FAIL + 1))
            log "FAIL  oom-low-cap  rc=$low_rc  hung/killed ($LOW_LOG)"
        else
            FINDINGS=$((FINDINGS + 1))
            log "INFO  oom-low-cap  rc=$low_rc (bounded child terminated; allocation failure is documented in REPORT.md) ($LOW_LOG)"
        fi
    else
        log "BLOCKED oom-high-cap  missing $TCC_EXE (omit --no-build)"
        BLOCKED=$((BLOCKED + 1))
    fi
else
    log "BLOCKED oom-high-cap  prlimit unavailable or TCC disabled"
    BLOCKED=$((BLOCKED + 1))
fi

END=$(date +%s)
ELAPSED=$((END - START))
log "elapsed_s=$ELAPSED failures=$FAIL blocked=$BLOCKED findings=$FINDINGS"
if [ "$FAIL" -ne 0 ]; then
    STATUS=FAIL
elif [ "$BLOCKED" -ne 0 ]; then
    STATUS=PASS_WITH_BLOCKED
else
    STATUS=PASS
fi
log "RESULT $STATUS (bounded run only; NOT a 24h campaign)"

python3 - "$OUT" "$STATUS" "$ELAPSED" "$FAIL" "$BLOCKED" "$FINDINGS" "$ROOT" <<'PY'
import json, os, re, sys
out, status, elapsed, fail, blocked, findings, root = sys.argv[1:8]
summary = os.path.join(out, "summary.txt")
text = open(summary, encoding="utf-8").read() if os.path.exists(summary) else ""

def log(name):
    p = os.path.join(out, name + ".log")
    return open(p, encoding="utf-8", errors="replace").read() if os.path.exists(p) else ""

iters = {}
m = re.search(r"fuzz PASS seeds=([^ ]+) iters ([^\n]+)", log("fuzz-tcc"))
if m:
    seeds = m.group(1)
    for part in m.group(2).split():
        if "=" in part:
            k, v = part.split("=", 1)
            iters[k] = int(v)
else:
    seeds = ""
debug = log("debug-probe-asan")
fuzz = {}
for key in ("protocol", "protocol_corpus", "transport", "state", "state_corpus", "path"):
    mm = re.search(rf"fuzz_{key}=(\d+)", debug)
    fuzz[key] = int(mm.group(1)) if mm else 0
checks = len(re.findall(r"^(PASS|FAIL|BLOCKED|INFO)", text, re.M))
record = {
    "packet": "P6.3",
    "name": "Fuzzers and sanitizer campaign (bounded)",
    "status": status.lower(),
    "bounded": True,
    "not_24h": True,
    "duration_s": int(elapsed),
    "duration_note": "bounded campaign including builds; not 24h",
    "head": re.search(r"head=([0-9a-f]+)", text).group(1) if re.search(r"head=([0-9a-f]+)", text) else "",
    "seeds": seeds,
    "iterations": iters,
    "debug_fuzz_cases": fuzz,
    "checks_recorded": checks,
    "failures": int(fail),
    "blocked": int(blocked),
    "findings": int(findings),
    "reproduce": "scripts/ui-fuzz.sh",
    "corpora": "lang/tests/ui/fuzz/corpus/",
}
with open(os.path.join(out, "summary.json"), "w", encoding="utf-8") as f:
    json.dump(record, f, indent=2, sort_keys=True)
    f.write("\n")
print(json.dumps(record, sort_keys=True))
PY

if [ "$JSON" = "1" ]; then
    cat "$OUT/summary.json"
fi

if [ "$FAIL" -ne 0 ]; then
    exit 1
fi
exit 0
