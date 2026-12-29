#!/usr/bin/env bash
# Chemical competitive benchmark-proof entry point (P0.3/P0.4).
#
#   scripts/bench-prove.sh doctor
#   scripts/bench-prove.sh build [--modes tcc,llvm] [--base <ref>] [--head HEAD]
#   scripts/bench-prove.sh run --suite micro --workload hello --out <dir> [--allow-exploratory]
#   scripts/bench-prove.sh run --all --out <dir> [--allow-exploratory]
#   scripts/bench-prove.sh validate --receipts <dir-or-file> [--targets <json>]
#   scripts/bench-prove.sh gate --suite <name> [--suite ...] [--claim perf] [--allow-exploratory]
#   scripts/bench-prove.sh gate --scope release-a [--results <dir>] [--host-policy current]
#   scripts/bench-prove.sh gate --all [--claim feature,perf] [--allow-exploratory]
#   scripts/bench-prove.sh report --receipts <dir> --out <summary.md> [--check]
#   scripts/bench-prove.sh self-test [--out bench/competitive/results/harness-smoke]
#
# Policy: no silent pass. Missing/invalid evidence, failed parity/A-A/audits,
# exploratory receipts without --allow-exploratory, or unavailable rivals all
# fail the gate (nonzero exit). Exploratory evidence never awards a claim.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_PY="$ROOT/bench/competitive/harness/run.py"

usage() {
    sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() { echo "bench-prove: $*" >&2; exit 2; }

[ -f "$RUN_PY" ] || die "harness missing: $RUN_PY"
[ $# -ge 1 ] || { usage >&2; exit 2; }
cmd="$1"; shift

case "$cmd" in
    doctor|validate|gate|report|self-test|audit-runtime)
        exec python3 "$RUN_PY" "$cmd" "$@"
        ;;
    build)
        modes="tcc"
        base=""
        head="HEAD"
        jobs=""
        while [ $# -gt 0 ]; do
            case "$1" in
                --modes) shift; [ $# -gt 0 ] || die "--modes needs a value"; modes="$1" ;;
                --modes=*) modes="${1#*=}" ;;
                --base) shift; [ $# -gt 0 ] || die "--base needs a ref"; base="$1" ;;
                --base=*) base="${1#*=}" ;;
                --head) shift; [ $# -gt 0 ] || die "--head needs a ref"; head="$1" ;;
                --head=*) head="${1#*=}" ;;
                --jobs|-j) shift; [ $# -gt 0 ] || die "-j needs a value"; jobs="$1" ;;
                --jobs=*) jobs="${1#*=}" ;;
                --help|-h) usage; exit 0 ;;
                *) die "unknown build option '$1'" ;;
            esac
            shift
        done
        echo "bench-prove build: modes=$modes base=${base:-<current>} head=$head"
        if [ -n "$base" ]; then
            echo "bench-prove build: NOTE this script builds the current checkout; check out base/head worktrees for a base-vs-head receipt (see METHODOLOGY.md)."
        fi
        IFS=',' read -r -a mode_arr <<< "$modes"
        built=0
        for m in "${mode_arr[@]}"; do
            case "$m" in
                tcc)
                    if [ -n "$jobs" ]; then "$ROOT/scripts/build.sh" --tcc -j "$jobs"; else "$ROOT/scripts/build.sh" --tcc; fi
                    built=1
                    ;;
                llvm)
                    if [ -n "$jobs" ]; then "$ROOT/scripts/build.sh" --llvm -j "$jobs"; else "$ROOT/scripts/build.sh" --llvm; fi
                    built=1
                    ;;
                *) die "unknown mode '$m' (expected tcc,llvm)" ;;
            esac
        done
        [ "$built" = 1 ] || die "no modes built"
        echo "bench-prove build: commit $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
        for b in "$ROOT/cmake-build-debug/TCCCompiler" "$ROOT/cmake-build-release/TCCCompiler" "$ROOT/cmake-build-debug/Compiler"; do
            if [ -f "$b" ]; then
                printf 'bench-prove build: %s bytes=%s sha256=%s\n' "${b#$ROOT/}" "$(stat -c%s "$b")" "$(sha256sum "$b" | awk '{print $1}')"
            fi
        done
        exit 0
        ;;
    run)
        args=()
        run_all=0
        suite=""
        out_dir=""
        while [ $# -gt 0 ]; do
            case "$1" in
                --allow-exploratory)
                    # Exploratory receipts are always allowed to be recorded by `run`;
                    # this flag documents intent for local smoke runs. Claims/gate still fail closed.
                    ;;
                --all) run_all=1 ;;
                --suite) shift; [ $# -gt 0 ] || die "--suite needs a value"; suite="$1"; args+=(--suite "$1") ;;
                --suite=*) suite="${1#*=}"; args+=("$1") ;;
                --out) shift; [ $# -gt 0 ] || die "--out needs a value"; out_dir="$1"; args+=(--out "$1") ;;
                --out=*) out_dir="${1#*=}"; args+=("$1") ;;
                --help|-h) usage; exit 0 ;;
                *) args+=("$1") ;;
            esac
            shift
        done
        if [ "$run_all" = 1 ]; then
            [ -n "$out_dir" ] || die "run --all requires --out <dir>"
            shopt -s nullglob
            benches=("$ROOT"/bench/competitive/suites/*/*/bench.toml)
            shopt -u nullglob
            [ ${#benches[@]} -gt 0 ] || die "no bench.toml files found"
            rc=0
            for bt in "${benches[@]}"; do
                bdir="$(dirname "$bt")"
                echo "bench-prove run --all: $bdir"
                if ! python3 "$RUN_PY" run --bench-dir "$bdir" "${args[@]}"; then
                    rc=1
                fi
            done
            exit "$rc"
        fi
        # Convenience: `run --suite micro` with no workload runs hello.
        has_workload=0
        for a in "${args[@]}"; do
            case "$a" in --workload|--workload=*) has_workload=1 ;; esac
        done
        if [ -n "$suite" ] && [ "$has_workload" = 0 ]; then
            args+=(--workload hello)
        fi
        exec python3 "$RUN_PY" run "${args[@]}"
        ;;
    --help|-h|help)
        usage
        exit 0
        ;;
    *)
        die "unknown subcommand '$cmd' (expected doctor, build, run, validate, gate, report, self-test)"
        ;;
esac
