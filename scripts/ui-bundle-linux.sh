#!/usr/bin/env bash
# P8.2a Linux bundles for the four UI example apps.
#
# Produces, per app:
#   - a relocatable .tar.gz containing usr/{bin,lib,share}
#   - a real .deb built with dpkg-deb
#
# Staged layout (deterministic):
#   usr/bin/chemical-ui-<app>                          launcher (sets asset root)
#   usr/lib/chemical-ui/<module>/<module>_app          native binary
#   usr/share/chemical-ui/<module>/assets/             manifest + assets
#   usr/share/icons/hicolor/256x256/apps/<app>.png     icon
#   usr/share/applications/chemical-ui-<app>.desktop   desktop entry
#   usr/share/doc/chemical-ui-<app>/{LICENSE,README.md,copyright}
#
# No AppImage claim. No root/sudo. No developer/build paths are copied into a
# bundle: the launcher resolves the install prefix from its own path at runtime.
#
# Exit codes: 0 success, 1 build/package failure, 2 usage error.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TCC="${TCC_COMPILER:-$ROOT/cmake-build-debug/TCCCompiler}"
OUT_DIR="$ROOT/out/ui-bundles"
CACHE_DIR="$ROOT/out/ui-bundles/build"
VERSION="${CHEMICAL_UI_BUNDLE_VERSION:-0.6.0}"
NO_BUILD=0
declare -a REQUESTED=()
declare -a APPS=()

usage() {
    cat <<'EOF'
Usage: scripts/ui-bundle-linux.sh [options]

  --app NAME         Bundle one app: settings | dashboard | chat | media
  --all              Bundle all four apps (default when --app is omitted)
  --no-build         Reuse cached TCC binaries (do not invoke TCCCompiler)
  --out DIR          Artifact/stage directory (default: out/ui-bundles)
  --help             Show this help

Outputs <out>/chemical-ui-<app>_<version>_<arch>.deb and
        <out>/chemical-ui-<app>-<version>-linux-<arch>.tar.gz
EOF
}

die() { echo "ui-bundle-linux: error: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --app) shift; [ $# -gt 0 ] || { echo "ui-bundle-linux: --app needs a value" >&2; exit 2; }; REQUESTED+=("$1") ;;
        --app=*) REQUESTED+=("${1#*=}") ;;
        --all) REQUESTED+=("all") ;;
        --no-build) NO_BUILD=1 ;;
        --out) shift; [ $# -gt 0 ] || { echo "ui-bundle-linux: --out needs a path" >&2; exit 2; }; OUT_DIR="$1" ;;
        --out=*) OUT_DIR="${1#*=}" ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-bundle-linux: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ "${#REQUESTED[@]}" -eq 0 ]; then
    REQUESTED=("all")
fi

for req in "${REQUESTED[@]}"; do
    case "$req" in
        all)
            for a in settings dashboard chat media; do
                case " ${APPS[*]-} " in *" $a "*) ;; *) APPS+=("$a") ;; esac
            done
            ;;
        settings|dashboard|chat|media)
            case " ${APPS[*]-} " in *" $req "*) ;; *) APPS+=("$req") ;; esac
            ;;
        *) die "unknown app '$req' (expected settings, dashboard, chat, media, or all)" ;;
    esac
done

app_field() { # app_field <app> <field>
    case "$1" in
        settings)
            case "$2" in
                module) echo ui_settings ;;
                appname) echo settings ;;
                pkg) echo chemical-ui-settings ;;
                display) echo "Chemical UI Settings" ;;
                generic) echo "Settings" ;;
                comment) echo "Example Settings application built with Chemical UI" ;;
                categories) echo "Settings;" ;;
                screenshot) echo "lang/examples/ui_settings/screenshots/profile_light.png" ;;
                pkgdir) echo ui_settings ;;
            esac ;;
        dashboard)
            case "$2" in
                module) echo ui_dashboard ;;
                appname) echo dashboard ;;
                pkg) echo chemical-ui-dashboard ;;
                display) echo "Chemical UI Analytics Dashboard" ;;
                generic) echo "Analytics Dashboard" ;;
                comment) echo "Example analytics dashboard built with Chemical UI" ;;
                categories) echo "Office;" ;;
                screenshot) echo "lang/examples/ui_dashboard/screenshots/overview_light.png" ;;
                pkgdir) echo ui_dashboard ;;
            esac ;;
        chat)
            case "$2" in
                module) echo ui_chat ;;
                appname) echo chat ;;
                pkg) echo chemical-ui-chat ;;
                display) echo "Chemical UI Chat" ;;
                generic) echo "Chat" ;;
                comment) echo "Example chat application built with Chemical UI" ;;
                categories) echo "Network;" ;;
                screenshot) echo "lang/examples/ui_chat/screenshots/conversation_light.png" ;;
                pkgdir) echo ui_chat ;;
            esac ;;
        media)
            case "$2" in
                module) echo ui_media ;;
                appname) echo media ;;
                pkg) echo chemical-ui-media ;;
                display) echo "Chemical UI Media Library" ;;
                generic) echo "Media Library" ;;
                comment) echo "Example local media library built with Chemical UI" ;;
                categories) echo "AudioVideo;Audio;" ;;
                screenshot) echo "lang/examples/ui_media/screenshots/library_light.png" ;;
                pkgdir) echo ui_media ;;
            esac ;;
    esac
}

[ -x "$TCC" ] || die "TCCCompiler not found or not executable: $TCC"
[ -f "$ROOT/LICENSE" ] || die "missing repository LICENSE"

ARCH="$(dpkg --print-architecture 2>/dev/null || true)"
[ -n "$ARCH" ] || die "dpkg --print-architecture returned no architecture"

OUT_DIR="$(mkdir -p "$OUT_DIR" && cd "$OUT_DIR" && pwd -P)"
CACHE_DIR="$(mkdir -p "$CACHE_DIR" && cd "$CACHE_DIR" && pwd -P)"
case "$OUT_DIR" in
    /|"$ROOT"|"$ROOT"/) die "--out must be a dedicated directory, not '$OUT_DIR'" ;;
esac
[ "$OUT_DIR" != "$CACHE_DIR" ] || die "--out must not be the build cache directory"

validate_manifest() { # validate_manifest <source_assets> <dest_assets> <module>
    python3 - "$1" "$2" "$3" <<'PY'
import hashlib, json, os, shutil, sys
src, dst, module = sys.argv[1:4]
manifest_path = os.path.join(src, "manifest.json")
if not os.path.isfile(manifest_path):
    print(f"ui-bundle-linux: error: missing asset manifest {manifest_path}", file=sys.stderr)
    sys.exit(1)
try:
    data = json.load(open(manifest_path, encoding="utf-8"))
except Exception as exc:
    print(f"ui-bundle-linux: error: invalid manifest {manifest_path}: {exc}", file=sys.stderr)
    sys.exit(1)
if data.get("schema") != 1:
    print("ui-bundle-linux: error: manifest schema must be 1", file=sys.stderr)
    sys.exit(1)
if data.get("app") != module:
    print(f"ui-bundle-linux: error: manifest app {data.get('app')!r} != {module!r}", file=sys.stderr)
    sys.exit(1)
assets = data.get("assets")
if not isinstance(assets, list):
    print("ui-bundle-linux: error: manifest assets must be a list", file=sys.stderr)
    sys.exit(1)
os.makedirs(dst, exist_ok=True)
seen = set()
count = 0
for entry in assets:
    if not isinstance(entry, dict):
        print("ui-bundle-linux: error: manifest asset entry is not an object", file=sys.stderr)
        sys.exit(1)
    name = entry.get("name")
    size = entry.get("size")
    digest = entry.get("sha256")
    if not isinstance(name, str) or not name or name.startswith(("/", "\\")):
        print(f"ui-bundle-linux: error: unsafe asset name {name!r}", file=sys.stderr)
        sys.exit(1)
    parts = name.split("/")
    if any(p in ("", ".", "..") for p in parts) or "\\" in name or "\0" in name:
        print(f"ui-bundle-linux: error: unsafe asset name {name!r}", file=sys.stderr)
        sys.exit(1)
    if name in seen:
        print(f"ui-bundle-linux: error: duplicate asset {name!r}", file=sys.stderr)
        sys.exit(1)
    seen.add(name)
    if not isinstance(size, int) or size < 0 or not isinstance(digest, str) or len(digest) != 64:
        print(f"ui-bundle-linux: error: bad manifest metadata for {name!r}", file=sys.stderr)
        sys.exit(1)
    source = os.path.join(src, name)
    if not os.path.isfile(source):
        print(f"ui-bundle-linux: error: manifest lists missing asset {source}", file=sys.stderr)
        sys.exit(1)
    payload = open(source, "rb").read()
    if len(payload) != size:
        print(f"ui-bundle-linux: error: size mismatch for {name}: {len(payload)} != {size}", file=sys.stderr)
        sys.exit(1)
    actual = hashlib.sha256(payload).hexdigest()
    if actual != digest:
        print(f"ui-bundle-linux: error: sha256 mismatch for {name}: {actual} != {digest}", file=sys.stderr)
        sys.exit(1)
    target = os.path.join(dst, *parts)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    shutil.copyfile(source, target)
    count += 1
shutil.copyfile(manifest_path, os.path.join(dst, "manifest.json"))
print(count)
PY
}

sanitize_binary_paths() { # sanitize_binary_paths <binary> <developer-root>
    python3 - "$1" "$2" <<'PY'
import os, sys
path, root = sys.argv[1], sys.argv[2]
raw = open(path, "rb").read()
needle = os.fsencode(root)
if needle not in raw:
    sys.exit(0)
# Same-length neutral prefix keeps every embedded C-string offset/length intact.
base = b"/opt/chemical-ui"
if len(base) > len(needle):
    base = b"/opt/chem"
replacement = base + b"_" * (len(needle) - len(base))
if len(replacement) != len(needle):
    print("ui-bundle-linux: error: could not build neutral path replacement", file=sys.stderr)
    sys.exit(1)
raw = raw.replace(needle, replacement)
open(path, "wb").write(raw)
PY
}

make_icon() { # make_icon <screenshot> <dest>
    python3 - "$1" "$2" <<'PY'
import os, shutil, sys
src, dst = sys.argv[1:3]
os.makedirs(os.path.dirname(dst), exist_ok=True)
try:
    from PIL import Image
    im = Image.open(src).convert("RGBA")
    w, h = im.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    im = im.crop((left, top, left + side, top + side)).resize((256, 256), Image.LANCZOS)
    im.save(dst, "PNG")
except Exception:
    # A real committed screenshot is still a valid icon if Pillow is absent.
    shutil.copyfile(src, dst)
PY
}

write_launcher() { # write_launcher <path> <module> <binary_name> <launcher>
    local path="$1" module="$2" binary_name="$3" launcher="$4"
    cat > "$path" <<LAUNCHER
#!/bin/sh
# Generated by scripts/ui-bundle-linux.sh. Resolves this install prefix at runtime.
set -eu
self="\$0"
case "\$self" in
    */*) ;;
    *) self="\$(command -v -- "\$self" 2>/dev/null || printf '%s' "\$self")" ;;
esac
if command -v readlink >/dev/null 2>&1; then
    resolved="\$(readlink -f -- "\$self" 2>/dev/null || true)"
    if [ -n "\${resolved:-}" ]; then self="\$resolved"; fi
fi
bindir="\$(CDPATH= cd -- "\$(dirname -- "\$self")" && pwd -P)"
prefix="\$(CDPATH= cd -- "\$bindir/../.." && pwd -P)"
assets="\$prefix/usr/share/chemical-ui/$module/assets"
binary="\$prefix/usr/lib/chemical-ui/$module/$binary_name"
if [ ! -x "\$binary" ]; then
    echo "$launcher: missing executable \$binary" >&2
    exit 127
fi
if [ ! -d "\$assets" ]; then
    echo "$launcher: missing asset directory \$assets" >&2
    exit 1
fi
export CHEMICAL_UI_ASSETS="\$assets"
unset CHEMICAL_UI_ASSETS_DEV || true
exec "\$binary" "\$@"
LAUNCHER
    chmod 0755 "$path"
}

bundle_one() {
    local app="$1"
    local module appname pkg display generic comment categories screenshot
    module="$(app_field "$app" module)"
    appname="$(app_field "$app" appname)"
    pkg="$(app_field "$app" pkg)"
    display="$(app_field "$app" display)"
    generic="$(app_field "$app" generic)"
    comment="$(app_field "$app" comment)"
    categories="$(app_field "$app" categories)"
    screenshot="$(app_field "$app" screenshot)"
    local launcher="chemical-ui-$app"
    local binary_name="${module}_app"
    local stage="$OUT_DIR/stage/$app"
    local cache="$CACHE_DIR/$app"
    local bin="$cache/$binary_name"
    local mod="$ROOT/lang/examples/$module/app/chemical.mod"
    local assets_src="$ROOT/lang/examples/$module/assets"
    local assets_dst="$stage/usr/share/chemical-ui/$module/assets"

    echo "ui-bundle-linux: [$app] staging $stage"
    rm -rf "$stage"
    mkdir -p "$stage/usr/bin" "$stage/usr/lib/chemical-ui/$module" \
        "$stage/usr/share/chemical-ui/$module" \
        "$stage/usr/share/icons/hicolor/256x256/apps" \
        "$stage/usr/share/applications" \
        "$stage/usr/share/doc/$pkg"

    if [ "$NO_BUILD" = "1" ]; then
        [ -x "$bin" ] || die "[$app] --no-build requested but cached binary is missing: $bin"
    else
        echo "ui-bundle-linux: [$app] building with $TCC"
        mkdir -p "$cache" "$CACHE_DIR/builddir/$app"
        "$TCC" "$mod" -o "$bin" --build-dir "$CACHE_DIR/builddir/$app" \
            --mode release_fast --no-cache >"$cache/build.log" 2>&1 \
            || die "[$app] TCC build failed; see $cache/build.log"
    fi
    [ -x "$bin" ] || die "[$app] build did not produce executable $bin"
    cp "$bin" "$stage/usr/lib/chemical-ui/$module/$binary_name"
    sanitize_binary_paths "$stage/usr/lib/chemical-ui/$module/$binary_name" "$ROOT" \
        || die "[$app] embedded source-path sanitization failed"
    if grep -RIl -- "$ROOT" "$stage/usr/share" >/tmp/ui-bundle-path-leaks.$$ 2>/dev/null; then
        cat /tmp/ui-bundle-path-leaks.$$ >&2
        rm -f /tmp/ui-bundle-path-leaks.$$
        die "[$app] staged share files contain developer absolute paths"
    fi
    rm -f /tmp/ui-bundle-path-leaks.$$

    local asset_count
    asset_count="$(validate_manifest "$assets_src" "$assets_dst" "$module")" \
        || die "[$app] asset manifest validation/staging failed"
    echo "ui-bundle-linux: [$app] assets=$asset_count"

    write_launcher "$stage/usr/bin/$launcher" "$module" "$binary_name" "$launcher"

    cat > "$stage/usr/share/applications/$launcher.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Version=1.5
Name=$display
GenericName=$generic
Comment=$comment
Exec=$launcher
TryExec=$launcher
Icon=$launcher
Terminal=false
Categories=$categories
StartupNotify=false
DESKTOP
    chmod 0644 "$stage/usr/share/applications/$launcher.desktop"
    if command -v desktop-file-validate >/dev/null 2>&1; then
        desktop-file-validate "$stage/usr/share/applications/$launcher.desktop" \
            || die "[$app] desktop-file-validate rejected $launcher.desktop"
    fi

    [ -f "$ROOT/$screenshot" ] || die "[$app] missing icon source $screenshot"
    make_icon "$ROOT/$screenshot" "$stage/usr/share/icons/hicolor/256x256/apps/$launcher.png" \
        || die "[$app] icon generation failed"

    cp "$ROOT/LICENSE" "$stage/usr/share/doc/$pkg/LICENSE"
    cp "$ROOT/lang/examples/$module/README.md" "$stage/usr/share/doc/$pkg/README.md"
    cat > "$stage/usr/share/doc/$pkg/copyright" <<COPYRIGHT
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: chemical
Files: *
Copyright: Chemical contributors
License: see LICENSE in this directory
COPYRIGHT

    local tar="$OUT_DIR/chemical-ui-$app-$VERSION-linux-$ARCH.tar.gz"
    rm -f "$tar"
    tar --sort=name --mtime='UTC 1970-01-01' --owner=0 --group=0 --numeric-owner \
        --format=gnu -C "$stage" -czf "$tar" usr

    mkdir -p "$stage/DEBIAN"
    cat > "$stage/DEBIAN/control" <<CONTROL
Package: $pkg
Version: $VERSION
Section: graphics
Priority: optional
Architecture: $ARCH
Maintainer: Chemical UI Examples <noreply@chemical-lang.org>
Depends: libc6, libgtk-3-0, libnotify4
Description: $display
 $comment.
 .
 This package contains the example app, bundled assets, launcher, icon and
 desktop entry. It is a demonstration build, not a production media/chat tool.
CONTROL
    chmod 0644 "$stage/DEBIAN/control"
    local deb="$OUT_DIR/${pkg}_${VERSION}_${ARCH}.deb"
    rm -f "$deb"
    dpkg-deb --build --root-owner-group "$stage" "$deb" >/dev/null \
        || die "[$app] dpkg-deb failed"
    rm -rf "$stage/DEBIAN"

    local deb_size tar_size
    deb_size="$(stat -c '%s' "$deb")"
    tar_size="$(stat -c '%s' "$tar")"
    echo "ui-bundle-linux: [$app] deb=$deb ($deb_size bytes)"
    echo "ui-bundle-linux: [$app] tar=$tar ($tar_size bytes)"
}

for app in "${APPS[@]}"; do
    bundle_one "$app"
done

SUMS="$OUT_DIR/SHA256SUMS"
: > "$SUMS"
for app in "${APPS[@]}"; do
    pkg="$(app_field "$app" pkg)"
    for f in "$OUT_DIR/${pkg}_${VERSION}_${ARCH}.deb" \
             "$OUT_DIR/chemical-ui-$app-$VERSION-linux-$ARCH.tar.gz"; do
        [ -f "$f" ] || continue
        (cd "$OUT_DIR" && sha256sum "$(basename "$f")") >> "$SUMS"
    done
done
echo "ui-bundle-linux: wrote $SUMS"
