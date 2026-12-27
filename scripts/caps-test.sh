#!/usr/bin/env bash
# A1.13 optional capability manifest (`caps`) gate.
#
# Covers:
#   - manifest syntax / diagnostics SAFE-CAP-010..013 and c_files/ffi 006
#   - optional/absent behaviour: uncapped modules unchanged
#   - grants vs missing for fs/net/env/process/unsafe/ffi
#   - empty caps rejects restricted surfaces
#   - indirect/dynamic fail-closed unless all six capabilities are granted
#   - mod -> build.lab converter emits Module.setCapabilities
#   - direct chemical.mod dependency path propagates caps independently
#
#   ./scripts/caps-test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
cd "$root"

compiler="${CHX_COMPILER:-cmake-build-debug/TCCCompiler}"
[ -x "$compiler" ] || compiler="cmake-build-debug/TCCCompiler.exe"
if [ ! -x "$compiler" ]; then
    echo "caps-test: no compiler at cmake-build-debug/TCCCompiler (build it with ./scripts/build.sh --tcc)" >&2
    exit 1
fi
compiler="$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")"

work="$(mktemp -d "${TMPDIR:-/tmp}/chemical-caps-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT

checks=0
failed=0
ok() {
    checks=$((checks + 1))
    if [ "$2" = "1" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1" >&2
        failed=$((failed + 1))
    fi
}
has() { grep -qF -- "$2" "$1" 2>/dev/null && echo 1 || echo 0; }

# run_case <name> <mod-text> <ch-text>
run_case() {
    local name="$1" mod="$2" ch="$3"
    local dir="$work/$name"
    mkdir -p "$dir/src"
    printf '%s\n' "$mod" > "$dir/chemical.mod"
    printf '%s\n' "$ch" > "$dir/src/main.ch"
    "$compiler" "$dir/chemical.mod" --no-cache --build-dir "$dir/build" \
        -o "$dir/out.exe" > "$dir/log" 2>&1
    return $?
}

expect_ok() {
    local name="$1" mod="$2" ch="$3"
    local log="$work/$name/log"
    if run_case "$name" "$mod" "$ch"; then
        ok "$name compiles" 1
    else
        ok "$name compiles" 0
        tail -15 "$log" >&2
    fi
}

expect_err() {
    local name="$1" mod="$2" ch="$3" code="$4"
    local log="$work/$name/log"
    local rc=0
    run_case "$name" "$mod" "$ch" || rc=$?
    if [ "$rc" = "0" ]; then
        ok "$name rejected ($code)" 0
    else
        ok "$name rejected ($code)" "$(has "$log" "$code")"
    fi
}

expect_err_text() {
    local name="$1" mod="$2" ch="$3" text="$4"
    local log="$work/$name/log"
    local rc=0
    run_case "$name" "$mod" "$ch" || rc=$?
    if [ "$rc" = "0" ]; then
        ok "$name rejected ($text)" 0
    else
        ok "$name rejected ($text)" "$(has "$log" "$text")"
    fi
}

MAIN='public func main() : int { return 0 }'
FS_CH='public func main() : int {
    var e = fs::io_error(fs::FsError.NotFound())
    return 0
}'

echo "== manifest grammar and diagnostics"
expect_ok "caps-empty" 'application caps_empty
source "src"
import std
caps {}' "$MAIN"
expect_ok "caps-multiline-semicolon" 'application caps_multi
caps {
 fs,
 net
 env, process, unsafe, ffi,
}
source "src";
import std
' "$MAIN"
expect_err "caps-unknown" 'application caps_bad
source "src"
caps { foo }' "$MAIN" "SAFE-CAP-010"
expect_err "caps-duplicate" 'application caps_bad
source "src"
caps { fs, fs }' "$MAIN" "SAFE-CAP-011"
expect_err "caps-second-block" 'application caps_bad
source "src"
caps { fs }
caps { net }' "$MAIN" "SAFE-CAP-012"
expect_err "caps-missing-brace" 'application caps_bad
source "src"
caps fs' "$MAIN" "SAFE-CAP-013"
expect_err "caps-string-value" 'application caps_bad
source "src"
caps { "fs" }' "$MAIN" "SAFE-CAP-013"
expect_err "caps-stray-comma" 'application caps_bad
source "src"
caps { , }' "$MAIN" "SAFE-CAP-013"
expect_err_text "caps-option-unknown" 'application caps_bad
source "src"
option caps = true' "$MAIN" "unknown option 'caps'"
expect_err "caps-cfile-without-ffi" 'application caps_bad
source "src"
caps { }
link c "helper.c"' "$MAIN" "SAFE-CAP-006"

echo "== absent capability policy is unchanged"
expect_ok "caps-absent-uses-fs-unsafe-ffi" 'application uncapped
source "src"
import std
import fs' '@extern func c_abs(x : int) : int
public func main() : int {
    unsafe { }
    var e = fs::io_error(fs::FsError.NotFound())
    return 0
}'

echo "== service grants vs missing"
expect_err "fs-missing" 'application cap
source "src"
import std
import fs
caps { }' "$FS_CH" "SAFE-CAP-001"
expect_ok "fs-granted" 'application cap
source "src"
import std
import fs
caps { fs }' "$FS_CH"

NET_CH='public func main() : int {
    net::raw::set_recv_timeout(0 as net::raw::Socket, 0, 0)
    return 0
}'
expect_err "net-missing" 'application cap
source "src"
import net
caps { }' "$NET_CH" "SAFE-CAP-002"
expect_ok "net-granted" 'application cap
source "src"
import net
caps { net }' "$NET_CH"

ENV_CH='public func main() : int {
    var x = environment::get("HOME")
    return 0
}'
expect_err "env-missing" 'application cap
source "src"
import std
import environment
caps { }' "$ENV_CH" "SAFE-CAP-003"
expect_ok "env-granted" 'application cap
source "src"
import std
import environment
caps { env }' "$ENV_CH"

GETENV_CH='public func main() : int {
    var x = std::get_env("HOME")
    return 0
}'
expect_err "get-env-missing" 'application cap
source "src"
import std
caps { }' "$GETENV_CH" "SAFE-CAP-003"
expect_ok "get-env-granted" 'application cap
source "src"
import std
caps { env }' "$GETENV_CH"

PROC_CH='public func main() : int {
    var p = process::current_pid()
    return 0
}'
expect_err "process-missing" 'application cap
source "src"
import process
caps { }' "$PROC_CH" "SAFE-CAP-004"
expect_ok "process-granted" 'application cap
source "src"
import process
caps { process }' "$PROC_CH"

echo "== unsafe / raw / FFI"
expect_err "unsafe-block-missing" 'application cap
source "src"
import std
caps { }' 'public func main() : int {
    unsafe { }
    return 0
}' "SAFE-CAP-005"
expect_ok "unsafe-block-granted" 'application cap
source "src"
import std
caps { unsafe }' 'public func main() : int {
    unsafe { }
    return 0
}'
expect_err "unsafe-expr-missing" 'application cap
source "src"
import std
caps { }' 'public func main() : int {
    var x = 1
    var y = unsafe(x)
    return 0
}' "SAFE-CAP-005"
expect_err "raw-pointer-missing" 'application cap
source "src"
import std
caps { }' 'struct Holder { var p : *char }
public func main() : int {
    var p : *mut int = null
    return 0
}' "SAFE-CAP-005"
expect_ok "raw-pointer-granted" 'application cap
source "src"
import std
caps { unsafe }' 'struct Holder { var p : *char }
public func main() : int {
    var p : *mut int = null
    return 0
}'
expect_err "raw-address-missing" 'application cap
source "src"
import std
caps { }' 'public func main() : int {
    var x = 1
    var p = &raw mut x
    return 0
}' "SAFE-CAP-005"
expect_err "pointer-cast-missing" 'application cap
source "src"
import std
caps { }' 'public func main() : int {
    var x = 1
    var p = x as *char
    return 0
}' "SAFE-CAP-005"
expect_err "extern-decl-missing" 'application cap
source "src"
import std
caps { }' '@extern func c_abs(x : int) : int
public func main() : int { return 0 }' "SAFE-CAP-006"
expect_ok "extern-decl-granted" 'application cap
source "src"
import std
caps { ffi }' '@extern func c_abs(x : int) : int
public func main() : int { return 0 }'
expect_err "extern-unsafe-missing-ffi" 'application cap
source "src"
import std
caps { unsafe }' '@extern unsafe func c_raw(x : int) : int
public func main() : int { return 0 }' "SAFE-CAP-006"
expect_err "extern-unsafe-missing-unsafe" 'application cap
source "src"
import std
caps { ffi }' '@extern unsafe func c_raw(x : int) : int
public func main() : int { return 0 }' "SAFE-CAP-005"
expect_ok "extern-unsafe-both-granted" 'application cap
source "src"
import std
caps { ffi, unsafe }' '@extern unsafe func c_raw(x : int) : int
public func main() : int { return 0 }'

echo "== indirect / dynamic fail-closed and generics"
IND_CH='func helper() : int { return 1 }
public func main() : int {
    var fp : () => int = helper
    return fp()
}'
expect_err "indirect-missing" 'application cap
source "src"
import std
caps { fs }' "$IND_CH" "SAFE-CAP-007"
expect_ok "indirect-all-caps" 'application cap
source "src"
import std
caps { fs, net, env, process, unsafe, ffi }' "$IND_CH"
DYN_CH='interface Show { func show(&self) : int }
struct S { var n : int }
impl Show for S { func show(&self) : int { return self.n } }
public func main() : int {
    var s = S { n : 1 }
    var d : dyn Show = dyn<Show>(s)
    return d.show() - 1
}'
expect_err "dynamic-missing" 'application cap
source "src"
import core
caps { }' "$DYN_CH" "SAFE-CAP-007"
expect_ok "dynamic-all-caps" 'application cap
source "src"
import core
caps { fs, net, env, process, unsafe, ffi }' "$DYN_CH"
expect_err "generic-master-checked" 'application cap
source "src"
import std
import fs
caps { }' 'func <T> bad(x : T) : int {
    var e = fs::io_error(fs::FsError.NotFound())
    return 0
}
public func main() : int { return bad<int>(0) }' "SAFE-CAP-001"

echo "== converter and direct-module metadata propagation"
conv_dir="$work/convert"
mkdir -p "$conv_dir/src"
printf '%s\n' 'application conv_app
caps { fs }
source "src"
import std' > "$conv_dir/chemical.mod"
printf '%s\n' "$MAIN" > "$conv_dir/src/main.ch"
if "$compiler" "$conv_dir/chemical.mod" -o "$conv_dir/app.lab" > "$conv_dir/convert.log" 2>&1; then
    ok "converter emits Module.setCapabilities for caps { fs }" \
       "$(has "$conv_dir/app.lab" 'mod.setCapabilities("fs");')"
else
    ok "converter emits Module.setCapabilities for caps { fs }" 0
fi
printf '%s\n' 'application conv_empty
caps { }
source "src"
import std' > "$conv_dir/chemical.mod"
if "$compiler" "$conv_dir/chemical.mod" -o "$conv_dir/empty.lab" > "$conv_dir/convert2.log" 2>&1; then
    ok "converter emits empty Module.setCapabilities for caps {}" \
       "$(has "$conv_dir/empty.lab" 'mod.setCapabilities("");')"
else
    ok "converter emits empty Module.setCapabilities for caps {}" 0
fi
printf '%s\n' 'application conv_none
source "src"
import std' > "$conv_dir/chemical.mod"
if "$compiler" "$conv_dir/chemical.mod" -o "$conv_dir/none.lab" > "$conv_dir/convert3.log" 2>&1; then
    ok "converter emits no setCapabilities without caps" \
       "$([ "$(has "$conv_dir/none.lab" 'setCapabilities')" = "0" ] && echo 1 || echo 0)"
else
    ok "converter emits no setCapabilities without caps" 0
fi

dir="$work/dep_uncapped"
mkdir -p "$dir/src" "$dir/dep/src"
printf '%s\n' 'application dep_app
source "src"
caps { }
import "./dep"' > "$dir/chemical.mod"
printf '%s\n' 'public func main() : int { return dep_use_fs() }' > "$dir/src/main.ch"
printf '%s\n' 'module dep_uncapped
source "src"
import fs' > "$dir/dep/chemical.mod"
printf '%s\n' "$FS_CH" | sed 's/func main()/func dep_use_fs()/' > "$dir/dep/src/lib.ch"
if "$compiler" "$dir/chemical.mod" --no-cache --build-dir "$dir/build" \
        -o "$dir/out.exe" > "$dir/log" 2>&1; then
    ok "uncapped local dependency using fs compiles (capped caller allowed)" 1
else
    ok "uncapped local dependency using fs compiles (capped caller allowed)" 0
    tail -15 "$dir/log" >&2
fi

for fixture in caps_dep_uncapped caps_dep_enforced; do
    log="$work/$fixture.log"
    rc=0
    "$compiler" "lang/tests/negative_fixtures/$fixture/chemical.mod" --no-cache \
        --build-dir "$work/${fixture}_build" -o "$work/$fixture.exe" > "$log" 2>&1 || rc=$?
    if [ "$fixture" = "caps_dep_uncapped" ]; then
        ok "fixture $fixture compiles" "$([ "$rc" = "0" ] && echo 1 || echo 0)"
    else
        if [ "$rc" = "0" ]; then
            ok "fixture $fixture dependency caps enforced (SAFE-CAP-001)" 0
        else
            ok "fixture $fixture dependency caps enforced (SAFE-CAP-001)" "$(has "$log" "SAFE-CAP-001")"
        fi
    fi
done

echo "caps-test: $checks checks, $failed failed"
[ "$failed" = "0" ]
