#!/usr/bin/env bash
# Emission determinism gate: `--jobs 1` versus `--jobs >1` byte identity.
#
# The compiler's MIR lowering and front-end passes run concurrently. Generated
# lambda/for-in/async-capture names, generic instantiation order, inline-struct
# order and parallel diagnostics must not depend on worker scheduling. This
# gate builds the `emit_determinism` fixture (32 plain functions plus async
# functions across several files that use Option.map lambdas, capturing
# lambdas, named-function callbacks, for-in loops, generic instantiations,
# sync/async closures and the std/core/cstd/async modules) at a fixed path
# and verifies that emitted C, object files and the linked executable are
# byte-identical across:
#
#   * `--jobs 1`, `--jobs 4`, `--jobs 8`
#   * `CHEM_MIR_LOWER_WORKERS=1` versus `8`
#   * repeated clean builds
#
# It checks both backends by default (TCC and LLVM). Path-bearing compiler
# stdout/stderr is intentionally not byte-compared (it embeds output paths and
# debug shuffle seed lines); only emitted artifacts and runtime exit status are
# gated.
#
# Usage:
#   ./scripts/emit-determinism-test.sh
#   CHX_TCC_COMPILER=... CHX_LLVM_COMPILER=... CHEM_EMIT_DET_RUNS=3 ./scripts/emit-determinism-test.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
cd "$root"

tmpdir="${TMPDIR:-/var/tmp/chem-tmp}"
work_root="${CHEM_EMIT_DET_ROOT:-/var/tmp/chem-emit-det}"
runs="${CHEM_EMIT_DET_RUNS:-2}"
file_seed="${CHEM_EMIT_DET_SEED:-1}"
fixture="lang/tests/fixtures/emit_determinism"

# Keep explicit coverage guard: async closures must remain in the corpus so the
# per-function async capture naming counter is exercised by the byte gate.
if ! grep -q "import async" "$fixture/chemical.mod" || \
   ! grep -q "async |" "$fixture/src/e.ch" || \
   ! grep -q "async ||" "$fixture/src/e.ch"; then
    echo "FAIL determinism fixture does not exercise async closures/functions" >&2
    exit 1
fi

tcc_compiler="${CHX_TCC_COMPILER:-}"
if [ -z "$tcc_compiler" ]; then
    if [ -x "cmake-build-debug/TCCCompiler" ]; then
        tcc_compiler="cmake-build-debug/TCCCompiler"
    elif [ -x "cmake-build-release/TCCCompiler" ]; then
        tcc_compiler="cmake-build-release/TCCCompiler"
    fi
fi
llvm_compiler="${CHX_LLVM_COMPILER:-cmake-build-release/Compiler}"

fail=0
check() {
    if [ "$2" = "1" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1" >&2
        fail=1
    fi
}

run_success() {
    local exe="$1"
    local expected_rc="$2"
    local rc=0
    "$exe" >/dev/null 2>&1 || rc=$?
    [ "$rc" = "$expected_rc" ] && echo 1 || echo 0
}

# Fixed absolute work path so path-bearing strings embedded in artifacts are
# identical across configurations. Each backend gets its own fixed path.
test_tcc() {
    local compiler="$1"
    local work="$work_root/gate-tcc"
    local proj="$work/proj"
    local out="$work/app"
    rm -rf "$work"
    mkdir -p "$work"
    cp -a "$fixture" "$proj"

    local baseline=""
    local base_desc=""
    local configs=("1:1" "1:8" "4:8" "8:8")
    local run
    for run in $(seq 1 "$runs"); do
        for cfg in "${configs[@]}"; do
            local jobs="${cfg%%:*}"
            local mirw="${cfg##*:}"
            rm -rf "$proj/build" "$out"
            local rc=0
            TMPDIR="$tmpdir" LC_ALL=C LANG=C TZ=UTC FILE_ORDER_SEED="$file_seed" \
                CHEM_MIR_LOWER_WORKERS="$mirw" \
                "$compiler" "$proj/chemical.mod" --mode debug_quick --emit-c \
                --no-cache --jobs "$jobs" -o "$out" \
                >"$work/log-$run-$jobs-$mirw.txt" 2>&1 || rc=$?
            if [ "$rc" -ne 0 ] || [ ! -f "$proj/build/Translated.c" ] || [ ! -x "$out" ]; then
                echo "FAIL TCC jobs=$jobs mirw=$mirw run=$run compile rc=$rc" >&2
                tail -5 "$work/log-$run-$jobs-$mirw.txt" >&2 || true
                fail=1
                continue
            fi
            local c_sha obj_sha bin_sha
            c_sha=$(sha256sum "$proj/build/Translated.c" | awk '{print $1}')
            obj_sha=$(sha256sum "$proj/build/object_tcc.o" | awk '{print $1}')
            bin_sha=$(sha256sum "$out" | awk '{print $1}')
            local sig="$c_sha:$obj_sha:$bin_sha"
            local run_ok
            run_ok=$(run_success "$out" 0)
            if [ "$run_ok" != "1" ]; then
                echo "FAIL TCC jobs=$jobs mirw=$mirw run=$run runtime" >&2
                fail=1
            fi
            if [ -z "$baseline" ]; then
                baseline="$sig"
                base_desc="jobs=$jobs mirw=$mirw run=$run"
                echo "ok   TCC baseline $base_desc C=${c_sha:0:12} obj=${obj_sha:0:12} bin=${bin_sha:0:12}"
            else
                if [ "$sig" = "$baseline" ]; then
                    echo "ok   TCC jobs=$jobs mirw=$mirw run=$run C/object/binary identical"
                else
                    echo "FAIL TCC jobs=$jobs mirw=$mirw run=$run differs from $base_desc" >&2
                    echo "     got C=${c_sha:0:12} obj=${obj_sha:0:12} bin=${bin_sha:0:12}" >&2
                    echo "     base C=${baseline%%:*} obj=$(echo "$baseline" | cut -d: -f2) bin=$(echo "$baseline" | cut -d: -f3)" >&2
                    fail=1
                fi
            fi
        done
    done
}

module_object_hashes() {
    local build_dir="$1"
    # Sort by module-relative path so directory iteration order cannot matter.
    (cd "$build_dir/modules" 2>/dev/null && \
        find . -name object.o -print | LC_ALL=C sort | \
        while IFS= read -r f; do sha256sum "$f"; done) || true
}

test_llvm() {
    local compiler="$1"
    local work="$work_root/gate-llvm"
    local proj="$work/proj"
    local out="$work/app"
    rm -rf "$work"
    mkdir -p "$work"
    cp -a "$fixture" "$proj"

    local baseline=""
    local base_desc=""
    local configs=("1:1" "1:8" "4:8" "8:8")
    local run
    for run in $(seq 1 "$runs"); do
        for cfg in "${configs[@]}"; do
            local jobs="${cfg%%:*}"
            local mirw="${cfg##*:}"
            rm -rf "$proj/build" "$out"
            local rc=0
            TMPDIR="$tmpdir" LC_ALL=C LANG=C TZ=UTC FILE_ORDER_SEED="$file_seed" \
                CHEM_MIR_LOWER_WORKERS="$mirw" \
                "$compiler" "$proj/chemical.mod" --mode debug_quick \
                --no-cache --jobs "$jobs" -o "$out" \
                >"$work/log-$run-$jobs-$mirw.txt" 2>&1 || rc=$?
            if [ "$rc" -ne 0 ] || [ ! -x "$out" ]; then
                echo "FAIL LLVM jobs=$jobs mirw=$mirw run=$run compile rc=$rc" >&2
                tail -5 "$work/log-$run-$jobs-$mirw.txt" >&2 || true
                fail=1
                continue
            fi
            local objs_sha bin_sha
            objs_sha=$(module_object_hashes "$proj/build" | sha256sum | awk '{print $1}')
            bin_sha=$(sha256sum "$out" | awk '{print $1}')
            local sig="$objs_sha:$bin_sha"
            local run_ok
            run_ok=$(run_success "$out" 0)
            if [ "$run_ok" != "1" ]; then
                echo "FAIL LLVM jobs=$jobs mirw=$mirw run=$run runtime" >&2
                fail=1
            fi
            if [ -z "$baseline" ]; then
                baseline="$sig"
                base_desc="jobs=$jobs mirw=$mirw run=$run"
                echo "ok   LLVM baseline $base_desc objs=${objs_sha:0:12} bin=${bin_sha:0:12}"
            else
                if [ "$sig" = "$baseline" ]; then
                    echo "ok   LLVM jobs=$jobs mirw=$mirw run=$run objects/binary identical"
                else
                    echo "FAIL LLVM jobs=$jobs mirw=$mirw run=$run differs from $base_desc" >&2
                    echo "     got objs=${objs_sha:0:12} bin=${bin_sha:0:12}" >&2
                    fail=1
                fi
            fi
        done
    done
}

if [ -n "$tcc_compiler" ] && [ -x "$tcc_compiler" ]; then
    echo "== TCC: $tcc_compiler =="
    test_tcc "$tcc_compiler"
else
    echo "FAIL TCC compiler not found (set CHX_TCC_COMPILER)" >&2
    fail=1
fi

if [ "${CHEM_EMIT_DET_SKIP_LLVM:-0}" != "1" ]; then
    if [ -x "$llvm_compiler" ]; then
        echo "== LLVM: $llvm_compiler =="
        test_llvm "$llvm_compiler"
    else
        echo "FAIL LLVM compiler not found (set CHX_LLVM_COMPILER or CHEM_EMIT_DET_SKIP_LLVM=1)" >&2
        fail=1
    fi
fi

if [ "$fail" -ne 0 ]; then
    echo "FAIL: emitted C/object/binary depends on --jobs or MIR worker count" >&2
    exit 1
fi
echo "PASS: emitted C/objects/binary are byte-identical across --jobs and MIR workers"
