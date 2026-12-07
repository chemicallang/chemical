#!/usr/bin/env bash
# UI lint (P0.3b minimal rules + P5.9 hardening).
#
#   scripts/ui-lint.sh                 # scan the repo targets
#   scripts/ui-lint.sh --fixtures      # clean fixture passes, each bad fixture fails
#   scripts/ui-lint.sh --path DIR      # scan a path
#   scripts/ui-lint.sh --json          # machine-readable findings + per-rule counts
#   scripts/ui-lint.sh --ui-lint=off   # explicit migration opt-out (typed skipped status)
#
# Rules (all are source-level heuristics; none is a CBI hook):
#   UI-KEY-001     list loop without a key
#   UI-LIST-001    huge non-virtualised list
#   UI-RAW-001     raw pointer in app/view code without an unsafe host boundary
#   UI-A11Y-001/2  missing accessible name / relation
#   UI-PANIC-001   panic/unwrap/expect/unreachable/unchecked access in UI code
#   UI-PANIC-002   panic() without a PANIC: justification
#   UI-ALLOC-001   infallible growth/allocation in a kit hot path
#   UI-THEME-001   raw Color/Color.new in a kit component
#   UI-IO-001      blocking fs/net/http/sleep in a view/paint body
#   UI-DUP-KEY-001 duplicate literal key expression in one brace block
#   UI-ICON-001    b.icon/Icon node without a nearby semantics/label/test_id/aria
#   UI-TOKEN-001   raw #RRGGBB or Color{}/Color.new in app/kit view/paint code
#   UI-PANIC-003   unreachable/panic/trap in ui* + font/image/window, unless whitelisted
#   UI-SAFE-001    unsafe in app view/paint code outside an unsafe func/host boundary
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 - "$ROOT" "$@" <<'PY'
import json, bisect, os, re, sys
from collections import defaultdict

root = sys.argv[1]
args = sys.argv[2:]
path = None
as_json = False
fixtures = False
opt_out = None
i = 0
while i < len(args):
    a = args[i]
    if a == "--path":
        if i + 1 >= len(args):
            print("ui-lint: --path needs a directory", file=sys.stderr)
            sys.exit(2)
        path = args[i + 1]
        i += 2
        continue
    if a.startswith("--path="):
        path = a.split("=", 1)[1]
    elif a == "--json":
        as_json = True
    elif a == "--fixtures":
        fixtures = True
    elif a in ("--off", "--ui-lint=off", "--ui-lint=OFF"):
        opt_out = a
    elif a.startswith("--ui-lint="):
        val = a.split("=", 1)[1]
        if val.lower() in ("off", "0", "false"):
            opt_out = a
        else:
            print(f"ui-lint: unsupported value in {a}", file=sys.stderr)
            sys.exit(2)
    elif a in ("--help", "-h"):
        print("scripts/ui-lint.sh [--path DIR] [--fixtures] [--json] [--ui-lint=off|--off]")
        sys.exit(0)
    else:
        print(f"ui-lint: unknown argument {a}", file=sys.stderr)
        sys.exit(2)
    i += 1

RULES = [
    "UI-KEY-001", "UI-LIST-001", "UI-RAW-001", "UI-A11Y-001", "UI-A11Y-002",
    "UI-PANIC-001", "UI-PANIC-002", "UI-ALLOC-001", "UI-THEME-001",
    "UI-IO-001", "UI-DUP-KEY-001", "UI-ICON-001", "UI-TOKEN-001",
    "UI-PANIC-003", "UI-SAFE-001",
]
RULE_FIX = {
    "UI-KEY-001": "give every repeated visible node a stable b.key/key_of/key_pair",
    "UI-LIST-001": "virtualise the list or split it into bounded pages",
    "UI-RAW-001": "keep raw pointers in a host adapter or add a host-boundary proof",
    "UI-A11Y-001": "publish b.semantics with a Role and a non-empty name",
    "UI-A11Y-002": "attach a label/description/controls relation to the interactive role",
    "UI-PANIC-001": "return a typed UiError instead of panicking/unwrapping",
    "UI-PANIC-002": "replace panic() with a typed error or add a PANIC: justification",
    "UI-ALLOC-001": "reserve capacity up front; keep allocation out of the hot path",
    "UI-THEME-001": "use a ColorToken instead of a raw Color in kit code",
    "UI-IO-001": "move fs/net/http/sleep work into setup/update and pass data into view/paint",
    "UI-DUP-KEY-001": "include the row/index in a key_of/key_pair suffix (or use distinct keys)",
    "UI-ICON-001": "add b.semantics (label/name) or a test_id/aria relation for the icon",
    "UI-TOKEN-001": "use a semantic ColorToken; raw hex/Color bypasses the theme",
    "UI-PANIC-003": "return a typed error, or add a precise proof to PANIC_WHITELIST.md",
    "UI-SAFE-001": "move the unsafe operation behind a documented host boundary or unsafe func",
}

# ── source masking / function extraction ────────────────────────────────────
# The scanner must not treat braces or keywords inside strings/comments as code.
def mask_source(text):
    out = list(text)
    i, n = 0, len(text)
    state = "code"
    while i < n:
        c = text[i]
        if state == "code":
            if c == "/" and i + 1 < n and text[i + 1] == "/":
                out[i] = " "; out[i + 1] = " "; i += 2; state = "line"
            elif c == "/" and i + 1 < n and text[i + 1] == "*":
                out[i] = " "; out[i + 1] = " "; i += 2; state = "block"
            elif c == '"':
                out[i] = " "; i += 1; state = "string"
            elif c == "'":
                out[i] = " "; i += 1; state = "char"
            elif c == "`":
                out[i] = " "; i += 1; state = "backtick"
            else:
                i += 1
        elif state == "line":
            if c == "\n":
                state = "code"; i += 1
            else:
                out[i] = " "; i += 1
        elif state == "block":
            if c == "*" and i + 1 < n and text[i + 1] == "/":
                out[i] = " "; out[i + 1] = " "; i += 2; state = "code"
            else:
                if c != "\n":
                    out[i] = " "
                i += 1
        else:
            quote = '"' if state == "string" else ("'" if state == "char" else "`")
            if c == "\\":
                out[i] = " "
                if i + 1 < n:
                    if text[i + 1] != "\n":
                        out[i + 1] = " "
                    i += 2
                else:
                    i += 1
            elif c == quote:
                out[i] = " "; i += 1; state = "code"
            else:
                if c != "\n":
                    out[i] = " "
                i += 1
    return "".join(out)

func_re = re.compile(
    r"\b(?:public\s+|private\s+|internal\s+|export\s+|static\s+|comptime\s+|unsafe\s+)*"
    r"func\s+([A-Za-z_][A-Za-z0-9_]*)"
)

def matching_paren(masked, open_idx):
    depth = 0
    for i in range(open_idx, len(masked)):
        c = masked[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
    return -1

def parse_funcs(text, masked, line_starts):
    funcs = []
    for m in func_re.finditer(masked):
        open_idx = masked.find("(", m.end())
        if open_idx < 0:
            continue
        close = matching_paren(masked, open_idx)
        if close < 0:
            continue
        k = close + 1
        # A function body starts at the next '{' on the signature line (or a
        # wrapped signature). A prototype/interface method has no body.
        brace = masked.find("{", k)
        semi = masked.find(";", k)
        if brace < 0 or (semi >= 0 and semi < brace):
            continue
        if "func" in masked[k:brace] or masked[k:brace].count("\n") > 2:
            continue
        depth, end = 0, None
        for i in range(brace, len(masked)):
            c = masked[i]
            if c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0:
                    end = i
                    break
        if end is None:
            continue
        unsafe_func = "unsafe" in m.group(0).split("func")[0].split()
        funcs.append({
            "name": m.group(1),
            "start": brace,
            "end": end,
            "start_line": bisect.bisect_right(line_starts, brace),
            "end_line": bisect.bisect_right(line_starts, end),
            "unsafe": unsafe_func,
        })
    return funcs

def func_at(funcs, offset):
    best = None
    for f in funcs:
        if f["start"] <= offset <= f["end"]:
            if best is None or (f["end"] - f["start"]) < (best["end"] - best["start"]):
                best = f
    return best

def split_args(s):
    out, start, depth, quote, i = [], 0, 0, None, 0
    while i < len(s):
        c = s[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
        else:
            if c in "\"'`":
                quote = c
            elif c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif c == "," and depth == 0:
                out.append(s[start:i])
                start = i + 1
        i += 1
    out.append(s[start:])
    return out

def arg_literal(a):
    m = re.match(r'\s*"((?:[^"\\]|\\.)*)"\s*$', a) or re.match(r"\s*'((?:[^'\\]|\\.)*)'\s*$", a)
    return m.group(1) if m else None

def enclosing_blocks(masked, fstart, offset):
    stack = []
    for i in range(fstart, offset):
        c = masked[i]
        if c == "{":
            stack.append(i)
        elif c == "}" and stack:
            stack.pop()
    return stack

def block_is_loop_body(masked, fstart, block_start):
    pre = masked[max(fstart, block_start - 160):block_start]
    seg = re.split(r"[;{}]", pre)[-1]
    return re.search(r"\b(?:for|while)\s*\(", seg) is not None

# ── scanner ─────────────────────────────────────────────────────────────────
panic_re = re.compile(r"\b(?:panic|unwrap|expect|unreachable)\b|\b(?:take_|get_)?unchecked\b")
raw_re = re.compile(r"ui::raw|as\s+\*mut|as\s+\*const|&raw\s+mut|&raw\b")
list_start = re.compile(r"\bfor\s*\(|\bwhile\s*\(")
visible_call = re.compile(r"\bb\.(text|row|column|grid|image|icon|virtual_list)\s*\(")
key_call_loose = re.compile(r"\b(b\.key|key_of|key_pair|\bkey|\bmk)\s*\(")
io_re = re.compile(
    r"\b(?:fs|net|http)::"
    r"|\b(?:sleep|sleep_ms)\s*\("
    r"|\b(?:std::concurrent\.)?sleep_ms\s*\("
    r"|\bFile\s*\.\s*(?:open|create|read|write)\b"
    r"|\b(?:read_dir|metadata|remove_file|create_dir_all)\s*\("
)
key_occ_re = re.compile(r"(?<![A-Za-z0-9_])(?:(b)\.)?(key_of|key_pair|key)\s*\(")
icon_re = re.compile(r"(?<![A-Za-z0-9_])(?:b\.icon|Icon)\s*\(")
color_re = re.compile(r"\bColor\s*\{|\bColor\s*\.\s*(?:new|rgba|from_u32)\b")
hex_re = re.compile(r"""["']#[0-9a-fA-F]{3,8}["']""")
safe_re = re.compile(r"\bunsafe\b")
panic3_re = re.compile(r"\bunreachable\b|\b(?:panic|trap|abort)\s*\(")
boundary_re = re.compile(r"host boundary|UI-SAFE-001:\s*allow|HOST-BOUNDARY", re.IGNORECASE)

def scan_file(p, rules, whitelist=None):
    findings, panic_hits = [], []
    try:
        text = open(p, encoding="utf-8").read()
    except Exception:
        return findings, panic_hits
    lines = text.splitlines()
    masked = mask_source(text)
    mlines = masked.splitlines()
    line_starts = [0]
    for i, c in enumerate(text):
        if c == "\n":
            line_starts.append(i + 1)

    def line_of(off):
        return bisect.bisect_right(line_starts, off)

    def line_text(n):
        return lines[n - 1] if 1 <= n <= len(lines) else ""

    def code_window(n, before, after):
        # Comments/string bodies are blank in mlines, so a comment such as
        # "no label nearby" cannot satisfy an accessibility check.
        lo, hi = max(0, n - 1 - before), min(len(mlines), n + after)
        return "\n".join(mlines[lo:hi])

    funcs = parse_funcs(text, masked, line_starts)
    norm = p.replace(os.sep, "/")
    is_fixture = "/fixtures/lint/" in norm
    is_lang_test = "/tests/" in norm and "/tests/ui/" not in norm
    # Legacy rules keep the P0.3b test exclusion. P5.9 extends only the panic
    # rules to lang/tests/ui; intentional language/compiler tests stay out.
    in_contract = ("lang/tests/ui/contracts" in norm or "/ui_probe/" in norm
                   or ("/tests/" in norm and not is_fixture))
    panic_excluded = ("lang/tests/ui/contracts" in norm or "/ui_probe/" in norm or is_lang_test)
    # Rules that inspect only draw code use this predicate.
    def in_view(off):
        f = func_at(funcs, off)
        return f is not None and f["name"] in ("view", "paint")

    def add(rule, line, msg):
        findings.append({"rule": rule, "path": p, "line": line,
                         "message": msg + "; fix: " + RULE_FIX[rule]})

    if "UI-KEY-001" in rules and not in_contract:
        for m in list_start.finditer(masked):
            n = line_of(m.start())
            block = masked[m.start():m.start() + 400]
            # Only the loop body is relevant; a key anywhere in the next few
            # hundred chars may belong to an outer call.
            if visible_call.search(block) and not key_call_loose.search(block):
                add("UI-KEY-001", n, "repeated visible node loop has no b.key/key_of/key_pair")

    if "UI-PANIC-001" in rules and not panic_excluded:
        for m in panic_re.finditer(masked):
            add("UI-PANIC-001", line_of(m.start()), "panic/unwrap/expect/unreachable/unchecked access in UI code")

    if "UI-RAW-001" in rules and not in_contract:
        for m in raw_re.finditer(masked):
            n = line_of(m.start())
            prev = line_text(n - 1).strip()
            if ("unsafe" not in line_text(n) and not boundary_re.search(line_text(n))
                    and not boundary_re.search(prev)):
                add("UI-RAW-001", n, "raw pointer in app/view code without an unsafe host-boundary comment")

    if "UI-LIST-001" in rules and not in_contract:
        for m in re.finditer(r"(?:while|for)\s*\([^\n]*?(?:<\s*(?:2[0-9][0-9]|[0-9]{3,})|1000)", masked):
            n = line_of(m.start())
            window = masked[m.start():m.start() + 1200]
            if "virtual_list" not in window:
                add("UI-LIST-001", n, "large non-virtualized repeated list")

    if "UI-A11Y-001" in rules and not in_contract and ("/ui_kit/" in norm or is_fixture):
        has_semantics = "b.semantics" in masked
        for m in re.finditer(r"\bb\.text\s*\(", masked):
            n = line_of(m.start())
            line = line_text(n)
            if not has_semantics and "examples.push" not in line and "code:" not in line:
                add("UI-A11Y-001", n, "component text has no semantics/name")

    if "UI-A11Y-002" in rules and not in_contract and ("/ui_kit/" in norm or is_fixture):
        for m in re.finditer(r"\bRole\s*\.\s*(?:Button|Link)\b", masked):
            n = line_of(m.start())
            window = code_window(n, 4, 4)
            if "label" not in window and "props.text" not in window and "text" not in window:
                add("UI-A11Y-002", n, "interactive role has no label relation")

    if "UI-PANIC-002" in rules and not panic_excluded:
        for m in re.finditer(r"\bpanic\s*\(", masked):
            n = line_of(m.start())
            window = line_text(n) + "\n" + line_text(n - 1)
            if "PANIC:" not in window:
                add("UI-PANIC-002", n, "panic without PANIC: justification")

    if "UI-ALLOC-001" in rules and not in_contract and ("/ui_kit/" in norm or is_fixture):
        for m in re.finditer(r"\b(?:malloc|realloc)\s*\(", masked):
            add("UI-ALLOC-001", line_of(m.start()), "infallible growth/allocation in kit hot path")

    if "UI-THEME-001" in rules and not in_contract and ("/ui_kit/" in norm or is_fixture):
        for m in re.finditer(r"\bColor\s*\{|\bColor\s*\.\s*(?:new|rgba|from_u32)\b", masked):
            add("UI-THEME-001", line_of(m.start()), "raw color in kit component; use ColorToken")

    # ── P5.9 rules ──────────────────────────────────────────────────────────
    if "UI-IO-001" in rules:
        for m in io_re.finditer(masked):
            if in_view(m.start()):
                add("UI-IO-001", line_of(m.start()), "blocking IO/sleep inside a view/paint body")

    if "UI-DUP-KEY-001" in rules:
        seen = defaultdict(int)
        for m in key_occ_re.finditer(masked):
            f = func_at(funcs, m.start())
            if f is None:
                continue
            open_idx = m.end() - 1
            close = matching_paren(masked, open_idx)
            if close < 0:
                continue
            inner = text[open_idx + 1:close]
            args = split_args(inner)
            kind = m.group(2)
            if kind == "key" or m.group(1) == "b":
                if len(args) != 1:
                    continue
                lit = arg_literal(args[0])
                if lit is None:
                    continue
                # key("x").id()/tag() derives a suffix from an existing node
                # key; it does not create a second node with that key.
                if re.match(r"\s*\.\s*(?:id|tag|hash)\s*\(", text[close + 1:close + 40]):
                    continue
                sig = ("key", lit)
            else:
                if len(args) < 2:
                    continue
                lit = arg_literal(args[0])
                if lit is None:
                    continue
                # Only a literal suffix is compared. A suffix expression such
                # as (key.id() << 8) | i may intentionally repeat the literal
                # text in sibling statements; treating it as a duplicate needs
                # real AST/dataflow and is out of scope for this heuristic.
                if not all(re.fullmatch(r"\s*[0-9]+(?:[uUiIlLfF][0-9]*)?\s*", a) for a in args[1:]):
                    continue
                suffix = ",".join(re.sub(r"\s+", " ", a).strip() for a in args[1:])
                sig = (kind, lit, suffix)
            blocks = enclosing_blocks(masked, f["start"], m.start())
            block_id = blocks[-1] if blocks else f["start"]
            group = (f["start"], block_id, sig)
            seen[group] += 1
            n = line_of(m.start())
            if seen[group] > 1:
                add("UI-DUP-KEY-001", n,
                    f"duplicate literal key {lit!r} in one {f['name']} brace block")
            elif sig[0] == "key" and any(block_is_loop_body(masked, f["start"], b) for b in blocks):
                add("UI-DUP-KEY-001", n,
                    f"literal key {lit!r} repeats every loop iteration; include the index")

    if "UI-ICON-001" in rules:
        for m in icon_re.finditer(masked):
            n = line_of(m.start())
            window = code_window(n, 4, 6)
            if not re.search(r"\bsemantics\b|\blabel\b|\btest_id\b|\baria\b", window):
                add("UI-ICON-001", n, "icon-only node without an accessible label/name")

    if "UI-TOKEN-001" in rules:
        for m in color_re.finditer(masked):
            if in_view(m.start()):
                add("UI-TOKEN-001", line_of(m.start()), "raw Color constructor in view/paint code")
        for m in hex_re.finditer(text):
            # Strings are blanked in the masked copy; a match whose start is
            # blank and whose original byte is a quote is a string literal.
            # A '#' start is a comment and must not be flagged.
            if text[m.start()] not in "\"'" or masked[m.start():m.start() + 1].strip() != "":
                continue
            if in_view(m.start()):
                add("UI-TOKEN-001", line_of(m.start()), "raw #RRGGBB colour in view/paint code")

    if "UI-SAFE-001" in rules:
        for m in safe_re.finditer(masked):
            f = func_at(funcs, m.start())
            if f is None or f["name"] not in ("view", "paint") or f["unsafe"]:
                continue
            n = line_of(m.start())
            window = "\n".join(lines[max(0, n - 2):n + 1])
            if not boundary_re.search(window):
                add("UI-SAFE-001", n, "unsafe in app/view/paint code without a host-boundary proof")

    if "UI-PANIC-003" in rules:
        rel = os.path.relpath(p, root).replace(os.sep, "/")
        for m in panic3_re.finditer(masked):
            n = line_of(m.start())
            panic_hits.append({"path": rel, "line": n})
            if whitelist is not None and (rel, n) in whitelist:
                continue
            add("UI-PANIC-003", n, "unreachable/panic/trap site is not in PANIC_WHITELIST.md")

    return findings, panic_hits

# ── paths ───────────────────────────────────────────────────────────────────
def all_ch(d):
    if os.path.isfile(d):
        return [d]
    out = []
    for dp, _, fs in os.walk(d):
        if "/build/" in dp.replace(os.sep, "/"):
            continue
        for f in fs:
            if f.endswith(".ch"):
                out.append(os.path.join(dp, f))
    return sorted(out)

def ui_dirs(*bases):
    out = []
    for base in bases:
        if not os.path.isdir(base):
            continue
        for name in os.listdir(base):
            if name == "ui" or name.startswith("ui_"):
                out.append(os.path.join(base, name))
    return out

def app_dirs():
    return ui_dirs(os.path.join(root, "lang/compiled"), os.path.join(root, "lang/examples"))

def kit_dirs():
    return [
        os.path.join(root, "lang/libs/ui_kit/src"),
        os.path.join(root, "lang/libs/ui_patterns/src"),
        os.path.join(root, "lang/libs/ui_charts/src"),
    ]

def test_ui_dirs():
    base = os.path.join(root, "lang/tests/ui")
    return [os.path.join(base, "src"), os.path.join(base, "a11y_app/src"),
            os.path.join(base, "debug_app/src"), os.path.join(base, "shot/src")]

def paths_for(rule):
    if path:
        return [path]
    if rule == "UI-KEY-001":
        return [os.path.join(root, "lang/tests/ui/src")] + app_dirs()
    if rule in ("UI-PANIC-001", "UI-PANIC-002"):
        # P5.9 extends panic scans to UI tests/apps. Intentional language and
        # compiler-negative tests stay out (scan_file's is_lang_test excludes
        # anything under lang/tests that is not lang/tests/ui).
        return ui_dirs(os.path.join(root, "lang/libs"),
                       os.path.join(root, "lang/compiled"),
                       os.path.join(root, "lang/examples")) + test_ui_dirs()
    if rule in ("UI-A11Y-001", "UI-A11Y-002", "UI-ALLOC-001", "UI-THEME-001"):
        return [os.path.join(root, "lang/libs/ui_kit/src/component.ch")]
    if rule == "UI-LIST-001":
        return [os.path.join(root, "lang/tests/ui/src")]
    if rule in ("UI-IO-001", "UI-DUP-KEY-001", "UI-ICON-001", "UI-TOKEN-001",
                "UI-SAFE-001"):
        return ui_dirs(os.path.join(root, "lang/libs")) + app_dirs() + kit_dirs()
    if rule == "UI-PANIC-003":
        return (ui_dirs(os.path.join(root, "lang/libs"))
                + [os.path.join(root, "lang/libs/font"),
                   os.path.join(root, "lang/libs/image"),
                   os.path.join(root, "lang/libs/window")]
                + ui_dirs(os.path.join(root, "lang/compiled")))
    return app_dirs()

def scan(paths, rules, whitelist=None):
    fs, hits = [], []
    for p in paths:
        for f in all_ch(p):
            x, h = scan_file(f, rules, whitelist)
            fs += x
            hits += h
    return fs, hits

# ── panic whitelist ─────────────────────────────────────────────────────────
WL_REL = "lang/docs/ui/PANIC_WHITELIST.md"

def load_whitelist():
    entries, errors = {}, []
    full = os.path.join(root, WL_REL)
    if not os.path.isfile(full):
        return entries, [{"rule": "UI-PANIC-003", "path": full, "line": 1,
                          "message": "PANIC_WHITELIST.md is missing; fix: restore it"}]
    for n, line in enumerate(open(full, encoding="utf-8"), 1):
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) < 8:
            continue
        ident, callsite = cells[0], cells[1].strip("`")
        if ident in ("ID", "—", "-", "") or re.match(r"^:?-+:?$", ident):
            continue
        m = re.match(r"^(.+):(\d+)$", callsite)
        if not m:
            errors.append({"rule": "UI-PANIC-003", "path": full, "line": n,
                           "message": f"whitelist row {ident} has no path:line callsite; fix: use lang/.../file.ch:NN"})
            continue
        rel, ln = m.group(1).replace(os.sep, "/").lstrip("./"), int(m.group(2))
        proof, test = cells[3], cells[4]
        if not proof or proof in ("—", "-"):
            errors.append({"rule": "UI-PANIC-003", "path": full, "line": n,
                           "message": f"whitelist row {ident} has no mechanical proof; fix: state the local invariant"})
            continue
        if not test or test in ("—", "-"):
            errors.append({"rule": "UI-PANIC-003", "path": full, "line": n,
                           "message": f"whitelist row {ident} names no test/guard; fix: cite one"})
            continue
        entries[(rel, ln)] = {"id": ident, "callsite": callsite, "row": n,
                              "proof": proof, "test": test}
    return entries, errors

def stale_whitelist(entries, hits):
    errors = []
    hit_set = {(h["path"], h["line"]) for h in hits}
    for key, e in sorted(entries.items(), key=lambda kv: kv[1]["row"]):
        if key not in hit_set:
            errors.append({"rule": "UI-PANIC-003", "path": os.path.join(root, WL_REL),
                           "line": e["row"],
                           "message": f"stale whitelist entry {e['id']} ({e['callsite']}) no longer matches a trap site; fix: remove or update it"})
    return errors

# ── fixtures ────────────────────────────────────────────────────────────────
FX = os.path.join(root, "lang/tests/ui/fixtures/lint")

def fixtures_run():
    clean = os.path.join(FX, "clean")
    bads = {
        "bad_key": ("UI-KEY-001", os.path.join(FX, "bad_key")),
        "bad_unchecked": ("UI-PANIC-001", os.path.join(FX, "bad_unchecked")),
        "bad_panic": ("UI-PANIC-001", os.path.join(FX, "bad_panic")),
        "bad_raw": ("UI-RAW-001", os.path.join(FX, "bad_raw")),
        "bad_list": ("UI-LIST-001", os.path.join(FX, "bad_list")),
        "bad_a11y": ("UI-A11Y-001", os.path.join(FX, "bad_a11y")),
        "bad_a11y2": ("UI-A11Y-002", os.path.join(FX, "bad_a11y2")),
        "bad_panic2": ("UI-PANIC-002", os.path.join(FX, "bad_panic2")),
        "bad_alloc": ("UI-ALLOC-001", os.path.join(FX, "bad_alloc")),
        "bad_theme": ("UI-THEME-001", os.path.join(FX, "bad_theme")),
        "bad_io": ("UI-IO-001", os.path.join(FX, "bad_io")),
        "bad_dup_key": ("UI-DUP-KEY-001", os.path.join(FX, "bad_dup_key")),
        "bad_icon": ("UI-ICON-001", os.path.join(FX, "bad_icon")),
        "bad_token": ("UI-TOKEN-001", os.path.join(FX, "bad_token")),
        "bad_panic3": ("UI-PANIC-003", os.path.join(FX, "bad_panic3")),
        "bad_safe": ("UI-SAFE-001", os.path.join(FX, "bad_safe")),
    }
    ok = True
    clean_findings, _ = scan([clean], RULES)
    if clean_findings:
        ok = False
    result = {"clean": "pass" if not clean_findings else "fail", "bad": {}, "counts": {}}
    for name, (rule, badpath) in bads.items():
        f, _ = scan([badpath], [rule])
        passed = any(x["rule"] == rule for x in f)
        result["bad"][name] = "fail" if passed else "pass"
        result["counts"][rule] = result["counts"].get(rule, 0) + (1 if passed else 0)
        ok = ok and passed
    # Seeded multi-rule app: it must trip at least three independent rules.
    multi = os.path.join(FX, "bad_multi")
    multi_findings, _ = scan([multi], RULES)
    multi_rules = sorted({x["rule"] for x in multi_findings})
    result["multi"] = {"rules": multi_rules, "caught": len(multi_rules) >= 3}
    ok = ok and len(multi_rules) >= 3
    if as_json:
        print(json.dumps({"fixtures": result, "counts": result["counts"],
                          "status": "pass" if ok else "fail"}, sort_keys=True))
    else:
        print(f"ui-lint fixtures: clean={result['clean']} "
              + " ".join(f"{k}={v}" for k, v in result["bad"].items()))
        print(f"ui-lint fixtures: multi caught={len(multi_rules)} rules={','.join(multi_rules)}")
        print("ui-lint: PASS" if ok else "ui-lint: FAIL")
    sys.exit(0 if ok else 1)

# ── opt-out ─────────────────────────────────────────────────────────────────
if opt_out:
    skipped = {"status": "skipped", "reason": "opt-out", "flag": opt_out,
               "ci": "off", "note": "explicit migration opt-out; CI must not use this"}
    if as_json:
        print(json.dumps(skipped, sort_keys=True))
    else:
        print(f"ui-lint: SKIPPED (opt-out {opt_out}; CI must stay on)")
    sys.exit(0)

if fixtures:
    fixtures_run()

# ── normal scan ─────────────────────────────────────────────────────────────
wl, wl_errors = load_whitelist()
findings = []
panic_hits = []
for rule in RULES:
    if rule == "UI-PANIC-003":
        fs, hits = scan(paths_for(rule), [rule], wl)
        panic_hits += hits
    else:
        fs, _ = scan(paths_for(rule), [rule])
    findings += fs
# Line-precise whitelist entries are only validated on a full-tree scan; a
# --path run intentionally sees a subset and cannot judge staleness.
if path is None:
    findings += wl_errors
    findings += stale_whitelist(wl, panic_hits)

counts = {r: sum(1 for f in findings if f["rule"] == r) for r in RULES}
status = "pass" if not findings else "fail"
if as_json:
    print(json.dumps({"findings": findings, "counts": counts, "status": status,
                      "whitelist": {"entries": len(wl), "hits": len(panic_hits)},
                      "mode": "source-heuristics"}, sort_keys=True))
else:
    for f in findings:
        print(f"{f['path']}:{f['line']}: {f['rule']}: {f['message']}")
    print(f"ui-lint: {status} ({len(findings)} findings; "
          f"UI-PANIC-003 {len(panic_hits)} hits, {len(wl)} whitelisted)")
sys.exit(0 if not findings else 1)
PY
