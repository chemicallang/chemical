#!/usr/bin/env python3
"""Mechanical first-party legacy-feature usage audit (execution plan §2.4 / A1.24).

This tool is one input to the fail-closed deletion readiness gate
(`scripts/deletion-gate.sh`).  It finds legacy feature syntax in first-party
Chemical source while deliberately ignoring comments, string literals, char
literals and backtick template literal text (code inside `${...}` template
interpolations IS scanned).  It never infers approval and never succeeds by
skipping files silently: an empty scan or an unimplemented detector is an
error (exit 2).

Default scan roots (relative to the Chemical repo root):
  lang/libs, lang/examples, lang/compiled, lang/tests, bench/competitive

Only Chemical source files (`.ch` and `*.ch.*` templates) are scanned from
those roots; generated build directories are skipped.  Default fixture paths
intentionally containing legacy syntax are excluded and enumerated in the
report:
  lang/tests/negative
  lang/tests/migration
  bench/competitive/suites/micro/origin-inference/chemical-explicit/src/main.ch
  bench/competitive/compat-corpus/programs/06_explicit_lifetimes/src/main.ch

The last two are intentional legacy fixtures: the generated explicit-lifetime
baseline for the origin-inference compile microbenchmark and the frozen pre-A
compatibility-corpus program.  They must stay explicit for parity comparison and
are not migrated in A1.23.

Use `--fixtures` to include those fixture paths, `--exclude PATH|GLOB` to add
explicit exclusions, or `--include PATTERN` to replace the default include set.
Exclusions are always reported; they are never silent.

Exit codes: 0 = no uses, 1 = uses found, 2 = tool/config/detector error.
"""
from __future__ import annotations

import argparse
import datetime
import fnmatch
import json
import os
import re
import sys
import tempfile
from pathlib import Path

DEFAULT_ROOTS = [
    "lang/libs",
    "lang/examples",
    "lang/compiled",
    "lang/tests",
    "bench/competitive",
]

# Intentional legacy-syntax fixtures enumerated by the execution plan.  These
# are excluded by default and listed in `default_fixture_excludes` in every
# report; `--fixtures` includes them for explicit inspection.
DEFAULT_FIXTURE_EXCLUDES = [
    "lang/tests/negative",
    "lang/tests/migration",
    # Generated explicit-lifetime baseline for the origin-inference compile
    # microbenchmark (explicit-vs-inferred comparison must keep explicit forms).
    "bench/competitive/suites/micro/origin-inference/chemical-explicit/src/main.ch",
    # Frozen pre-A compatibility corpus program pinned to explicit lifetimes.
    "bench/competitive/compat-corpus/programs/06_explicit_lifetimes/src/main.ch",
]

DEFAULT_SKIP_DIR_NAMES = {".git", "build", "node_modules", "__pycache__"}

# Extensible registry.  Stubs are fail-closed: they exit 2 instead of returning
# a misleading zero count.
DETECTORS = {
    "lifetimes": {
        "implemented": True,
        "description": (
            "Explicit named lifetime syntax: any code token 'name except "
            "'static (binders <'a>, references &'a, generic/type arguments "
            "Foo<'a>, where/outlives bounds 'a: 'b and T: 'a, HRTB for<'a>, "
            "and ': 'self' prefixes).  'static is allowed and is not counted; "
            "'_ is counted as an explicit lifetime placeholder.  Matches in "
            "comments, strings, char literals and backtick template text are "
            "ignored by the lexer."
        ),
        "rules": [
            "lexer masks // line comments, /* */ block comments, \"...\" strings with escapes, valid char literals, and backtick template literal text (keeping ${...} code)",
            "regex on masked code: (?<![A-Za-z0-9_])'([A-Za-z_][A-Za-z0-9_]*)",
            "whitelist: name == 'static'",
            "categories: hrtb (for<...>), reference (&'a), outlives (colon-bound/return prefix), binder (declaration lifetime list), generic_arg (other <...>), other",
        ],
    },
    "call-modes": {
        "implemented": False,
        "description": "stub: explicit call-site move/mut markers (B3); detector not implemented yet",
    },
    "linear-std": {
        "implemented": False,
        "description": "stub: legacy implicit-drop std resources (B4); detector not implemented yet",
    },
    "closures": {
        "implemented": False,
        "description": "stub: implicit escaping closure usage (B6); detector not implemented yet",
    },
    "caps": {
        "implemented": False,
        "description": "stub: capability-manifest default-deny migration (B7); detector not implemented yet",
    },
}

LIFETIME_RE = re.compile(r"(?<![A-Za-z0-9_])'([A-Za-z_][A-Za-z0-9_]*)")
IDENT_RE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")

DECL_CONTEXT_RE = re.compile(
    r"\b(?:func|struct|variant|union|impl|trait|interface|enum|class|type)"
    r"\s+(?:[A-Za-z_][A-Za-z0-9_]*\s*)?<[^<>]*$"
)
FUNC_IMPL_BINDER_RE = re.compile(r"\b(?:func|impl)\s*<[^<>]*$")
FOR_HRTB_RE = re.compile(r"\bfor\s*<[^<>]*$")


class AuditError(Exception):
    pass


# ---------------------------------------------------------------------------
# Comment/string/char/template masking lexer
# ---------------------------------------------------------------------------

def _mask_range(out, a, b):
    for k in range(a, b):
        if out[k] not in "\r\n":
            out[k] = " "


def mask_comments_and_strings(text):
    """Return text with comments/literals blanked, preserving offsets/newlines."""
    out = list(text)
    n = len(text)

    def char_literal_end(i):
        # Strict char literal recognition so lifetimes like <'a, 'b> are not
        # mistaken for an apostrophe-delimited literal.
        if i + 1 >= n:
            return None
        c = text[i + 1]
        if c == "\\":
            j = i + 2
            if j >= n:
                return None
            esc = text[j]
            if esc in "nrt0abfv\\'\"":
                j += 1
            elif esc == "x":
                j += 1
                h = 0
                while j < n and h < 2 and text[j] in "0123456789abcdefABCDEF":
                    j += 1
                    h += 1
                if h == 0:
                    return None
            elif esc == "u":
                j += 1
                if j < n and text[j] == "{":
                    close = text.find("}", j + 1)
                    if close < 0 or close - j > 12:
                        return None
                    j = close + 1
                else:
                    h = 0
                    while j < n and h < 4 and text[j] in "0123456789abcdefABCDEF":
                        j += 1
                        h += 1
                    if h == 0:
                        return None
            else:
                # Unknown escape: require the closing quote immediately after.
                j += 1
            if j < n and text[j] == "'":
                return j + 1
            return None
        # Single Unicode code point (Python str indices are code points).
        if i + 2 < n and text[i + 2] == "'":
            return i + 3
        return None

    def single_quoted_literal_end(i):
        """Recognise JS/CSS-style '...' literals in raw macro blocks without
        eating valid Chemical lifetime tokens such as <'a, 'b> or &'a T."""
        # Strong lifetime context: immediately after <, & or , or a decl keyword.
        k = i - 1
        while k >= 0 and out[k] in " \t":
            k -= 1
        prev_ch = out[k] if k >= 0 else ""
        word = ""
        if k >= 0 and (out[k].isalnum() or out[k] == "_"):
            e = k + 1
            while k >= 0 and (out[k].isalnum() or out[k] == "_"):
                k -= 1
            word = "".join(out[k + 1:e])
        strong = prev_ch in "<&" or word in (
            "where", "for", "impl", "func", "struct", "variant", "union",
            "trait", "interface", "type", "enum", "class",
        )
        if strong:
            return None
        # Outside a plausible lifetime position (declaration keyword, < & , :),
        # a single-quoted string with a closing quote is a JS/CSS literal.
        lifetime_pos = prev_ch in ",:" or word in (
            "where", "for", "impl", "func", "struct", "variant", "union",
            "trait", "interface", "type", "enum", "class",
        )
        j = i + 1
        while j < n and text[j] not in "\r\n":
            if text[j] == "\\":
                j += 2
                continue
            if text[j] == "'":
                end = j + 1
                content = text[i + 1:j]
                m = IDENT_RE.match(content)
                if not m:
                    return end
                after = content[m.end():]
                if after == "":
                    return end
                stripped = after.lstrip()
                if not lifetime_pos:
                    return end
                if stripped:
                    ch0 = stripped[0]
                    if ch0 in ",:":
                        # 'a, 'b / 'a: 'b have only whitespace before the next
                        # quote; JS strings like 'Chosen: none' do not.
                        if stripped[1:].strip() == "":
                            return None
                        return end
                    if ch0 in ">)]}":
                        # Lifetime list terminator (e.g. Foo<'a>) before another
                        # quote/string later on the line.
                        return None
                return end
            j += 1
        return None

    def scan_string(i):
        # i at opening double quote; returns index after closing quote.
        j = i + 1
        while j < n:
            c = text[j]
            if c == "\\":
                j += 2
                continue
            if c == '"':
                j += 1
                break
            j += 1
        j = min(j, n)
        _mask_range(out, i, j)
        return j

    def scan_triple_string(i):
        close = text.find('"""', i + 3)
        j = n if close < 0 else close + 3
        _mask_range(out, i, j)
        return j

    def scan_code(i, stop_at_brace=False, end=None):
        """Scan code, blanking comments/literals.  Returns index after end."""
        j = i
        limit = n if end is None else end
        depth = 0
        while j < limit:
            c = text[j]
            if stop_at_brace and c == "}" and depth == 0:
                _mask_range(out, j, j + 1)
                return j + 1
            if c == "/" and j + 1 < limit and text[j + 1] == "/":
                k = text.find("\n", j + 2)
                if k < 0:
                    k = limit
                _mask_range(out, j, k)
                j = k
                continue
            if c == "/" and j + 1 < limit and text[j + 1] == "*":
                close = text.find("*/", j + 2)
                if close < 0:
                    close = limit
                    k = limit
                else:
                    k = close + 2
                _mask_range(out, j, k)
                j = k
                continue
            if c == '"':
                if text.startswith('"""', j):
                    j = scan_triple_string(j)
                else:
                    j = scan_string(j)
                continue
            if c == "`":
                j = scan_template(j)
                continue
            if c == "'":
                ce = char_literal_end(j)
                if ce is not None:
                    _mask_range(out, j, ce)
                    j = ce
                    continue
                se = single_quoted_literal_end(j)
                if se is not None:
                    _mask_range(out, j, se)
                    j = se
                    continue
                # Not a literal: leave apostrophe (lifetime) untouched.
                j += 1
                continue
            if stop_at_brace:
                if c == "{":
                    depth += 1
                elif c == "}" and depth > 0:
                    depth -= 1
            j += 1
        return j

    def scan_template(i):
        # i at opening backtick; mask literal text, scan ${...} as code.
        j = i + 1
        _mask_range(out, i, i + 1)
        while j < n:
            c = text[j]
            if c == "\\":
                _mask_range(out, j, min(j + 2, n))
                j += 2
                continue
            if c == "`":
                _mask_range(out, j, j + 1)
                return j + 1
            if c == "$" and j + 1 < n and text[j + 1] == "{":
                _mask_range(out, j, j + 2)
                j = scan_code(j + 2, stop_at_brace=True)
                continue
            if c not in "\r\n":
                out[j] = " "
            j += 1
        return j

    scan_code(0)
    return "".join(out)


def line_number(text, pos):
    return text.count("\n", 0, pos) + 1


def categorize(before, after):
    if FOR_HRTB_RE.search(before):
        return "hrtb"
    if re.search(r"&\s*$", before):
        return "reference"
    if before.rstrip().endswith(":") or after.lstrip().startswith(":"):
        return "outlives"
    if FUNC_IMPL_BINDER_RE.search(before) or DECL_CONTEXT_RE.search(before):
        return "binder"
    if "<" in before[-120:] and ">" not in before[before.rfind("<") + 1:]:
        return "generic_arg"
    return "other"


def find_lifetimes(masked, original):
    uses = []
    for m in LIFETIME_RE.finditer(masked):
        name = m.group(1)
        if name == "static":
            continue
        start = m.start()
        before = masked[max(0, start - 160):start]
        after = masked[m.end():min(len(masked), m.end() + 80)]
        uses.append({
            "line": line_number(original, start),
            "column": start - original.rfind("\n", 0, start),
            "match": "'" + name,
            "name": name,
            "category": categorize(before, after),
        })
    return uses


# ---------------------------------------------------------------------------
# File collection / exclusions
# ---------------------------------------------------------------------------

def _clean_rel(path):
    return str(path).replace(os.sep, "/").lstrip("./")


def _is_excluded(rel, excludes):
    rel = _clean_rel(rel)
    for ex in excludes:
        ex = _clean_rel(ex).rstrip("/")
        if not ex:
            continue
        if any(ch in ex for ch in "*?["):
            if fnmatch.fnmatchcase(rel, ex):
                return True
            continue
        if rel == ex or rel.startswith(ex + "/"):
            return True
    return False


def _is_chemical_source(path):
    name = path.name
    return name.endswith(".ch") or ".ch." in name


def _skip_dir(name):
    return name in DEFAULT_SKIP_DIR_NAMES or name.startswith("cmake-build-")


def _iter_walk(root, rel_base, skip_excludes, excludes):
    base = root / rel_base if rel_base else root
    if not base.exists():
        return
    for dirpath, dirnames, filenames in os.walk(base, followlinks=False):
        dirnames[:] = sorted(d for d in dirnames if not _skip_dir(d))
        for fn in sorted(filenames):
            p = Path(dirpath) / fn
            if not _is_chemical_source(p):
                continue
            try:
                rel = p.relative_to(root).as_posix()
            except ValueError:
                rel = p.as_posix()
            if skip_excludes and _is_excluded(rel, excludes):
                continue
            yield p, rel


def collect_files(root, includes, extra_excludes, include_fixtures,
                   missing_default_roots=None):
    root = Path(root).resolve()
    default_excludes = [] if include_fixtures else list(DEFAULT_FIXTURE_EXCLUDES)
    excludes = default_excludes + list(extra_excludes)
    files = []
    seen = set()

    if includes:
        for pat in includes:
            raw = pat.replace(os.sep, "/")
            has_glob = any(ch in raw for ch in "*?[")
            if has_glob:
                # Walk the whole root (skipping generated dirs) and match rel path.
                matched = False
                for p, rel in _iter_walk(root, "", False, []):
                    if fnmatch.fnmatchcase(rel, raw) or fnmatch.fnmatchcase(rel, raw.lstrip("./")):
                        matched = True
                        if _is_excluded(rel, excludes):
                            continue
                        if rel not in seen:
                            seen.add(rel)
                            files.append((p, rel))
                # Also allow matching an explicit non-.ch file pattern (e.g. *.txt)
                # only when it directly names a file or matches non-.ch files.
                if not matched:
                    for p in sorted(root.glob(raw)):
                        if p.is_file():
                            rel = p.relative_to(root).as_posix()
                            matched = True
                            if _is_excluded(rel, excludes):
                                continue
                            if rel not in seen:
                                seen.add(rel)
                                files.append((p, rel))
            else:
                target = (root / raw).resolve()
                if not target.exists():
                    raise AuditError(f"include path does not exist: {pat} (under {root})")
                if target.is_dir():
                    rel_base = target.relative_to(root).as_posix()
                    for p, rel in _iter_walk(root, rel_base, True, excludes):
                        if rel not in seen:
                            seen.add(rel)
                            files.append((p, rel))
                elif target.is_file():
                    rel = target.relative_to(root).as_posix()
                    if not _is_excluded(rel, excludes):
                        if rel not in seen:
                            seen.add(rel)
                            files.append((target, rel))
                else:
                    raise AuditError(f"unsupported include path: {pat}")
    else:
        for relroot in DEFAULT_ROOTS:
            base = root / relroot
            if not base.exists():
                if missing_default_roots is not None:
                    missing_default_roots.append(relroot)
                continue
            for p, rel in _iter_walk(root, relroot, True, excludes):
                if rel not in seen:
                    seen.add(rel)
                    files.append((p, rel))

    files.sort(key=lambda x: x[1])
    return files, excludes, default_excludes


# ---------------------------------------------------------------------------
# Audit core
# ---------------------------------------------------------------------------

def area_of(rel):
    for prefix in ("lang/libs", "lang/examples", "lang/compiled", "lang/tests",
                   "bench/competitive"):
        if rel == prefix or rel.startswith(prefix + "/"):
            return prefix
    parts = rel.split("/")
    return parts[0] if len(parts) > 1 else "."


def audit_lifetimes(root, files):
    reports = []
    skipped = []
    total_uses = 0
    total_loc = 0
    total_matched_lines = 0
    uses_by_area = {}
    uses_by_category = {}
    files_by_area = {}
    loc_by_area = {}

    for p, rel in files:
        try:
            raw = p.read_bytes()
        except OSError as exc:
            raise AuditError(f"cannot read {rel}: {exc}") from exc
        if b"\x00" in raw:
            skipped.append({"path": rel, "reason": "binary (NUL byte)"})
            continue
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            skipped.append({"path": rel, "reason": "non-UTF-8"})
            continue
        masked = mask_comments_and_strings(text)
        uses = find_lifetimes(masked, text)
        loc = text.count("\n") + (1 if text and not text.endswith("\n") else 0)
        if not text:
            loc = 0
        total_loc += loc
        area = area_of(rel)
        loc_by_area[area] = loc_by_area.get(area, 0) + loc
        if uses:
            files_by_area[area] = files_by_area.get(area, 0) + 1
            uses_by_area[area] = uses_by_area.get(area, 0) + len(uses)
            matched_lines = len({u["line"] for u in uses})
            total_matched_lines += matched_lines
            total_uses += len(uses)
            for u in uses:
                uses_by_category[u["category"]] = (
                    uses_by_category.get(u["category"], 0) + 1
                )
            reports.append({
                "path": rel,
                "area": area,
                "loc": loc,
                "uses": len(uses),
                "matched_lines": sorted({u["line"] for u in uses}),
                "lines": uses,
            })

    return {
        "feature": "lifetimes",
        "total_uses": total_uses,
        "files_scanned": len(files) - len(skipped),
        "files_skipped": len(skipped),
        "files_with_uses": len(reports),
        "loc_lines": total_loc,
        "matched_lines": total_matched_lines,
        "uses_by_area": dict(sorted(uses_by_area.items())),
        "files_by_area": dict(sorted(files_by_area.items())),
        "uses_by_category": dict(sorted(uses_by_category.items())),
        "loc_by_area": dict(sorted(loc_by_area.items())),
        "files": reports,
        "skipped": skipped,
    }


def run_audit(feature, root, includes=None, excludes=None, include_fixtures=False):
    root = Path(root).resolve()
    if not root.exists() or not root.is_dir():
        raise AuditError(f"root does not exist or is not a directory: {root}")
    includes = includes or []
    excludes = excludes or []

    selected = list(DETECTORS) if feature == "all" else [feature]
    for f in selected:
        if f not in DETECTORS:
            raise AuditError(
                f"unknown feature '{f}' (known: {', '.join(sorted(DETECTORS))}, all)"
            )
    missing_roots = []
    files, effective_excludes, default_excludes = collect_files(
        root, includes, excludes, include_fixtures,
        missing_default_roots=missing_roots if not includes else None,
    )
    if not files:
        raise AuditError(
            f"no Chemical source files found under {root} "
            f"(includes={includes or DEFAULT_ROOTS}); refusing to pass an empty scan"
        )
    if not includes and len(missing_roots) == len(DEFAULT_ROOTS):
        raise AuditError(f"none of the default source roots exist under {root}")

    features = {}
    for f in selected:
        det = DETECTORS[f]
        if not det["implemented"]:
            raise AuditError(
                f"detector for feature '{f}' is not implemented: {det['description']}; "
                "fail closed (cannot prove zero legacy uses)"
            )
        if f == "lifetimes":
            result = audit_lifetimes(root, files)
        else:
            raise AuditError(f"no runner for feature '{f}'")
        features[f] = result

    return {
        "schema": "chemical-feature-usage-audit.v1",
        "root": str(root),
        "feature": feature,
        "features": features,
        "scanned_roots": includes if includes else list(DEFAULT_ROOTS),
        "missing_default_roots": missing_roots,
        "default_fixture_excludes": default_excludes,
        "exclusions": effective_excludes,
        "include_fixtures": include_fixtures,
        "detector_rules": {f: DETECTORS[f].get("rules", []) for f in selected},
    }


def _human_summary(result, list_files=False, count_only=False):
    lines = []
    lines.append(
        f"FEATURE USAGE AUDIT: feature={result['feature']} root={result['root']}"
    )
    lines.append(
        "excluded defaults: "
        + (", ".join(result["default_fixture_excludes"]) or "(none)")
        + "; extra excludes: "
        + (
            ", ".join(
                e for e in result["exclusions"]
                if e not in result["default_fixture_excludes"]
            )
            or "(none)"
        )
    )
    if result["missing_default_roots"]:
        lines.append(
            "missing default roots (skipped): "
            + ", ".join(result["missing_default_roots"])
        )
    total = 0
    for fname, r in result["features"].items():
        total += r["total_uses"]
        if count_only:
            lines.append(
                f"{fname}: uses={r['total_uses']} files_with_uses={r['files_with_uses']} "
                f"files_scanned={r['files_scanned']} loc={r['loc_lines']} "
                f"matched_lines={r['matched_lines']} skipped={r['files_skipped']}"
            )
            continue
        lines.append(
            f"[{fname}] uses={r['total_uses']} files_with_uses={r['files_with_uses']} "
            f"files_scanned={r['files_scanned']} files_skipped={r['files_skipped']} "
            f"loc_lines={r['loc_lines']} matched_lines={r['matched_lines']}"
        )
        lines.append(
            "  by_area: "
            + (json.dumps(r["uses_by_area"], sort_keys=True) or "{}")
        )
        lines.append(
            "  by_category: " + json.dumps(r["uses_by_category"], sort_keys=True)
        )
        lines.append(
            "  files_by_area: " + json.dumps(r["files_by_area"], sort_keys=True)
        )
        for entry in r["files"]:
            if list_files:
                lines.append(
                    f"  {entry['path']}: uses={entry['uses']} "
                    f"loc={entry['loc']} lines={entry['matched_lines']}"
                )
                for u in entry["lines"]:
                    lines.append(
                        f"    {entry['path']}:{u['line']}:{u['column']}: "
                        f"{u['match']} ({u['category']})"
                    )
            else:
                lines.append(
                    f"  {entry['path']}:{entry['lines'][0]['line']}: "
                    f"{entry['uses']} use(s) [{', '.join(sorted({u['category'] for u in entry['lines']}))}]"
                )
        if r["skipped"]:
            for s in r["skipped"]:
                lines.append(f"  skipped {s['path']}: {s['reason']}")
    verdict = "CLEAN (zero uses)" if total == 0 else f"NOT CLEAN ({total} use(s))"
    lines.append(f"RESULT: {verdict}")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Self-test
# ---------------------------------------------------------------------------

def self_test():
    failures = []

    def check(name, cond, detail=""):
        if not cond:
            failures.append(f"{name}: {detail}")

    # Lexer units
    synthetic = (
        "// <'a> comment\n"
        "/* struct S<'a> { r : &'a int } */\n"
        "var s = \"< 'a > &'a T for<'b>\"\n"
        "var c = 'a'\n"
        "var d = '\\''\n"
        'var e = "escaped \\" quote \'a\'"\n'
        "struct Clean { var n : int }\n"
        "func no_life(x : &int) : &int { return x }\n"
    )
    masked = mask_comments_and_strings(synthetic)
    check("lexer comments/strings/char masked",
          len(find_lifetimes(masked, synthetic)) == 0,
          str(find_lifetimes(masked, synthetic)))

    dirty = (
        "struct Holder<'a> { var r : &'a int }\n"
        "func <'a> id(x : &'a int) : &'a int { return x }\n"
        "func hrtb(f : for<'b> (x : &'b int) => int) {}\n"
        "func bound(x : &'a int) where 'a : 'other {}\n"
        "func st(x : &'static int) : &'static int { return x }\n"
        "var backtick = `text 'x' ${1 + 2}`\n"
        "var interp = `< 'a > ${func <'z> z(x : &'z int) : int { return *x }(1)}`\n"
    )
    m2 = mask_comments_and_strings(dirty)
    found = find_lifetimes(m2, dirty)
    names = [u["name"] for u in found]
    check("lifetime binder/ref/hrtb/outlives counted",
          names.count("a") >= 3 and "b" in names and "other" in names,
          str(names))
    check("'static not counted", "static" not in names, str(names))
    check("template interpolation code scanned", "z" in names, str(names))
    check("template literal text ignored", "x" not in names, str(names))

    with tempfile.TemporaryDirectory(prefix="chem-audit-selftest-") as td:
        root = Path(td)
        (root / "lang" / "libs").mkdir(parents=True)
        (root / "lang" / "tests" / "negative").mkdir(parents=True)
        (root / "lang" / "tests" / "migration").mkdir(parents=True)
        (root / "bench" / "competitive" / "suites" / "micro" / "origin-inference"
         / "chemical-explicit" / "src").mkdir(parents=True)
        (root / "bench" / "competitive" / "compat-corpus" / "programs"
         / "06_explicit_lifetimes" / "src").mkdir(parents=True)
        (root / "lang" / "libs" / "clean.ch").write_text(
            "// struct X<'a>\nvar s = \"&'a int\"\nvar c = 'a'\nfunc f(x : &int) : int { return *x }\n",
            encoding="utf-8")
        clean = run_audit("lifetimes", root)
        check("clean tree reports zero",
              clean["features"]["lifetimes"]["total_uses"] == 0,
              str(clean["features"]["lifetimes"]["total_uses"]))
        (root / "lang" / "libs" / "legacy.ch").write_text(
            "func <'a> get(x : &'a int) : &'a int { return x }\n",
            encoding="utf-8")
        dirty_res = run_audit("lifetimes", root)
        check("legacy use detected", dirty_res["features"]["lifetimes"]["total_uses"] > 0)
        check("legacy use categories present",
              "binder" in dirty_res["features"]["lifetimes"]["uses_by_category"]
              and "reference" in dirty_res["features"]["lifetimes"]["uses_by_category"],
              str(dirty_res["features"]["lifetimes"]["uses_by_category"]))
        # Negative/migration and intentional bench fixtures excluded by
        # default, included on request.
        (root / "lang" / "tests" / "negative" / "neg.ch").write_text(
            "func <'neg> bad(x : &'neg int) : &'neg int { return x }\n",
            encoding="utf-8")
        (root / "bench" / "competitive" / "suites" / "micro" / "origin-inference"
         / "chemical-explicit" / "src" / "main.ch").write_text(
            "func <'explicit> bench(x : &'explicit int) : &'explicit int { return x }\n",
            encoding="utf-8")
        (root / "bench" / "competitive" / "compat-corpus" / "programs"
         / "06_explicit_lifetimes" / "src" / "main.ch").write_text(
            "func <'compat> frozen(x : &'compat int) : &'compat int { return x }\n",
            encoding="utf-8")
        default_res = run_audit("lifetimes", root)
        before = default_res["features"]["lifetimes"]["total_uses"]
        check("default fixture list enumerates intentional legacy fixtures",
              default_res["default_fixture_excludes"] == list(DEFAULT_FIXTURE_EXCLUDES),
              str(default_res["default_fixture_excludes"]))
        after = run_audit("lifetimes", root, include_fixtures=True)["features"]["lifetimes"]["total_uses"]
        check("negative/migration/bench fixtures excluded by default", after > before,
              f"before={before} after={after}")
        check("default excludes bench explicit + compat fixtures",
              default_res["features"]["lifetimes"]["uses_by_area"].get("bench/competitive", 0) == 0,
              str(default_res["features"]["lifetimes"]["uses_by_area"]))
        (root / "lang" / "libs" / "binary.ch").write_bytes(b"\xff\xfe\x00'binary")
        with_skip = run_audit("lifetimes", root)
        check("non-UTF8/binary skipped gracefully",
              with_skip["features"]["lifetimes"]["files_skipped"] >= 1)
        try:
            run_audit("call-modes", root)
            check("unimplemented detector fails closed", False, "no error")
        except AuditError:
            pass
        empty = root / "empty"
        empty.mkdir()
        try:
            run_audit("lifetimes", empty)
            check("empty scan fails closed", False, "no error")
        except AuditError:
            pass

    if failures:
        for f in failures:
            print("SELFTEST FAIL: " + f, file=sys.stderr)
        return 1
    print("feature-usage-audit self-test: OK")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Mechanical legacy-feature usage audit for Chemical first-party sources.",
    )
    ap.add_argument("--feature", default="lifetimes",
                    help="lifetimes|call-modes|linear-std|closures|caps|all (default: lifetimes)")
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent),
                    help="Chemical repo root (default: repo containing this script)")
    ap.add_argument("--include", action="append", default=[],
                    help="Include pattern/path relative to --root; replaces default roots. Repeatable.")
    ap.add_argument("--exclude", action="append", default=[],
                    help="Extra excluded path prefix or glob relative to --root. Repeatable.")
    ap.add_argument("--fixtures", "--include-fixtures", dest="fixtures", action="store_true",
                    help="Include all default legacy fixture paths (lang/tests/negative, "
                         "lang/tests/migration, and the explicit benchmark/compat fixtures).")
    ap.add_argument("--json", action="store_true", help="Emit JSON report on stdout.")
    ap.add_argument("--count", action="store_true", help="Compact count summary.")
    ap.add_argument("--summary", action="store_true", help="Human summary (default).")
    ap.add_argument("--list-files", action="store_true", help="List every matched file/line.")
    ap.add_argument("--fail-on-use", action="store_true",
                    help="Exit 1 when uses are found (default behavior; explicit flag for CI readability).")
    ap.add_argument("--self-test", action="store_true", help="Run synthetic self-tests and exit.")
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()

    try:
        result = run_audit(
            args.feature, args.root, includes=args.include, excludes=args.exclude,
            include_fixtures=args.fixtures,
        )
    except AuditError as exc:
        print(f"feature-usage-audit: error: {exc}", file=sys.stderr)
        return 2

    if args.json:
        print(json.dumps(result, indent=2, sort_keys=False))
    else:
        print(_human_summary(result, list_files=args.list_files,
                             count_only=args.count and not args.summary))

    total = sum(r["total_uses"] for r in result["features"].values())
    return 1 if total > 0 else 0


if __name__ == "__main__":
    sys.exit(main())
