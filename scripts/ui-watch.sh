#!/usr/bin/env bash
# P5.7 client-side watch/restart for a TCC UI app.
#
# Rebuilds the app when a watched source changes, restarts it, and restores the
# last state.snapshot. It is opt-in, bounded, and leaves no daemon: the child is
# killed on exit and the loop stops after --max-restarts.
#
#   scripts/ui-watch.sh --app lang/compiled/my_app/chemical.mod --snapshot /tmp/s.json
#   scripts/ui-watch.sh --tcc --app ... --once --json
#
# Exit codes: 0 clean stop/once, 1 build/launch/restore failure, 2 usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND=tcc
APP=""
EXE=""
SNAPSHOT=""
INTERVAL=0.5
MAX_RESTARTS=20
ONCE=0
RESTORE=1
JSON=0
ROOTS=()
APP_ARGS=()

usage() {
    cat <<'EOF'
Usage: scripts/ui-watch.sh --app <chemical.mod> [options] [-- app args]

  --tcc | --llvm          Compiler backend (default --tcc)
  --app <chemical.mod>    Application module to build
  --exe <path>            Output executable (default lang/tests/ui/build/watch/<name>)
  --snapshot <path>       State snapshot file (default lang/tests/ui/build/watch/state.json)
  --root <dir>            Extra source root to watch (repeatable)
  --interval <seconds>    Poll interval (default 0.5)
  --max-restarts <n>      Stop after n rebuilds (default 20, 0 = unlimited)
  --once                  Build, launch, print READY, then watch one change
  --no-restore            Restart without restoring a snapshot
  --json                  Machine-readable event lines
  --help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --app) shift; [ $# -gt 0 ] || { echo "ui-watch: --app needs a value" >&2; exit 2; }; APP="$1" ;;
        --app=*) APP="${1#*=}" ;;
        --exe) shift; [ $# -gt 0 ] || { echo "ui-watch: --exe needs a value" >&2; exit 2; }; EXE="$1" ;;
        --exe=*) EXE="${1#*=}" ;;
        --snapshot) shift; [ $# -gt 0 ] || { echo "ui-watch: --snapshot needs a value" >&2; exit 2; }; SNAPSHOT="$1" ;;
        --snapshot=*) SNAPSHOT="${1#*=}" ;;
        --root) shift; [ $# -gt 0 ] || { echo "ui-watch: --root needs a value" >&2; exit 2; }; ROOTS+=("$1") ;;
        --root=*) ROOTS+=("${1#*=}") ;;
        --interval) shift; [ $# -gt 0 ] || { echo "ui-watch: --interval needs a value" >&2; exit 2; }; INTERVAL="$1" ;;
        --interval=*) INTERVAL="${1#*=}" ;;
        --max-restarts) shift; [ $# -gt 0 ] || { echo "ui-watch: --max-restarts needs a value" >&2; exit 2; }; MAX_RESTARTS="$1" ;;
        --max-restarts=*) MAX_RESTARTS="${1#*=}" ;;
        --once) ONCE=1 ;;
        --no-restore) RESTORE=0 ;;
        --json) JSON=1 ;;
        --help|-h) usage; exit 0 ;;
        --) shift; while [ $# -gt 0 ]; do APP_ARGS+=("$1"); shift; done; break ;;
        *) echo "ui-watch: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ -z "$APP" ]; then
    echo "ui-watch: --app <chemical.mod> is required" >&2
    exit 2
fi
if [ ! -f "$APP" ]; then
    echo "ui-watch: app module not found: $APP" >&2
    exit 2
fi
case "$APP" in
    /*) APP_ABS="$APP" ;;
    *) APP_ABS="$ROOT/$APP" ;;
esac
if [ ! -f "$APP_ABS" ]; then
    echo "ui-watch: app module not found: $APP" >&2
    exit 2
fi

if [ "$BACKEND" = "tcc" ]; then
    COMPILER="$ROOT/cmake-build-debug/TCCCompiler"
else
    COMPILER="$ROOT/cmake-build-debug/Compiler"
fi
if [ ! -x "$COMPILER" ]; then
    echo "ui-watch: missing compiler $COMPILER" >&2
    exit 1
fi

APP_DIR="$(cd "$(dirname "$APP_ABS")" && pwd)"
APP_NAME="$(basename "$APP_DIR")"
BUILD_DIR="$ROOT/lang/tests/ui/build/watch"
mkdir -p "$BUILD_DIR"
[ -n "$EXE" ] || EXE="$BUILD_DIR/${APP_NAME}_${BACKEND}"
[ -n "$SNAPSHOT" ] || SNAPSHOT="$BUILD_DIR/${APP_NAME}_state.json"
mkdir -p "$(dirname "$EXE")" "$(dirname "$SNAPSHOT")"
LOG="$BUILD_DIR/${APP_NAME}.log"
mkdir -p "$(dirname "$LOG")"

if [ ${#ROOTS[@]} -eq 0 ]; then
    ROOTS=("$APP_DIR")
fi

now_ns() { date +%s%N; }
ms_between() { # start_ns end_ns
    local a="$1" b="$2"
    awk -v a="$a" -v b="$b" 'BEGIN { printf "%.3f", (b-a)/1000000.0 }'
}

signature() {
    local list=()
    local r
    for r in "${ROOTS[@]}"; do
        [ -d "$r" ] || continue
        while IFS= read -r -d '' f; do
            list+=("$f")
        done < <(find "$r" -type f \( -name '*.ch' -o -name '*.mod' \) -print0 2>/dev/null)
    done
    if [ ${#list[@]} -eq 0 ]; then
        echo "empty"
        return
    fi
    printf '%s\0' "${list[@]}" | sort -z | xargs -0 stat -c '%n %Y %s' 2>/dev/null | sha256sum | awk '{print $1}'
}

free_port() {
    python3 -c 'import socket
s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

discovery_path() {
    local pid="$1" dir
    dir="${XDG_RUNTIME_DIR:-/tmp}"
    echo "$dir/chemical-ui-$pid.json"
}

PID=0
PORT=0
STOP=0

kill_app() {
    if [ "$PID" -gt 0 ] && kill -0 "$PID" 2>/dev/null; then
        kill "$PID" 2>/dev/null || true
        local n=0
        while kill -0 "$PID" 2>/dev/null && [ $n -lt 50 ]; do sleep 0.02; n=$((n+1)); done
        kill -9 "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
    fi
    PID=0
    PORT=0
}

cleanup() {
    STOP=1
    kill_app
}
trap cleanup EXIT INT TERM

START_MS=0.0
start_app() {
    local t0 t1 d
    PORT="$(free_port)"
    t0="$(now_ns)"
    "$EXE" "--ui-debug-port=$PORT" "${APP_ARGS[@]}" >"$LOG" 2>&1 &
    PID=$!
    d="$(discovery_path "$PID")"
    local deadline=$(( $(date +%s) + 30 ))
    while [ ! -f "$d" ]; do
        if ! kill -0 "$PID" 2>/dev/null; then
            echo "ui-watch: app exited before discovery; see $LOG" >&2
            tail -40 "$LOG" >&2 || true
            return 1
        fi
        if [ "$(date +%s)" -ge "$deadline" ]; then
            echo "ui-watch: app did not write discovery within 30s" >&2
            return 1
        fi
        sleep 0.02
    done
    # Wait for the first published frame so the snapshot is meaningful.
    "$ROOT/scripts/ui-cli.sh" hello --pid "$PID" --timeout-ms 15000 >/dev/null 2>&1 || {
        echo "ui-watch: app did not answer hello" >&2
        return 1
    }
    "$ROOT/scripts/ui-cli.sh" wait idle --pid "$PID" --timeout-ms 15000 >/dev/null 2>&1 || true
    t1="$(now_ns)"
    START_MS="$(ms_between "$t0" "$t1")"
}

take_snapshot() {
    local t0 t1
    [ "$RESTORE" = "1" ] || { echo "0.000"; return 0; }
    t0="$(now_ns)"
    if ! "$ROOT/scripts/ui-cli.sh" state snapshot --out "$SNAPSHOT" --pid "$PID" --timeout-ms 5000 >"$BUILD_DIR/snapshot.out" 2>"$BUILD_DIR/snapshot.err"; then
        echo "ui-watch: state snapshot failed: $(cat "$BUILD_DIR/snapshot.out" 2>/dev/null) $(cat "$BUILD_DIR/snapshot.err" 2>/dev/null)" >&2
        return 1
    fi
    t1="$(now_ns)"
    ms_between "$t0" "$t1"
}

restore_snapshot() {
    local t0 t1
    [ "$RESTORE" = "1" ] || { echo "0.000"; return 0; }
    [ -f "$SNAPSHOT" ] || { echo "ui-watch: no snapshot to restore" >&2; return 1; }
    t0="$(now_ns)"
    if ! "$ROOT/scripts/ui-cli.sh" state restore "$SNAPSHOT" --pid "$PID" --timeout-ms 5000 >"$BUILD_DIR/restore.out" 2>"$BUILD_DIR/restore.err"; then
        echo "ui-watch: state restore failed: $(cat "$BUILD_DIR/restore.out" 2>/dev/null) $(cat "$BUILD_DIR/restore.err" 2>/dev/null)" >&2
        return 1
    fi
    t1="$(now_ns)"
    ms_between "$t0" "$t1"
}

build_app() {
    local out="$EXE.new.$$" t0 t1
    t0="$(now_ns)"
    if ! "$COMPILER" "$APP_ABS" -o "$out" --mode debug_quick >"$BUILD_DIR/build.log" 2>&1; then
        rm -f "$out"
        echo "ui-watch: build failed; see $BUILD_DIR/build.log" >&2
        tail -30 "$BUILD_DIR/build.log" >&2 || true
        return 1
    fi
    mv "$out" "$EXE"
    t1="$(now_ns)"
    ms_between "$t0" "$t1"
}


verify_restore() {
    local after="$SNAPSHOT.after"
    [ "$RESTORE" = "1" ] || { echo "0"; return 0; }
    if ! "$ROOT/scripts/ui-cli.sh" state snapshot --out "$after" --pid "$PID" --timeout-ms 5000 >/dev/null 2>"$BUILD_DIR/verify.err"; then
        echo "0"; return 0
    fi
    python3 - "$SNAPSHOT" "$after" <<'PYEOF'
import json, sys
try:
    a = json.load(open(sys.argv[1], encoding="utf-8"))
    b = json.load(open(sys.argv[2], encoding="utf-8"))
except Exception:
    print("0"); sys.exit(0)
sa = a.get("state", {})
sb = b.get("state", {})
# frame/hash are outside state; compare every durable field exactly.
print("1" if sa == sb else "0")
PYEOF
}

emit_event() { # rebuild restart snapshot restore verified
    local rebuild="$1" restart="$2" snap="$3" restore="$4" verified="$5"
    if [ "$JSON" = "1" ]; then
        printf '{"event":"restart","pid":%s,"rebuild_ms":%s,"restart_ms":%s,"snapshot_ms":%s,"restore_ms":%s,"verified":%s,"snapshot":"%s"}\n' \
            "$PID" "$rebuild" "$restart" "$snap" "$restore" "$verified" "$SNAPSHOT"
    else
        printf 'WATCH_EVENT pid=%s rebuild_ms=%s restart_ms=%s snapshot_ms=%s restore_ms=%s verified=%s\n' \
            "$PID" "$rebuild" "$restart" "$snap" "$restore" "$verified"
    fi
}

build_ms="$(build_app)" || exit 1
start_app || { kill_app; exit 1; }
restart_ms="$START_MS"
if [ "$JSON" = "1" ]; then
    printf '{"event":"ready","pid":%s,"port":%s,"exe":"%s","snapshot":"%s","build_ms":%s,"restart_ms":%s}\n' \
        "$PID" "$PORT" "$EXE" "$SNAPSHOT" "$build_ms" "$restart_ms"
else
    printf 'WATCH_READY pid=%s port=%s exe=%s snapshot=%s build_ms=%s restart_ms=%s\n' \
        "$PID" "$PORT" "$EXE" "$SNAPSHOT" "$build_ms" "$restart_ms"
fi

if [ "$ONCE" = "1" ]; then
    # Wait for exactly one source change, then do one rebuild/restart/restore.
    last="$(signature)"
    while [ "$STOP" = "0" ]; do
        sleep "$INTERVAL"
        cur="$(signature)"
        if [ "$cur" != "$last" ]; then
            snap_ms="$(take_snapshot)" || { last="$cur"; continue; }
            rebuild_ms="$(build_app)" || { last="$(signature)"; continue; }
            kill_app
            start_app || { kill_app; exit 1; }
restart_ms="$START_MS"
            restore_ms="$(restore_snapshot)" || { kill_app; exit 1; }
            verified="$(verify_restore)"
            emit_event "$rebuild_ms" "$restart_ms" "$snap_ms" "$restore_ms" "$verified"
            if [ "$verified" != "1" ]; then
                echo "ui-watch: restored state does not match the saved snapshot" >&2
                kill_app
                exit 1
            fi
            exit 0
        fi
    done
    exit 0
fi

last="$(signature)"
count=0
while [ "$STOP" = "0" ]; do
    sleep "$INTERVAL"
    cur="$(signature)"
    if [ "$cur" = "$last" ]; then
        continue
    fi
    snap_ms="$(take_snapshot)" || { last="$cur"; continue; }
    rebuild_ms="$(build_app)" || { last="$(signature)"; continue; }
    kill_app
    start_app || { kill_app; exit 1; }
restart_ms="$START_MS"
    restore_ms="$(restore_snapshot)" || { kill_app; exit 1; }
    verified="$(verify_restore)"
    emit_event "$rebuild_ms" "$restart_ms" "$snap_ms" "$restore_ms" "$verified"
    if [ "$verified" != "1" ]; then
        echo "ui-watch: restored state does not match the saved snapshot" >&2
        kill_app
        exit 1
    fi
    last="$(signature)"
    count=$((count+1))
    if [ "$MAX_RESTARTS" -gt 0 ] && [ "$count" -ge "$MAX_RESTARTS" ]; then
        break
    fi
done

kill_app
exit 0
