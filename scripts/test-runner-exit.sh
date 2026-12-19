#!/usr/bin/env bash
# End-to-end gate for the @test runner's process exit code.
#
# A failing @test suite must make the process exit non-zero, otherwise a CI job
# that runs the suite sees success even when tests failed. The runner cannot
# test itself recursively, so this builds the `test_runner_exit` fixture (one
# always-passing test, one test that fails only when EXPECT_TEST_FAILURE is set)
# and checks both outcomes from the same binary.
#
#   ./scripts/test-runner-exit.sh
#   COMPILER=/path/to/TCCCompiler ./scripts/test-runner-exit.sh
set -eu

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="${CHEMICAL_ROOT:-$(dirname "$here")}"
cd "$root"

compiler="${COMPILER:-${CHX_COMPILER:-cmake-build-debug/TCCCompiler.exe}}"
[ -x "$compiler" ] || compiler="cmake-build-debug/TCCCompiler"
if [ ! -x "$compiler" ]; then
    echo "FAIL: no compiler found (set COMPILER, or build cmake-build-debug/TCCCompiler)" >&2
    exit 2
fi

fixture="lang/tests/fixtures/test_runner_exit"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/test-runner-exit.XXXXXX")"
cleanup() {
    rm -rf "$tmp" "$fixture/build"
}
trap cleanup EXIT

exe="$tmp/test_runner_exit"
echo "== building fixture with $compiler =="
if ! "$compiler" "$fixture/chemical.mod" -o "$exe" --mode debug_quick > "$tmp/build.log" 2>&1; then
    cat "$tmp/build.log" >&2
    echo "FAIL: fixture did not compile" >&2
    exit 1
fi

fail=0

echo "== suite with all tests passing =="
set +e
"$exe" > "$tmp/pass.log" 2>&1
pass_rc=$?
set -e
if [ "$pass_rc" -eq 0 ]; then
    echo "PASS: passing suite exits 0"
else
    echo "FAIL: passing suite exited $pass_rc, expected 0" >&2
    cat "$tmp/pass.log" >&2
    fail=1
fi

echo "== suite with one failing test =="
set +e
EXPECT_TEST_FAILURE=1 "$exe" > "$tmp/fail.log" 2>&1
fail_rc=$?
set -e
if [ "$fail_rc" -eq 1 ]; then
    echo "PASS: failing suite exits 1"
else
    echo "FAIL: failing suite exited $fail_rc, expected 1" >&2
    cat "$tmp/fail.log" >&2
    fail=1
fi

if [ "$fail" -ne 0 ]; then
    echo "FAIL: @test runner exit code regression" >&2
    exit 1
fi
echo "PASS: @test runner exit code matches the suite result"
