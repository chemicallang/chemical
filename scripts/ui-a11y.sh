#!/usr/bin/env bash
# P6.6 accessibility automation: real AT-SPI smoke for all four examples,
# the fixture a11y probe, and the semantics/audit suite. Manual checklist items
# are printed explicitly; this script never turns them into a pass.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="tcc"
NO_BUILD=0
SKIP_EXAMPLES=0

usage() {
    cat <<'EOF'
Usage: scripts/ui-a11y.sh [options]

  --tcc | --llvm     Backend (default: tcc)
  --no-build         Reuse cached example binaries and test executables
  --skip-examples    Skip the four-app AT-SPI smoke
  --help             Show this help

Automated:
  * four example apps: real AT-SPI tree, non-empty frame, names/roles,
    per-app labels, one safe idempotent action, tree remains alive
  * P3.8 fixture: names/roles/focus-state exposure
  * headless semantics/audit suite
  * real AT-SPI fixture probe

P6.6b live probes (separate, real; run from this script's directory):
  * scripts/ui_keyboard_probe.py   keyboard-only traversal + ATK focus
  * scripts/ui_text200_live.py     live runtime 200% reflow
  * scripts/ui-orca-probe.sh       real Orca walkthrough (isolated D-Bus)
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --no-build) NO_BUILD=1 ;;
        --skip-examples) SKIP_EXAMPLES=1 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-a11y: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ "${CHEMICAL_UI_TEST_HEADED:-0}" != "1" ]; then
    export CHEMICAL_UI_TEST_HIDDEN=1
fi

# Repository-built example binaries resolve their covers through the explicit
# dev-only ui_assets fallback. Packaged/bundled apps use CHEMICAL_UI_ASSETS
# instead, but this harness builds and launches the repository examples.
export CHEMICAL_UI_ASSETS_DEV=1

STATUS=0
RUN_ARGS=()
if [ "$NO_BUILD" = "1" ]; then RUN_ARGS+=(--no-build); fi

if [ "$SKIP_EXAMPLES" = "0" ]; then
    echo "== AT-SPI example smoke ($BACKEND) =="
    if ! python3 "$ROOT/scripts/ui_a11y_examples.py" --backend "$BACKEND" \
            --keyboard "${RUN_ARGS[@]}"; then
        STATUS=1
    fi
else
    echo "a11y-examples SKIPPED by request"
fi

echo "== P3.8 AT-SPI fixture probe ($BACKEND) =="
if ! "$ROOT/scripts/ui-test.sh" "--$BACKEND" "${RUN_ARGS[@]}" --filter a11y; then
    STATUS=1
fi

echo "== semantics/audit suite ($BACKEND) =="
if ! "$ROOT/scripts/ui-test.sh" "--$BACKEND" "${RUN_ARGS[@]}" --filter semantics; then
    STATUS=1
fi

cat <<'EOF'

== P6.6b live accessibility probes (run separately) ==
See lang/docs/ui/A11Y-CHECKLIST.md and evidence/P6.6b/REPORT.md.
  scripts/ui_keyboard_probe.py --backend tcc|llvm
  scripts/ui_text200_live.py  --backend tcc|llvm
  scripts/ui-orca-probe.sh    --tcc|--llvm
These drive the real apps through the real debug/AT-SPI path and are not part
of this short smoke script.
EOF

if [ "$STATUS" -ne 0 ]; then
    echo "ui-a11y: FAIL"
    exit 1
fi
echo "ui-a11y: PASS (automated portions)"
