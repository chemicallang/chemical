#!/usr/bin/env bash
# Provision/probe pinned competitive toolchains for Chemical P0.4.
#
#   scripts/bench-provision.sh --check             # probe only; always exit 0
#   scripts/bench-provision.sh --install goose     # provision a pinned asset if safely verifiable
#   scripts/bench-provision.sh --install all       # provision what is possible; nonzero if still missing
#
# Rules:
# - Pins live in bench/competitive/pins.toml. Missing tools are `unavailable`,
#   recorded with minimum install commands; never silently substituted or zero.
# - Verify SHA-256 whenever an asset is locally available. Never install from an
#   unverified/mismatched archive.
# - Never install Bend/BendRT for runtime comparison. Bend is EXCLUDED from
#   runtime/RSS/binary-size comparison (design-only; zero-runtime rule).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PINS="$ROOT/bench/competitive/pins.toml"
CACHE="${CHEMICAL_BENCH_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/chemical-bench}"
TOOL_DIR="$CACHE/toolchains"

say() { printf '%s\n' "$*"; }
die() { echo "bench-provision: $*" >&2; exit 2; }

probe_cmd() {
    local name="$1" vercmd="$2"
    if command -v "$name" >/dev/null 2>&1; then
        local ver
        ver="$($vercmd 2>&1 | head -1 || true)"
        printf '%-16s available  %-10s %s\n' "$name" "$(command -v "$name")" "$ver"
        return 0
    fi
    printf '%-16s unavailable  (minimum: install and expose `%s` on PATH)\n' "$name" "$name"
    return 1
}

sha_ok() {
    local file="$1" expected="$2"
    [ -f "$file" ] || return 1
    [ -n "$expected" ] && [ "$expected" != "unavailable" ] || return 1
    local actual
    actual="$(sha256sum "$file" | awk '{print $1}')"
    [ "$actual" = "$expected" ]
}

check_mode() {
    say "== Chemical competitive toolchain probe (P0.4) =="
    say "pins: $PINS"
    say "cache: $TOOL_DIR (not created by --check)"
    say ""
    say "-- host tools --"
    probe_cmd clang "clang --version" || true
    probe_cmd gcc "gcc --version" || true
    probe_cmd g++ "g++ --version" || true
    probe_cmd rustc "rustc --version" || true
    probe_cmd cargo "cargo --version" || true
    probe_cmd python3 "python3 --version" || true
    probe_cmd node "node --version" || true
    probe_cmd perf "perf --version" || true
    probe_cmd taskset "taskset --version" || true
    probe_cmd readelf "readelf --version" || true
    probe_cmd strings "strings --version" || true
    probe_cmd ldd "ldd --version" || true
    probe_cmd go "go version" || true
    probe_cmd blood "blood --version" || true
    probe_cmd hyperfine "hyperfine --version" || true
    probe_cmd tcc "tcc -v" || true

    say ""
    say "-- pinned toolchains (explicit pins.toml paths + sha256/version verification) --"
    python3 - "$ROOT" <<'PY'
import importlib.util, sys
from pathlib import Path
root = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("h", root / "bench/competitive/harness/run.py")
h = importlib.util.module_from_spec(spec); spec.loader.exec_module(h)
c = h.resolve_pinned_clang23()
print("clang-23", "available" if c.get("available") and c.get("pinned_match") else "unavailable/mismatch",
      c.get("version_output") or c.get("reason"), "path=", c.get("path"), "sha256=", c.get("sha256"))
r = h.resolve_pinned_rust()
rc = r.get("rustc", {}); cg = r.get("cargo", {})
print("rust-cargo", "available" if r.get("available") and r.get("pinned_match") else "unavailable/mismatch",
      rc.get("version") or rc.get("reason"), "path=", rc.get("path"), "sha256=", rc.get("sha256"))
print("cargo", cg.get("version") or cg.get("reason"), "path=", cg.get("path"), "sha256=", cg.get("sha256"))
PY
    say ""
    say "-- pinned/asset checks --"
    local goose_archive="${GOOSE_ARCHIVE:-/tmp/opencode/goose/goose.tar.gz}"
    local goose_bin="${GOOSE_BIN:-/tmp/opencode/goose/goose-v2026.6-linux-x64/goose}"
    if [ -f "$goose_archive" ] && sha_ok "$goose_archive" "76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b"; then
        say "goose v2026.6 archive SHA-256 OK: $goose_archive"
    elif [ -f "$goose_archive" ]; then
        say "goose archive present but SHA-256 MISMATCH/unknown: $goose_archive (refusing to trust)"
    else
        say "goose archive unavailable at $goose_archive"
    fi
    if [ -f "$goose_bin" ] && sha_ok "$goose_bin" "cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade"; then
        say "goose binary SHA-256 OK: $goose_bin"
    else
        say "goose binary unavailable or SHA-256 mismatch at $goose_bin"
    fi
    if [ -f "$TOOL_DIR/goose-v2026.6/goose" ]; then
        say "goose cached historically: $TOOL_DIR/goose-v2026.6/goose (out-of-scope/unclaimed on pinned host)"
    else
        say "goose not provisioned (out-of-scope/unavailable per OD-11/OD-16; never claimed)"
    fi
    say "Go 1.27.4: $(command -v go >/dev/null 2>&1 && go version || echo unavailable)"
    say "Blood v0.0.17: $(command -v blood >/dev/null 2>&1 && blood --version | head -1 || echo unavailable)"
    say "clang-23: resolved from pins.toml explicit local path above (host clang is labelled fallback, never claim-grade)"
    say "rust-cargo 1.100.1: resolved from pins.toml explicit local toolchain paths above (host default 1.96.0 kept untouched/never claim-grade)"
    say "Goose/Blood/Go/Goose-evals/UI: unavailable/out-of-scope on pinned host (never claimed)"
    say "Bend: EXCLUDED (design-only; never provision BendRT for runtime comparison)"
    say ""
    say "-- libraries (probe) --"
    if command -v pkg-config >/dev/null 2>&1; then
        for m in libpng libjpeg libwebp liblz4 libdeflate zlib; do
            if v="$(pkg-config --modversion "$m" 2>/dev/null)"; then
                printf '%-14s available %s\n' "$m" "$v"
            else
                printf '%-14s unavailable (pin exact release + SHA-256 in pins.toml at provisioning)\n' "$m"
            fi
        done
    else
        say "pkg-config unavailable; library versions not probed (pin at provisioning)"
    fi
    say ""
    say "Diagnostics only: absent pins are unavailable, never zero. Release A claim scope (OD-10/OD-11): pinned clang-23 + Rust/Cargo 1.100.1 + self; Goose/Goose-evals/UI/Blood/Go/Bend and impossible rivals are out-of-scope/unavailable and never claimed."
}

install_goose() {
    local archive="${GOOSE_ARCHIVE:-/tmp/opencode/goose/goose.tar.gz}"
    local expected_archive="76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b"
    local expected_bin="cd1e768d7ebc2c3ccac7e636a88f3946912de596240028be25c4637275487ade"
    if [ ! -f "$archive" ]; then
        say "goose: archive missing at $archive"
        say "minimum manual install:"
        say "  curl -fL -o goose-v2026.6-linux-x64.tar.gz https://github.com/aardappel/goose/releases/download/v2026.6/goose-v2026.6-linux-x64.tar.gz"
        say "  echo '$expected_archive  goose-v2026.6-linux-x64.tar.gz' | sha256sum -c -"
        say "  mkdir -p '$TOOL_DIR/goose-v2026.6' && tar -xzf goose-v2026.6-linux-x64.tar.gz --strip-components=1 -C '$TOOL_DIR/goose-v2026.6'"
        say "  export GOOSE_BIN='$TOOL_DIR/goose-v2026.6/goose'"
        return 1
    fi
    if ! sha_ok "$archive" "$expected_archive"; then
        echo "bench-provision: goose archive SHA-256 mismatch; refusing to extract $archive" >&2
        return 1
    fi
    mkdir -p "$TOOL_DIR/goose-v2026.6"
    tar -xzf "$archive" --strip-components=1 -C "$TOOL_DIR/goose-v2026.6"
    if ! sha_ok "$TOOL_DIR/goose-v2026.6/goose" "$expected_bin"; then
        echo "bench-provision: extracted goose binary SHA-256 mismatch; removing cache" >&2
        rm -rf "$TOOL_DIR/goose-v2026.6"
        return 1
    fi
    say "goose: provisioned and SHA-256 verified at $TOOL_DIR/goose-v2026.6/goose"
    return 0
}

install_other() {
    local name="$1"
    case "$name" in
        bend|bendrt)
            say "bend: EXCLUDED from runtime comparison (zero-runtime rule); refusing to install BendRT."
            return 1
            ;;
        goose) install_goose; return $? ;;
        clang-23)
            say "clang-23: provisioned locally 2026-12-29 from pinned apt.llvm.org debs extracted under ~/.cache/chemical-bench/toolchains/clang-23 (exact package versions/sha256 in pins.toml; wrapper bin/clang-23). Not auto-installed here; verify pins.toml + scripts/bench-pinned-preflight.sh."
            return 1
            ;;
        rust-cargo|rust)
            say "rust-cargo 1.100.1: provisioned locally via rustup minimal toolchain (exact rustc/cargo paths/sha256 in pins.toml; host default stable 1.96.0 untouched). Verify with scripts/bench-pinned-preflight.sh."
            return 1
            ;;
        go)
            say "go 1.27.4: not auto-installed (no pinned archive SHA in pins.toml)."
            say "minimum: download go1.27.4.linux-amd64.tar.gz, verify upstream SHA-256, extract to $TOOL_DIR/go1.27.4, add bin to PATH."
            return 1
            ;;
        blood)
            say "blood v0.0.17: not auto-installed (pin release asset URL + SHA-256 first)."
            say "minimum: install pinned Blood release compiler into $TOOL_DIR/blood-v0.0.17, verify SHA-256, expose blood on PATH."
            return 1
            ;;
        clang|gcc|rustc|cargo|python3|node|perf|taskset|readelf|strings|ldd|hyperfine|tcc)
            say "$name: host tool; install via OS package manager if missing (version recorded by doctor)."
            return 1
            ;;
        liblz4|libdeflate|libpng|libjpeg-turbo|libwebp|yyjson|simdjson|libs|all-libs)
            say "$name: not auto-installed; pin exact release + SHA-256 in pins.toml, build/install, record library hash in receipt."
            return 1
            ;;
        *)
            say "unknown target '$name' (valid: goose, clang-23, rust-cargo, go, blood, libs; bend is excluded)"
            return 2
            ;;
    esac
}

mode="check"
declare -a targets=()
while [ $# -gt 0 ]; do
    case "$1" in
        --check) mode="check" ;;
        --install)
            mode="install"
            shift
            if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then
                while [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; do targets+=("$1"); shift; done
                continue
            fi
            ;;
        --cache) shift; [ $# -gt 0 ] || die "--cache needs a dir"; CACHE="$1"; TOOL_DIR="$CACHE/toolchains" ;;
        --cache=*) CACHE="${1#*=}"; TOOL_DIR="$CACHE/toolchains" ;;
        --help|-h)
            sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) die "unknown argument '$1'" ;;
    esac
    shift
done

if [ "$mode" = "check" ]; then
    check_mode
    exit 0
fi

[ -f "$PINS" ] || die "pins missing: $PINS"
[ ${#targets[@]} -gt 0 ] || targets=("goose" "clang-23" "go" "blood" "libs")
say "== provision into $TOOL_DIR =="
rc=0
for t in "${targets[@]}"; do
    if [ "$t" = "all" ]; then
        for sub in goose clang-23 go blood libs; do
            install_other "$sub" || rc=1
        done
    else
        install_other "$t" || rc=1
    fi
done
if [ "$rc" -ne 0 ]; then
    say "bench-provision: one or more targets remain unavailable (see minimum commands above; never zero, never BendRT)."
fi
exit "$rc"
