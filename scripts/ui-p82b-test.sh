#!/usr/bin/env bash
# P8.2b update-feed + crash/diagnostics bundle tests.
#
#   scripts/ui-p82b-test.sh --tcc
#   scripts/ui-p82b-test.sh --llvm
#   scripts/ui-p82b-test.sh --both
#   scripts/ui-p82b-test.sh --both --asan
#
# Every signature is generated with OpenSSL Ed25519; every download and crash
# bundle is real. No network is required for file:// and the local HTTP test.
# Exit codes: 0 pass, 1 test failure, 2 usage.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BACKEND=""
ASAN=0
LOGDIR="$ROOT/lang/tests/ui/build/p82b"
for arg in "$@"; do
    case "$arg" in
        --tcc) BACKEND=tcc ;;
        --llvm) BACKEND=llvm ;;
        --both) BACKEND=both ;;
        --asan) ASAN=1 ;;
        --help|-h)
            sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "ui-p82b-test: unknown argument '$arg'" >&2; exit 2 ;;
    esac
done
if [ -z "$BACKEND" ]; then
    echo "ui-p82b-test: pass --tcc, --llvm, or --both" >&2
    exit 2
fi
mkdir -p "$LOGDIR"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ui-p82b.XXXXXX")"
SERVER_PID=""
cleanup() {
    if [ -n "$SERVER_PID" ]; then kill "$SERVER_PID" 2>/dev/null || true; fi
    rm -rf "$TMP"
}
trap cleanup EXIT

PASS=0
FAIL=0
note() { printf '%s\n' "$*"; }
ok() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*" >&2; }

compiler_for() {
    if [ "$1" = "tcc" ]; then printf '%s\n' "$ROOT/cmake-build-debug/TCCCompiler"
    else printf '%s\n' "$ROOT/cmake-build-debug/Compiler"; fi
}

build_app() { # backend mod exe extra...
    local backend="$1" mod="$2" exe="$3"; shift 3
    local cc; cc="$(compiler_for "$backend")"
    local extra=("$@")
    if [ "$backend" = "tcc" ]; then
        "$cc" "$mod" -o "$exe" --mode debug_quick --no-cache >"$LOGDIR/build-$(basename "$exe").log" 2>&1
    else
        "$cc" "$mod" -o "$exe" --mode debug_quick "${extra[@]}" >"$LOGDIR/build-$(basename "$exe").log" 2>&1
    fi
}

gen_key() { # dir name -> prints pubkey hex
    local dir="$1" name="$2"
    openssl genpkey -algorithm ED25519 -out "$dir/$name-priv.pem" >/dev/null 2>&1
    openssl pkey -in "$dir/$name-priv.pem" -pubout -out "$dir/$name-pub.pem" >/dev/null 2>&1
    openssl pkey -in "$dir/$name-priv.pem" -pubout -outform DER | tail -c 32 | xxd -p -c 64
}

make_manifest() { # dir name payload_url size sha version min app channel notes -> prints manifest path
    local dir="$1" name="$2" url="$3" size="$4" sha="$5" version="$6" min="$7" app="$8" channel="$9" notes="${10}"
    python3 - "$dir" "$name" "$url" "$size" "$sha" "$version" "$min" "$app" "$channel" "$notes" <<'PY'
import json, sys
w, name, url, size, sha, version, minv, app, channel, notes = sys.argv[1:]
payload = {
    "schema": 1,
    "app_id": app,
    "channel": channel,
    "version": version,
    "min_version": minv,
    "notes": notes,
    "url": url,
    "size": int(size),
    "sha256": sha,
    "published_at": "2026-12-11T20:00:00Z",
}
canon = json.dumps(payload, separators=(',', ':'), ensure_ascii=False).encode('utf-8')
open(f"{w}/{name}.canonical", 'wb').write(canon)
PY
    openssl pkeyutl -sign -inkey "$dir/feed-priv.pem" -rawin \
        -in "$dir/$name.canonical" -out "$dir/$name.sig" >/dev/null 2>&1
    local sig; sig="$(xxd -p -c 200 "$dir/$name.sig")"
    python3 - "$dir" "$name" "$sig" <<'PY'
import sys
w, name, sig = sys.argv[1:]
canon = open(f"{w}/{name}.canonical", 'rb').read().decode('utf-8')
assert canon.endswith('}')
open(f"{w}/{name}.json", 'w').write(canon[:-1] + ',"signature":"' + sig + '"}')
PY
    printf '%s\n' "$dir/$name.json"
}

run_expect_ok() { # label cmd...
    local label="$1"; shift
    local out="$TMP/${label// /_}.out"
    if "$@" >"$out" 2>&1; then ok "$label"; else bad "$label"; sed 's/^/    /' "$out" >&2; fi
}
run_expect_fail() { # label expected-substr cmd...
    local label="$1" needle="$2"; shift 2
    local out="$TMP/${label// /_}.out"
    if "$@" >"$out" 2>&1; then
        bad "$label (unexpected success)"; sed 's/^/    /' "$out" >&2
    elif ! grep -Fq "$needle" "$out"; then
        bad "$label (missing '$needle')"; sed 's/^/    /' "$out" >&2
    else
        ok "$label"
    fi
}

update_tests() { # backend exe
    local backend="$1" exe="$2"
    local W="$TMP/update-$backend"
    mkdir -p "$W"
    local pub wrongpub manifest payload sha size
    pub="$(gen_key "$W" feed)"
    wrongpub="$(gen_key "$W" wrong)"
    printf 'chemical-ui update payload %s\n' "$backend" > "$W/payload.bin"
    size="$(stat -c %s "$W/payload.bin")"
    sha="$(sha256sum "$W/payload.bin" | cut -d' ' -f1)"
    manifest="$(make_manifest "$W" feed "file://$W/payload.bin" "$size" "$sha" "1.2.0" "1.0.0" "ui_settings" "stable" "Fixes \"quoting\" and unicode é")"

    # Canonical bytes are exactly the bytes OpenSSL signed.
    "$exe" canonical "$manifest" > "$W/probe.canonical" 2>"$W/canonical.err"
    head -c "$(stat -c %s "$W/feed.canonical")" "$W/probe.canonical" > "$W/probe.canonical.trim"
    if cmp -s "$W/feed.canonical" "$W/probe.canonical.trim"; then ok "canonical payload ($backend)"; else bad "canonical payload ($backend)"; fi
    local b64sig b64manifest
    b64sig="$(base64 -w0 "$W/feed.sig")"
    python3 - "$W" "$b64sig" <<'PYB64'
import sys
w, sig = sys.argv[1:]
canon = open(w + '/feed.canonical', 'rb').read().decode('utf-8')
open(w + '/feed-b64.json', 'w').write(canon[:-1] + ',"signature":"' + sig + '"}')
PYB64
    b64manifest="$W/feed-b64.json"
    run_expect_ok "base64 signature ($backend)" "$exe" check "$b64manifest" "$pub" ui_settings stable 1.1.0

    run_expect_ok "check available ($backend)" "$exe" check "$manifest" "$pub" ui_settings stable 1.1.0
    run_expect_ok "check up-to-date ($backend)" "$exe" check "$manifest" "$pub" ui_settings stable 9.9.9
    run_expect_ok "check min incompatible ($backend)" "$exe" check "$manifest" "$pub" ui_settings stable 0.9.0

    python3 - "$manifest" "$W/tampered.json" <<'PY'
import sys
src, dst = sys.argv[1:]
s = open(src, encoding='utf-8').read().replace('Fixes', 'Breaks', 1)
open(dst, 'w', encoding='utf-8').write(s)
PY
    run_expect_fail "reject tampered manifest ($backend)" "signature verification failed" \
        "$exe" check "$W/tampered.json" "$pub" ui_settings stable 1.1.0
    run_expect_fail "reject wrong key ($backend)" "signature verification failed" \
        "$exe" check "$manifest" "$wrongpub" ui_settings stable 1.1.0
    run_expect_fail "reject app mismatch ($backend)" "does not match" \
        "$exe" check "$manifest" "$pub" ui_chat stable 1.1.0
    run_expect_fail "reject channel mismatch ($backend)" "does not match" \
        "$exe" check "$manifest" "$pub" ui_settings beta 1.1.0

    python3 - "$manifest" "$W/extra.json" <<'PY'
import sys
src, dst = sys.argv[1:]
s = open(src, encoding='utf-8').read()
open(dst, 'w', encoding='utf-8').write(s[:-1] + ',"extra":1}')
PY
    run_expect_fail "reject unknown field ($backend)" "exactly the 11 contract fields" \
        "$exe" check "$W/extra.json" "$pub" ui_settings stable 1.1.0

    local dest="$W/downloaded.bin"
    run_expect_ok "file download ($backend)" "$exe" download "$manifest" "$pub" ui_settings stable 1.1.0 "$dest"
    if cmp -s "$W/payload.bin" "$dest"; then ok "file download bytes ($backend)"; else bad "file download bytes ($backend)"; fi
    local checked="$W/checked.bin"
    run_expect_ok "checked download ($backend)" "$exe" download-checked "$manifest" "$pub" ui_settings stable 1.1.0 "$checked"
    if cmp -s "$W/payload.bin" "$checked"; then ok "checked download bytes ($backend)"; else bad "checked download bytes ($backend)"; fi
    run_expect_ok "file download reuse ($backend)" "$exe" download "$manifest" "$pub" ui_settings stable 1.1.0 "$dest"
    if grep -q "reused=true" "$TMP/file_download_reuse_($backend).out"; then ok "download reuse flag ($backend)"; else bad "download reuse flag ($backend)"; fi

    # Corrupt the payload after signing: hash check must reject and leave no dest.
    cp "$W/payload.bin" "$W/payload.good"
    printf 'X' | dd of="$W/payload.bin" bs=1 seek=0 conv=notrunc status=none
    local baddest="$W/bad.bin"
    run_expect_fail "reject hash mismatch ($backend)" "SHA-256 mismatch" \
        "$exe" download "$manifest" "$pub" ui_settings stable 1.1.0 "$baddest"
    if [ ! -e "$baddest" ]; then ok "hash failure leaves no destination ($backend)"; else bad "hash failure leaves no destination ($backend)"; fi
    mv "$W/payload.good" "$W/payload.bin"

    # A genuinely signed manifest that lies about size is still rejected by the
    # payload size check.
    local liesize=$((size + 1))
    local lie_manifest; lie_manifest="$(make_manifest "$W" lie "file://$W/payload.bin" "$liesize" "$sha" "1.2.1" "1.0.0" "ui_settings" "stable" "size lie")"
    run_expect_fail "reject size mismatch ($backend)" "size mismatch" \
        "$exe" download "$lie_manifest" "$pub" ui_settings stable 1.1.0 "$W/lie.bin"

    # Signed but unsupported URL: the file transport must be typed, not fake.
    local url_manifest; url_manifest="$(make_manifest "$W" url "https://example.invalid/payload.bin" "$size" "$sha" "1.2.2" "1.0.0" "ui_settings" "stable" "url test")"
    run_expect_fail "typed unsupported file URL ($backend)" "unsupported download URL" \
        "$exe" download "$url_manifest" "$pub" ui_settings stable 1.1.0 "$W/url.bin"

    # Semver prerelease ordering.
    local pre_manifest; pre_manifest="$(make_manifest "$W" pre "file://$W/payload.bin" "$size" "$sha" "2.0.0-beta.2" "1.5.0" "ui_chat" "beta" "pre")"
    run_expect_ok "prerelease newer than beta.1 ($backend)" "$exe" check "$pre_manifest" "$pub" ui_chat beta 2.0.0-beta.1
    run_expect_ok "prerelease older than beta.10 ($backend)" "$exe" check "$pre_manifest" "$pub" ui_chat beta 2.0.0-beta.10

    # Real local HTTP transport.
    mkdir -p "$W/http"
    cp "$W/payload.bin" "$W/http/payload.bin"
    (cd "$W/http" && python3 -u -m http.server 0 --bind 127.0.0.1 >"$W/http.log" 2>&1) &
    SERVER_PID=$!
    local port=""
    for _ in $(seq 1 100); do
        port="$(sed -n 's/.*port \([0-9][0-9]*\).*/\1/p' "$W/http.log" | head -1)"
        [ -n "$port" ] && break
        sleep 0.05
    done
    if [ -z "$port" ]; then
        bad "local HTTP server ($backend)"
    else
        local http_manifest; http_manifest="$(make_manifest "$W" http "http://127.0.0.1:$port/payload.bin" "$size" "$sha" "1.3.0" "1.0.0" "ui_settings" "stable" "http")"
        run_expect_ok "HTTP download ($backend)" "$exe" download-http "$http_manifest" "$pub" ui_settings stable 1.1.0 "$W/http.bin"
        if cmp -s "$W/payload.bin" "$W/http.bin"; then ok "HTTP download bytes ($backend)"; else bad "HTTP download bytes ($backend)"; fi
    fi
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
    SERVER_PID=""
}

diag_tests() { # backend exe
    local backend="$1" exe="$2"
    local W="$TMP/diag-$backend"
    mkdir -p "$W"
    printf 'real screenshot bytes for %s\n' "$backend" > "$W/shot.png"
    local out report_dir
    out="$TMP/diag_report_($backend).out"
    if ! "$exe" report "$W/bundles" ui_settings 1.0.0 "$backend" "linux-x86_64" "$W/shot.png" >"$out" 2>&1; then
        bad "non-crash report ($backend)"; sed 's/^/    /' "$out" >&2; return
    fi
    ok "non-crash report ($backend)"
    report_dir="$(sed -n 's/.*report=\([^ ]*\).*/\1/p' "$out" | head -1)"
    for f in metadata.json logs.txt state.json README.txt screenshot.png; do
        if [ -s "$report_dir/$f" ]; then ok "report $f non-empty ($backend)"; else bad "report $f non-empty ($backend)"; fi
    done
    python3 - "$report_dir" <<'PY'
import json, sys
p = sys.argv[1]
m = json.load(open(p + '/metadata.json', encoding='utf-8'))
assert m['kind'] == 'error'
assert m['app_id'] == 'ui_settings'
assert m['version'] == '1.0.0'
assert m['pid'] > 0
assert m['timestamp_unix'] > 0
assert m['timestamp_iso']
assert m['error_kind'] == 'ui_error'
assert 'disk full' in m['message']
assert m['screenshot'].endswith('shot.png')
assert open(p + '/logs.txt', encoding='utf-8').read().count('ui:') == 2
assert json.load(open(p + '/state.json', encoding='utf-8'))['screen'] == 'settings'
PY
    if [ $? -eq 0 ]; then ok "report metadata/log/state JSON ($backend)"; else bad "report metadata/log/state JSON ($backend)"; fi

    run_expect_ok "report without screenshot ($backend)" "$exe" report "$W/b2" ui_settings 1.0.0 "$backend" linux-x86_64 ""

    # Deliberate real signal crash.
    set +e
    "$exe" crash-segv "$W/bundles" ui_chat 2.1.0 "$backend" linux-x86_64 "$W/shot.png" >"$TMP/crash_($backend).out" 2>&1
    local rc=$?
    set -e
    if [ "$rc" -eq 139 ]; then ok "SIGSEGV exit status ($backend)"; else bad "SIGSEGV exit status ($backend): $rc"; fi
    local crash_dir
    crash_dir="$(find "$W/bundles" -maxdepth 1 -type d -name 'crash-*' | head -1)"
    if [ -n "$crash_dir" ]; then ok "crash bundle directory ($backend)"; else bad "crash bundle directory ($backend)"; fi
    for f in metadata.json backtrace.txt logs.txt state.json README.txt screenshot.png; do
        if [ -s "$crash_dir/$f" ]; then ok "crash $f non-empty ($backend)"; else bad "crash $f non-empty ($backend)"; fi
    done
    python3 - "$crash_dir" <<'PY'
import json, sys
p = sys.argv[1]
m = json.load(open(p + '/metadata.json', encoding='utf-8'))
assert m['kind'] == 'crash'
assert m['app_id'] == 'ui_chat'
assert m['version'] == '2.1.0'
assert m['pid'] > 0
assert m['timestamp_unix'] > 0
assert m['signal'] == 11
bt = open(p + '/backtrace.txt', encoding='utf-8').read()
assert 'frames (raw return addresses):' in bt
assert '[0] 0x' in bt
assert 'crash probe about to raise signal' in open(p + '/logs.txt', encoding='utf-8').read()
assert json.load(open(p + '/state.json', encoding='utf-8'))['screen'] == 'crash-probe'
PY
    if [ $? -eq 0 ]; then ok "crash metadata/backtrace/log/state ($backend)"; else bad "crash metadata/backtrace/log/state ($backend)"; fi

    # The same handler covers SIGFPE and SIGILL; each gets its own real bundle.
    local spec mode sig expected root dir rc2
    for spec in "crash-fpe:8:136" "crash-ill:4:132"; do
        IFS=':' read -r mode sig expected <<<"$spec"
        root="$W/bundles-$mode"
        set +e
        "$exe" "$mode" "$root" ui_chat 2.1.0 "$backend" linux-x86_64 "" >"$TMP/$mode-($backend).out" 2>&1
        rc2=$?
        set -e
        if [ "$rc2" -eq "$expected" ]; then ok "$mode exit status ($backend)"; else bad "$mode exit status ($backend): $rc2"; fi
        dir="$(find "$root" -maxdepth 1 -type d -name 'crash-*' | head -1)"
        if [ -s "$dir/metadata.json" ] && [ -s "$dir/backtrace.txt" ]; then ok "$mode bundle files ($backend)"; else bad "$mode bundle files ($backend)"; fi
        if python3 - "$dir" "$sig" <<'PYFPE'
import json, sys
m = json.load(open(sys.argv[1] + '/metadata.json', encoding='utf-8'))
assert m['kind'] == 'crash'
assert m['signal'] == int(sys.argv[2])
assert m['pid'] > 0
assert m['timestamp_unix'] > 0
PYFPE
        then ok "$mode metadata signal ($backend)"; else bad "$mode metadata signal ($backend)"; fi
    done
}

asan_tests() {
    local exe="$TMP/update_feed_probe_asan" dex="$TMP/diagnostics_probe_asan"
    local W="$TMP/asan"; mkdir -p "$W"
    local pub manifest
    if ! build_app llvm "$ROOT/lang/tests/update_feed/chemical.mod" "$exe" --sanitize=address; then
        note "BLOCKED ASAN update probe build"; return
    fi
    if ! build_app llvm "$ROOT/lang/tests/diagnostics/chemical.mod" "$dex" --sanitize=address; then
        note "BLOCKED ASAN diagnostics probe build"; return
    fi
    pub="$(gen_key "$W" feed)"
    printf 'asan payload\n' > "$W/payload.bin"
    local size sha; size="$(stat -c %s "$W/payload.bin")"; sha="$(sha256sum "$W/payload.bin" | cut -d' ' -f1)"
    manifest="$(make_manifest "$W" feed "file://$W/payload.bin" "$size" "$sha" "1.2.0" "1.0.0" "ui_settings" "stable" "asan")"
    if ASAN_OPTIONS=detect_leaks=1 "$exe" download "$manifest" "$pub" ui_settings stable 1.1.0 "$W/dl.bin" >"$LOGDIR/asan-update.log" 2>&1; then ok "ASAN update check/download"; else bad "ASAN update check/download"; fi
    if ASAN_OPTIONS=detect_leaks=1 "$dex" report "$W/b" ui_settings 1.0.0 llvm linux-x86_64 "" >"$LOGDIR/asan-diagnostics.log" 2>&1; then ok "ASAN non-crash report"; else bad "ASAN non-crash report"; fi
    if grep -Eq "ERROR: AddressSanitizer|runtime error:" "$LOGDIR/asan-update.log" "$LOGDIR/asan-diagnostics.log"; then bad "ASAN clean logs"; else ok "ASAN clean logs"; fi
    note "ASAN crash-signal path is intentionally not exercised: ASan owns SIGSEGV and would replace the diagnostics handler"
}

size_report() {
    local out="$LOGDIR/sizes.txt"
    : > "$out"
    for backend in tcc llvm; do
        if [ "$BACKEND" != "both" ] && [ "$BACKEND" != "$backend" ]; then continue; fi
        local cc; cc="$(compiler_for "$backend")"
        local exe="$TMP/size-$backend"
        build_app "$backend" "$ROOT/lang/tests/update_feed/chemical.mod" "$exe"
        strip "$exe" 2>/dev/null || true
        printf '%s update_feed_probe bytes=%s\n' "$backend" "$(stat -c %s "$exe")" >> "$out"
        local dex="$TMP/size-diag-$backend"
        build_app "$backend" "$ROOT/lang/tests/diagnostics/chemical.mod" "$dex"
        strip "$dex" 2>/dev/null || true
        printf '%s diagnostics_probe bytes=%s\n' "$backend" "$(stat -c %s "$dex")" >> "$out"
    done
    cat "$out"
}

note "P8.2b: backend=$BACKEND openssl=$(openssl version)"
if [ "$BACKEND" = "tcc" ] || [ "$BACKEND" = "both" ]; then
    build_app tcc "$ROOT/lang/tests/update_feed/chemical.mod" "$TMP/update_feed_probe_tcc"
    build_app tcc "$ROOT/lang/tests/diagnostics/chemical.mod" "$TMP/diagnostics_probe_tcc"
    update_tests tcc "$TMP/update_feed_probe_tcc"
    diag_tests tcc "$TMP/diagnostics_probe_tcc"
fi
if [ "$BACKEND" = "llvm" ] || [ "$BACKEND" = "both" ]; then
    build_app llvm "$ROOT/lang/tests/update_feed/chemical.mod" "$TMP/update_feed_probe_llvm"
    build_app llvm "$ROOT/lang/tests/diagnostics/chemical.mod" "$TMP/diagnostics_probe_llvm"
    update_tests llvm "$TMP/update_feed_probe_llvm"
    diag_tests llvm "$TMP/diagnostics_probe_llvm"
fi
if [ "$ASAN" = "1" ]; then asan_tests; fi
size_report

note "----------------------------------------"
note "P8.2b PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
