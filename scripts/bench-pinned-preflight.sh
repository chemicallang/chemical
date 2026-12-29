#!/usr/bin/env bash
# Non-timing preflight for claim-grade benchmark runs on the owner-designated
# pinned host (OD-10/OD-11). Fails closed when any claim-grade condition is
# unmet; --report-only prints the same status but exits 0 (prep/diagnostics).
#
# Usage: scripts/bench-pinned-preflight.sh [--report-only]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPORT_ONLY=0
for arg in "$@"; do
    case "$arg" in
        --report-only) REPORT_ONLY=1 ;;
        --help|-h)
            sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) echo "bench-pinned-preflight: unknown argument '$arg'" >&2; exit 2 ;;
    esac
done

EXPECTED_FP="4f8f17997b3dd203458568fa7ea138e00c5ac58f17809c08c567357630c08468"
EXPECTED_TCC_SHA="8831d80a459ab643c9bd0d0478aac3b30679908a373f6723fff5c7a0b7ccd709"
EXPECTED_LLVM_SHA="a1892c86c734f6da6cbedbac679144179db6006c893691317d4a7f8a2007734e"
MAX_LOAD="0.5"
MIN_DISK_BYTES=10737418240

blockers=()
warnings=()
ok=()

pass() { ok+=("$*"); }
warn() { warnings+=("$*"); }
fail() { blockers+=("$*"); }

# --- host identity / fingerprint (read-only, via harness doctor) ---
TMP="$(mktemp -d /var/tmp/chem-pinned-preflight-XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
if [ -x "$ROOT/scripts/bench-prove.sh" ]; then
    if "$ROOT/scripts/bench-prove.sh" doctor --out "$TMP/doctor.json" >/dev/null 2>&1; then
        fp="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["host"]["host_fingerprint_sha256"])' "$TMP/doctor.json")"
        gov="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["host"]["cpu_governor"])' "$TMP/doctor.json")"
        if [ "$fp" = "$EXPECTED_FP" ]; then pass "host fingerprint $fp"; else fail "host fingerprint mismatch: $fp != $EXPECTED_FP"; fi
        if [ "$gov" = "performance" ]; then pass "cpu governor performance"; else fail "cpu governor is '$gov' (claim protocol requires stable performance governor)"; fi
    else
        fail "harness doctor failed"
    fi
else
    fail "missing scripts/bench-prove.sh"
fi

# --- load gate (idle/quiesced requirement) ---
load="$(awk '{print $1}' /proc/loadavg)"
if awk -v l="$load" -v m="$MAX_LOAD" 'BEGIN { exit !(l <= m) }'; then
    pass "load_1m $load <= $MAX_LOAD"
else
    fail "host not idle: load_1m $load > $MAX_LOAD"
fi

# --- disk space ---
free_bytes="$(df -B1 --output=avail "$ROOT" | tail -1 | tr -d ' ')"
if [ "$free_bytes" -ge "$MIN_DISK_BYTES" ]; then
    pass "disk free $free_bytes bytes >= $MIN_DISK_BYTES"
else
    fail "low disk space: $free_bytes bytes free (< $MIN_DISK_BYTES required for scratch/fixtures)"
fi

# --- clean commit/tree (head_dirty must be false) ---
if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    if [ -z "$(git -C "$ROOT" status --porcelain)" ]; then
        pass "clean git worktree at $(git -C "$ROOT" rev-parse --short HEAD)"
    else
        fail "dirty git worktree/untracked files: $(git -C "$ROOT" status --porcelain | head -3 | tr '\n' ' ')"
    fi
else
    fail "not a git repository: $ROOT"
fi

# --- release compiler binaries current & exact ---
for spec in \
    "cmake-build-release/TCCCompiler:$EXPECTED_TCC_SHA" \
    "cmake-build-release/Compiler:$EXPECTED_LLVM_SHA"; do
    rel="${spec%%:*}"; want="${spec##*:}"
    f="$ROOT/$rel"
    if [ ! -x "$f" ]; then
        fail "missing release compiler $rel"
        continue
    fi
    got="$(sha256sum "$f" | awk '{print $1}')"
    if [ "$got" = "$want" ]; then pass "release compiler $rel sha256 matches"; else fail "release compiler $rel sha256 $got != expected $want"; fi
done

# --- required harness files ---
for f in bench/competitive/harness/run.py bench/competitive/receipt.schema.json \
         bench/competitive/targets.json bench/competitive/pins.toml scripts/bench-prove.sh; do
    [ -f "$ROOT/$f" ] && pass "harness file $f" || fail "missing harness file $f"
done

# --- claim-grade toolchain pins (explicit pins.toml paths, never PATH defaults) ---
if [ -f "$TMP/doctor.json" ]; then
    clang_ok="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])).get("pinned_toolchains",{}).get("clang-23",{}); print("1" if d.get("available") and d.get("pinned_match") else "0")' "$TMP/doctor.json")"
    clang_desc="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])).get("pinned_toolchains",{}).get("clang-23",{}); print("{} path={} sha256={} reason={}".format(d.get("version_output"), d.get("path"), d.get("sha256"), d.get("reason")))' "$TMP/doctor.json")"
    if [ "$clang_ok" = "1" ]; then
        pass "pinned clang-23 verified: $clang_desc"
    else
        fail "pinned clang-23 unavailable/sha-version mismatch (only clang-21 fallback is claim-ineligible): $clang_desc"
    fi
    rust_ok="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])).get("pinned_toolchains",{}).get("rust-cargo",{}); print("1" if d.get("available") and d.get("pinned_match") else "0")' "$TMP/doctor.json")"
    rust_desc="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])).get("pinned_toolchains",{}).get("rust-cargo",{}); r=d.get("rustc",{}); c=d.get("cargo",{}); print("rustc={} path={} sha256={}; cargo={} path={} sha256={}; reason={}".format(r.get("version"), r.get("path"), r.get("sha256"), c.get("version"), c.get("path"), c.get("sha256"), d.get("reason")))' "$TMP/doctor.json")"
    if [ "$rust_ok" = "1" ]; then
        pass "pinned Rust/cargo 1.100.1 verified: $rust_desc"
    else
        fail "pinned Rust/cargo 1.100.1 unavailable/sha-version mismatch (host 1.96.0 default is claim-ineligible): $rust_desc"
    fi
else
    fail "pinned toolchain checks unavailable (doctor.json missing)"
fi
if command -v gcc >/dev/null 2>&1; then
    warn "gcc present ($(gcc --version | head -1)); pins.toml marks gcc-fallback claim_eligible=false"
else
    warn "gcc absent"
fi
if command -v clang >/dev/null 2>&1; then
    warn "host clang $(clang --version | head -1) is labelled fallback, never clang-23"
fi

# --- report ---
echo "== Chemical pinned-host claim preflight =="
echo "root: $ROOT"
echo "host: $(hostname) $(uname -sr) fp=$EXPECTED_FP"
for x in "${ok[@]}"; do echo "PASS: $x"; done
for x in "${warnings[@]}"; do echo "WARN: $x"; done
for x in "${blockers[@]}"; do echo "BLOCK: $x"; done
echo "summary: ${#ok[@]} pass, ${#warnings[@]} warn, ${#blockers[@]} blocker(s)"
if [ "${#blockers[@]}" -gt 0 ]; then
    echo "verdict: NOT CLAIM-READY (0 claim-grade receipts)"
    if [ "$REPORT_ONLY" = 1 ]; then exit 0; fi
    exit 1
fi
echo "verdict: CLAIM-READY (run scripts/bench-pinned-run.sh --execute with host quiesced)"
