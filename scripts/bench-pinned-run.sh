#!/usr/bin/env bash
# Claim-grade pinned-host orchestration for the Release A scoped core suites:
# C/clang-23 (clbg-kernels), self (micro + self-build) and Rust 1.100.1 tool
# prerequisite verification. DRY-RUN BY DEFAULT: prints exact commands without
# executing any timing run. Use --execute only when the host is idle/quiesced,
# tree is clean, and scripts/bench-pinned-preflight.sh passes (OD-10/OD-11).
#
# JSON is correctness-only (C-reference synthetic fixture) and excluded from
# rival performance claims; zlib/lz4/image/compile-scale are suite-local and
# documented separately; goose*/ui/safety-overhead/size-rss-startup are
# out-of-scope/unavailable; Bend/Blood/other rivals are never provisioned or
# claimed. See docs/memory-safety-pinned-host-provisioning.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROVE="$ROOT/scripts/bench-prove.sh"
PREFLIGHT="$ROOT/scripts/bench-pinned-preflight.sh"
SELF_RUNNER="$ROOT/bench/competitive/suites/self-build/runner.py"
LLVM_CC="$ROOT/cmake-build-release/Compiler"
TCC_CC="$ROOT/cmake-build-release/TCCCompiler"
CPU="${CHEMICAL_BENCH_CPU:-11}"
VERSION="${CHEMICAL_RELEASE_VERSION:-v0.6.11}"
OUT_ROOT="$ROOT/bench/competitive/results/$VERSION"
BASE=""
EXECUTE=0
SUITES=()

usage() {
    cat <<'EOF'
Usage: scripts/bench-pinned-run.sh [--dry-run|--execute] [--suite NAME]...
       [--version VERSION] [--out-root DIR] [--base REF] [--cpu N]

  --dry-run   (default) print exact commands only; never times anything
  --execute   run preflight then execute claim-grade runs/gates (idle host only)
  --suite     clbg-kernels | micro | self-build (repeatable; default all three)
  --version   receipt directory under bench/competitive/results/ (default v0.6.11)
  --out-root  override output root directory
  --base      optional git base ref (default: receipt base = HEAD)
  --cpu       pinned CPU (default 11)
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --execute) EXECUTE=1 ;;
        --dry-run) EXECUTE=0 ;;
        --suite) shift; [ $# -gt 0 ] || { echo "--suite needs a value" >&2; exit 2; }; SUITES+=("$1") ;;
        --suite=*) SUITES+=("${1#*=}") ;;
        --version) shift; [ $# -gt 0 ] || { echo "--version needs a value" >&2; exit 2; }; VERSION="$1"; OUT_ROOT="$ROOT/bench/competitive/results/$VERSION" ;;
        --version=*) VERSION="${1#*=}"; OUT_ROOT="$ROOT/bench/competitive/results/$VERSION" ;;
        --out-root) shift; [ $# -gt 0 ] || { echo "--out-root needs a value" >&2; exit 2; }; OUT_ROOT="$1" ;;
        --out-root=*) OUT_ROOT="${1#*=}" ;;
        --base) shift; [ $# -gt 0 ] || { echo "--base needs a value" >&2; exit 2; }; BASE="$1" ;;
        --base=*) BASE="${1#*=}" ;;
        --cpu) shift; [ $# -gt 0 ] || { echo "--cpu needs a value" >&2; exit 2; }; CPU="$1" ;;
        --cpu=*) CPU="${1#*=}" ;;
        --help|-h) usage; exit 0 ;;
        *) echo "bench-pinned-run: unknown argument '$1'" >&2; exit 2 ;;
    esac
    shift
done

if [ "${#SUITES[@]}" -eq 0 ]; then
    SUITES=(clbg-kernels micro self-build)
fi
for s in "${SUITES[@]}"; do
    case "$s" in
        clbg-kernels|micro|self-build) ;;
        json)
            echo "bench-pinned-run: 'json' is correctness-only (C-reference synthetic fixture) and excluded from rival performance claims / scoped claim gate; run separately with bench-prove run --allow-exploratory for self/correctness evidence only" >&2
            exit 2 ;;
        compile-scale|rust)
            echo "bench-pinned-run: '$s' is suite-local and documented separately (not a shared chemical-bench.v1 claim suite); pinned Rust/Cargo 1.100.1 prerequisite is checked by preflight/scope gate. See bench/competitive/suites/compile-scale/README.md" >&2
            exit 2 ;;
        zlib|lz4|image|goose|goose-evaluations|safety-overhead|size-rss-startup|ui)
            echo "bench-pinned-run: '$s' is suite-local/unavailable/out of Release A claim scope and never claimed" >&2
            exit 2 ;;
        *) echo "bench-pinned-run: unknown suite '$s'" >&2; exit 2 ;;
    esac
done

# Mixed-suite results in one root would poison gate (gate scans all receipts in
# its results dir); keep per-suite directories under OUT_ROOT.
bench_run() {
    local workload="$1" out_sub="$2"; shift 2
    local args=(run --suite "$SUB_SUITE" --workload "$workload" --out "$OUT_ROOT/$out_sub"
        --runs 10 --warmup 3 --order ABBA --cpu "$CPU" "$@")
    if [ -n "$BASE" ]; then args+=(--base "$BASE"); fi
    printf '+ '
    printf '%q ' "$PROVE" "${args[@]}"
    printf '\n'
    if [ "$EXECUTE" = 1 ]; then
        "$PROVE" "${args[@]}"
    fi
}

echo "# Chemical pinned-host claim run (dry-run=$((1-EXECUTE)))"
echo "# version=$VERSION out_root=$OUT_ROOT cpu=$CPU base=${BASE:-<HEAD>}"
if [ "$EXECUTE" = 1 ]; then
    "$PREFLIGHT"
    # Allow only the tracked README.md policy file to pre-exist; never reuse
    # historical/exploratory receipts in a claim results root.
    if [ -d "$OUT_ROOT" ] && [ -n "$(find "$OUT_ROOT" -mindepth 1 -type f ! -name README.md -print -quit 2>/dev/null)" ]; then
        echo "bench-pinned-run: output dir already populated (besides README.md): $OUT_ROOT (use fresh dir for clean gate)" >&2
        exit 1
    fi
    mkdir -p "$OUT_ROOT"
fi

rc=0
for SUB_SUITE in "${SUITES[@]}"; do
    case "$SUB_SUITE" in
        clbg-kernels)
            # C/clang core: 5 strict-1to1 kernels vs C reference compiled by pinned clang-23.
            for w in binary-trees fannkuch-redux mandelbrot nbody spectral-norm; do
                bench_run "$w" clbg-kernels --tier strict-1to1 \
                    --chemical-compiler "$LLVM_CC" --chemical-flag=--no-cache \
                    --allow-pthread
            done
            ;;
        micro)
            # CLI hello size/RSS/startup (TCC release compiler) + placeholder unavailable record.
            bench_run hello micro --tier strict-1to1 \
                --chemical-compiler "$TCC_CC" --chemical-flag=--no-cache \
                --allow-pthread
            bench_run checked-overflow micro
            ;;
        self-build)
            # Bounded first-party Chemical corpus self-build (TCC subject vs LLVM self arm).
            printf '+ TMPDIR=%q python3 %q --execute --out %q --runs 10 --warmup 3 --order ABBA --cpu %q --max-load 0.5 --chemical-compiler %q --rival-compiler %q\n' \
                "${TMPDIR:-/tmp}" "$SELF_RUNNER" "$OUT_ROOT/self-build" "$CPU" "$TCC_CC" "$LLVM_CC"
            if [ "$EXECUTE" = 1 ]; then
                python3 "$SELF_RUNNER" --execute --out "$OUT_ROOT/self-build" \
                    --runs 10 --warmup 3 --order ABBA --cpu "$CPU" --max-load 0.5 \
                    --chemical-compiler "$TCC_CC" --rival-compiler "$LLVM_CC" || rc=$?
            fi
            ;;
    esac
done

echo "# validate receipts (schema/host/parity/stats/AA/audit/target recompute)"
printf '+ '
printf '%q ' "$PROVE" validate --receipts "$OUT_ROOT" --host-policy current
printf '\n'
if [ "$EXECUTE" = 1 ]; then
    "$PROVE" validate --receipts "$OUT_ROOT" --host-policy current
fi

echo "# fail-closed claim gates per suite (isolated results root; excludes old exploratory receipts)"
for SUB_SUITE in "${SUITES[@]}"; do
    printf '+ '
    printf '%q ' "$PROVE" gate --suite "$SUB_SUITE" --results "$OUT_ROOT" --host-policy current
    printf '\n'
    if [ "$EXECUTE" = 1 ]; then
        "$PROVE" gate --suite "$SUB_SUITE" --results "$OUT_ROOT" --host-policy current || rc=1
    fi
done
echo "# fail-closed Release A scoped gate (requires pinned clang-23 + Rust 1.100.1 + all scope receipts)"
printf '+ '
printf '%q ' "$PROVE" gate --scope release-a --results "$OUT_ROOT" --host-policy current
printf '\n'
if [ "$EXECUTE" = 1 ]; then
    "$PROVE" gate --scope release-a --results "$OUT_ROOT" --host-policy current || rc=1
fi

echo "# render report/tables from validated receipts"
printf '+ '
printf '%q ' "$PROVE" report --receipts "$OUT_ROOT" --out "$OUT_ROOT/summary.md"
printf '\n'
if [ "$EXECUTE" = 1 ]; then
    "$PROVE" report --receipts "$OUT_ROOT" --out "$OUT_ROOT/summary.md" || rc=1
fi

if [ "$EXECUTE" = 1 ]; then
    echo "# Do not commit receipts until owner review; report exit status collected above."
    exit "$rc"
else
    echo "# DRY-RUN only: no benchmarks were run. Re-run with --execute on an idle/quiesced host."
fi
