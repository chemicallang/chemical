#!/usr/bin/env bash
# P8.2a bundle acceptance test.
#
# Builds/stages/installs the four UI example bundles, then runs each installed
# app headlessly from a directory unrelated to the repository. Assertions:
#   - .tar.gz and .deb exist, deb control/contents are correct, no AppImage claim
#   - manifest sizes/sha256 match the installed assets
#   - launcher sets CHEMICAL_UI_ASSETS and resolves the install prefix
#   - the missing-asset path is typed (trace + placeholder) and does not crash
#   - no developer absolute path is present in the binary/staged files or run log
#
# Exit codes: 0 pass, 1 assertion/build failure, 2 usage error.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT/out/ui-bundles"
LOG_DIR="$ROOT/out/ui-bundle-test-logs"
NO_BUILD=0
KEEP=0
declare -a REQUESTED=()
declare -a APPS=()

usage() {
    cat <<'EOF'
Usage: scripts/ui-bundle-test.sh [options]

  --app NAME       Test one app: settings | dashboard | chat | media
  --all            Test all four apps (default)
  --no-build       Pass --no-build to ui-bundle-linux.sh
  --out DIR        Artifact directory (default: out/ui-bundles)
  --log-dir DIR    Write test logs here (default: out/ui-bundle-test-logs)
  --keep           Keep the temporary install/prefix directory
  --help           Show this help
EOF
}

die() { echo "ui-bundle-test: error: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --app) shift; [ $# -gt 0 ] || { echo "ui-bundle-test: --app needs a value" >&2; exit 2; }; REQUESTED+=("$1") ;;
        --app=*) REQUESTED+=("${1#*=}") ;;
        --all) REQUESTED+=("all") ;;
        --no-build) NO_BUILD=1 ;;
        --out) shift; [ $# -gt 0 ] || { echo "ui-bundle-test: --out needs a path" >&2; exit 2; }; OUT_DIR="$1" ;;
        --out=*) OUT_DIR="${1#*=}" ;;
        --log-dir) shift; [ $# -gt 0 ] || { echo "ui-bundle-test: --log-dir needs a path" >&2; exit 2; }; LOG_DIR="$1" ;;
        --log-dir=*) LOG_DIR="${1#*=}" ;;
        --keep) KEEP=1 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-bundle-test: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ "${#REQUESTED[@]}" -eq 0 ]; then REQUESTED=("all"); fi
for req in "${REQUESTED[@]}"; do
    case "$req" in
        all) for a in settings dashboard chat media; do
                case " ${APPS[*]-} " in *" $a "*) ;; *) APPS+=("$a") ;; esac
             done ;;
        settings|dashboard|chat|media)
             case " ${APPS[*]-} " in *" $req "*) ;; *) APPS+=("$req") ;; esac ;;
        *) die "unknown app '$req'" ;;
    esac
done

app_field() {
    case "$1" in
        settings) case "$2" in module) echo ui_settings;; pkg) echo chemical-ui-settings;; launcher) echo chemical-ui-settings;; expected_assets) echo 0;; esac ;;
        dashboard) case "$2" in module) echo ui_dashboard;; pkg) echo chemical-ui-dashboard;; launcher) echo chemical-ui-dashboard;; expected_assets) echo 0;; esac ;;
        chat) case "$2" in module) echo ui_chat;; pkg) echo chemical-ui-chat;; launcher) echo chemical-ui-chat;; expected_assets) echo 0;; esac ;;
        media) case "$2" in module) echo ui_media;; pkg) echo chemical-ui-media;; launcher) echo chemical-ui-media;; expected_assets) echo 6;; esac ;;
    esac
}

mkdir -p "$OUT_DIR" "$LOG_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd -P)"
LOG_DIR="$(mkdir -p "$LOG_DIR" && cd "$LOG_DIR" && pwd -P)"
VERSION="${CHEMICAL_UI_BUNDLE_VERSION:-0.6.0}"
ARCH="$(dpkg --print-architecture)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/chemical-ui-bundle-test.XXXXXX")"
cleanup() {
    if [ "$KEEP" = "1" ]; then
        echo "ui-bundle-test: kept temporary prefix at $WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

BUNDLE_ARGS=(--out "$OUT_DIR")
if [ "$NO_BUILD" = "1" ]; then BUNDLE_ARGS+=(--no-build); fi
for app in "${APPS[@]}"; do BUNDLE_ARGS+=(--app "$app"); done

echo "ui-bundle-test: building bundles"
"$ROOT/scripts/ui-bundle-linux.sh" "${BUNDLE_ARGS[@]}" | tee "$LOG_DIR/bundle-build.log"

cat > "$LOG_DIR/bundle-summary.txt" <<EOF
version=$VERSION
arch=$ARCH
out=$OUT_DIR
EOF

overall=0
APP_FAILED=0
APP_NOTE="-"
declare -a RESULTS=()

assert_ok() { # assert_ok <message>
    echo "ui-bundle-test: ok: $1"
}

fail_app() { # fail_app <app> <message>
    echo "ui-bundle-test: FAIL [$1] $2" >&2
    APP_FAILED=1
    APP_NOTE="$2"
    overall=1
}

run_app() { # run_app <app> <launcher> <cwd> <log> <env-trace>
    local launcher="$1" cwd="$2" log="$3" trace="$4"
    (
        cd "$cwd"
        if [ "$trace" = "1" ]; then export CHEMICAL_UI_ASSETS_TRACE=1; fi
        "$launcher" --ui-headless
    ) >"$log" 2>&1
}

validate_installed_manifest() { # validate_installed_manifest <assets-dir> <module> <expected>
    python3 - "$1" "$2" "$3" <<'PY'
import hashlib, json, os, sys
assets_dir, module, expected = sys.argv[1], sys.argv[2], int(sys.argv[3])
path = os.path.join(assets_dir, "manifest.json")
if not os.path.isfile(path):
    print(f"missing manifest {path}", file=sys.stderr)
    sys.exit(1)
data = json.load(open(path, encoding="utf-8"))
if data.get("schema") != 1 or data.get("app") != module:
    print("bad manifest schema/app", file=sys.stderr)
    sys.exit(1)
entries = data.get("assets")
if not isinstance(entries, list) or len(entries) != expected:
    print(f"expected {expected} assets, got {len(entries) if isinstance(entries, list) else 'non-list'}", file=sys.stderr)
    sys.exit(1)
seen = set()
for e in entries:
    name, size, digest = e.get("name"), e.get("size"), e.get("sha256")
    if name in seen or not isinstance(name, str) or name.startswith(("/", "\\")) or ".." in name.split("/"):
        print(f"bad asset name {name!r}", file=sys.stderr)
        sys.exit(1)
    seen.add(name)
    p = os.path.join(assets_dir, *name.split("/"))
    if not os.path.isfile(p):
        print(f"missing asset {p}", file=sys.stderr)
        sys.exit(1)
    raw = open(p, "rb").read()
    if len(raw) != size:
        print(f"size mismatch {name}", file=sys.stderr)
        sys.exit(1)
    if hashlib.sha256(raw).hexdigest() != digest:
        print(f"sha256 mismatch {name}", file=sys.stderr)
        sys.exit(1)
print(f"manifest-ok assets={len(entries)}")
PY
}

check_no_dev_paths() { # check_no_dev_paths <root> <label>
    local target="$1" label="$2" bad=0
    if grep -RIl -- "$ROOT" "$target" >"$WORK/leaks.txt" 2>/dev/null; then
        echo "ui-bundle-test: developer path in $label text files:" >&2
        cat "$WORK/leaks.txt" >&2
        bad=1
    fi
    while IFS= read -r -d '' f; do
        if strings "$f" | grep -qF -- "$ROOT"; then
            echo "ui-bundle-test: developer path in $label binary $f" >&2
            bad=1
        fi
    done < <(find "$target" -type f -print0)
    return "$bad"
}

for app in "${APPS[@]}"; do
    module="$(app_field "$app" module)"
    pkg="$(app_field "$app" pkg)"
    launcher_name="$(app_field "$app" launcher)"
    expected_assets="$(app_field "$app" expected_assets)"
    deb="$OUT_DIR/${pkg}_${VERSION}_${ARCH}.deb"
    tarball="$OUT_DIR/chemical-ui-$app-$VERSION-linux-$ARCH.tar.gz"
    app_log="$LOG_DIR/$app.log"
    : > "$app_log"
    APP_FAILED=0
    APP_NOTE="-"

    echo "ui-bundle-test: [$app] checking artifacts" | tee -a "$app_log"
    [ -s "$deb" ] || { fail_app "$app" "missing $deb"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    [ -s "$tarball" ] || { fail_app "$app" "missing $tarball"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }

    deb_size="$(stat -c '%s' "$deb")"
    tar_size="$(stat -c '%s' "$tarball")"
    echo "ui-bundle-test: [$app] deb=$deb_size tar=$tar_size" | tee -a "$app_log"
    {
        echo "deb=$(sha256sum "$deb" | awk '{print $1}') size=$deb_size"
        echo "tar=$(sha256sum "$tarball" | awk '{print $1}') size=$tar_size"
    } >> "$LOG_DIR/bundle-summary.txt"

    # Deb control and contents.
    dpkg-deb -I "$deb" > "$LOG_DIR/$app-deb-info.log"
    grep -q "^ Package: $pkg$" "$LOG_DIR/$app-deb-info.log" || { fail_app "$app" "deb Package mismatch"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    grep -q "^ Architecture: $ARCH$" "$LOG_DIR/$app-deb-info.log" || { fail_app "$app" "deb Architecture mismatch"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    grep -q '^ Depends: .*libgtk-3-0' "$LOG_DIR/$app-deb-info.log" || { fail_app "$app" "deb Depends missing libgtk-3-0"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    dpkg-deb -c "$deb" > "$LOG_DIR/$app-deb-contents.log"
    for want in \
        "./usr/bin/$launcher_name" \
        "./usr/lib/chemical-ui/$module/${module}_app" \
        "./usr/share/chemical-ui/$module/assets/manifest.json" \
        "./usr/share/applications/$launcher_name.desktop" \
        "./usr/share/icons/hicolor/256x256/apps/$launcher_name.png" \
        "./usr/share/doc/$pkg/LICENSE" \
        "./usr/share/doc/$pkg/README.md"; do
        grep -qF -- "$want" "$LOG_DIR/$app-deb-contents.log" || { fail_app "$app" "deb missing $want"; }
    done
    if grep -q 'AppImage' "$LOG_DIR/$app-deb-info.log" "$LOG_DIR/$app-deb-contents.log"; then
        fail_app "$app" "unexpected AppImage claim in deb metadata"
    fi

    # Portable tar must be relocatable and contain only relative usr paths.
    tar -tzf "$tarball" > "$LOG_DIR/$app-tar-contents.log"
    if grep -qE '^/|\.\./' "$LOG_DIR/$app-tar-contents.log"; then
        fail_app "$app" "tar contains absolute/escaping path"
    fi
    for want in \
        "usr/bin/$launcher_name" \
        "usr/lib/chemical-ui/$module/${module}_app" \
        "usr/share/chemical-ui/$module/assets/manifest.json" \
        "usr/share/applications/$launcher_name.desktop"; do
        grep -qxF -- "$want" "$LOG_DIR/$app-tar-contents.log" || { fail_app "$app" "tar missing $want"; }
    done

    # Install the .deb into a temporary, non-root prefix.
    prefix="$WORK/prefix/$app"
    mkdir -p "$prefix" "$WORK/cwd/$app"
    dpkg-deb -x "$deb" "$prefix"
    launcher="$prefix/usr/bin/$launcher_name"
    assets_dir="$prefix/usr/share/chemical-ui/$module/assets"
    binary="$prefix/usr/lib/chemical-ui/$module/${module}_app"
    [ -x "$launcher" ] || { fail_app "$app" "installed launcher not executable"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    [ -x "$binary" ] || { fail_app "$app" "installed binary not executable"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    [ -d "$assets_dir" ] || { fail_app "$app" "installed assets dir missing"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }

    grep -q 'CHEMICAL_UI_ASSETS' "$launcher" || fail_app "$app" "launcher does not set CHEMICAL_UI_ASSETS"
    if command -v desktop-file-validate >/dev/null 2>&1; then
        desktop-file-validate "$prefix/usr/share/applications/$launcher_name.desktop" \
            > "$LOG_DIR/$app-desktop-validate.log" 2>&1 \
            || fail_app "$app" "desktop-file-validate failed"
    else
        grep -q "^Exec=$launcher_name$" "$prefix/usr/share/applications/$launcher_name.desktop" \
            || fail_app "$app" "desktop Exec mismatch"
        grep -q "^Icon=$launcher_name$" "$prefix/usr/share/applications/$launcher_name.desktop" \
            || fail_app "$app" "desktop Icon mismatch"
    fi
    file "$prefix/usr/share/icons/hicolor/256x256/apps/$launcher_name.png" | grep -q 'PNG image data' \
        || fail_app "$app" "installed icon is not a PNG"

    manifest_out="$(validate_installed_manifest "$assets_dir" "$module" "$expected_assets" 2>&1)" \
        || { fail_app "$app" "$manifest_out"; RESULTS+=("$app|FAIL|$APP_NOTE"); continue; }
    echo "ui-bundle-test: [$app] $manifest_out" | tee -a "$app_log"

    check_no_dev_paths "$prefix" "installed-$app" || fail_app "$app" "developer path leaked into installed tree"

    # Run the installed launcher from a directory unrelated to the repository.
    if run_app "$launcher" "$WORK/cwd/$app" "$LOG_DIR/$app-installed-run.log" 1; then
        echo "ui-bundle-test: [$app] installed run rc=0" | tee -a "$app_log"
    else
        fail_app "$app" "installed headless run failed (see $LOG_DIR/$app-installed-run.log)"
    fi
    if grep -qF -- "$ROOT" "$LOG_DIR/$app-installed-run.log"; then
        fail_app "$app" "installed run log contains repository path"
    fi
    if [ "$app" = "media" ]; then
        grep -qF -- "$prefix/usr/share/chemical-ui/$module/assets" "$LOG_DIR/$app-installed-run.log" \
            || fail_app "$app" "installed run did not resolve assets under the install prefix"
        resolved="$(grep -c '^ui_assets: resolved ' "$LOG_DIR/$app-installed-run.log" || true)"
        [ "$resolved" -ge 6 ] || fail_app "$app" "expected >=6 resolved covers, got $resolved"
    fi

    # Relocated tar run.
    tar_prefix="$WORK/tar/$app"
    mkdir -p "$tar_prefix" "$WORK/tar-cwd/$app"
    tar -xzf "$tarball" -C "$tar_prefix"
    tar_launcher="$tar_prefix/usr/bin/$launcher_name"
    if run_app "$tar_launcher" "$WORK/tar-cwd/$app" "$LOG_DIR/$app-tar-run.log" 1; then
        echo "ui-bundle-test: [$app] tar run rc=0" | tee -a "$app_log"
    else
        fail_app "$app" "relocated tar run failed (see $LOG_DIR/$app-tar-run.log)"
    fi
    if [ "$app" = "media" ]; then
        grep -qF -- "$tar_prefix/usr/share/chemical-ui/$module/assets" "$LOG_DIR/$app-tar-run.log" \
            || fail_app "$app" "tar run did not resolve assets under the extracted prefix"
    fi

    # Missing asset must be a typed, visible fallback: no crash, trace line.
    if [ "$app" = "media" ]; then
        missing_prefix="$WORK/missing/$app"
        mkdir -p "$missing_prefix" "$WORK/missing-cwd/$app"
        dpkg-deb -x "$deb" "$missing_prefix"
        rm -f "$missing_prefix/usr/share/chemical-ui/$module/assets/covers/cover_5.png"
        # Bypass the launcher's forced root so the env-root path is exercised too.
        if (
            cd "$WORK/missing-cwd/$app"
            CHEMICAL_UI_ASSETS="$missing_prefix/usr/share/chemical-ui/$module/assets" \
            CHEMICAL_UI_ASSETS_TRACE=1 \
            "$missing_prefix/usr/lib/chemical-ui/$module/${module}_app" --ui-headless
        ) > "$LOG_DIR/$app-missing-run.log" 2>&1; then
            grep -q '^ui_assets: missing ' "$LOG_DIR/$app-missing-run.log" \
                || fail_app "$app" "missing asset did not produce typed trace"
            grep -q 'covers/cover_5.png' "$LOG_DIR/$app-missing-run.log" \
                || fail_app "$app" "missing asset trace does not name cover_5.png"
        else
            fail_app "$app" "missing asset crashed the app (see $LOG_DIR/$app-missing-run.log)"
        fi
    fi

    if [ "$APP_FAILED" = "0" ]; then
        RESULTS+=("$app|PASS|-")
    else
        RESULTS+=("$app|FAIL|$APP_NOTE")
    fi
done

echo
printf 'APP       RESULT  NOTE\n'
printf -- '--------  ------  ----\n'
for r in "${RESULTS[@]}"; do
    IFS='|' read -r a s n <<< "$r"
    printf '%-8s  %-6s  %s\n' "$a" "$s" "$n"
done
echo "ui-bundle-test: logs in $LOG_DIR"
if [ "$overall" -ne 0 ]; then
    echo "ui-bundle-test: FAIL"
    exit 1
fi
echo "ui-bundle-test: PASS (${#APPS[@]} app(s))"
