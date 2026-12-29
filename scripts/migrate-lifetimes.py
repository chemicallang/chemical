#!/usr/bin/env python3
"""A1.23 legacy-lifetime to origin-only migration helper.

Rewrites the safely-inferable legacy lifetime syntax accepted by Chemical:

  * generic/function/struct/impl lifetime binders  `<'a, T>` -> `<T>`
  * generic lifetime arguments                     `Holder<'a, T>` -> `Holder<T>`
  * reference lifetime annotations                 `&'a T` -> `&T`
  * return lifetime prefixes                       `: 'self string_view` -> `: string_view`
  * higher-ranked lifetime binders                 `for<'a> (x: &'a T) => &'a T` -> `(x: &T) => &T`
  * outlives / lifetime where bounds               `where 'a : 'b`, `T : 'a`

`'static` is preserved verbatim. Comments and string/char literals are tokenized
opaque and never rewritten. Origin inference and `@from(...)` are accepted by
the origin-only output; the compiler's `--deny-legacy-lifetimes` strict mode
can verify migrated files.

The tool is intentionally conservative. When removing explicit lifetimes
would change the return-origin contract (for example a multi-input function
whose explicit return lifetime names one input and therefore needs
`@from(param)`), or a lifetime appears in an unclassified position, the file is
reported for manual review and is NOT rewritten (even in `--write` mode).

Usage:
    python3 scripts/migrate-lifetimes.py <file-or-dir>...             # dry run
    python3 scripts/migrate-lifetimes.py --diff <file-or-dir>...      # show diffs
    python3 scripts/migrate-lifetimes.py --write <file-or-dir>...     # rewrite

Exit status: 0 = success/no manual review, 1 = manual-review/unresolved cases,
2 = command or I/O error. No third-party packages are used.
"""
from __future__ import annotations

import argparse
import difflib
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, Optional, Sequence

SKIP_DIR_NAMES = {".git", "__pycache__", "build", "node_modules"}
PRIMITIVE_TYPE_NAMES = {
    "void", "bool", "char", "int", "uint", "float", "double",
    "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64",
    "f32", "f64", "isize", "usize", "size_t", "intptr_t", "uintptr_t",
    "byte", "ubyte", "short", "ushort", "long", "ulong",
}
BORROW_TYPE_NAMES = {
    "span", "mut_span", "string_view", "str", "string", "string_builder",
    "FutureHandle", "Chunk", "slice_pair",
}


@dataclass
class Token:
    kind: str
    text: str
    start: int
    end: int


@dataclass
class Edit:
    start: int
    end: int
    replacement: str


def _is_ident_start(ch: str) -> bool:
    return ch == "_" or ch.isalpha()


def _is_ident_part(ch: str) -> bool:
    return ch == "_" or ch.isalnum()


def _universal_block_end(source: str, start: int) -> int:
    """Return the end offset of a #universal component block.

    Universal component bodies contain JS/CSS-like text that is not Chemical
    syntax. Migration must treat the whole component block as opaque so
    apostrophes in JS/CSS selectors/font names are never mistaken for lifetime
    tokens. Returns start if no opening brace is found.
    """
    n = len(source)
    i = start
    while i < n and source[i] not in "{;\n":
        i += 1
    if i >= n or source[i] != "{":
        return start
    depth = 0
    while i < n:
        ch = source[i]
        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            i += 2
            while i < n and source[i] not in "\r\n":
                i += 1
            continue
        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            i += 2
            while i + 1 < n and not (source[i] == "*" and source[i + 1] == "/"):
                i += 1
            i = min(n, i + 2)
            continue
        if ch in "\"'`":
            quote = ch
            i += 1
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if source[i] == quote:
                    i += 1
                    break
                i += 1
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return i


def tokenize(source: str) -> list[Token]:
    """Tokenize enough Chemical lexical structure for a safe syntax rewrite."""
    tokens: list[Token] = []
    n = len(source)
    i = 0

    def emit(kind: str, start: int, end: int) -> None:
        tokens.append(Token(kind, source[start:end], start, end))

    while i < n:
        ch = source[i]

        if ch == "#" and i + 1 < n and _is_ident_start(source[i + 1]):
            j = i + 1
            while j < n and _is_ident_part(source[j]):
                j += 1
            macro = source[i + 1:j]
            if macro in {
                "universal", "universal_test", "html", "css", "js",
                "json", "globaljs", "globalcss", "styled", "shell",
            }:
                uend = _universal_block_end(source, j)
                if uend > j:
                    emit("string", i, uend)
                    i = uend
                    continue

        if ch in " \t\r\n\f\v":
            start = i
            while i < n and source[i] in " \t\r\n\f\v":
                i += 1
            emit("ws", start, i)
            continue

        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            start = i
            i += 2
            while i < n and source[i] not in "\r\n":
                i += 1
            emit("comment", start, i)
            continue

        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            start = i
            i += 2
            while i + 1 < n and not (source[i] == "*" and source[i + 1] == "/"):
                i += 1
            i = min(n, i + 2)
            emit("comment", start, i)
            continue

        if ch == '"':
            start = i
            if source.startswith('"""', i):
                i += 3
                while i < n and not source.startswith('"""', i):
                    if source[i] == "\\" and i + 1 < n:
                        i += 2
                    else:
                        i += 1
                if i < n:
                    i += 3
                emit("string", start, i)
                continue
            i += 1
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                elif source[i] == '"':
                    i += 1
                    break
                else:
                    i += 1
            emit("string", start, i)
            continue

        if ch == "`":
            # Raw/template literal: keep opaque so embedded text is untouched.
            start = i
            i += 1
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                elif source[i] == "`":
                    i += 1
                    break
                else:
                    i += 1
            emit("string", start, i)
            continue

        if ch == "'":
            start = i
            i += 1
            if i < n and _is_ident_start(source[i]):
                j = i + 1
                while j < n and _is_ident_part(source[j]):
                    j += 1
                if j < n and source[j] == "'":
                    # Character literal whose payload happens to be an identifier.
                    i = j + 1
                    emit("char", start, i)
                    continue
                i = j
                emit("lifetime", start, i)
                continue
            # Escape or non-identifier character literal.
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                elif source[i] == "'":
                    i += 1
                    break
                elif source[i] in "\r\n":
                    break
                else:
                    i += 1
            emit("char", start, i)
            continue

        if _is_ident_start(ch):
            start = i
            i += 1
            while i < n and _is_ident_part(source[i]):
                i += 1
            emit("ident", start, i)
            continue

        if ch.isdigit():
            start = i
            i += 1
            while i < n and (source[i].isalnum() or source[i] in "._"):
                i += 1
            emit("num", start, i)
            continue

        # Multi-character punctuation that must not be mistaken for `<`/`>`/`:`.
        two = source[i:i + 2]
        three = source[i:i + 3]
        if three == "...":
            i += 3
            emit("punct", i - 3, i)
            continue
        if two in ("=>", "->", "<=", ">=", "==", "!=", "::", "&&", "||",
                   "+=", "-=", "*=", "/=", "%=", "..", "++", "--"):
            i += 2
            emit("punct", i - 2, i)
            continue
        if ch in "<>" and two in ("<<", ">>"):
            # Keep shift/nested-generic brackets as single characters so nested
            # generic closing `>>` never hides a `>`.
            i += 2
            emit("punct", i - 2, i - 1)
            emit("punct", i - 1, i)
            continue

        i += 1
        emit("punct", i - 1, i)

    return tokens


def is_trivia(tok: Token) -> bool:
    return tok.kind in ("ws", "comment")


def code_indices(tokens: Sequence[Token]) -> list[int]:
    return [i for i, t in enumerate(tokens) if not is_trivia(t)]


def next_code(tokens: Sequence[Token], idx: int) -> Optional[int]:
    for j in range(idx + 1, len(tokens)):
        if not is_trivia(tokens[j]):
            return j
    return None


def prev_code(tokens: Sequence[Token], idx: int) -> Optional[int]:
    for j in range(idx - 1, -1, -1):
        if not is_trivia(tokens[j]):
            return j
    return None


def line_number(source: str, offset: int) -> int:
    return source.count("\n", 0, offset) + 1


def apply_edits(source: str, edits: Iterable[Edit]) -> str:
    ordered = sorted(edits, key=lambda e: (e.start, e.end))
    last_end = -1
    for edit in ordered:
        if edit.start < last_end or edit.start > edit.end:
            raise ValueError(f"overlapping or invalid edit {edit}")
        last_end = edit.end
    out = source
    for edit in reversed(ordered):
        out = out[:edit.start] + edit.replacement + out[edit.end:]
    return out


def _consume_horizontal_ws(source: str, pos: int) -> int:
    while pos < len(source) and source[pos] in " \t":
        pos += 1
    return pos


def strip_hrtb_binders(source: str) -> tuple[str, bool]:
    """Remove `for<'a, ...>` HRTB binder heads (leaving the function type)."""
    tokens = tokenize(source)
    edits: list[Edit] = []
    code = code_indices(tokens)
    for pos, idx in enumerate(code):
        tok = tokens[idx]
        if tok.kind != "ident" or tok.text != "for":
            continue
        if pos + 1 >= len(code) or tokens[code[pos + 1]].text != "<":
            continue
        open_tok = tokens[code[pos + 1]]
        depth = 0
        close_idx = None
        inside_ok = True
        saw_lifetime = False
        for k in range(pos + 1, len(code)):
            t = tokens[code[k]]
            if t.text == "<":
                depth += 1
            elif t.text == ">":
                depth -= 1
                if depth == 0:
                    close_idx = code[k]
                    break
            elif depth == 1:
                if t.kind == "lifetime":
                    if t.text != "'static":
                        saw_lifetime = True
                elif t.text != ",":
                    inside_ok = False
            elif depth > 1:
                inside_ok = False
        if close_idx is None or not inside_ok or not saw_lifetime:
            continue
        close_tok = tokens[close_idx]
        end = _consume_horizontal_ws(source, close_tok.end)
        edits.append(Edit(tok.start, end, ""))
    if not edits:
        return source, False
    return apply_edits(source, edits), True


def strip_reference_lifetimes(source: str) -> tuple[str, bool]:
    """Remove `'a` from `&'a T` / `&'a mut T` (never `'static`)."""
    tokens = tokenize(source)
    edits: list[Edit] = []
    for idx, tok in enumerate(tokens):
        if tok.kind != "lifetime" or tok.text == "'static":
            continue
        prev_i = prev_code(tokens, idx)
        if prev_i is None:
            continue
        is_ref = tokens[prev_i].text == "&"
        if not is_ref and tokens[prev_i].text == "mut":
            before_mut = prev_code(tokens, prev_i)
            is_ref = before_mut is not None and tokens[before_mut].text == "&"
        if not is_ref:
            continue
        start = tok.start
        # For `&'a T` absorb surrounding horizontal whitespace to yield `&T`.
        # For `&mut 'a self` keep the space before the lifetime so `mut` and
        # `self` do not merge when the lifetime + trailing space are removed.
        if tokens[prev_i].text == "&" and idx > 0 and tokens[idx - 1].kind == "ws" \
                and "\n" not in tokens[idx - 1].text and "\r" not in tokens[idx - 1].text \
                and idx - 1 == prev_i + 1:
            start = tokens[idx - 1].start
        end = _consume_horizontal_ws(source, tok.end)
        edits.append(Edit(start, end, ""))
    if not edits:
        return source, False
    return apply_edits(source, edits), True


def strip_return_prefix_lifetimes(source: str) -> tuple[str, bool]:
    """Remove return/type-prefix lifetimes such as `: 'self string_view`."""
    tokens = tokenize(source)
    edits: list[Edit] = []
    for idx, tok in enumerate(tokens):
        if tok.kind != "lifetime" or tok.text == "'static":
            continue
        prev_i = prev_code(tokens, idx)
        if prev_i is None or tokens[prev_i].text != ":":
            continue
        end = _consume_horizontal_ws(source, tok.end)
        edits.append(Edit(tok.start, end, ""))
    if not edits:
        return source, False
    return apply_edits(source, edits), True


def strip_where_lifetimes(source: str) -> tuple[str, bool]:
    """Remove outlives constraints and non-static lifetime bounds in `where`."""
    tokens = tokenize(source)
    code = code_indices(tokens)
    edits: list[Edit] = []

    pos = 0
    while pos < len(code):
        idx = code[pos]
        tok = tokens[idx]
        if tok.kind != "ident" or tok.text != "where":
            pos += 1
            continue

        # Find the extent of this where clause: stop at top-level body/end
        # delimiter. Nested generic angles/parens/brackets/braces are tracked.
        depth = {"(": 0, "[": 0, "{": 0, "<": 0}
        end_code_pos = None
        scan = pos + 1
        while scan < len(code):
            t = tokens[code[scan]]
            text = t.text
            top = all(v == 0 for v in depth.values())
            if top and text in ("{", ";", "=>", "@", "["):
                end_code_pos = scan
                break
            if text in ("(", "[", "{", "<"):
                if text == "<":
                    depth["<"] += 1
                else:
                    depth[text] += 1
            elif text in (")", "]", "}"):
                key = {")": "(", "]": "[", "}": "{"}[text]
                if depth[key] > 0:
                    depth[key] -= 1
            elif text == ">":
                if depth["<"] > 0:
                    depth["<"] -= 1
            scan += 1
        if end_code_pos is None:
            end_code_pos = len(code)
        end_token_idx = code[end_code_pos] if end_code_pos < len(code) else None
        end_last_bound_idx = code[end_code_pos - 1] if end_code_pos > pos + 1 else None

        # Split clause into comma-separated constraints at top level.
        items: list[list[int]] = []
        current: list[int] = []
        nest = 0
        for k in range(pos + 1, end_code_pos):
            t = tokens[code[k]]
            if t.text in ("(", "[", "{", "<"):
                nest += 1
            elif t.text in (")", "]", "}", ">"):
                if nest > 0:
                    nest -= 1
            if t.text == "," and nest == 0:
                if current:
                    items.append(current)
                current = []
                continue
            current.append(code[k])
        if current:
            items.append(current)

        changed = False
        kept_texts: list[str] = []
        for item in items:
            first = tokens[item[0]]
            last = tokens[item[-1]]
            raw_item = source[first.start:last.end]
            if first.kind == "lifetime":
                # `where 'a : 'b` (or `'a : 'static`) is wholly a legacy
                # outlives declaration: drop the whole constraint.
                changed = True
                continue

            # Find top-level ':' in this item.
            colon_token: Optional[Token] = None
            nest = 0
            colon_pos = None
            for j, tidx in enumerate(item):
                t = tokens[tidx]
                if t.text in ("(", "[", "{", "<"):
                    nest += 1
                elif t.text in (")", "]", "}", ">"):
                    if nest > 0:
                        nest -= 1
                elif t.text == ":" and nest == 0:
                    colon_token = t
                    colon_pos = j
                    break
            if colon_token is None:
                kept_texts.append(raw_item)
                continue

            lhs_text = source[first.start:colon_token.start].strip()
            # Split RHS bounds by top-level '+'.
            bounds: list[list[int]] = []
            cur: list[int] = []
            nest = 0
            for tidx in item[colon_pos + 1:]:
                t = tokens[tidx]
                if t.text in ("(", "[", "{", "<"):
                    nest += 1
                elif t.text in (")", "]", "}", ">"):
                    if nest > 0:
                        nest -= 1
                if t.text == "+" and nest == 0:
                    if cur:
                        bounds.append(cur)
                    cur = []
                else:
                    cur.append(tidx)
            if cur:
                bounds.append(cur)

            kept_bounds: list[str] = []
            item_changed = False
            for bound in bounds:
                bfirst = tokens[bound[0]]
                blast = tokens[bound[-1]]
                if len(bound) == 1 and bfirst.kind == "lifetime":
                    if bfirst.text == "'static":
                        kept_bounds.append(source[bfirst.start:blast.end])
                    else:
                        item_changed = True
                    continue
                kept_bounds.append(source[bfirst.start:blast.end])

            if not kept_bounds:
                changed = True
                continue
            if item_changed:
                changed = True
                kept_texts.append(f"{lhs_text} : " + " + ".join(kept_bounds))
            else:
                kept_texts.append(raw_item)

        if not changed:
            pos = end_code_pos
            continue

        if kept_texts:
            if end_token_idx is not None:
                replace_end = tokens[end_token_idx].start
            elif end_last_bound_idx is not None:
                replace_end = tokens[end_last_bound_idx].end
            else:
                replace_end = tok.end
            replacement = " " + ", ".join(kept_texts) + " "
            edits.append(Edit(tok.end, replace_end, replacement))
        else:
            if end_token_idx is not None:
                remove_end = tokens[end_token_idx].start
            else:
                remove_end = len(source)
            edits.append(Edit(tok.start, remove_end, ""))
        pos = end_code_pos

    if not edits:
        return source, False
    return apply_edits(source, edits), True


def _find_angle_pairs(tokens: Sequence[Token]) -> list[tuple[int, int]]:
    """Return (open_index, close_index) for innermost matched `<...>` pairs."""
    code = code_indices(tokens)
    stack: list[int] = []
    pairs: list[tuple[int, int]] = []
    for idx in code:
        text = tokens[idx].text
        if text == "<":
            stack.append(idx)
        elif text == ">":
            if stack:
                open_idx = stack.pop()
                pairs.append((open_idx, idx))
    return pairs


def strip_generic_angle_lifetimes_once(source: str) -> tuple[str, bool]:
    """Strip non-static lifetime items from innermost generic/binder lists."""
    tokens = tokenize(source)
    code = code_indices(tokens)
    pairs = _find_angle_pairs(tokens)
    edits: list[Edit] = []
    # Only innermost pairs (no nested '<' token inside) this pass.
    pair_set = {o for o, _ in pairs}
    for open_idx, close_idx in pairs:
        if any(open_idx < code[k] < close_idx and tokens[code[k]].text == "<"
               for k in range(len(code)) if code[k] > open_idx and code[k] < close_idx):
            continue
        # Split inner text into top-level comma-separated items.
        items: list[list[int]] = []
        current: list[int] = []
        nest = 0
        for k in range(len(code)):
            cidx = code[k]
            if cidx <= open_idx or cidx >= close_idx:
                continue
            t = tokens[cidx]
            if t.text in ("(", "[", "{"):
                nest += 1
            elif t.text in (")", "]", "}"):
                if nest > 0:
                    nest -= 1
            if t.text == "," and nest == 0:
                if current:
                    items.append(current)
                current = []
                continue
            current.append(cidx)
        if current:
            items.append(current)
        if not items:
            continue

        removable = []
        for item in items:
            if len(item) == 1 and tokens[item[0]].kind == "lifetime" \
                    and tokens[item[0]].text != "'static":
                removable.append(True)
            else:
                removable.append(False)
        if not any(removable):
            continue

        item_spans = [(tokens[item[0]].start, tokens[item[-1]].end) for item in items]
        if all(removable):
            start = tokens[open_idx].start
            end = tokens[close_idx].end
            # Collapse one side of surrounding horizontal whitespace for forms
            # like `func <'a> f` so removing the empty list doesn't double it.
            if start > 0 and source[start - 1] in " \t" and end < len(source) and source[end] in " \t":
                end = _consume_horizontal_ws(source, end)
            edits.append(Edit(start, end, ""))
            continue

        run_start = None
        for i in range(len(items) + 1):
            is_rem = i < len(items) and removable[i]
            if is_rem and run_start is None:
                run_start = i
            elif not is_rem and run_start is not None:
                run_end = i - 1
                if run_end < len(items) - 1:
                    start = item_spans[run_start][0]
                    end = item_spans[run_end + 1][0]
                else:
                    start = item_spans[run_start - 1][1]
                    end = item_spans[run_end][1]
                edits.append(Edit(start, end, ""))
                run_start = None

    if not edits:
        return source, False
    return apply_edits(source, edits), True


def strip_generic_angle_lifetimes(source: str, max_passes: int = 200) -> tuple[str, bool]:
    changed_any = False
    for _ in range(max_passes):
        source, changed = strip_generic_angle_lifetimes_once(source)
        if not changed:
            break
        changed_any = True
    return source, changed_any


def strip_space_separated_struct_lifetimes(source: str) -> tuple[str, bool]:
    """Remove legacy `struct Name 'a` space-separated lifetime parameters."""
    tokens = tokenize(source)
    code = code_indices(tokens)
    edits: list[Edit] = []
    for pos, idx in enumerate(code):
        tok = tokens[idx]
        if tok.kind != "ident" or tok.text != "struct":
            continue
        if pos + 1 >= len(code):
            continue
        name_tok = tokens[code[pos + 1]]
        if name_tok.kind != "ident":
            continue
        # Collect consecutive lifetime parameter tokens immediately after name.
        k = pos + 2
        lifetime_tokens: list[Token] = []
        while k < len(code) and tokens[code[k]].kind == "lifetime":
            lifetime_tokens.append(tokens[code[k]])
            k += 1
        if not lifetime_tokens:
            continue
        nonstatic = [t for t in lifetime_tokens if t.text != "'static"]
        if not nonstatic or len(nonstatic) != len(lifetime_tokens):
            # Keep `'static` untouched; mixed static/named binders are unusual
            # enough to leave for manual review (remaining-lifetime detector).
            continue
        start = lifetime_tokens[0].start
        if pos + 2 > 0 and tokens[code[pos + 2] - 1].kind == "ws" \
                and "\n" not in tokens[code[pos + 2] - 1].text \
                and "\r" not in tokens[code[pos + 2] - 1].text \
                and code[pos + 2] - 1 == code[pos + 1] + 1:
            start = tokens[code[pos + 2] - 1].start
        end = lifetime_tokens[-1].end
        edits.append(Edit(start, end, ""))
    if not edits:
        return source, False
    return apply_edits(source, edits), True


def transform_source(source: str) -> str:
    """Apply all safe mechanical rewrites."""
    for fn in (
        strip_hrtb_binders,
        strip_reference_lifetimes,
        strip_where_lifetimes,
        strip_return_prefix_lifetimes,
        strip_generic_angle_lifetimes,
        strip_space_separated_struct_lifetimes,
    ):
        source, _ = fn(source)
    return source


# ---------------------------------------------------------------------------
# Conservative manual-review analysis (runs on the original source)
# ---------------------------------------------------------------------------

@dataclass
class ManualIssue:
    line: int
    message: str


def _find_matching_paren(tokens: Sequence[Token], open_idx: int) -> Optional[int]:
    depth = 0
    for idx in range(open_idx, len(tokens)):
        t = tokens[idx]
        if t.kind in ("ws", "comment"):
            continue
        if t.text == "(":
            depth += 1
        elif t.text == ")":
            depth -= 1
            if depth == 0:
                return idx
    return None


def _split_top_level(tokens: Sequence[Token], full_indices: Sequence[int], sep: str = ",") -> list[list[int]]:
    parts: list[list[int]] = []
    current: list[int] = []
    depth = 0
    for idx in full_indices:
        t = tokens[idx]
        if t.kind in ("ws", "comment"):
            continue
        if t.text in ("(", "[", "{", "<"):
            depth += 1
        elif t.text in (")", "]", "}", ">"):
            if depth > 0:
                depth -= 1
        if t.text == sep and depth == 0:
            if current:
                parts.append(current)
            current = []
            continue
        current.append(idx)
    if current:
        parts.append(current)
    return parts


def _lifetimes_in(tokens: Sequence[Token], indices: Iterable[int]) -> set[str]:
    out: set[str] = set()
    for idx in indices:
        t = tokens[idx]
        if t.kind == "lifetime" and t.text != "'static":
            out.add(t.text)
    return out


def _has_from_annotation(tokens: Sequence[Token], func_idx: int, signature_end: int) -> bool:
    # Trailing annotation in signature (before body/end).
    for i in range(func_idx, signature_end):
        t = tokens[i]
        if t.kind == "punct" and t.text == "@":
            nxt = next_code(tokens, i)
            if nxt is not None and tokens[nxt].kind == "ident" and tokens[nxt].text == "from":
                return True
    # Leading annotation(s) directly before func.
    cur = prev_code(tokens, func_idx)
    while cur is not None:
        t = tokens[cur]
        if t.text == ")":
            # Find matching '(' backward.
            depth = 0
            j = cur
            while j >= 0:
                if tokens[j].text == ")":
                    depth += 1
                elif tokens[j].text == "(":
                    depth -= 1
                    if depth == 0:
                        break
                j -= 1
            if j >= 0:
                name_idx = prev_code(tokens, j)
                if name_idx is not None and tokens[name_idx].kind == "ident" and tokens[name_idx].text == "from":
                    at_idx = prev_code(tokens, name_idx)
                    if at_idx is not None and tokens[at_idx].text == "@":
                        return True
                cur = name_idx
                continue
        if t.kind == "ident" and t.text == "from":
            at_idx = prev_code(tokens, cur)
            if at_idx is not None and tokens[at_idx].text == "@":
                return True
        # Stop at likely previous declaration / statement boundary.
        if t.text in ("{", "}", ";"):
            break
        cur = prev_code(tokens, cur)
    return False


def _param_info(tokens: Sequence[Token], segment: list[int]) -> tuple[str, set[str], bool]:
    """Extract (name, lifetimes, may_carry_origin) for a parameter."""
    texts = [tokens[i] for i in segment]
    # Find top-level ':' for `name : type`.
    colon_pos = None
    depth = 0
    for j, t in enumerate(texts):
        if t.text in ("(", "[", "{", "<"):
            depth += 1
        elif t.text in (")", "]", "}", ">"):
            if depth > 0:
                depth -= 1
        elif t.text == ":" and depth == 0:
            colon_pos = j
            break
    if colon_pos is not None:
        name_tokens = [t for t in texts[:colon_pos] if t.kind == "ident"]
        name = name_tokens[-1].text if name_tokens else "?"
        type_tokens = texts[colon_pos + 1:]
    else:
        name = texts[-1].text if texts else "?"
        type_tokens = texts

    lifetimes = {t.text for t in type_tokens if t.kind == "lifetime" and t.text != "'static"}
    has_ref = any(t.text == "&" for t in type_tokens)
    ident_names = {t.text for t in type_tokens if t.kind == "ident"}
    # Conservative: primitives/raw pointers carry no origin; any other named,
    # generic, aggregate, reference or known view type may carry an origin.
    stripped_idents = {n for n in ident_names if n not in ("mut", "const", "raw", "self")}
    if has_ref or lifetimes:
        may_carry = True
    elif not stripped_idents:
        may_carry = False
    elif stripped_idents <= PRIMITIVE_TYPE_NAMES:
        may_carry = False
    elif all(t.text == "*" for t in type_tokens if t.kind == "punct") and stripped_idents <= PRIMITIVE_TYPE_NAMES:
        may_carry = False
    else:
        # Known views or composite/unknown type names, including generic T.
        may_carry = True
    return name, lifetimes, may_carry


def detect_manual_reviews(source: str) -> list[ManualIssue]:
    """Report constructs that cannot be rewritten safely without @from/review."""
    issues: list[ManualIssue] = []
    tokens = tokenize(source)
    code = code_indices(tokens)

    # 1. Function declarations with explicit return lifetimes tied to inputs.
    for pos, idx in enumerate(code):
        tok = tokens[idx]
        if tok.kind != "ident" or tok.text != "func":
            continue
        scan = pos + 1
        # Optional generic parameter list.
        if scan < len(code) and tokens[code[scan]].text == "<":
            depth = 0
            while scan < len(code):
                t = tokens[code[scan]]
                if t.text == "<":
                    depth += 1
                elif t.text == ">":
                    depth -= 1
                    if depth == 0:
                        scan += 1
                        break
                scan += 1
        # Optional function name (extension functions may start with '(').
        if scan < len(code) and tokens[code[scan]].kind == "ident":
            scan += 1
        if scan >= len(code) or tokens[code[scan]].text != "(":
            continue
        open_paren_idx = code[scan]
        close_paren_idx = _find_matching_paren(tokens, open_paren_idx)
        if close_paren_idx is None:
            continue
        close_pos = code.index(close_paren_idx)
        param_indices = [i for i in code if open_paren_idx < i < close_paren_idx]
        param_segments = _split_top_level(tokens, param_indices, ",")
        params: dict[str, tuple[set[str], bool]] = {}
        for seg in param_segments:
            pname, plifetimes, pcarry = _param_info(tokens, seg)
            params[pname] = (plifetimes, pcarry)

        # Scan signature tail up to body/semicolon; split return and where.
        tail_pos = close_pos + 1
        ret_indices: list[int] = []
        where_indices: list[int] = []
        sig_end_idx = None
        in_where = False
        depth = 0
        while tail_pos < len(code):
            ti = code[tail_pos]
            t = tokens[ti]
            if t.text in ("(", "[", "{", "<"):
                if t.text == "{" and depth == 0:
                    sig_end_idx = ti
                    break
                depth += 1
            elif t.text in (")", "]", "}"):
                if t.text == "}" and depth == 0:
                    sig_end_idx = ti
                    break
                if depth > 0:
                    depth -= 1
            elif t.text == ">":
                if depth > 0:
                    depth -= 1
            elif depth == 0:
                if t.text == ";":
                    sig_end_idx = ti
                    break
                if t.kind == "ident" and t.text == "where":
                    in_where = True
                    tail_pos += 1
                    continue
                if t.text == "[" and in_where:
                    # trailing effect list after where clause
                    sig_end_idx = ti
                    break
            if in_where:
                where_indices.append(ti)
            else:
                ret_indices.append(ti)
            tail_pos += 1
        if sig_end_idx is None and tail_pos < len(code):
            sig_end_idx = code[tail_pos]
        sig_end = sig_end_idx if sig_end_idx is not None else (code[-1] + 1 if code else 0)

        if _has_from_annotation(tokens, idx, sig_end):
            continue

        ret_lifetimes = _lifetimes_in(tokens, ret_indices)
        if not ret_lifetimes:
            continue

        # Outlives graph from where constraints: `'a : 'b` => edge a -> b.
        edges: dict[str, set[str]] = {}
        for seg in _split_top_level(tokens, where_indices, ","):
            code_seg = [tokens[i] for i in seg]
            if len(code_seg) >= 3 and code_seg[0].kind == "lifetime" and code_seg[1].text == ":":
                lhs = code_seg[0].text
                for t in code_seg[2:]:
                    if t.kind == "lifetime" and t.text != "'static" and t.text != ",":
                        edges.setdefault(lhs, set()).add(t.text)

        def can_flow(src_life: str, dst_life: str) -> bool:
            if src_life == dst_life:
                return True
            seen = set()
            stack_l = [src_life]
            while stack_l:
                cur = stack_l.pop()
                for nxt in edges.get(cur, ()):
                    if nxt == dst_life:
                        return True
                    if nxt not in seen:
                        seen.add(nxt)
                        stack_l.append(nxt)
            return False

        sources: set[str] = set()
        unmapped: list[str] = []
        for ret_life in sorted(ret_lifetimes):
            matched_any = False
            for pname, (plifetimes, _) in params.items():
                if ret_life == "'self" and pname == "self":
                    sources.add(pname)
                    matched_any = True
                    continue
                if any(can_flow(pl, ret_life) for pl in plifetimes):
                    sources.add(pname)
                    matched_any = True
            if not matched_any:
                unmapped.append(ret_life)

        if unmapped:
            issues.append(ManualIssue(
                line_number(source, tok.start),
                f"function here returns explicit lifetime(s) {', '.join(sorted(unmapped))} "
                "that do not map to a parameter; review manually (use @from(...) or 'static)",
            ))
            continue

        # Every other potentially origin-carrying parameter would be added to
        # the inferred union after stripping; preserve the narrower contract by
        # reporting @from(...) rather than silently widening.
        all_carriers = {pname for pname, (_, carry) in params.items() if carry}
        extra = sorted(all_carriers - sources)
        if extra:
            suggestion = ", ".join(sorted(sources))
            issues.append(ManualIssue(
                line_number(source, tok.start),
                f"function returns lifetime(s) {', '.join(sorted(ret_lifetimes))} tied to "
                f"parameter(s) {suggestion}, but parameter(s) {', '.join(extra)} may also carry origins; "
                f"add `@from({suggestion})` manually before stripping (inferred union would widen the contract)",
            ))
            continue

    # 2. Higher-ranked function types with explicit return lifetime ties.
    for pos, idx in enumerate(code):
        tok = tokens[idx]
        if tok.kind != "ident" or tok.text != "for":
            continue
        if pos + 1 >= len(code) or tokens[code[pos + 1]].text != "<":
            continue
        depth = 0
        close_pos = None
        for k in range(pos + 1, len(code)):
            t = tokens[code[k]]
            if t.text == "<":
                depth += 1
            elif t.text == ">":
                depth -= 1
                if depth == 0:
                    close_pos = k
                    break
        if close_pos is None or close_pos + 1 >= len(code):
            continue
        if tokens[code[close_pos + 1]].text != "(":
            continue
        open_paren_idx = code[close_pos + 1]
        close_paren_idx = _find_matching_paren(tokens, open_paren_idx)
        if close_paren_idx is None:
            continue
        # Find `=>` after parameters.
        arrow_idx = None
        for k, cidx in enumerate(code):
            if cidx > close_paren_idx and tokens[cidx].text == "=>":
                arrow_idx = cidx
                break
        if arrow_idx is None:
            continue
        ret_indices: list[int] = []
        depth = 0
        for cidx in code[code.index(arrow_idx) + 1:]:
            t = tokens[cidx]
            if t.text in ("(", "[", "{", "<"):
                depth += 1
            elif t.text in (")", "]", "}", ">"):
                if depth == 0:
                    break
                depth -= 1
            elif depth == 0 and t.text in (",", ";", "=", "{", "}"):
                break
            ret_indices.append(cidx)
        ret_lifetimes = _lifetimes_in(tokens, ret_indices)
        if not ret_lifetimes:
            continue
        param_indices = [i for i in code if open_paren_idx < i < close_paren_idx]
        params_info = [_param_info(tokens, seg) for seg in _split_top_level(tokens, param_indices, ",")]
        sources: set[str] = set()
        unmapped = False
        for ret_life in sorted(ret_lifetimes):
            matched = {pname for pname, pl, _ in params_info if ret_life in pl}
            if not matched:
                unmapped = True
            sources.update(matched)
        carriers = {pname for pname, _, carry in params_info if carry}
        if unmapped or not carriers <= sources:
            issues.append(ManualIssue(
                line_number(source, tok.start),
                "higher-ranked function type has an explicit return lifetime tied to specific input(s) "
                f"(return {', '.join(sorted(ret_lifetimes))}); @from is not available on function types, review manually",
            ))

    return issues


def find_remaining_legacy_lifetimes(source: str) -> list[ManualIssue]:
    issues: list[ManualIssue] = []
    for tok in tokenize(source):
        if tok.kind == "lifetime" and tok.text != "'static":
            issues.append(ManualIssue(
                line_number(source, tok.start),
                f"unresolved legacy lifetime syntax `{tok.text}`; refusing silent rewrite",
            ))
    return issues


def migrate_text(source: str) -> tuple[str, list[ManualIssue]]:
    """Return (migrated_source, manual_issues). Manual issues mean no rewrite."""
    issues = detect_manual_reviews(source)
    if issues:
        return source, issues
    new_source = transform_source(source)
    remaining = find_remaining_legacy_lifetimes(new_source)
    if remaining:
        # e.g. unusual position the mechanical passes deliberately left alone.
        return source, remaining
    # Optional internal idempotence guard: rewriting our own output must be a
    # no-op and produce no new manual-review findings.
    again = transform_source(new_source)
    if again != new_source:
        return source, [ManualIssue(1, "internal error: rewrite is not idempotent; refusing to write")]
    again_issues = detect_manual_reviews(new_source)
    if again_issues:
        return source, again_issues
    return new_source, []


def collect_files(paths: Sequence[str]) -> list[Path]:
    files: list[Path] = []
    for raw in paths:
        p = Path(raw)
        if p.is_dir():
            for child in sorted(p.rglob("*.ch"), key=lambda x: str(x)):
                rel_parts = child.relative_to(p).parts
                if any(part in SKIP_DIR_NAMES or part.startswith("cmake-build-")
                       for part in rel_parts[:-1]):
                    continue
                if child.is_file():
                    files.append(child)
        elif p.is_file():
            files.append(p)
        else:
            raise FileNotFoundError(f"path not found: {raw}")
    # De-duplicate while preserving deterministic path order.
    seen: set[Path] = set()
    unique: list[Path] = []
    for f in files:
        key = f.resolve()
        if key not in seen:
            seen.add(key)
            unique.append(f)
    return unique


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Migrate Chemical legacy lifetime syntax to origin-only syntax (A1.23).",
    )
    parser.add_argument("paths", nargs="+", help="files and/or directories (.ch scanned recursively)")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write", action="store_true", help="rewrite files in place")
    mode.add_argument("--diff", action="store_true", help="print unified diffs without writing")
    parser.add_argument("--quiet", action="store_true", help="suppress per-file summary lines")
    args = parser.parse_args(argv)

    try:
        files = collect_files(args.paths)
    except OSError as exc:
        print(f"migrate-lifetimes: error: {exc}", file=sys.stderr)
        return 2

    if not files:
        print("migrate-lifetimes: error: no .ch files found", file=sys.stderr)
        return 2

    changed_count = 0
    manual_count = 0
    io_error = False

    for path in files:
        try:
            raw = path.read_bytes()
            source = raw.decode("utf-8")
        except (OSError, UnicodeDecodeError) as exc:
            print(f"migrate-lifetimes: error: {path}: {exc}", file=sys.stderr)
            io_error = True
            continue

        new_source, issues = migrate_text(source)
        if issues:
            manual_count += 1
            for issue in issues:
                print(f"[manual] {path}:{issue.line}: {issue.message}")
            if not args.quiet:
                print(f"[skip] {path}: manual review required; not rewritten")
            continue

        if new_source == source:
            if not args.quiet:
                print(f"[unchanged] {path}")
            continue

        changed_count += 1
        if args.diff:
            diff = difflib.unified_diff(
                source.splitlines(keepends=True),
                new_source.splitlines(keepends=True),
                fromfile=str(path),
                tofile=str(path),
            )
            sys.stdout.writelines(diff)
        if args.write:
            try:
                path.write_bytes(new_source.encode("utf-8"))
            except OSError as exc:
                print(f"migrate-lifetimes: error: writing {path}: {exc}", file=sys.stderr)
                io_error = True
                continue
            if not args.quiet:
                print(f"[write] {path}")
        else:
            if not args.quiet:
                print(f"[would-migrate] {path}")

    if not args.quiet:
        action = "written" if args.write else "would migrate"
        print(
            f"migrate-lifetimes: files={len(files)} {action}={changed_count} "
            f"manual-review={manual_count} unchanged={len(files) - changed_count - manual_count}",
            file=sys.stderr if args.diff else sys.stdout,
        )

    if io_error:
        return 2
    if manual_count:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
