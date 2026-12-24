#!/usr/bin/env python3
# Extract public declarations from API.md code fences into a stable JSON index.
#
# P0.3a is a scaffold: P0.2 refines the schema and gates removals/renames.
# Identical repeated declarations are recorded under `identical_duplicates`
# (API.md currently repeats UiCtx.set_text_scale); conflicting duplicates are
# fatal. Cross-platform Python port of scripts/ui-api-index.sh.
import difflib
import json
import re
import sys
from pathlib import Path

for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(newline="\n")
    except Exception:
        pass

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "lang/docs/ui/API.md"
BASELINE = ROOT / "lang/docs/ui/ui_api_index.json"
DEFAULT_OUT = ROOT / "lang/docs/ui/ui_api_index.json"

USAGE = """Usage: scripts/ui-api-index.sh [--out <path>] [--check] [--help]

Reads lang/docs/ui/API.md, extracts declarations from Chemical code fences, and
writes a stable sorted JSON index (default: lang/docs/ui/ui_api_index.json).
--check writes to a temp file and fails if the committed index differs (removed,
renamed, or changed signature/default). Exits 1 on a conflicting duplicate key.
"""


def main(argv):
    out_path = None
    check = False
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--out":
            if i + 1 >= len(argv):
                print("ui-api-index: --out needs a path", file=sys.stderr)
                return 2
            out_path = argv[i + 1]
            i += 2
            continue
        if a.startswith("--out="):
            out_path = a.split("=", 1)[1]
        elif a == "--check":
            check = True
        elif a in ("--help", "-h"):
            print(USAGE, end="")
            return 0
        else:
            print(f"ui-api-index: unknown argument '{a}'", file=sys.stderr)
            print(USAGE, end="", file=sys.stderr)
            return 2
        i += 1

    if not SRC.is_file():
        print(f"ui-api-index: missing {SRC}", file=sys.stderr)
        return 1

    # Universal newlines: API.md is read the same on Windows and Linux.
    lines = SRC.read_text(encoding="utf-8").splitlines()

    decl_re = re.compile(
        r'^\s*(?:public\s+)?(?:comptime\s+)?'
        r'(func|struct|interface|variant|union|enum|type|const|namespace)\b')
    name_re = re.compile(
        r'\b(?:func|struct|interface|variant|union|enum|type|const|namespace)\s+'
        r'(?:<[^>]*>\s*)?([A-Za-z_][A-Za-z0-9_]*)')

    def norm(text):
        return " ".join(text.split())

    def name_of(text):
        m = name_re.search(text)
        if m:
            return m.group(1)
        # `type Name<T> = ...` or punctuation-heavy declarations
        m = re.search(r'([A-Za-z_][A-Za-z0-9_]*)\s*(?:<|=|:)', text)
        return m.group(1) if m else "?"

    decls = []
    fence = 0
    in_code = False
    lang = ""
    scope = []  # (kind, name, brace_depth_at_open)
    depth = 0
    i = 0
    while i < len(lines):
        raw = lines[i]
        stripped = raw.strip()
        if stripped.startswith("```"):
            if not in_code:
                in_code = True
                lang = stripped[3:].strip()
                fence += 1
            else:
                in_code = False
                lang = ""
            i += 1
            continue
        if in_code and lang in ("chemical", "ch", ""):
            # Track namespace/type scopes by brace depth. Declarations and
            # closes are normally one line each in API.md.
            m = decl_re.match(raw)
            if m:
                kind = m.group(1)
                start = i
                text = raw.strip()
                # A function signature can wrap: consume until parentheses
                # balance, and include a leading `:` return on the next line.
                parens = text.count("(") - text.count(")")
                while parens > 0 and i + 1 < len(lines):
                    i += 1
                    nxt = lines[i].strip()
                    text += " " + nxt
                    parens += nxt.count("(") - nxt.count(")")
                if i + 1 < len(lines) and lines[i + 1].strip().startswith(":"):
                    i += 1
                    text += " " + lines[i].strip()
                name = name_of(text)
                owner = "::".join(s[1] for s in scope)
                if kind != "namespace":
                    members = []
                    if "{" in raw:
                        body_depth = 0
                        j = i
                        body_lines = []
                        while j < len(lines):
                            line = lines[j]
                            body_depth += line.count("{") - line.count("}")
                            body_lines.append(line)
                            if body_depth <= 0 and j >= i:
                                break
                            j += 1
                        for line in body_lines:
                            stripped_member = line.strip()
                            if not stripped_member or stripped_member.startswith("//"):
                                continue
                            if stripped_member in ("{", "}"):
                                continue
                            # drop the outer braces from the first/last lines
                            stripped_member = stripped_member.strip("{").strip("}").strip()
                            if stripped_member:
                                members.append(norm(stripped_member))
                    decls.append({
                        "kind": kind,
                        "name": name,
                        "owner": owner,
                        "signature": norm(text),
                        "members": members,
                        "fence": fence,
                        "line": start + 1,
                        "key": f"{kind}|{owner}|{name}",
                    })
                if kind in ("struct", "interface", "variant", "union", "enum", "namespace"):
                    scope.append((kind, name, depth))
            depth += raw.count("{") - raw.count("}")
            while scope and depth <= scope[-1][2]:
                scope.pop()
        i += 1

    # Stable sorted output. Identical duplicate keys are recorded; a conflicting
    # duplicate key (same kind/owner/name, different signature) fails the index.
    by_key = {}
    for d in decls:
        by_key.setdefault(d["key"], []).append(d)
    identical = []
    conflicts = []
    unique = []
    for key in sorted(by_key):
        group = by_key[key]
        if len(group) > 1:
            sigs = {g["signature"] for g in group}
            if len(sigs) > 1:
                conflicts.append((key, [g["line"] for g in group]))
                continue
            identical.append({"key": key, "lines": [g["line"] for g in group]})
        unique.append(group[0])

    if conflicts:
        for key, locs in conflicts:
            print(f"ui-api-index: conflicting duplicate key {key!r} at lines {locs}",
                  file=sys.stderr)
        return 1

    unique.sort(key=lambda d: (d["key"], d["line"]))
    out = {
        "schema": 1,
        "source": "lang/docs/ui/API.md",
        "count": len(unique),
        "identical_duplicates": identical,
        "declarations": unique,
    }
    payload = json.dumps(out, separators=(",", ":"), sort_keys=True) + "\n"

    if check:
        if not BASELINE.is_file():
            print(f"ui-api-index: --check needs a committed baseline at {BASELINE}",
                  file=sys.stderr)
            return 1
        baseline = BASELINE.read_bytes()
        if payload.encode("utf-8") == baseline:
            print("ui-api-index: --check OK (index matches baseline)", file=sys.stderr)
            return 0
        print("ui-api-index: API index changed; review the diff and update the baseline",
              file=sys.stderr)
        diff = difflib.unified_diff(
            baseline.decode("utf-8", errors="replace").splitlines(),
            payload.splitlines(),
            fromfile=str(BASELINE),
            tofile="generated",
            lineterm="",
        )
        for n, line in enumerate(diff):
            if n >= 80:
                break
            print(line, file=sys.stderr)
        return 1

    target = Path(out_path) if out_path is not None else DEFAULT_OUT
    if target.parent and not target.parent.exists():
        target.parent.mkdir(parents=True, exist_ok=True)
    # Write LF bytes explicitly so the index stays byte-stable on Windows.
    with open(target, "wb") as f:
        f.write(payload.encode("utf-8"))
    shown = out_path if out_path is not None else str(DEFAULT_OUT)
    print(f"ui-api-index: {len(decls)} declarations, {len(identical)} identical duplicate(s) -> {shown}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
