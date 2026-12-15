#!/usr/bin/env bash
# Chemical-only UI audit gate (P9.8).
#
#   scripts/ui-chemical-only.sh              # scan this repository
#   scripts/ui-chemical-only.sh --self-test  # bad C/link-c fixture must fail
#   scripts/ui-chemical-only.sh --help
#
# First-party UI libraries and tests must be Chemical only. C/C++/Rust/JS/TS
# source shims and `link c` entries in UI modules are rejected. Research probes
# under lang/tests/ui_probe are explicitly excluded: they are throwaway compiler
# capability experiments, not library/test implementation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="scan"
while [ $# -gt 0 ]; do
    case "$1" in
        --self-test) MODE="self-test" ;;
        --help|-h)
            echo "Usage: scripts/ui-chemical-only.sh [--self-test]"
            echo "Rejects non-Chemical UI library/test source files and link c entries."
            exit 0
            ;;
        *) echo "ui-chemical-only: unknown argument '$1'" >&2; exit 2 ;;
    esac
    shift
done

scan_root() {
    local root="$1"
    local rc=0
    local roots=()
    local d
    while IFS= read -r d; do
        [ -n "$d" ] && roots+=("$d")
    done < <(find "$root/lang/libs" -maxdepth 1 -type d -name 'ui*' 2>/dev/null | sort)
    [ -d "$root/lang/tests/ui" ] && roots+=("$root/lang/tests/ui")
    [ -d "$root/lang/examples" ] && roots+=("$root/lang/examples")
    local scanned="${#roots[@]}"
    local forbidden=0
    local links=0

    if [ "$scanned" -gt 0 ]; then
        local f
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            echo "ui-chemical-only: forbidden non-Chemical source: ${f#$root/}" >&2
            forbidden=$((forbidden + 1))
        done < <(
            find "${roots[@]}" \
                \( -type d -name build -o -type d -name .git \) -prune -o \
                -type f \( \
                    -name '*.c' -o -name '*.cc' -o -name '*.cpp' -o -name '*.cxx' -o \
                    -name '*.h' -o -name '*.hh' -o -name '*.hpp' -o -name '*.hxx' -o \
                    -name '*.m' -o -name '*.mm' -o -name '*.rs' -o -name '*.go' -o \
                    -name '*.java' -o -name '*.kt' -o -name '*.swift' -o -name '*.cs' -o \
                    -name '*.rb' -o -name '*.py' -o -name '*.js' -o -name '*.mjs' -o \
                    -name '*.cjs' -o -name '*.ts' -o -name '*.tsx' -o -name '*.jsx' -o \
                    -name '*.lua' -o -name '*.zig' -o -name '*.nim' -o -name '*.d' \
                \) -print 2>/dev/null | sort
        )

        while IFS= read -r f; do
            [ -n "$f" ] || continue
            local line
            line="$(grep -n -m1 -E '^[[:space:]]*link c([[:space:]]|$)' "$f" 2>/dev/null || true)"
            if [ -n "$line" ]; then
                echo "ui-chemical-only: forbidden link c in ${f#$root/}:$line" >&2
                links=$((links + 1))
            fi
        done < <(find "${roots[@]}" \
                    \( -type d -name build -o -type d -name .git \) -prune -o \
                    -type f -name 'chemical.mod' -print 2>/dev/null | sort)
    fi

    if [ "$forbidden" -ne 0 ] || [ "$links" -ne 0 ]; then
        echo "ui-chemical-only: FAIL ($forbidden forbidden source file(s), $links link c entr$([ "$links" -eq 1 ] && echo y || echo ies))" >&2
        rc=1
    else
        echo "ui-chemical-only: PASS ($scanned UI source tree(s), 0 forbidden source files, 0 link c entries; research probes lang/tests/ui_probe excluded)"
    fi
    return "$rc"
}

if [ "$MODE" = "self-test" ]; then
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/ui-chemical-only.XXXXXX")"
    trap 'rm -rf "$tmp"' EXIT
    mkdir -p "$tmp/lang/libs/ui/src" "$tmp/lang/tests/ui" "$tmp/lang/examples/demo"
    printf 'library ui\nsource "src"\nimport std\n' > "$tmp/lang/libs/ui/chemical.mod"
    printf 'public func ok() : int { return 0 }\n' > "$tmp/lang/libs/ui/src/main.ch"
    printf 'root = true\n' > "$tmp/lang/tests/ui/chemical.mod"
    printf 'public func main() : int { return 0 }\n' > "$tmp/lang/examples/demo/main.ch"
    if ! scan_root "$tmp" >/dev/null 2>&1; then
        echo "ui-chemical-only: self-test FAIL: clean fixture was rejected" >&2
        exit 1
    fi
    printf 'int bad(void) { return 0; }\n' > "$tmp/lang/libs/ui/src/bad.c"
    if scan_root "$tmp" >/dev/null 2>&1; then
        echo "ui-chemical-only: self-test FAIL: .c fixture was accepted" >&2
        exit 1
    fi
    rm "$tmp/lang/libs/ui/src/bad.c"
    printf 'library ui\nsource "src"\nlink c "src/bad.c"\n' > "$tmp/lang/libs/ui/chemical.mod"
    if scan_root "$tmp" >/dev/null 2>&1; then
        echo "ui-chemical-only: self-test FAIL: link c fixture was accepted" >&2
        exit 1
    fi
    printf 'library ui\nsource "src"\n' > "$tmp/lang/libs/ui/chemical.mod"
    printf 'console.log(1)\n' > "$tmp/lang/tests/ui/bad.js"
    if scan_root "$tmp" >/dev/null 2>&1; then
        echo "ui-chemical-only: self-test FAIL: .js fixture was accepted" >&2
        exit 1
    fi
    echo "ui-chemical-only: self-test PASS (clean accepted, .c rejected, link c rejected, .js rejected)"
    exit 0
fi

scan_root "$ROOT"
