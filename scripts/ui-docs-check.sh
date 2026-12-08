#!/usr/bin/env bash
# P7.7 docs framework checks: relative links, anchors, chapter/TOC integrity,
# component-gallery coverage, referenced command paths, and optional full gates.
#
#   scripts/ui-docs-check.sh                 # links + anchors + commands
#   scripts/ui-docs-check.sh --run-commands  # also run safe --help commands
#   scripts/ui-docs-check.sh --full          # + catalog/API/lint/verify
#   scripts/ui-docs-check.sh --hello         # + build/run the book hello app
#
# No network access. Exit codes: 0 pass, 1 check failure, 2 usage,
# 3 blocked (compiler/display/runtime missing for the optional --hello build).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_COMMANDS=0
FULL=0
HELLO=0

usage() {
    cat <<'EOF'
Usage: scripts/ui-docs-check.sh [options]

  --run-commands   Run safe --help commands referenced by the book
  --full           Run catalog --check, API index --check, ui_lint, and
                   ui-verify --self-test after the docs checks
  --hello          Build/run lang/docs/ui/book/examples/hello on TCC and LLVM
  --help           Show this help

Checks: relative file links, heading anchors, book chapter/TOC presence,
all 73 catalog component pages linked from the gallery, and referenced
scripts/compiler paths existing. No static-site generator is required.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --run-commands) RUN_COMMANDS=1 ;;
        --full) FULL=1 ;;
        --hello) HELLO=1 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "ui-docs-check: unknown argument '$1'" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

cd "$ROOT"

python3 - "$ROOT" "$RUN_COMMANDS" <<'PY'
import json
import os
import re
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
run_commands = sys.argv[2] == "1"
book = root / "lang/docs/ui/book"
errors = []
checked_links = 0
checked_files = 0

# Markdown files that participate in link checking.
md_files = [
    book / "README.md",
    book / "01-getting-started.md",
    book / "02-architecture.md",
    book / "03-component-gallery.md",
    book / "04-cookbook.md",
    book / "05-debugging.md",
    book / "06-agent-guide.md",
    book / "07-migration-versioning.md",
    book / "08-release-checklist.md",
    book / "examples/hello/README.md",
    root / "README.md",
    root / "lang/docs/ui/README.md",
    root / "lang/examples/README.md",
]

required_chapters = [
    "01-getting-started.md",
    "02-architecture.md",
    "03-component-gallery.md",
    "04-cookbook.md",
    "05-debugging.md",
    "06-agent-guide.md",
    "07-migration-versioning.md",
    "08-release-checklist.md",
]

for name in required_chapters:
    path = book / name
    if not path.is_file():
        errors.append(f"missing chapter {path.relative_to(root)}")
        continue
    first = path.read_text(encoding="utf-8").splitlines()[0] if path.stat().st_size else ""
    if not first.startswith("# "):
        errors.append(f"{path.relative_to(root)}: first line is not a level-1 heading")

# README TOC must link every chapter.
readme = (book / "README.md").read_text(encoding="utf-8")
for name in required_chapters:
    if f"]({name})" not in readme:
        errors.append(f"book/README.md TOC does not link {name}")

def slugify(text):
    text = text.strip()
    text = re.sub(r"`([^`]*)`", r"\1", text)
    text = re.sub(r"<[^>]+>", "", text)
    text = text.lower()
    text = re.sub(r"[^\w\s-]", "", text, flags=re.UNICODE)
    text = re.sub(r"\s+", "-", text)
    return text.strip("-")

def anchors_for(path):
    seen = {}
    out = set()
    in_code = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        m = re.match(r"^(#{1,6})\s+(.*?)\s*#*\s*$", line)
        if m:
            base = slugify(m.group(2))
            count = seen.get(base, 0)
            out.add(base if count == 0 else f"{base}-{count}")
            seen[base] = count + 1
    return out

link_re = re.compile(r"(!?)\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")

for md in md_files:
    if not md.is_file():
        errors.append(f"missing checked file {md.relative_to(root)}")
        continue
    checked_files += 1
    text = md.read_text(encoding="utf-8")
    in_code = False
    for lineno, line in enumerate(text.splitlines(), 1):
        if line.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        for _, target in link_re.findall(line):
            target = target.strip()
            if target.startswith("<") and target.endswith(">"):
                target = target[1:-1]
            if re.match(r"^(https?|mailto|tel|data):", target) or target.startswith("//"):
                continue
            if target.startswith("#"):
                anchor = target[1:]
                if anchor and anchor not in anchors_for(md):
                    errors.append(f"{md.relative_to(root)}:{lineno}: missing anchor #{anchor}")
                continue
            path_part, _, anchor = target.partition("#")
            if not path_part:
                continue
            dest = (md.parent / path_part).resolve()
            checked_links += 1
            if not dest.exists():
                errors.append(f"{md.relative_to(root)}:{lineno}: missing link target {target}")
                continue
            if anchor and dest.is_file() and dest.suffix == ".md":
                if anchor not in anchors_for(dest):
                    errors.append(f"{md.relative_to(root)}:{lineno}: missing anchor #{anchor} in {path_part}")

# All 73 generated catalog component pages must be reachable from the gallery.
catalog_path = root / "lang/docs/ui/catalog.json"
gallery = book / "03-component-gallery.md"
if not catalog_path.is_file():
    errors.append("missing lang/docs/ui/catalog.json")
elif not gallery.is_file():
    errors.append("missing gallery chapter")
else:
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    gallery_text = gallery.read_text(encoding="utf-8")
    gallery_links = set()
    for _, target in link_re.findall(gallery_text):
        if target.startswith("../components/") and target.endswith(".md"):
            resolved = (gallery.parent / target).resolve()
            if resolved.name != "README.md":
                gallery_links.add(resolved)
    docs = [(root / c["docs"]).resolve() for c in catalog if c.get("docs")]
    missing = [p for p in docs if p not in gallery_links]
    if missing:
        for p in missing[:10]:
            errors.append(f"gallery missing component page {p.relative_to(root)}")
        if len(missing) > 10:
            errors.append(f"gallery missing {len(missing) - 10} more component pages")
    if len(gallery_links) != len(docs):
        errors.append(f"gallery links {len(gallery_links)} component pages, catalog has {len(docs)}")
    if len(catalog) != 73:
        errors.append(f"catalog has {len(catalog)} components, expected 73 for v1 docs")

# Root README headline UI numbers must match the committed bench.json files.
root_readme = (root / "README.md").read_text(encoding="utf-8")
bench_apps = ["ui_settings", "ui_dashboard", "ui_chat", "ui_media"]
for app in bench_apps:
    bp = root / "lang/examples" / app / "bench.json"
    if not bp.is_file():
        errors.append(f"missing {bp.relative_to(root)}")
        continue
    d = json.loads(bp.read_text(encoding="utf-8"))
    for claim in (f"{d['binary_bytes']:,} B", f"{d['startup_ms']} ms", f"{d['rss_kb']:,} KB"):
        if claim not in root_readme:
            errors.append(f"README.md does not contain {app} {claim} from bench.json")

# Referenced repo paths in command examples must exist.
path_re = re.compile(r"(?<![\w./-])((?:scripts|cmake-build-debug|lang|compiler|\.agents)/[A-Za-z0-9_./-]+)")
seen_commands = set()
for md in md_files:
    if not md.is_file():
        continue
    for lineno, line in enumerate(md.read_text(encoding="utf-8").splitlines(), 1):
        for m in path_re.finditer(line):
            candidate = m.group(1).rstrip(".,;:)")
            # Ignore prose globs/placeholders and compiler build directories.
            if "<" in candidate or ">" in candidate or "*" in candidate:
                continue
            if candidate.startswith("lang/tests/ui/build/") or "/build/" in candidate:
                continue
            if candidate.startswith("lang/compiled/"):
                continue
            if candidate.startswith("cmake-build-debug/") and candidate.count("/") > 1:
                continue
            full = root / candidate
            if not full.exists():
                errors.append(f"{md.relative_to(root)}:{lineno}: referenced path missing: {candidate}")
            elif full.suffix in (".sh", ".py") and full.is_file():
                seen_commands.add(candidate)

if run_commands:
    safe = [
        "scripts/ui-test.sh",
        "scripts/ui-cli.sh",
        "scripts/ui-bundle-linux.sh",
        "scripts/ui-bundle-test.sh",
        "scripts/ui-a11y.sh",
        "scripts/ui-shot.sh",
        "scripts/ui-docs-check.sh",
        "scripts/ui-verify.sh",
    ]
    for script in safe:
        p = root / script
        if not p.is_file():
            errors.append(f"missing command {script}")
            continue
        r = subprocess.run([str(p), "--help"], cwd=root, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL)
        if r.returncode not in (0,):
            errors.append(f"{script} --help exited {r.returncode}")
    mcp = root / "scripts/ui-mcp.py"
    r = subprocess.run([sys.executable, str(mcp), "--help"], cwd=root,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if r.returncode != 0:
        errors.append(f"scripts/ui-mcp.py --help exited {r.returncode}")

if errors:
    for e in errors:
        print(f"ui-docs-check: {e}", file=sys.stderr)
    print(f"ui-docs-check: FAIL ({len(errors)} issues)", file=sys.stderr)
    sys.exit(1)
print(f"ui-docs-check: OK ({checked_files} files, {checked_links} links, "
      f"{len(seen_commands)} referenced command paths)")
PY

if [ "$FULL" = "1" ]; then
    echo "== ui-catalog --check =="
    scripts/ui-catalog.sh --check
    echo "== ui-api-index --check =="
    scripts/ui-api-index.sh --check
    echo "== ui-lint =="
    scripts/ui-lint.sh
    echo "== ui-verify --self-test =="
    scripts/ui-verify.sh --self-test
fi

if [ "$HELLO" = "1" ]; then
    TCC="$ROOT/cmake-build-debug/TCCCompiler"
    LLVM="$ROOT/cmake-build-debug/Compiler"
    MOD="$ROOT/lang/docs/ui/book/examples/hello/chemical.mod"
    for exe in "$TCC" "$LLVM"; do
        if [ ! -x "$exe" ]; then
            echo "ui-docs-check: BLOCKED: missing $exe (build the compiler first)" >&2
            exit 3
        fi
    done
    OUT="${TMPDIR:-/tmp}/ui-docs-hello"
    rm -rf "$OUT"
    mkdir -p "$OUT"
    echo "== hello TCC =="
    "$TCC" "$MOD" -o "$OUT/hello_tcc" --mode release_fast --no-cache \
        --build-dir "$OUT/build_tcc" >"$OUT/hello-tcc-build.log" 2>&1
    "$OUT/hello_tcc" --ui-headless >"$OUT/hello-tcc-run.log" 2>&1
    echo "== hello LLVM =="
    "$LLVM" "$MOD" -o "$OUT/hello_llvm" --mode release_fast --no-cache \
        --build-dir "$OUT/build_llvm" >"$OUT/hello-llvm-build.log" 2>&1
    "$OUT/hello_llvm" --ui-headless >"$OUT/hello-llvm-run.log" 2>&1
    echo "ui-docs-check: hello TCC+LLVM build/run OK ($OUT)"
fi

echo "ui-docs-check: PASS"
