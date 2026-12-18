// ===== Build-time minification (JS + CSS) =====
//
// The emitted bundle is machine-generated JavaScript: four-space indentation, one
// statement per line, and explanatory comments. None of that has to reach the
// browser, and removing it is the cheapest wire-byte win in the stack —
// `minify_js` takes a router/app bundle to ~55% of its bytes with no other change.
//
// The rules are deliberately conservative, because a minifier that changes meaning
// is worse than a large bundle:
//
//   * string and template literals are copied byte for byte (including anything
//     inside `${…}`, which is why an interpolated expression is not minified);
//   * a newline is kept wherever automatic semicolon insertion could depend on it.
//     This emitter writes no semicolons, so collapsing newlines blindly merges
//     statements: `a = []` + newline + `b = 0` would become `a = []b = 0`;
//   * a space is kept wherever dropping it could change a token (`return x`,
//     `a + +b`, `1 .toString()`);
//   * a regular-expression literal is an atom, copied byte for byte, the way a
//     string is. Telling a regex from a division is done from the previous token
//     (`min_kind_after_char`), and the one genuinely ambiguous position - `/`
//     directly after `}` - still makes the whole call fall back to the original
//     bytes, because a wrong guess there silently deletes code.
//     `js_is_minifiable` reports that fallback, so a build can print it instead of
//     wondering why one chunk is larger.
//
// Everything here is deterministic — the same input always produces the same
// bytes — so a content hash still names the output it describes.
//
// Timing: this is a build-time cost (`StaticSite.build()`), never per request.

// ── Shared helpers ──────────────────────────────────────────────────────────

func min_word_char(c : char) : bool {
    if(c >= 'a' && c <= 'z') { return true }
    if(c >= 'A' && c <= 'Z') { return true }
    if(c >= '0' && c <= '9') { return true }
    return c == '_' || c == '$'
}

func min_space_char(c : char) : bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 11 || c == 12
}

func min_view_eq(v : std::string_view, lit : std::string_view) : bool {
    if(v.size() != lit.size()) { return false }
    var i : size_t = 0
    while(i < v.size()) {
        if(v.at(i) != lit.at(i)) { return false }
        i = i + 1
    }
    return true
}

// ── JavaScript literal boundaries ───────────────────────────────────────────
// Each helper takes the index of the opening delimiter and returns the index just
// past the literal. `ok` goes false on an unterminated literal, which makes the
// caller fall back to the original bytes.

public struct MinSpan {
    var end : size_t
    var ok : bool
}

func min_skip_quoted(src : std::string_view, start : size_t, quote : char) : MinSpan {
    var i = start + 1
    var n = src.size()
    while(i < n) {
        var c = src.at(i)
        if(c == '\\') { i = i + 2; continue }
        if(c == quote) { return MinSpan { end : i + 1, ok : true } }
        i = i + 1
    }
    return MinSpan { end : n, ok : false }
}

// Code inside `${ … }`: strings, nested templates and comments are honoured, and
// the closing brace is matched by depth.
func min_skip_interpolation(src : std::string_view, start : size_t) : MinSpan {
    var i = start
    var n = src.size()
    var depth : size_t = 1
    while(i < n) {
        var c = src.at(i)
        if(c == '\\') { i = i + 2; continue }
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(src, i, c)
            if(!s.ok) { return MinSpan { end : n, ok : false } }
            i = s.end
            continue
        }
        if(c == '`') {
            var t = min_skip_template(src, i)
            if(!t.ok) { return MinSpan { end : n, ok : false } }
            i = t.end
            continue
        }
        if(c == '/' && i + 1 < n) {
            var d = src.at(i + 1)
            if(d == '/') {
                var j = i
                while(j < n && src.at(j) != '\n') { j = j + 1 }
                i = j
                continue
            }
            if(d == '*') {
                var j = i + 2
                while(j + 1 < n) {
                    if(src.at(j) == '*' && src.at(j + 1) == '/') { j = j + 2; break }
                    j = j + 1
                }
                if(j + 1 >= n && (n < 2 || src.at(n - 1) != '/' || src.at(n - 2) != '*')) {
                    return MinSpan { end : n, ok : false }
                }
                i = j
                continue
            }
        }
        if(c == '{') { depth = depth + 1 }
        else if(c == '}') {
            depth = depth - 1
            if(depth == 0) { return MinSpan { end : i + 1, ok : true } }
        }
        i = i + 1
    }
    return MinSpan { end : n, ok : false }
}

func min_skip_template(src : std::string_view, start : size_t) : MinSpan {
    var i = start + 1
    var n = src.size()
    while(i < n) {
        var c = src.at(i)
        if(c == '\\') { i = i + 2; continue }
        if(c == '`') { return MinSpan { end : i + 1, ok : true } }
        if(c == '$' && i + 1 < n && src.at(i + 1) == '{') {
            var e = min_skip_interpolation(src, i + 2)
            if(!e.ok) { return MinSpan { end : n, ok : false } }
            i = e.end
            continue
        }
        i = i + 1
    }
    return MinSpan { end : n, ok : false }
}

func min_skip_line_comment(src : std::string_view, start : size_t) : size_t {
    var i = start
    var n = src.size()
    while(i < n && src.at(i) != '\n') { i = i + 1 }
    return i
}

func min_skip_block_comment(src : std::string_view, start : size_t) : MinSpan {
    var i = start + 2
    var n = src.size()
    while(i + 1 < n) {
        if(src.at(i) == '*' && src.at(i + 1) == '/') {
            return MinSpan { end : i + 2, ok : true }
        }
        i = i + 1
    }
    return MinSpan { end : n, ok : false }
}

// True when `[start, end)` contains a line terminator. A block comment is only a
// line terminator (for ASI / restricted productions) when it contains one; a
// single-line block comment between `return` and its operand must stay a space.
func min_span_has_newline(src : std::string_view, start : size_t, end : size_t) : bool {
    var i = start
    while(i < end) {
        var c = src.at(i)
        if(c == '\n' || c == '\r') { return true }
        i = i + 1
    }
    return false
}

// A regular-expression literal, from its opening `/` to the byte after its
// flags. A regex cannot span a line, so a newline before the closing `/` means the
// `/` was a division and this is not a literal. `[...]` is honoured because a `/`
// inside a character class does not close the regex (`/[a/]/`), and a backslash
// escapes the next byte.
func min_skip_regex(src : std::string_view, start : size_t) : MinSpan {
    var i = start + 1
    var n = src.size()
    var in_class = false
    while(i < n) {
        var c = src.at(i)
        if(c == '\\') { i = i + 2; continue }
        if(c == '\n' || c == '\r') { return MinSpan { end : n, ok : false } }
        if(in_class) {
            if(c == ']') { in_class = false }
        } else if(c == '[') {
            in_class = true
        } else if(c == '/') {
            i = i + 1
            // Flags: `g`, `i`, `m`, `s`, `u`, `y`, `d`, `v`.
            while(i < n) {
                var f = src.at(i)
                if(f >= 'a' && f <= 'z') { i = i + 1; continue }
                if(f >= 'A' && f <= 'Z') { i = i + 1; continue }
                break
            }
            return MinSpan { end : i, ok : true }
        }
        i = i + 1
    }
    return MinSpan { end : n, ok : false }
}

// ── Whitespace policy ───────────────────────────────────────────────────────

/// True when removing the whitespace between `a` and `b` would merge them into a
/// different token.
func min_needs_space(a : char, b : char) : bool {
    if(min_word_char(a) && min_word_char(b)) { return true }
    if(a == b && (a == '+' || a == '-')) { return true }
    if(a == '/' && (b == '/' || b == '*')) { return true }
    // `1 .toString()` is not `1.toString()`; a digit followed by a dot needs the
    // space unless the dot starts a fraction.
    if(a >= '0' && a <= '9' && b == '.') { return true }
    return false
}

/// True when a newline between `a` and `b` has to survive: the emitter writes no
/// semicolons, so a statement boundary depends on it.
func min_keeps_newline(a : char, b : char) : bool {
    // After an operator/punctuation an expression continues: no ASI can happen.
    if(a == '(' || a == ',' || a == '=' || a == '+' || a == '-' || a == '*' || a == '/' || a == '%' ||
       a == '&' || a == '|' || a == '^' || a == '!' || a == '~' || a == '?' || a == ':' ||
       a == '<' || a == '>' || a == '[' || a == '{' || a == ';') {
        return false
    }
    // Before a closing token or a continuation the newline cannot end a statement.
    if(b == ')' || b == ']' || b == '}' || b == ',' || b == ';' || b == ':' || b == '.' ||
       b == '=' || b == '+' || b == '-' || b == '*' || b == '/' || b == '%' || b == '&' ||
       b == '|' || b == '^' || b == '?' || b == ':' || b == '<' || b == '>' || b == '[') {
        return false
    }
    return true
}

/// Words after which a `/` starts a regular-expression literal rather than a
/// division.
func min_prefix_keyword(word : std::string_view) : bool {
    if(min_view_eq(word, "return")) { return true }
    if(min_view_eq(word, "typeof")) { return true }
    if(min_view_eq(word, "instanceof")) { return true }
    if(min_view_eq(word, "case")) { return true }
    if(min_view_eq(word, "in")) { return true }
    if(min_view_eq(word, "of")) { return true }
    if(min_view_eq(word, "new")) { return true }
    if(min_view_eq(word, "delete")) { return true }
    if(min_view_eq(word, "void")) { return true }
    if(min_view_eq(word, "throw")) { return true }
    if(min_view_eq(word, "else")) { return true }
    if(min_view_eq(word, "do")) { return true }
    if(min_view_eq(word, "yield")) { return true }
    if(min_view_eq(word, "await")) { return true }
    return false
}

// Token classes for the regex-vs-division question.
//   0 start          1 value (a `/` divides)
//   2 `}`            (ambiguous: treated as "a regex could start here" — safe)
//   3 prefix         (a `/` would start a regex literal)
func min_kind_after_char(kind : int, c : char) : int {
    if(c == ')' || c == ']') { return 1 }
    if(c == '}') { return 2 }
    if(min_word_char(c)) { return 1 }
    return 3
}

// ── JavaScript: can this be minified? ───────────────────────────────────────

/// True when `minify_js` will rewrite `source`. False means the source uses a
/// construct this minifier refuses to guess about (a regex literal in the one
/// position it cannot classify, or an unterminated literal/comment), and the
/// original bytes are kept.
public func js_is_minifiable(source : std::string_view) : bool {
    var i : size_t = 0
    var n = source.size()
    var kind : int = 0
    while(i < n) {
        var c = source.at(i)
        if(min_space_char(c)) { i = i + 1; continue }
        if(c == '/' && i + 1 < n) {
            var d = source.at(i + 1)
            if(d == '/') { i = min_skip_line_comment(source, i); continue }
            if(d == '*') {
                var b = min_skip_block_comment(source, i)
                if(!b.ok) { return false }
                i = b.end
                continue
            }
            // A `/` here could only be a regex literal when the previous token
            // cannot take a division, and then its bytes are an atom: the body is
            // copied verbatim by the emitter like a string. `}` stays ambiguous (a
            // block end or an object literal can both be followed by a division),
            // and a wrong guess would swallow code, so that case still keeps the
            // original bytes.
            if(kind == 0 || kind == 3) {
                var r = min_skip_regex(source, i)
                if(!r.ok) { return false }
                i = r.end
                kind = 1
                continue
            }
            if(kind == 2) { return false }
            i = i + 1
            kind = 3
            continue
        }
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            if(!s.ok) { return false }
            i = s.end
            kind = 1
            continue
        }
        if(c == '`') {
            var t = min_skip_template(source, i)
            if(!t.ok) { return false }
            i = t.end
            kind = 1
            continue
        }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(source.at(i))) { i = i + 1 }
            var head = unsafe(source.data() + start)
            var span = i - start
            var word = unsafe(std::string_view(head, span))
            kind = 1
            if(min_prefix_keyword(word)) { kind = 3 }
            continue
        }
        if(c == '{') { kind = 3; i = i + 1; continue }
        kind = min_kind_after_char(kind, c)
        i = i + 1
    }
    return true
}

// ── JavaScript: emit ────────────────────────────────────────────────────────

/// Where the last emitted byte left the minifier. Carrying it across two calls is
/// what makes it safe to minify a buffer in pieces: without it, `5` at the end of
/// one piece and `function` at the start of the next would be written `5function`.
public struct MinState {
    var has_last : bool = false
    var last : char = ' '
    var pending : bool = false
    var pending_nl : bool = false
    // Token class of the last byte, for the regex-vs-division question:
    // 0 start, 1 value, 2 `}`, 3 prefix. Carried across calls for the same reason
    // `last` is: a piece can begin with `/`.
    var kind : int = 0
    // The second-to-last emitted source char and whether the last emitted atom
    // was a regex literal: both decide whether a following newline must survive
    // (`i++` is a value end, `/a/` followed by an identifier reads as flags).
    var prev2 : char = ' '
    var last_was_regex : bool = false
}

func js_emit_minified(source : std::string_view, out : &mut std::string, state : &mut MinState) {
    var i : size_t = 0
    var n = source.size()
    var pending = state.pending
    var pending_nl = state.pending_nl
    var last = state.last
    var has_last = state.has_last
    var kind = state.kind
    var hist1 : char = ' '
    var hist_has : bool = false
    if(has_last) {
        hist1 = last
        hist_has = true
    }
    var hist2 : char = state.prev2
    var last_was_regex = state.last_was_regex

    while(i < n) {
        var c = source.at(i)

        if(min_space_char(c)) {
            pending = true
            if(c == '\n' || c == '\r') { pending_nl = true }
            i = i + 1
            continue
        }
        if(c == '/' && i + 1 < n) {
            var d = source.at(i + 1)
            if(d == '/') {
                i = min_skip_line_comment(source, i)
                pending = true
                pending_nl = true
                continue
            }
            if(d == '*') {
                var b = min_skip_block_comment(source, i)
                // Only a block comment containing a line terminator counts as one
                // for ASI: `return /*c*/ x` must not become `return\nx`.
                if(min_span_has_newline(source, i, b.end)) { pending_nl = true }
                i = b.end
                pending = true
                continue
            }
        }

        // Everything from `start` to `end` is copied byte for byte.
        var start = i
        var end = i + 1
        var atom_kind = 0
        var was_regex = false
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            end = s.end
            atom_kind = 1
        } else if(c == '`') {
            var t = min_skip_template(source, i)
            end = t.end
            atom_kind = 1
        } else if(min_word_char(c)) {
            var j = i
            while(j < n && min_word_char(source.at(j))) { j = j + 1 }
            end = j
            var head = unsafe(source.data() + i)
            var span = j - i
            var word = unsafe(std::string_view(head, span))
            atom_kind = 1
            if(min_prefix_keyword(word)) { atom_kind = 3 }
        } else if(c == '/' && (kind == 0 || kind == 3)) {
            // Not a comment (handled above), so this begins a regex literal when a
            // value cannot precede it. Copy the whole literal, body and flags.
            var r = min_skip_regex(source, i)
            if(r.ok) {
                end = r.end
                atom_kind = 1
                was_regex = true
            } else {
                atom_kind = 3
            }
        }

        if(pending && has_last) {
            var first = source.at(start)
            var keep_nl = min_keeps_newline(last, first)
            if(pending_nl) {
                // A postfix `++`/`--` ends a value, so the following newline is a
                // statement boundary (`i++\nfoo` must not glue to `i++foo`), and a
                // prefix `++`/`--` after a value cannot attach either (`a\n++b`).
                if((hist1 == '+' && hist2 == '+') || (hist1 == '-' && hist2 == '-')) { keep_nl = true }
                var val_end = min_word_char(last) || last == ')' || last == ']' || last == '"' || last == '\'' || last == '`' || last == '}'
                if(val_end && (first == '+' || first == '-') && start + 1 < n && source.at(start + 1) == first) { keep_nl = true }
                // After a regex literal an identifier would be read as flags.
                if(last_was_regex && ((first >= 'a' && first <= 'z') || (first >= 'A' && first <= 'Z'))) { keep_nl = true }
                if(min_needs_space(last, first) || keep_nl) {
                    out.append('\n')
                    last = '\n'
                }
            } else if(min_needs_space(last, first)) {
                out.append(' ')
                last = ' '
            }
        }
        pending = false
        pending_nl = false

        unsafe { out.append_with_len(source.data() + start, end - start) }
        if(end - start >= 2) {
            hist2 = source.at(end - 2)
        } else if(hist_has) {
            hist2 = hist1
        }
        hist1 = source.at(end - 1)
        hist_has = true
        last_was_regex = was_regex
        last = source.at(end - 1)
        has_last = true
        if(atom_kind != 0) {
            kind = atom_kind
        } else if(c == '{') {
            kind = 3
        } else {
            kind = min_kind_after_char(kind, c)
        }
        i = end
    }

    state.pending = pending
    state.pending_nl = pending_nl
    state.last = last
    state.has_last = has_last
    state.kind = kind
    state.prev2 = hist2
    state.last_was_regex = last_was_regex
}

/// Mangle every `function` definition and arrow unit in `source`, leaving
/// everything else byte for byte.
///
/// The page buffer written by `writeToDirectory` and the per-page chunk are one
/// text with several definitions in it, while a shared bundle is a table of unit
/// ranges. Scanning for definitions here means both paths get the same treatment
/// from the same rules: each definition is handed to `mangle_js_locals` whole, so
/// a nested closure's bindings are still inside the range being analysed.
public func mangle_js(source : std::string_view) : std::string {
    var out = std::string()
    var n = source.size()
    var copied : ubigint = 0
    var i : ubigint = 0
    var kind : int = 0
    // Open `(` positions, and the `(` matched by the most recent `)`. An arrow's
    // parameter list is the latter when `=>` follows a `)`.
    var parens = std::vector<ubigint>()
    var last_closed_paren : ubigint = 0
    var has_closed_paren : bool = false
    while(i < n) {
        var c = source.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            if(!s.ok) { break }
            i = s.end
            kind = 1
            continue
        }
        if(c == '`') {
            var t = min_skip_template(source, i)
            if(!t.ok) { break }
            i = t.end
            kind = 1
            continue
        }
        if(c == '/') {
            // A `/` after a value divides (or opens a comment). A `/` after an
            // operator, `(`, `,` and friends can only open a regex literal - and
            // that body must be jumped whole, because it can contain the word
            // `function`, a `}` and an escaped `\/` that would otherwise read as a
            // comment start and stop mangling for the rest of the bundle.
            if(kind != 1 && i + 1 < n) {
                var r = min_skip_regex(source, i)
                if(r.ok) { i = r.end; kind = 1; continue }
            }
            if(i + 1 < n) {
                var d = source.at(i + 1)
                // A comment only fits after a value; emitted text has none, so this
                // is a safety stop rather than a case the pipeline relies on.
                if(kind == 1 && (d == '/' || d == '*')) { break }
            }
            i = i + 1
            kind = 3
            continue
        }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(source.at(i))) { i = i + 1 }
            var word = min_slice(source, start, i - start)
            kind = 1
            if(min_prefix_keyword(word)) { kind = 3 }
            if(min_view_eq(word, "function")) {
                var end = min_function_block_end(source, start)
                if(end > start) {
                    if(start > copied) {
                        unsafe { out.append_with_len(source.data() + copied, start - copied) }
                    }
                    var block = min_slice(source, start, end - start)
                    var mangled = mangle_js_locals(block)
                    var mangled_view = mangled.to_view()
                    out.append_view(&mangled_view)
                    copied = end
                    i = end
                    // A definition ends with `}`.
                    kind = 2
                    continue
                }
            }
            continue
        }
        if(c == '(') {
            unsafe { parens.push_back(i) }
            kind = 3
            i = i + 1
            continue
        }
        if(c == ')') {
            if(parens.size() > 0) {
                unsafe { last_closed_paren = *parens.get_ptr(parens.size() - 1) }
                unsafe { parens.pop_back() }
                has_closed_paren = true
            }
            kind = 1
            i = i + 1
            continue
        }
        if(c == '=' && i + 1 < n && source.at(i + 1) == '>') {
            // An arrow whose parameter list is parenthesized and whose body is a
            // brace block is a unit exactly like a `function` definition. A
            // single-identifier parameter with a brace body is one too; an
            // expression body has no range we can locate, so it is left alone.
            var back = i
            while(back > 0 && min_space_char(source.at(back - 1))) { back = back - 1 }
            if(has_closed_paren && back > 0 && source.at(back - 1) == ')' && last_closed_paren < i) {
                var j = i + 2
                while(j < n && min_space_char(source.at(j))) { j = j + 1 }
                if(j < n && source.at(j) == '{') {
                    var bend = min_brace_block_end(source, j)
                    // `last_closed_paren < copied` means an inner unit (an arrow in a
                    // default parameter) was already emitted; mangling this range
                    // would emit those bytes twice.
                    if(bend > j && last_closed_paren >= copied) {
                        if(last_closed_paren > copied) {
                            unsafe { out.append_with_len(source.data() + copied, last_closed_paren - copied) }
                        }
                        var piece = min_slice(source, last_closed_paren, bend - last_closed_paren)
                        var mangled = mangle_arrow_locals(piece)
                        var mangled_view = mangled.to_view()
                        out.append_view(&mangled_view)
                        copied = bend
                        i = bend
                        kind = 2
                        continue
                    }
                }
            } else if(back > 0 && min_word_char(source.at(back - 1))) {
                var ws = back
                while(ws > 0 && min_word_char(source.at(ws - 1))) { ws = ws - 1 }
                var param = min_slice(source, ws, back - ws)
                // `ws >= copied` keeps a unit inside a default parameter from
                // being emitted twice, and a keyword or a digit-led word is not
                // a parameter.
                if(ws >= copied && !min_digit(source.at(ws)) && !min_is_keyword(param)) {
                    var j = i + 2
                    while(j < n && min_space_char(source.at(j))) { j = j + 1 }
                    if(j < n && source.at(j) == '{') {
                        var bend = min_brace_block_end(source, j)
                        if(bend > j) {
                            if(ws > copied) {
                                unsafe { out.append_with_len(source.data() + copied, ws - copied) }
                            }
                            var piece = min_slice(source, ws, bend - ws)
                            var mangled = mangle_arrow_locals(piece)
                            var mangled_view = mangled.to_view()
                            out.append_view(&mangled_view)
                            copied = bend
                            i = bend
                            kind = 2
                            continue
                        }
                    }
                }
            }
        }
        if(c == '{') { kind = 3 }
        else { kind = min_kind_after_char(kind, c) }
        i = i + 1
    }
    if(copied < n) {
        unsafe { out.append_with_len(source.data() + copied, n - copied) }
    }
    return out
}

/// Index just past the `}` of the function whose `function` keyword starts at
/// `start`, or `start` when the definition cannot be located unambiguously (an
/// unterminated literal, or no body).
func min_function_block_end(source : std::string_view, start : ubigint) : ubigint {
    var n = source.size()
    var i = start
    // `function` [name] `(`
    while(i < n && min_word_char(source.at(i))) { i = i + 1 }
    while(i < n && source.at(i) == ' ') { i = i + 1 }
    while(i < n && min_word_char(source.at(i))) { i = i + 1 }
    while(i < n && source.at(i) == ' ') { i = i + 1 }
    if(i >= n || source.at(i) != '(') { return start }
    var depth : ubigint = 0
    var kind : int = 3
    while(i < n) {
        var c = source.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            if(!s.ok) { return start }
            i = s.end
            kind = 1
            continue
        }
        if(c == '`') {
            var t = min_skip_template(source, i)
            if(!t.ok) { return start }
            i = t.end
            kind = 1
            continue
        }
        if(c == '/' && i + 1 < n) {
            var d = source.at(i + 1)
            if(d == '/' || d == '*') { break }
            if(kind != 1) {
                var r = min_skip_regex(source, i)
                if(r.ok) { i = r.end; kind = 1; continue }
            }
            i = i + 1
            kind = 3
            continue
        }
        if(min_word_char(c)) {
            var ws = i
            while(i < n && min_word_char(source.at(i))) { i = i + 1 }
            var head = unsafe(source.data() + ws)
            var span = i - ws
            var word = unsafe(std::string_view(head, span))
            kind = 1
            if(min_prefix_keyword(word)) { kind = 3 }
            continue
        }
        if(c == '(') { depth = depth + 1; kind = 3 }
        else if(c == ')') {
            depth = depth - 1
            kind = 1
            if(depth == 0) { i = i + 1; break }
        } else if(c == '{') {
            kind = 3
        } else {
            kind = min_kind_after_char(kind, c)
        }
        i = i + 1
    }
    while(i < n && source.at(i) == ' ') { i = i + 1 }
    if(i >= n || source.at(i) != '{') { return start }
    return min_brace_block_end(source, i)
}

/// Index just past the `}` matching the `{` at `start`, or `start` when the
/// block cannot be located unambiguously (an unterminated literal).
func min_brace_block_end(source : std::string_view, start : ubigint) : ubigint {
    var n = source.size()
    var i = start
    var depth : ubigint = 0
    var kind : int = 3
    while(i < n) {
        var c = source.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            if(!s.ok) { return start }
            i = s.end
            kind = 1
            continue
        }
        if(c == '`') {
            var t = min_skip_template(source, i)
            if(!t.ok) { return start }
            i = t.end
            kind = 1
            continue
        }
        if(c == '/' && i + 1 < n) {
            var d = source.at(i + 1)
            if(d == '/' || d == '*') { break }
            // A `/` after a value divides; after an operator or `(` it can only
            // begin a regex, whose body must not be brace-counted.
            if(kind != 1) {
                var r = min_skip_regex(source, i)
                if(r.ok) { i = r.end; kind = 1; continue }
            }
            i = i + 1
            kind = 3
            continue
        }
        if(min_word_char(c)) {
            var ws = i
            while(i < n && min_word_char(source.at(i))) { i = i + 1 }
            var head = unsafe(source.data() + ws)
            var span = i - ws
            var word = unsafe(std::string_view(head, span))
            kind = 1
            if(min_prefix_keyword(word)) { kind = 3 }
            continue
        }
        if(c == '{') { depth = depth + 1; kind = 3 }
        else if(c == '}') {
            depth = depth - 1
            kind = 2
            if(depth == 0) { return i + 1 }
        } else {
            kind = min_kind_after_char(kind, c)
        }
        i = i + 1
    }
    return start
}

/// Minify `source`, or return it unchanged when `js_is_minifiable` says no.
public func minify_js(source : std::string_view) : std::string {
    var out = std::string()
    if(!js_is_minifiable(source)) {
        var unchanged = source
        out.append_view(&unchanged)
        return out
    }
    var state = MinState()
    var whitespace = std::string()
    js_emit_minified(source, &mut whitespace, &mut state)
    var ws_view = whitespace.to_view()
    return mangle_js(ws_view)
}

// ── JavaScript: local-identifier mangling ───────────────────────────────────
//
// Whitespace is the cheap half of minification. The other half is the names the
// generator had to invent: a component body keeps its Chemical source names
// (`props`, `classes`, `card`, `out`), and each appears several times in a
// definition that costs ~600 bytes.
//
// Renaming a JavaScript binding needs scope analysis, because the same bytes are a
// binding in one place and a property key in another (`props.size` names no
// variable). Rather than build a scope model, this pass uses the strongest
// per-unit rule available:
//
//   * only a **function or arrow unit** is touched (a `function` definition, or
//     an arrow with a parenthesized parameter list and a brace body) — a range
//     `plan_chunks` may move out, so a renamed name can never be needed from
//     another file;
//   * candidates are that unit's parameters and its `var`/`let`/`const` bindings,
//     so a global component name (referenced from HTML by `$_uc`) is never one;
//   * a candidate is refused when **any** occurrence of its bytes is a property
//     access (`a.name`) or a shorthand property (`{name}` / `{name: …}`), which is
//     what makes a plain whole-word rewrite correct: every occurrence left is a
//     variable reference;
//   * the replacement must appear **nowhere in the unit** as a word, so a rename
//     cannot capture a global the body also refers to;
//   * a unit containing a backtick is refused outright: an interpolated `${…}` is
//     code, and this pass does not descend into templates.
//
// Anything refused keeps its bytes — a larger bundle, never a different program.

/// The alphabet short names are drawn from, cheapest (one character) first.
func min_alpha() : std::string_view {
    return std::string_view("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
}

/// Length of the name `slot` stands for: 52 one-character names, then two.
func min_short_len(slot : ubigint) : ubigint {
    if(slot < 52) { return 1 }
    return 2
}

/// The `i`th character of the name `slot` stands for.
func min_short_char(slot : ubigint, i : ubigint) : char {
    var alpha = min_alpha()
    if(slot < 52) { return alpha.at(slot) }
    var n = slot - 52
    if(i == 0) { return alpha.at(n / 52) }
    return alpha.at(n % 52)
}

/// A word JavaScript already means something else by.
func min_is_keyword(name : std::string_view) : bool {
    if(min_view_eq(name, "var")) { return true }
    if(min_view_eq(name, "let")) { return true }
    if(min_view_eq(name, "const")) { return true }
    if(min_view_eq(name, "function")) { return true }
    if(min_view_eq(name, "return")) { return true }
    if(min_view_eq(name, "if")) { return true }
    if(min_view_eq(name, "else")) { return true }
    if(min_view_eq(name, "for")) { return true }
    if(min_view_eq(name, "while")) { return true }
    if(min_view_eq(name, "do")) { return true }
    if(min_view_eq(name, "break")) { return true }
    if(min_view_eq(name, "continue")) { return true }
    if(min_view_eq(name, "switch")) { return true }
    if(min_view_eq(name, "case")) { return true }
    if(min_view_eq(name, "default")) { return true }
    if(min_view_eq(name, "new")) { return true }
    if(min_view_eq(name, "delete")) { return true }
    if(min_view_eq(name, "typeof")) { return true }
    if(min_view_eq(name, "instanceof")) { return true }
    if(min_view_eq(name, "in")) { return true }
    if(min_view_eq(name, "of")) { return true }
    if(min_view_eq(name, "void")) { return true }
    if(min_view_eq(name, "throw")) { return true }
    if(min_view_eq(name, "try")) { return true }
    if(min_view_eq(name, "catch")) { return true }
    if(min_view_eq(name, "finally")) { return true }
    if(min_view_eq(name, "class")) { return true }
    if(min_view_eq(name, "extends")) { return true }
    if(min_view_eq(name, "super")) { return true }
    if(min_view_eq(name, "this")) { return true }
    if(min_view_eq(name, "null")) { return true }
    if(min_view_eq(name, "true") || min_view_eq(name, "false")) { return true }
    if(min_view_eq(name, "yield")) { return true }
    if(min_view_eq(name, "await")) { return true }
    if(min_view_eq(name, "with")) { return true }
    if(min_view_eq(name, "debugger")) { return true }
    if(min_view_eq(name, "enum")) { return true }
    if(min_view_eq(name, "implements")) { return true }
    if(min_view_eq(name, "interface")) { return true }
    if(min_view_eq(name, "package")) { return true }
    if(min_view_eq(name, "private")) { return true }
    if(min_view_eq(name, "protected")) { return true }
    if(min_view_eq(name, "public")) { return true }
    if(min_view_eq(name, "static")) { return true }
    // Not reserved words, but never safe binding names: strict mode forbids
    // `eval`/`arguments`, and the others would shadow globals the body may mean.
    if(min_view_eq(name, "eval")) { return true }
    if(min_view_eq(name, "arguments")) { return true }
    if(min_view_eq(name, "undefined")) { return true }
    if(min_view_eq(name, "NaN")) { return true }
    if(min_view_eq(name, "Infinity")) { return true }
    return false
}

/// True when the name `slot` stands for is a reserved word or a contextual keyword
/// (`do`, `if`, `in`, `of`). A replacement name is never checked by a parser, so
/// `min_short_char` must not hand one out: a function with enough bindings got a
/// local named `do` and the served bundle stopped parsing.
func min_slot_is_keyword(slot : ubigint) : bool {
    var name = std::string()
    name.append(min_short_char(slot, 0))
    if(min_short_len(slot) > 1) { name.append(min_short_char(slot, 1)) }
    var v = name.to_view()
    return min_is_keyword(v)
}

func min_digit(c : char) : bool {
    return c >= '0' && c <= '9'
}

/// One opaque range of a unit: a template or regular-expression literal.
struct MinRegion {
    var start : ubigint = 0
    var end : ubigint = 0
}

/// Collect the template and regular-expression literal ranges in `src`. A
/// whole-word rename is only sound outside them: a template's `${…}` is code
/// this pass does not descend into, and a regex body is not code at all.
/// Returns false when a literal is unterminated or a `/` after `)` cannot be
/// classified as regex or division - the same cases the old whole-unit refusal
/// covered, where guessing would silently delete code.
func min_collect_opaque(src : std::string_view, regions : &mut std::vector<MinRegion>) : bool {
    var n = src.size()
    var i : ubigint = 0
    var kind : int = 0
    var prev_char : char = ' '
    while(i < n) {
        var c = src.at(i)
        if(min_space_char(c)) { i = i + 1; continue }
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(src, i, c)
            if(!s.ok) { return false }
            i = s.end
            kind = 1
            prev_char = src.at(i - 1)
            continue
        }
        if(c == '`') {
            var t = min_skip_template(src, i)
            if(!t.ok) { return false }
            unsafe { regions.push_back(MinRegion { start : i, end : t.end }) }
            i = t.end
            kind = 1
            prev_char = '`'
            continue
        }
        if(c == '/' && i + 1 < n) {
            var d = src.at(i + 1)
            if(d == '/') { i = min_skip_line_comment(src, i); continue }
            if(d == '*') {
                var b = min_skip_block_comment(src, i)
                if(!b.ok) { return false }
                i = b.end
                continue
            }
            if(kind == 2) {
                // A `/` directly after `}` is regex or division and the bytes
                // cannot say which: the same fallback `js_is_minifiable` takes.
                return false
            }
            if(kind != 1) {
                var r = min_skip_regex(src, i)
                if(r.ok) {
                    unsafe { regions.push_back(MinRegion { start : i, end : r.end }) }
                    i = r.end
                    kind = 1
                    prev_char = '/'
                    continue
                }
            } else if(prev_char == ')') {
                // `if(a)/re/.test(a)` is a regex but `(a+b)/2` is division: the
                // token before `/` cannot tell them apart, so keep the names.
                return false
            }
            i = i + 1
            kind = 3
            prev_char = '/'
            continue
        }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(src.at(i))) { i = i + 1 }
            var head = unsafe(src.data() + start)
            var span = i - start
            var word = unsafe(std::string_view(head, span))
            kind = 1
            prev_char = src.at(i - 1)
            if(min_prefix_keyword(word)) { kind = 3 }
            continue
        }
        if(c == '{') { kind = 3; prev_char = c; i = i + 1; continue }
        kind = min_kind_after_char(kind, c)
        prev_char = c
        i = i + 1
    }
    return true
}

/// Byte compare of `[start, start+length)` in `src` with `name`.
func min_bytes_eq(src : std::string_view, start : ubigint, length : ubigint, name : std::string_view) : bool {
    if(length != name.size()) { return false }
    var i : ubigint = 0
    while(i < length) {
        if(src.at(start + i) != name.at(i)) { return false }
        i = i + 1
    }
    return true
}

/// A view of the word at `[start, start+length)`. The view borrows `src`, so it
/// only lives as long as the source it was taken from.
func min_slice(src : std::string_view, start : ubigint, length : ubigint) : std::string_view {
    if(length == 0) { return std::string_view("") }
    return unsafe(std::string_view(src.data() + start, length))
}

/// True when the name `a`, `b` (`b` unused when `len` is 1) occurs as a whole word
/// in `[start, end)`. Used for opaque regions: their bytes are copied verbatim,
/// but a replacement that appears in them could still capture a name - a
/// template's `${…}` is code, and being conservative about a regex body costs
/// only a longer name.
func min_range_has_short(src : std::string_view, start : ubigint, end : ubigint, a : char, b : char, len : ubigint) : bool {
    var i = start
    while(i < end) {
        if(!min_word_char(src.at(i))) { i = i + 1; continue }
        var ws = i
        while(i < end && min_word_char(src.at(i))) { i = i + 1 }
        if(i - ws == len && src.at(ws) == a) {
            if(len == 1 || src.at(ws + 1) == b) { return true }
        }
    }
    return false
}

/// True when the two-character name `a`, `b` (`b` unused when `len` is 1) occurs as
/// a whole word in `src`. Used to prove a replacement is free in the unit.
func min_src_has_short(src : std::string_view, regions : &std::vector<MinRegion>, a : char, b : char, len : ubigint) : bool {
    var n = src.size()
    var i : ubigint = 0
    var ri : ubigint = 0
    while(i < n) {
        while(ri < regions.size()) {
            var reg_scan = unsafe(&*regions.get_ptr(ri))
            if(reg_scan.end > i) { break }
            ri = ri + 1
        }
        if(ri < regions.size()) {
            var rg = unsafe(&*regions.get_ptr(ri))
            if(i >= rg.start && i < rg.end) {
                if(min_range_has_short(src, rg.start, rg.end, a, b, len)) { return true }
                i = rg.end
                ri = ri + 1
                continue
            }
        }
        var c = src.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(src, i, c)
            if(!s.ok) { return true }
            i = s.end
            continue
        }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(src.at(i))) { i = i + 1 }
            if(i - start == len && src.at(start) == a) {
                if(len == 1 || src.at(start + 1) == b) { return true }
            }
            continue
        }
        i = i + 1
    }
    return false
}

/// True when the unit starts with a `function` keyword: only a definition is
/// mangled, never the top-level code in a gap (shared by every page).
func min_is_function_unit(src : std::string_view) : bool {
    var i : ubigint = 0
    var n = src.size()
    while(i < n && min_space_char(src.at(i))) { i = i + 1 }
    const marker = std::string_view("function")
    if(i + marker.size() >= n) { return false }
    if(!min_bytes_eq(src, i, marker.size(), marker)) { return false }
    var after = i + marker.size()
    // `function name(…)` is named and `function(…)` is anonymous; the generator
    // emits both (an anonymous handler is the common shape in event code), and
    // refusing the anonymous one left the biggest bundle unmangled.
    if(!min_space_char(src.at(after)) && src.at(after) != '(') { return false }
    return true
}

struct MinBinding {
    var start : ubigint = 0
    var length : ubigint = 0
    var slot : ubigint = 0
    var renamed : bool = false
    // `let`/`const` are block scoped: an occurrence at a shallower brace depth
    // is a different binding (or a global), so the name must not be renamed.
    var block_scoped : bool = false
    var depth : ubigint = 0
}

/// Queue `[start, start+length)` as a candidate unless the same bytes are already
/// queued (a name declared in two nested scopes is one candidate, so both
/// declarations and every use are renamed together — the shadowing is unchanged).
func min_push_binding(list : &mut std::vector<MinBinding>, src : std::string_view, start : ubigint, length : ubigint, block_scoped : bool = false, depth : ubigint = 0) {
    if(length < 2) { return }
    var word = min_slice(src, start, length)
    var i : ubigint = 0
    while(i < list.size()) {
        var b = unsafe(&*list.get_ptr(i))
        if(b.length == length && min_bytes_eq(src, b.start, b.length, word)) { return }
        i = i + 1
    }
    unsafe { list.push_back(MinBinding { start : start, length : length, slot : 0, renamed : false, block_scoped : block_scoped, depth : depth }) }
}

/// The leading word of one parameter segment is a binding (`...rest` has none, and a
/// `{destructured}` parameter is refused later as a shorthand property).
func min_push_param(list : &mut std::vector<MinBinding>, src : std::string_view, start : ubigint, end : ubigint, block_scoped : bool = false, depth : ubigint = 0) {
    var i = start
    while(i < end && src.at(i) == ' ') { i = i + 1 }
    if(i >= end || !min_word_char(src.at(i)) || min_digit(src.at(i))) { return }
    var s = i
    while(i < end && min_word_char(src.at(i))) { i = i + 1 }
    min_push_binding(list, src, s, i - s, block_scoped, depth)
}

/// Mark every binding that occurs as a whole word inside `[start, end)` unusable.
/// The region is opaque to the rename, so a binding used in it cannot be renamed
/// anywhere else in the unit without splitting its occurrences.
func min_mark_region_unusable(src : std::string_view, start : ubigint, end : ubigint, bindings : &mut std::vector<MinBinding>, usable : &mut std::vector<ubigint>) {
    var i = start
    while(i < end) {
        if(!min_word_char(src.at(i))) { i = i + 1; continue }
        var ws = i
        while(i < end && min_word_char(src.at(i))) { i = i + 1 }
        var length = i - ws
        var word = min_slice(src, ws, length)
        var k : ubigint = 0
        while(k < bindings.size()) {
            var bd = unsafe(&*bindings.get_ptr(k))
            if(bd.length == length && min_bytes_eq(src, bd.start, bd.length, word)) {
                unsafe { *usable.get_ptr(k) = 0 }
            }
            k = k + 1
        }
    }
}

/// Index of the `)` matching the `(` at `open`, or `src.size()` when it is not
/// terminated. Strings and opaque regions are skipped; used for `catch (…)`.
func min_matching_paren(src : std::string_view, open : ubigint, regions : &std::vector<MinRegion>) : ubigint {
    var n = src.size()
    var i = open + 1
    var depth : ubigint = 0
    var ri : ubigint = 0
    while(i < n) {
        while(ri < regions.size()) {
            var reg_scan = unsafe(&*regions.get_ptr(ri))
            if(reg_scan.end > i) { break }
            ri = ri + 1
        }
        if(ri < regions.size()) {
            var rg = unsafe(&*regions.get_ptr(ri))
            if(i >= rg.start && i < rg.end) { i = rg.end; ri = ri + 1; continue }
        }
        var c = src.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(src, i, c)
            if(!s.ok) { return n }
            i = s.end
            continue
        }
        if(c == '(') { depth = depth + 1 }
        else if(c == ')') {
            if(depth == 0) { return i }
            depth = depth - 1
        }
        i = i + 1
    }
    return n
}

/// Mangle the parameters and `var`/`let`/`const` bindings of one function unit.
/// Returns a copy of the input when the unit is not a function, contains a
/// backtick, or made no safe rename.
public func mangle_js_locals(piece : std::string_view) : std::string {
    if(!min_is_function_unit(piece)) {
        var out = std::string()
        var unchanged = piece
        out.append_view(&unchanged)
        return out
    }
    return mangle_bindings(piece)
}

/// `piece` is an arrow function starting at its parameter list (`(a, b) => { … }`).
/// The same rules as a `function` unit apply: the body is one flat scope and a
/// refused piece keeps its bytes.
func mangle_arrow_locals(piece : std::string_view) : std::string {
    return mangle_bindings(piece)
}

/// The parameter/binding analysis shared by `function` and arrow units.
func mangle_bindings(piece : std::string_view) : std::string {
    var out = std::string()
    var n = piece.size()
    var unchanged = piece
    // Template and regex literals are opaque, not unit-wide refusals: their bytes
    // are copied verbatim and any binding that occurs inside one keeps its name,
    // while the other bindings of the same unit are still renamed.
    var regions = std::vector<MinRegion>()
    if(!min_collect_opaque(piece, &mut regions)) {
        out.append_view(&unchanged)
        return out
    }

    var bindings = std::vector<MinBinding>()

    // ── Parameters: the first `(`, split at depth-0 commas.
    var pstart : ubigint = 0
    var pfound : bool = false
    var i : ubigint = 0
    var ri : ubigint = 0
    // A single-identifier arrow unit (`x => { … }`) has no parameter list to
    // split: its one parameter is the leading word.
    var leading_arrow : bool = false
    var la : ubigint = 0
    while(la < n && min_space_char(piece.at(la))) { la = la + 1 }
    if(la < n && min_word_char(piece.at(la)) && !min_digit(piece.at(la))) {
        var lw = la
        while(la < n && min_word_char(piece.at(la))) { la = la + 1 }
        var le = la
        while(la < n && min_space_char(piece.at(la))) { la = la + 1 }
        if(la + 1 < n && piece.at(la) == '=' && piece.at(la + 1) == '>') {
            min_push_binding(&mut bindings, piece, lw, le - lw)
            leading_arrow = true
        }
    }
    while(!leading_arrow && i < n) {
        while(ri < regions.size()) {
            var reg_scan = unsafe(&*regions.get_ptr(ri))
            if(reg_scan.end > i) { break }
            ri = ri + 1
        }
        if(ri < regions.size()) {
            var rg = unsafe(&*regions.get_ptr(ri))
            if(i >= rg.start && i < rg.end) { i = rg.end; ri = ri + 1; continue }
        }
        var c = piece.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(piece, i, c)
            if(!s.ok) { out.append_view(&unchanged); return out }
            i = s.end
            continue
        }
        if(c == '(') { pstart = i + 1; pfound = true; break }
        i = i + 1
    }
    if(pfound) {
        var depth : ubigint = 0
        var seg : ubigint = pstart
        var j : ubigint = pstart
        ri = 0
        while(j < n) {
            while(ri < regions.size()) {
                var reg_scan = unsafe(&*regions.get_ptr(ri))
                if(reg_scan.end > j) { break }
                ri = ri + 1
            }
            if(ri < regions.size()) {
                var rg = unsafe(&*regions.get_ptr(ri))
                if(j >= rg.start && j < rg.end) { j = rg.end; ri = ri + 1; continue }
            }
            var c = piece.at(j)
            if(c == '"' || c == '\'') {
                var s = min_skip_quoted(piece, j, c)
                if(!s.ok) { out.append_view(&unchanged); return out }
                j = s.end
                continue
            }
            if(c == '(' || c == '[' || c == '{') { depth = depth + 1; j = j + 1; continue }
            if(c == ')') {
                if(depth == 0) { min_push_param(&mut bindings, piece, seg, j); break }
                depth = depth - 1
                j = j + 1
                continue
            }
            if(c == ']' || c == '}') {
                if(depth > 0) { depth = depth - 1 }
                j = j + 1
                continue
            }
            if(c == ',' && depth == 0) {
                min_push_param(&mut bindings, piece, seg, j)
                seg = j + 1
                j = j + 1
                continue
            }
            j = j + 1
        }
    }

    // ── `var`/`let`/`const` bindings anywhere in the body.
    var scan_depth : ubigint = 0
    // The unit's own leading name is never a candidate: a `function component()`
    // may be referenced as a global from HTML or another chunk.
    var lead_fn : ubigint = 0
    var has_lead_fn : bool = false
    var lf : ubigint = 0
    while(lf < n && min_space_char(piece.at(lf))) { lf = lf + 1 }
    const fn_marker = std::string_view("function")
    if(lf + fn_marker.size() <= n && min_bytes_eq(piece, lf, fn_marker.size(), fn_marker)) {
        lead_fn = lf
        has_lead_fn = true
    }
    i = 0
    ri = 0
    while(i < n) {
        while(ri < regions.size()) {
            var reg_scan = unsafe(&*regions.get_ptr(ri))
            if(reg_scan.end > i) { break }
            ri = ri + 1
        }
        if(ri < regions.size()) {
            var rg = unsafe(&*regions.get_ptr(ri))
            if(i >= rg.start && i < rg.end) { i = rg.end; ri = ri + 1; continue }
        }
        var c = piece.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(piece, i, c)
            if(!s.ok) { out.append_view(&unchanged); return out }
            i = s.end
            continue
        }
        if(c == '{') { scan_depth = scan_depth + 1; i = i + 1; continue }
        if(c == '}') { if(scan_depth > 0) { scan_depth = scan_depth - 1 }; i = i + 1; continue }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(piece.at(i))) { i = i + 1 }
            var word = min_slice(piece, start, i - start)
            // A class body has field/method names that are not references, and a
            // `with` scope resolves names dynamically: the flat-scope analysis
            // cannot rename safely inside either, so the unit keeps its bytes.
            if(min_view_eq(word, "class") || min_view_eq(word, "with")) {
                out.append_view(&unchanged)
                return out
            }
            var is_decl = min_view_eq(word, "var") || min_view_eq(word, "let") || min_view_eq(word, "const")
            if(is_decl) {
                var k = i
                while(k < n && piece.at(k) == ' ') { k = k + 1 }
                if(k < n && min_word_char(piece.at(k)) && !min_digit(piece.at(k))) {
                    var dstart = k
                    while(k < n && min_word_char(piece.at(k))) { k = k + 1 }
                    var is_block = min_view_eq(word, "let") || min_view_eq(word, "const")
                    min_push_binding(&mut bindings, piece, dstart, k - dstart, is_block, scan_depth)
                }
            } else if(min_view_eq(word, "catch")) {
                // `catch (e)` binds `e` for the catch block only, like a `let`
                // declared just inside it.
                var k = i
                while(k < n && min_space_char(piece.at(k))) { k = k + 1 }
                if(k < n && piece.at(k) == '(') {
                    var pend = min_matching_paren(piece, k, &regions)
                    if(pend < n) { min_push_param(&mut bindings, piece, k + 1, pend, true, scan_depth + 1) }
                }
            } else if(min_view_eq(word, "function")) {
                // A nested `function name()` is a binding of this unit. The
                // unit's own leading name is skipped (it can be a global).
                var k = i
                while(k < n && min_space_char(piece.at(k))) { k = k + 1 }
                if(k < n && piece.at(k) == '*') {
                    k = k + 1
                    while(k < n && min_space_char(piece.at(k))) { k = k + 1 }
                }
                if(k < n && min_word_char(piece.at(k)) && !min_digit(piece.at(k))) {
                    var fs = k
                    while(k < n && min_word_char(piece.at(k))) { k = k + 1 }
                    if(!(has_lead_fn && start == lead_fn)) {
                        min_push_binding(&mut bindings, piece, fs, k - fs)
                    }
                }
            }
            continue
        }
        i = i + 1
    }

    if(bindings.size() == 0) {
        out.append_view(&unchanged)
        return out
    }

    // ── Pass 1: classify every occurrence.
    //
    // An occurrence after `.` is a property name, not a reference to a binding, so
    // it neither counts as a use nor blocks the rename — `props.size` says nothing
    // about the `size` binding, it just must not be rewritten when emitting. A
    // *shorthand* property (`{size}` / `{size: …}`) is the ambiguous case: the same
    // bytes are the key, so that binding keeps its name.
    var refs = std::vector<ubigint>()
    var usable = std::vector<ubigint>()
    var b : ubigint = 0
    while(b < bindings.size()) {
        unsafe { refs.push_back(0) }
        unsafe { usable.push_back(1) }
        b = b + 1
    }
    var prev : char = ' '
    var prev2 : char = ' '
    var has_prev : bool = false
    var prev_word : std::string_view = std::string_view()
    var use_depth : ubigint = 0
    i = 0
    ri = 0
    while(i < n) {
        while(ri < regions.size()) {
            var reg_scan = unsafe(&*regions.get_ptr(ri))
            if(reg_scan.end > i) { break }
            ri = ri + 1
        }
        if(ri < regions.size()) {
            var rg = unsafe(&*regions.get_ptr(ri))
            if(i >= rg.start && i < rg.end) {
                min_mark_region_unusable(piece, rg.start, rg.end, &mut bindings, &mut usable)
                i = rg.end
                ri = ri + 1
                prev2 = prev
                has_prev = true
                prev = piece.at(i - 1)
                prev_word = std::string_view()
                continue
            }
        }
        var c = piece.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(piece, i, c)
            if(!s.ok) { out.append_view(&unchanged); return out }
            i = s.end
            prev2 = prev
            has_prev = true
            prev = piece.at(i - 1)
            prev_word = std::string_view()
            continue
        }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(piece.at(i))) { i = i + 1 }
            var length = i - start
            var word = min_slice(piece, start, length)
            if(min_is_keyword(word)) {
                prev2 = prev
                has_prev = true
                prev = piece.at(i - 1)
                prev_word = word
                continue
            }
            var next : char = ' '
            var nx = i
            while(nx < n && piece.at(nx) == ' ') { nx = nx + 1 }
            if(nx < n) { next = piece.at(nx) }
            // A spread `...x` ends in a dot, but its operand is a variable use,
            // not a property access.
            var after_dot = has_prev && prev == '.' && prev2 != '.'
            var shorthand = has_prev && (prev == '{' || prev == ',') && (next == '}' || next == ',' || next == ':')
            // A member definition (`{size(){}}`, `{get size(){}}`, a class field
            // or method/statics) names a property, not the same-named binding:
            // renaming the definition would break every access to it.
            var member_prev_word = min_view_eq(prev_word, "get") || min_view_eq(prev_word, "set") ||
                min_view_eq(prev_word, "static") || min_view_eq(prev_word, "async")
            var member_prev = has_prev && (prev == '{' || prev == ',' || prev == ';' || prev == '}')
            var definition = (member_prev && (next == '(' || next == '=')) ||
                (member_prev_word && next == '(')
            if(definition) { shorthand = true }
            var k : ubigint = 0
            while(k < bindings.size()) {
                var bd = unsafe(&*bindings.get_ptr(k))
                if(bd.length == length && min_bytes_eq(piece, bd.start, bd.length, word)) {
                    if(shorthand) {
                        unsafe { *usable.get_ptr(k) = 0 }
                    } else if(!after_dot) {
                        // A block-scoped binding seen at a shallower depth is not
                        // the same name: the rewrite would capture an outer one.
                        // The declaration itself sits just outside its block
                        // (`catch (e)`), so it is exempt from the depth test.
                        if(bd.block_scoped && use_depth < bd.depth && start != bd.start) {
                            unsafe { *usable.get_ptr(k) = 0 }
                        } else {
                            var seen = unsafe(*refs.get_ptr(k))
                            unsafe { *refs.get_ptr(k) = seen + 1 }
                        }
                    }
                }
                k = k + 1
            }
            if(length >= 2) { prev2 = piece.at(i - 2) } else { prev2 = prev }
            has_prev = true
            prev = piece.at(i - 1)
            prev_word = word
            continue
        }
        if(!min_space_char(c)) {
            if(c == '{') { use_depth = use_depth + 1 }
            else if(c == '}') { if(use_depth > 0) { use_depth = use_depth - 1 } }
            prev2 = prev; has_prev = true; prev = c; prev_word = std::string_view()
        }
        i = i + 1
    }

    // ── Pass 2: hand out the shortest name that appears nowhere in the unit.
    var slot : ubigint = 0
    var renamed_any : bool = false
    b = 0
    while(b < bindings.size()) {
        var bd = unsafe(&mut *bindings.get_ptr(b))
        var ok = unsafe(*usable.get_ptr(b) == 1 && *refs.get_ptr(b) >= 2)
        if(ok) {
            while(slot < 2756) {
                var candidate_slot = slot
                slot = slot + 1
                var len = min_short_len(candidate_slot)
                if(min_slot_is_keyword(candidate_slot)) { continue }
                if(!min_src_has_short(piece, &regions, min_short_char(candidate_slot, 0), min_short_char(candidate_slot, 1), len)) {
                    bd.slot = candidate_slot
                    bd.renamed = true
                    renamed_any = true
                    break
                }
            }
        }
        b = b + 1
    }
    if(!renamed_any) {
        out.append_view(&unchanged)
        return out
    }

    // ── Pass 3: rewrite the unit, replacing whole word tokens only.
    i = 0
    ri = 0
    var emit_prev : char = ' '
    var emit_prev2 : char = ' '
    var emit_has_prev : bool = false
    while(i < n) {
        while(ri < regions.size()) {
            var reg_scan = unsafe(&*regions.get_ptr(ri))
            if(reg_scan.end > i) { break }
            ri = ri + 1
        }
        if(ri < regions.size()) {
            var rg = unsafe(&*regions.get_ptr(ri))
            if(i >= rg.start && i < rg.end) {
                unsafe { out.append_with_len(piece.data() + i, rg.end - i) }
                i = rg.end
                ri = ri + 1
                emit_prev2 = emit_prev
                emit_has_prev = true
                emit_prev = piece.at(i - 1)
                continue
            }
        }
        var c = piece.at(i)
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(piece, i, c)
            unsafe { out.append_with_len(piece.data() + i, s.end - i) }
            i = s.end
            emit_prev2 = emit_prev
            emit_has_prev = true
            emit_prev = piece.at(i - 1)
            continue
        }
        if(min_word_char(c)) {
            var start = i
            while(i < n && min_word_char(piece.at(i))) { i = i + 1 }
            var length = i - start
            var replaced = false
            // A word after `.` is a property name: it is copied even when it matches
            // a renamed binding. A spread operand (`...x`) is a variable use, so
            // the dot of an ellipsis does not count.
            if(!(emit_has_prev && emit_prev == '.' && emit_prev2 != '.')) {
                var k : ubigint = 0
                while(k < bindings.size()) {
                    var bd = unsafe(&*bindings.get_ptr(k))
                    if(bd.renamed && bd.length == length && min_bytes_eq(piece, bd.start, bd.length, min_slice(piece, start, length))) {
                        var len = min_short_len(bd.slot)
                        out.append(min_short_char(bd.slot, 0))
                        if(len > 1) { out.append(min_short_char(bd.slot, 1)) }
                        replaced = true
                        break
                    }
                    k = k + 1
                }
            }
            if(!replaced) {
                unsafe { out.append_with_len(piece.data() + start, length) }
            }
            if(length >= 2) { emit_prev2 = piece.at(i - 2) } else { emit_prev2 = emit_prev }
            emit_has_prev = true
            emit_prev = piece.at(i - 1)
            continue
        }
        if(!min_space_char(c)) { emit_prev2 = emit_prev; emit_has_prev = true; emit_prev = c }
        out.append(c)
        i = i + 1
    }
    return out
}


// ── CSS ─────────────────────────────────────────────────────────────────────

/// True when `minify_css` will rewrite `source` (an unterminated string or
/// comment makes it keep the original bytes).
public func css_is_minifiable(source : std::string_view) : bool {
    var i : size_t = 0
    var n = source.size()
    while(i < n) {
        var c = source.at(i)
        if(c == '/' && i + 1 < n && source.at(i + 1) == '*') {
            var b = min_skip_block_comment(source, i)
            if(!b.ok) { return false }
            i = b.end
            continue
        }
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            if(!s.ok) { return false }
            i = s.end
            continue
        }
        if(c == '\\') { i = i + 2; continue }
        i = i + 1
    }
    return true
}

func css_drops_space_after(c : char) : bool {
    return c == '{' || c == '}' || c == ';' || c == ':' || c == ',' || c == '>' || c == '('
}

func css_drops_space_before(c : char) : bool {
    return c == '{' || c == '}' || c == ';' || c == ':' || c == ',' || c == '>' || c == ')' || c == '!'
}

/// Minify CSS: comments and all insignificant whitespace go, the last `;` of a
/// block goes, and string literals and `url(…)` contents are left alone. CSS has
/// no automatic-semicolon problem, so newlines never have to survive.
public func minify_css(source : std::string_view) : std::string {
    var out = std::string()
    if(!css_is_minifiable(source)) {
        var unchanged = source
        out.append_view(&unchanged)
        return out
    }
    var i : size_t = 0
    var n = source.size()
    var has_last : bool = false
    var last : char = ' '
    var pending : bool = false
    // A comment alone is not whitespace: `.a/*c*/.b` is compound, while
    // `.a .b` (real whitespace) is a descendant combinator.
    var pending_comment : bool = false
    var brace_depth : int = 0
    // A `;` right before `}` is dropped, so it is held back until the next
    // non-space character is known.
    var held_semicolon : bool = false

    while(i < n) {
        var c = source.at(i)
        if(min_space_char(c)) { pending = true; i = i + 1; continue }
        if(c == '/' && i + 1 < n && source.at(i + 1) == '*') {
            var b = min_skip_block_comment(source, i)
            i = b.end
            pending_comment = true
            continue
        }

        var start = i
        var end = i + 1
        if(c == '"' || c == '\'') {
            var s = min_skip_quoted(source, i, c)
            end = s.end
        } else if(c == '\\') {
            end = i + 2
        }

        if(held_semicolon) {
            if(c != '}') {
                out.append(';')
                last = ';'
                has_last = true
            }
            held_semicolon = false
        }

        if(pending && has_last) {
            var first = source.at(start)
            var drop_before = css_drops_space_before(first)
            // Outside a declaration block a space before `:` is a descendant
            // combinator (`div :hover`), not layout.
            if(first == ':' && brace_depth == 0) { drop_before = false }
            if(!css_drops_space_after(last) && !drop_before) {
                out.append(' ')
                last = ' '
            }
        } else if(pending_comment && has_last) {
            var first = source.at(start)
            // Materialise a comment as a space only where the two sides would
            // otherwise merge into one token.
            if(min_word_char(last) && (min_word_char(first) || first == '-')) {
                out.append(' ')
                last = ' '
            }
        }
        pending = false
        pending_comment = false

        if(c == ';') {
            held_semicolon = true
            i = end
            continue
        }
        unsafe { out.append_with_len(source.data() + start, end - start) }
        if(c == '{') { brace_depth = brace_depth + 1 }
        else if(c == '}' && brace_depth > 0) { brace_depth = brace_depth - 1 }
        last = source.at(end - 1)
        has_last = true
        i = end
    }
    if(held_semicolon) { out.append(';') }
    return out
}
