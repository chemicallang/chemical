#!/usr/bin/env bash
# P6.6b real Orca walkthrough for the four example apps.
#
# The walk runs inside `dbus-run-session` so Orca and the apps share one
# isolated AT-SPI bus and a developer's terminal/Orca cannot contaminate the
# event stream. Orca is started by the session's shell process (not a Python
# child), which is the shape that starts reliably on this XWayland host.
#
#   scripts/ui-orca-probe.sh --tcc
#   scripts/ui-orca-probe.sh --llvm --no-build --only settings,chat --outdir /tmp/x
#
# The report only reads verbatim `SPEECH OUTPUT:` lines from Orca's real
# --debug-file. It fails if Orca never speaks the documented labels.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
NO_BUILD=0
ONLY=""
OUTDIR="$ROOT/lang/tests/ui/build/p66b-orca"
LOG=""

usage() {
    cat <<'EOF'
Usage: scripts/ui-orca-probe.sh [options]

  --tcc | --llvm     Backend (default: tcc)
  --no-build         Reuse cached example binaries
  --only A,B         App subset (settings,dashboard,chat,media)
  --outdir DIR       Build/log directory (default lang/tests/ui/build/p66b-orca)
  --log FILE         Report transcript file
  --help             Show this help

The walk runs under dbus-run-session with GSETTINGS_BACKEND=memory. It always
sets CHEMICAL_UI_TEST_HIDDEN=1 unless CHEMICAL_UI_TEST_HEADED=1.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --no-build) NO_BUILD=1 ;;
        --only) shift; ONLY="${1:-}" ;;
        --only=*) ONLY="${1#--only=}" ;;
        --outdir) shift; OUTDIR="${1:-}" ;;
        --outdir=*) OUTDIR="${1#--outdir=}" ;;
        --log) shift; LOG="${1:-}" ;;
        --log=*) LOG="${1#--log=}" ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-orca-probe: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ "${CHEMICAL_UI_TEST_HEADED:-0}" = "1" ]; then
    export CHEMICAL_UI_TEST_HIDDEN="${CHEMICAL_UI_TEST_HIDDEN:-0}"
else
    export CHEMICAL_UI_TEST_HIDDEN=1
fi
mkdir -p "$OUTDIR"

COMPILER="$ROOT/cmake-build-debug/TCCCompiler"
[ "$BACKEND" = "llvm" ] && COMPILER="$ROOT/cmake-build-debug/Compiler"
if [ ! -x "$COMPILER" ]; then
    echo "ui-orca-probe: missing compiler $COMPILER" >&2
    exit 1
fi

"$ROOT/scripts/ui-cli.sh" build >/dev/null

declare -A MODULES=(
    [settings]="$ROOT/lang/examples/ui_settings/app/chemical.mod"
    [dashboard]="$ROOT/lang/examples/ui_dashboard/app/chemical.mod"
    [chat]="$ROOT/lang/examples/ui_chat/app/chemical.mod"
    [media]="$ROOT/lang/examples/ui_media/app/chemical.mod"
)
declare -A STEPS=([settings]=10 [dashboard]=10 [chat]=18 [media]=12)
declare -A ACT=([settings]=3 [dashboard]=7 [chat]=2 [media]=2)
declare -A ACTKEY=([settings]=enter [dashboard]=enter [chat]=enter [media]=enter)

selected=()
for name in settings dashboard chat media; do
    if [ -n "$ONLY" ] && [[ ",$ONLY," != *",$name,"* ]]; then
        continue
    fi
    exe="$OUTDIR/ui_${name}_${BACKEND}"
    if [ "$NO_BUILD" = "0" ] || [ ! -x "$exe" ]; then
        log="$OUTDIR/ui_${name}_${BACKEND}.build.log"
        if ! "$COMPILER" "${MODULES[$name]}" -o "$exe" --mode debug_quick --no-cache >"$log" 2>&1; then
            echo "ui-orca-probe: build failed for $name (see $log)" >&2
            exit 1
        fi
    fi
    selected+=("$name")
done

if [ ${#selected[@]} -eq 0 ]; then
    echo "ui-orca-probe: no apps selected" >&2
    exit 2
fi

# Generate the walk exactly in the shape of the manual slow-walk harness:
# Orca must be a direct background job of the dbus-run-session shell.
WALK="$OUTDIR/walk.sh"
HIDDEN="${CHEMICAL_UI_TEST_HIDDEN:-1}"
cat > "$WALK" <<EOF
#!/usr/bin/env bash
set -u
export GSETTINGS_BACKEND=memory
export GTK_MODULES=gail:atk-bridge
export CHEMICAL_UI_TEST_HIDDEN=$HIDDEN
export CHEMICAL_UI_ASSETS_DEV=1
export CHEMICAL_UI_A11Y_LOG=1
unset NO_AT_BRIDGE
OUTDIR="$OUTDIR"
LOG="\$OUTDIR/orca-debug.log"
TRANSCRIPT="\$OUTDIR/orca-walk.txt"
CLI="$ROOT/lang/tests/ui/build/cli/ui_cli"
: > "\$TRANSCRIPT"
rm -f "\$LOG" "\$LOG.out"
OPID=""
APP_PID=""
cleanup() {
    if [ -n "\${APP_PID:-}" ]; then kill "\$APP_PID" 2>/dev/null || true; fi
    if [ -n "\${OPID:-}" ]; then kill "\$OPID" 2>/dev/null || true; fi
}
trap cleanup EXIT INT TERM
orca --replace --debug-file "\$LOG" --speech-system speechdispatcherfactory >"\$LOG.out" 2>&1 &
OPID=\$!
for _ in \$(seq 1 120); do
    grep -q 'About to launch Orca' "\$LOG" 2>/dev/null && break
    sleep 0.25
done
for _ in \$(seq 1 80); do
    grep -q 'SPEECH OUTPUT' "\$LOG" 2>/dev/null && break
    sleep 0.25
done
sleep 1
EOF

index=0
for name in "${selected[@]}"; do
    index=$((index + 1))
    exe="$OUTDIR/ui_${name}_${BACKEND}"
    port=$((48500 + ($$ % 100) * 3 + index))
    cat >> "$WALK" <<EOF
start_lines=\$(wc -l < "\$LOG")
"$exe" "--ui-debug-port=$port" >"\$OUTDIR/$name-app.log" 2>&1 &
APID=\$!
APP_PID=\$APID
for _ in \$(seq 1 120); do
    [ -f "\${XDG_RUNTIME_DIR:-/tmp}/chemical-ui-\$APID.json" ] && break
    sleep 0.25
done
"\$CLI" window focus w1:1 --pid "\$APID" >/dev/null 2>&1 || true
sleep 1
"\$CLI" window focus w1:1 --pid "\$APID" >/dev/null 2>&1 || true
sleep 1
i=0
while [ "\$i" -lt "${STEPS[$name]}" ]; do
    i=\$((i + 1))
    # Re-assert window focus each step; LLVM debug frames can be slower than
    # the toolkit/compositor handoff and a stale active window makes Orca
    # ignore the app's focus events.
    "\$CLI" window focus w1:1 --pid "\$APID" >/dev/null 2>&1 || true
    sleep 0.2
    "\$CLI" key Tab --pid "\$APID" >/dev/null 2>&1 || true
    sleep 1.2
    "\$CLI" state snapshot --pid "\$APID" >"\$OUTDIR/$name-tab\$i.json" 2>/dev/null || true
    if [ "\$i" = "${ACT[$name]}" ]; then
        "\$CLI" key "${ACTKEY[$name]}" --pid "\$APID" >/dev/null 2>&1 || true
        sleep 1.2
    fi
done
# Orca queues speech behind the final focus event; let it flush before the
# end marker so the app's last spoken control belongs to this app's range.
sleep 2.0
end_lines=\$(wc -l < "\$LOG")
echo "APP $name start=\$start_lines end=\$end_lines tabs=${STEPS[$name]} activate_after=${ACT[$name]} key=${ACTKEY[$name]} pid=\$APID" >> "\$TRANSCRIPT"
kill "\$APID" 2>/dev/null || true
APP_PID=""
sleep 0.7
EOF
done

cat >> "$WALK" <<'EOF'
kill $OPID 2>/dev/null
sleep 0.5
echo "walk complete: $TRANSCRIPT"
EOF
chmod +x "$WALK"

# Stop any Orca left over from a previous run; the walk starts its own.
pkill -x orca 2>/dev/null || true
sleep 0.5

dbus-run-session -- env \
    GSETTINGS_BACKEND=memory \
    GTK_MODULES=gail:atk-bridge \
    CHEMICAL_UI_TEST_HIDDEN="$HIDDEN" \
    CHEMICAL_UI_ASSETS_DEV=1 \
    CHEMICAL_UI_CLI_EXE="$ROOT/lang/tests/ui/build/cli/ui_cli" \
    "$WALK"

REPORT_ARGS=(--outdir "$OUTDIR")
if [ -n "$ONLY" ]; then REPORT_ARGS+=(--only "$ONLY"); fi
if [ -n "$LOG" ]; then REPORT_ARGS+=(--log "$LOG"); fi
python3 "$ROOT/scripts/ui_orca_report.py" "${REPORT_ARGS[@]}"
