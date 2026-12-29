#!/usr/bin/env bash
# Phase 2 public-API audit. Reports ordinary public raw-pointer surfaces and
# public unsafe functions across the explicit reviewed scope manifest
# (lang/docs/safety-sharpen/API_SCOPE.tsv, all 93 lang/libs packages).
# Legacy raw-buffer APIs are listed so migrations are visible; the reviewed
# allowlists live in lang/docs/safety-sharpen/API_ALLOWLIST.md and
# API_SAFE_NAMED_ALLOWLIST.tsv.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT/lang/docs/safety-sharpen/API_SCOPE.tsv"
ALLOW_FILE="$ROOT/lang/docs/safety-sharpen/API_SAFE_NAMED_ALLOWLIST.tsv"
[ -f "$MANIFEST" ] || { echo "error: missing API scope manifest: $MANIFEST" >&2; exit 2; }
[ -f "$ALLOW_FILE" ] || { echo "error: missing SAFE_NAMED allowlist: $ALLOW_FILE" >&2; exit 2; }

LIBS=()
declare -A seen_lib=()
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    IFS=$'\t' read -r lib tier notes <<< "$line"
    if [ -z "$lib" ] || [ -z "$tier" ] || [ -z "$notes" ]; then
        echo "error: malformed manifest row: $line" >&2
        exit 2
    fi
    if [ -n "${seen_lib[$lib]:-}" ]; then
        echo "error: duplicate manifest library: $lib" >&2
        exit 2
    fi
    seen_lib[$lib]=1
    LIBS+=("$lib")
done < "$MANIFEST"
if [ ${#LIBS[@]} -eq 0 ]; then
    echo "error: API scope manifest is empty" >&2
    exit 2
fi
for lib in "${LIBS[@]}"; do
    if [ ! -d "$ROOT/lang/libs/$lib" ]; then
        echo "error: manifest names missing library directory: $lib" >&2
        exit 2
    fi
done
for dir in "$ROOT"/lang/libs/*; do
    [ -d "$dir" ] || continue
    lib="${dir##*/}"
    if [ -z "${seen_lib[$lib]:-}" ]; then
        echo "error: library directory missing from API scope manifest: $lib" >&2
        exit 2
    fi
done

allow_rows="$(awk -F '\t' '!/^[ \t]*(#|$)/ { if (NF < 3 || $1 == "" || $2 == "") bad = 1; n++ } END { if (bad) exit 1; print n + 0 }' "$ALLOW_FILE")" || {
    echo "error: malformed SAFE_NAMED allowlist: $ALLOW_FILE" >&2
    exit 2
}
if [ "$allow_rows" -ne 2 ]; then
    echo "error: SAFE_NAMED allowlist must contain exactly 2 reviewed names (found $allow_rows)" >&2
    exit 2
fi

printf '%-14s %8s %12s %8s %10s\n' LIB RAW_PUBLIC RAW_NONRAW UNSAFE_PUBLIC SAFE_NAMED
total_safe_named=0
total_allowed=0
nonzero_nonraw=""
for lib in "${LIBS[@]}"; do
    dir="$ROOT/lang/libs/$lib"
    files=()
    while IFS= read -r -d '' f; do
        files+=("$f")
    done < <(find "$dir" -name '*.ch' -type f -print0 2>/dev/null)
    [ ${#files[@]} -gt 0 ] || continue
    # RAW_NONRAW counts public raw-pointer functions declared outside a
    # `raw`/`ffi`/`sys` namespace. That number is the safe-surface gate; the
    # RAW_PUBLIC total also counts reviewed `::raw` migration surface.
    counts="$(awk -v lib="$lib" -v root="$ROOT" -v allowfile="$ALLOW_FILE" '
        BEGIN {
          sq = sprintf("%c", 39); dq = sprintf("%c", 34); bs = sprintf("%c", 92)
          while ((getline line < allowfile) > 0) {
            if (line ~ /^[ \t]*(#|$)/) continue
            split(line, parts, "\t")
            if (parts[1] != "" && parts[2] != "") allowed[parts[1] ":" parts[2]] = 1
          }
          close(allowfile)
        }
        FNR == 1 { depth = 0; rawdepth = -1; incomment = 0 }
        {
          code = ""
          instring = 0
          n = length($0)
          for (i = 1; i <= n; i++) {
            c = substr($0, i, 1)
            if (incomment) {
              if (c == "*" && substr($0, i + 1, 1) == "/") { incomment = 0; i++ }
              continue
            }
            if (instring) {
              if (c == bs) { i++; continue }
              if (c == dq) { instring = 0 }
              continue
            }
            if (c == "/" && substr($0, i + 1, 1) == "/") { break }
            if (c == "/" && substr($0, i + 1, 1) == "*") { incomment = 1; i++; continue }
            if (c == dq) { instring = 1; continue }
            if (c == sq) {
              i++
              while (i <= n) {
                cc = substr($0, i, 1)
                if (cc == bs) { i += 2; continue }
                if (cc == sq) { break }
                i++
              }
              continue
            }
            code = code c
          }
          if (code ~ /^[ \t]*(public[ \t]+)?namespace[ \t]+(raw|ffi|sys)[ \t]*\{/) { rawdepth = depth + 1 }
          israw = (rawdepth >= 0 && depth >= rawdepth)
          if (code ~ /^[ \t]*public[ \t]+(comptime[ \t]+)?(unsafe[ \t]+)?func/ && code ~ /\*/) {
            raw++
            if (israw) inside++; else outside++
          }
          if (code ~ /^[ \t]*public[ \t]+unsafe[ \t]+(func|struct|type|variant|interface)/) unsafe++
          if (code ~ /^[ \t]*public[ \t]+(unsafe[ \t]+)?func[ \t]+/ &&
              (code ~ /func[ \t]+[A-Za-z0-9_]*_safe[ \t]*\(/ || code ~ /func[ \t]+safe_[A-Za-z0-9_]*[ \t]*\(/)) {
            tmp = code
            sub(/^[ \t]*public[ \t]+(unsafe[ \t]+)?func[ \t]+/, "", tmp)
            sub(/[ \t]*\(.*$/, "", tmp)
            rel = FILENAME
            if (substr(rel, 1, length(root) + 1) == root "/") rel = substr(rel, length(root) + 2)
            key = rel ":" tmp
            if (key in allowed) { allowseen++ }
            else {
              safenamed++
              print "error: " rel ":" FNR ": public API name '" tmp "' carries a 'safe' qualifier and is not in the reviewed allowlist" > "/dev/stderr"
            }
          }
          o = gsub(/\{/, "{", code); cl = gsub(/\}/, "}", code)
          depth += o - cl
          if (rawdepth >= 0 && depth < rawdepth) rawdepth = -1
        }
        END { printf "%d %d %d %d %d\n", raw+0, outside+0, unsafe+0, safenamed+0, allowseen+0 }
      ' "${files[@]}")"
    set -- $counts
    printf '%-14s %8s %12s %8s %10s\n' "$lib" "$1" "$2" "$3" "$4"
    total_safe_named=$((total_safe_named + $4))
    total_allowed=$((total_allowed + $5))
    if [ "$2" -gt 0 ]; then
        nonzero_nonraw="$nonzero_nonraw $lib($2)"
    fi
done

echo
echo "API audit scope: ${#LIBS[@]} libraries (lang/docs/safety-sharpen/API_SCOPE.tsv)"
echo "RAW_NONRAW is the naming gate (reviewed allowlist: API_ALLOWLIST.md)."
if [ -n "$nonzero_nonraw" ]; then
    echo "reviewed non-raw raw-pointer surface:$nonzero_nonraw"
fi
# Safe-by-default convention: the plain name is safe; no `*_safe`/`safe_*` API.
# Exact reviewed predicate names live in API_SAFE_NAMED_ALLOWLIST.tsv.
if [ "$total_safe_named" -ne 0 ]; then
    echo "error: $total_safe_named public API name(s) still carry a 'safe' qualifier;" >&2
    echo "       rename the API so the plain name is the safe one (see AGENTS.md)." >&2
    exit 1
fi
if [ "$total_allowed" -ne "$allow_rows" ]; then
    echo "error: SAFE_NAMED allowlist expected $allow_rows reviewed declaration(s), observed $total_allowed;" >&2
    echo "       update API_SAFE_NAMED_ALLOWLIST.tsv after review." >&2
    exit 1
fi
echo "SAFE_NAMED total: 0 (safe is the default name; reviewed predicates allowlisted: $total_allowed)"
# The soundness gate (parameters only, multi-line aware): accepting a raw
# pointer asserts caller-verified validity, so the declaration must be
# `unsafe func`. A safe-callable raw API lets safe code reach undefined
# behaviour through a caller-supplied length.
python3 "$ROOT/scripts/safety-raw-surface-audit.py" || exit 1
