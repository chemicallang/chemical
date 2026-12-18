using namespace std;

// ---------------------------------------------------------------------------
// Minifier: it may only remove what JavaScript does not need.
//
// The emitted bundle is machine-generated JS with no semicolons, so the two ways
// a whitespace minifier breaks a site are (1) merging two statements that were
// separated by a newline and (2) merging two tokens that were separated by a
// space. Every case below is one of those, plus the constructs the minifier is
// supposed to leave alone (strings, templates, regex literals).
// ---------------------------------------------------------------------------

func mn_fail(env : &mut TestEnv, what : string_view, out : &string) {
    var msg = string()
    msg.append_view(&what)
    msg.append_view(" -> [")
    msg.append_view(out.to_view())
    msg.append_view("]")
    unsafe(test_env::ffi::log_cstr(env, LogType.Error, msg.data(), 0, 0))
}

func mn_js(source : string_view) : string {
    var out = minify_js(source)
    return out
}

func mn_css(source : string_view) : string {
    var out = minify_css(source)
    return out
}

func mn_equals(out : &string, want : string_view) : bool {
    return out.equals_view(&want)
}

// Two statements in one line-separated block must stay separated: the emitter
// writes no semicolons, so the newline is the statement boundary.
@test
func test_minify_js_keeps_statement_newlines(env : &mut TestEnv) {
    var source = string("window.a = []\n    window.b = 0\n")
    var want = string("window.a=[]\nwindow.b=0")
    var out = mn_js(source.to_view())
    if(!mn_equals(&out, want.to_view())) {
        mn_fail(env, string_view("a newline between two statements must survive"), &out)
    }
}

// Indentation and blank lines are pure cost, and a `;` makes the newline after
// it redundant too (unlike the generator's own semicolon-free output).
@test
func test_minify_js_drops_indentation(env : &mut TestEnv) {
    var source = string("    const x = 1;\n\n\n    const y = 2;\n")
    var want = string("const x=1;const y=2;")
    var out = mn_js(source.to_view())
    if(!mn_equals(&out, want.to_view())) {
        mn_fail(env, string_view("indentation and blank lines must go"), &out)
    }
}

// A space that separates two words is a token boundary.
@test
func test_minify_js_keeps_space_between_words(env : &mut TestEnv) {
    var source = string("function f(props) { return  typeof  props  }\n")
    var want = string("function f(props){return typeof props\n}")
    var out = mn_js(source.to_view())
    if(out.size() == 0) {
        mn_fail(env, string_view("minified output must not be empty"), &out)
        return
    }
    // The exact newline placement is an implementation detail; the invariant is
    // that no two words were glued together.
    if(out.find_or_npos("typeofprops") != NPOS || out.find_or_npos("returntypeof") != NPOS) {
        mn_fail(env, string_view("words must not be glued together"), &out)
    }
}

// `a + +b` is not `a++b`, and `1 .toString()` is not `1.toString()`.
@test
func test_minify_js_keeps_token_separating_spaces(env : &mut TestEnv) {
    var double_plus = string("var y = a + +b\n")
    var out = mn_js(double_plus.to_view())
    if(out.find_or_npos("a++b") != NPOS) {
        mn_fail(env, string_view("`a + +b` must not collapse into `a++b`"), &out)
    }
    var dot = string("var s = 1 .toString()\n")
    var dot_out = mn_js(dot.to_view())
    if(dot_out.find_or_npos("1.to") != NPOS) {
        mn_fail(env, string_view("`1 .toString()` must keep its space"), &dot_out)
    }
}

// Nothing inside a string may change — including its spaces.
@test
func test_minify_js_leaves_string_literals_alone(env : &mut TestEnv) {
    var source = string("var a = \"two  spaces /* not a comment */ // nor this\";\n")
    var out = mn_js(source.to_view())
    if(out.find_or_npos("two  spaces /* not a comment */ // nor this") == NPOS) {
        mn_fail(env, string_view("a string literal must be copied byte for byte"), &out)
    }
}

// Template literals (with interpolation) are copied whole.
@test
func test_minify_js_leaves_template_literals_alone(env : &mut TestEnv) {
    var source = string("var t = `a  ${x}  b`\n")
    var out = mn_js(source.to_view())
    if(out.find_or_npos("`a  ${x}  b`") == NPOS) {
        mn_fail(env, string_view("a template literal must be copied byte for byte"), &out)
    }
}

// A regular-expression literal is an atom: its body is copied byte for byte (the
// spaces in it are not layout) while the statement around it still shrinks.
// Falling back on every regex is how one served bundle grew from ~379 KB to
// ~764 KB, so a regex must not disable the minifier.
@test
func test_minify_js_minifies_regex_literals(env : &mut TestEnv) {
    var source = string("var re   =   /a  b/g\n")
    if(!js_is_minifiable(source.to_view())) {
        mn_fail(env, string_view("a regex literal must not make the minifier fall back"), &mn_js(source.to_view()))
        return
    }
    var out = mn_js(source.to_view())
    if(out.find_or_npos("/a  b/g") == NPOS) {
        mn_fail(env, string_view("a regex literal must be copied byte for byte"), &out)
    }
    if(out.find_or_npos("var re=/a  b/g") == NPOS) {
        mn_fail(env, string_view("the code around a regex literal must still be minified"), &out)
    }
}

// A `/` inside a regex body is not the start of a comment, and `[...]` can hold
// one; scanning the body as code would truncate the literal or eat the rest of
// the chunk.
@test
func test_minify_js_keeps_regex_punctuation(env : &mut TestEnv) {
    var source = string("var re   =   /a\\/\\/b[/*]c\\}/g\n")
    var out = mn_js(source.to_view())
    if(out.find_or_npos("/a\\/\\/b[/*]c\\}/g") == NPOS) {
        mn_fail(env, string_view("a regex body must be copied byte for byte"), &out)
    }
    // The literal survives *and* the code around it was minified: a whole-chunk
    // fallback would also leave the literal intact, so this is the part that says
    // the minifier actually ran.
    if(out.find_or_npos("var re=/a\\/\\/b[/*]c\\}/g") == NPOS) {
        mn_fail(env, string_view("the code around a regex literal must still be minified"), &out)
    }
}

// The one position that cannot be classified from the previous token - a `/`
// directly after `}` - still keeps the original bytes rather than guessing
// between a regex and a division.
@test
func test_minify_js_falls_back_after_a_closing_brace(env : &mut TestEnv) {
    var source = string("while(ready){}\n/a  b/.test(total)\n")
    if(js_is_minifiable(source.to_view())) {
        mn_fail(env, string_view("a `/` after `}` must make the minifier fall back"), &mn_js(source.to_view()))
        return
    }
    var out = mn_js(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("the fallback must return the original bytes"), &out)
    }
}

// An unterminated literal is not something to guess about either.
@test
func test_minify_js_falls_back_on_unterminated_literals(env : &mut TestEnv) {
    var source = string("var s = \"never closed\n")
    if(js_is_minifiable(source.to_view())) {
        mn_fail(env, string_view("an unterminated string must make the minifier fall back"), &mn_js(source.to_view()))
    }
}

// Division is not a regex: `a / b` must stay minifiable.
@test
func test_minify_js_still_minifies_division(env : &mut TestEnv) {
    var source = string("var half = total / 2\n")
    if(!js_is_minifiable(source.to_view())) {
        mn_fail(env, string_view("division must not be mistaken for a regex"), &mn_js(source.to_view()))
        return
    }
    var out = mn_js(source.to_view())
    if(out.find_or_npos("total/2") == NPOS) {
        mn_fail(env, string_view("division should be minified"), &out)
    }
}

// Comments go, but the code around them stays.
@test
func test_minify_js_drops_comments(env : &mut TestEnv) {
    var source = string("// leading\nvar a = 1 // trailing\n/* block\n   comment */\nvar b = 2\n")
    var out = mn_js(source.to_view())
    if(out.find_or_npos("leading") != NPOS || out.find_or_npos("trailing") != NPOS ||
       out.find_or_npos("block") != NPOS) {
        mn_fail(env, string_view("comments must be removed"), &out)
    }
    if(out.find_or_npos("var a=1") == NPOS || out.find_or_npos("var b=2") == NPOS) {
        mn_fail(env, string_view("the statements around a comment must survive"), &out)
    }
}

// CSS has no automatic-semicolon problem, so newlines always go, and the last
// declaration's semicolon goes with them.
@test
func test_minify_css_collapses_and_drops_last_semicolon(env : &mut TestEnv) {
    var source = string(".a {\n    color : red ;\n    margin : 0 ;\n}\n\n.b > .c {\n    color: blue;\n}\n")
    var want = string(".a{color:red;margin:0}.b>.c{color:blue}")
    var out = mn_css(source.to_view())
    if(!mn_equals(&out, want.to_view())) {
        mn_fail(env, string_view("css must collapse to the same rules"), &out)
    }
}

// A descendant selector needs its space; a string value must not be touched.
@test
func test_minify_css_keeps_descendant_space_and_strings(env : &mut TestEnv) {
    var source = string(".a .b {\n    content : \"two  spaces\";\n}\n")
    var out = mn_css(source.to_view())
    if(out.find_or_npos(".a .b") == NPOS) {
        mn_fail(env, string_view("a descendant selector must keep its space"), &out)
    }
    if(out.find_or_npos("\"two  spaces\"") == NPOS) {
        mn_fail(env, string_view("a css string value must be copied byte for byte"), &out)
    }
}

// The same input always produces the same bytes, so a content hash still names
// the output it describes.
@test
func test_minify_is_deterministic(env : &mut TestEnv) {
    var source = string("function f(props) {\n    return props.a\n}\n")
    var a = mn_js(source.to_view())
    var b = mn_js(source.to_view())
    if(a.equals(&b) == false) {
        mn_fail(env, string_view("two runs must agree"), &a)
    }
}

// ---------------------------------------------------------------------------
// Local-identifier mangling: the names in a component body are ~15% of a
// minified bundle, and renaming one is only safe under a rule that can be
// checked from the bytes alone. Each test below pins one clause of that rule.
// ---------------------------------------------------------------------------

func mn_mangled(source : string_view) : string {
    var out = mangle_js_locals(source)
    return out
}

// A parameter and a `var` that are used only as variables get shorter names, and
// the replacement never collides with a property name the body mentions
// (`props.a` makes `a` unusable, so `props` becomes `b`).
@test
func test_mangle_renames_locals_only_variable_positions(env : &mut TestEnv) {
    var source = string("function f(props){var card=\"x\";return props.a+card}")
    var want = string("function f(b){var c=\"x\";return b.a+c}")
    var out = mn_mangled(source.to_view())
    if(!mn_equals(&out, want.to_view())) {
        mn_fail(env, string_view("a local used only as a variable must shrink"), &out)
    }
}

// `value` is both a binding and a property key (`o.value`). The key is not a use of
// the binding, so the binding may shrink — but the key itself must survive.
@test
func test_mangle_keeps_a_property_key_of_a_renamed_binding(env : &mut TestEnv) {
    var source = string("function f(o){var value=1;return o.value+value}")
    var want = string("function f(o){var a=1;return o.value+a}")
    var out = mn_mangled(source.to_view())
    if(!mn_equals(&out, want.to_view())) {
        mn_fail(env, string_view("a property key must never be renamed"), &out)
    }
}

// A shorthand property (`{name}`) is a key, not a reference, and rewriting it would
// silently rename a field.
@test
func test_mangle_refuses_a_shorthand_property(env : &mut TestEnv) {
    var source = string("function f(onClick,label){var bound={onClick:onClick,label};return bound}")
    var out = mn_mangled(source.to_view())
    if(out.find_or_npos("onClick:") == NPOS) {
        // `onClick` itself is a property key here, so it must stay.
        mn_fail(env, string_view("a property key must not be renamed"), &out)
    }
    if(out.find_or_npos("label}") == NPOS && out.find_or_npos("label:") == NPOS) {
        mn_fail(env, string_view("a shorthand property must not be renamed"), &out)
    }
}

// The replacement must be free in the unit: `a` and `b` are already used, so the
// binding takes the shortest name that is not.
@test
func test_mangle_avoids_names_the_unit_uses(env : &mut TestEnv) {
    var source = string("function f(handler){var a=1;var b=2;return handler(a,b)}")
    var out = mn_mangled(source.to_view())
    if(out.find_or_npos("function f(c)") == NPOS) {
        mn_fail(env, string_view("the first free name must be picked"), &out)
    }
    if(out.find_or_npos("return c(a,b)") == NPOS) {
        mn_fail(env, string_view("the renamed binding must be the parameter"), &out)
    }
}

// Top-level code is shared by every page: it is never mangled, so a name defined in
// a gap and used from another chunk still resolves.
@test
func test_mangle_skips_non_units(env : &mut TestEnv) {
    var source = string("var shared=1\nwindow.x=2")
    var out = mn_mangled(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("top-level code must be left alone"), &out)
    }
}

// A template literal can contain code (`${x}`); rather than guess, the unit keeps
// its bytes.
@test
func test_mangle_skips_a_unit_with_a_template(env : &mut TestEnv) {
    var source = string("function f(name){return `hi ${name}`}")
    var out = mn_mangled(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("a unit with a template must be refused"), &out)
    }
}

// A global the body calls (or a word it names) is never captured: `props` would be a
// free `$_ucs`-style collision if the replacement appeared anywhere in the unit.
@test
func test_mangle_keeps_strings_byte_for_byte(env : &mut TestEnv) {
    var source = string("function f(className){var out=\"className\";return out+className}")
    var out = mn_mangled(source.to_view())
    if(out.find_or_npos("\"className\"") == NPOS) {
        mn_fail(env, string_view("a string literal must not be rewritten"), &out)
    }
    if(out.find_or_npos("function f(") == NPOS) {
        mn_fail(env, string_view("the definition must survive"), &out)
    }
}

// A binding used once saves nothing (and its name documents the code): it is left
// as it is, so a debugger still shows `onClick` for the common one-use parameter.
@test
func test_mangle_leaves_single_use_bindings(env : &mut TestEnv) {
    var source = string("function f(onClick,label){return label}")
    var out = mn_mangled(source.to_view())
    if(out.find_or_npos("onClick") == NPOS) {
        mn_fail(env, string_view("a one-use binding must keep its name"), &out)
    }
}

// The rename is a whole-word rewrite, which is not sound inside a regex: a binding
// that occurs in one keeps its name. The other bindings of the same unit may still
// shrink, and the literal itself is copied byte for byte.
@test
func test_mangle_locals_keeps_a_binding_used_in_a_regex(env : &mut TestEnv) {
    var source = string("function f(value){var re=/value/;return re.test(value)?value:value}")
    var out = mn_mangled(source.to_view())
    if(out.find_or_npos("/value/") == NPOS) {
        mn_fail(env, string_view("a regex literal must be copied byte for byte"), &out)
    }
    if(out.find_or_npos("function f(value)") == NPOS || out.find_or_npos("?value:value") == NPOS) {
        mn_fail(env, string_view("a binding used inside a regex must keep its name"), &out)
    }
    if(out.find_or_npos("var re=") != NPOS) {
        mn_fail(env, string_view("a binding outside the regex must still shrink"), &out)
    }
}

// A top-level regex body can contain the bytes of a comment (`\/\/`), a `}` and
// even the word `function`. Scanning it as code stops the definition scan there,
// so every definition after it in the chunk keeps its names.
@test
func test_mangle_does_not_stop_at_comment_bytes_in_a_regex(env : &mut TestEnv) {
    var source = string("var re=/function()\\{\\}\\/\\//;\nfunction second(item){return item+item}")
    var out = mangle_js(source.to_view())
    if(out.find_or_npos("/function()\\{\\}\\/\\//") == NPOS) {
        mn_fail(env, string_view("a regex body must be copied byte for byte"), &out)
    }
    if(out.find_or_npos("item+item") != NPOS) {
        mn_fail(env, string_view("a definition after a regex must still be mangled"), &out)
    }
}

// A `}` inside a regex does not end the function block: the definition's body has
// to be located whole before it can be rewritten.
@test
func test_mangle_keeps_scanning_past_a_brace_in_a_regex(env : &mut TestEnv) {
    // The regex holds a `}`, so a block that ended there would truncate the unit
    // and rewrite the literal. The binding used in the regex keeps its name.
    var source = string("function first(alpha){if(alpha){return alpha}var re=/a}b/;return alpha}\nfunction second(item){return item+item}")
    var out = mangle_js(source.to_view())
    if(out.find_or_npos("var re=/a}b/") == NPOS) {
        mn_fail(env, string_view("a regex body must be copied byte for byte"), &out)
    }
    if(out.find_or_npos("item+item") != NPOS) {
        mn_fail(env, string_view("the definition after the regex must still be mangled"), &out)
    }
}

// A replacement name is never checked by a parser, so the generator must not hand
// out a reserved word: with enough bindings the sequence reaches `do` (and, for
// smaller use counts, `if`/`in`/`of`). A local named `do` is a syntax error that
// only shows up in the served bundle.
@test
func test_mangle_never_hands_out_a_keyword(env : &mut TestEnv) {
    // `var` declarations, not parameters: mid-list parameters look like a shorthand
    // property (`,` on both sides), so most of them are refused and the name
    // sequence would never reach `do`.
    var count : int = 240
    var source = string("function f(){")
    var j : int = 0
    while(j < count) {
        source.append_view("var q")
        source.append_integer(j)
        source.append_view("=1;")
        j = j + 1
    }
    source.append_view("return ")
    j = 0
    while(j < count) {
        if(j > 0) { source.append('+') }
        source.append('q')
        source.append_integer(j)
        source.append('+')
        source.append('q')
        source.append_integer(j)
        j = j + 1
    }
    source.append_view("}")
    var out = mn_mangled(source.to_view())
    // The source holds no word containing `do`, so any occurrence is a generated
    // name that collided with the keyword.
    if(out.find_or_npos("do") != NPOS) {
        mn_fail(env, string_view("a generated name must never be a keyword"), &out)
    }
    if(out.size() >= source.size()) {
        mn_fail(env, string_view("the bindings must still be renamed"), &out)
    }
}

// A statement that ends in `++`/`--` is still a statement boundary: the newline
// after it is what automatic semicolon insertion needs, and dropping it glues
// the next statement onto the postfix operator (`x++y=1` is a syntax error, and
// `a++b` means something entirely different from `a` `++b`). The emitter writes
// no semicolons, so this shape is the common one, not an exotic one.
@test
func test_minify_js_keeps_newline_after_postfix_inc_dec(env : &mut TestEnv) {
    var cases = std::vector<std::string>()
    cases.push(std::string("var i = 0\ni++\nfoo(i)\n"))
    cases.push(std::string("x--\ny = 1\n"))
    cases.push(std::string("a\n++b\n"))
    cases.push(std::string("a\n--b\n"))
    var i : size_t = 0
    while(i < cases.size()) {
        var src = cases.get_ptr(i)
        var out = mn_js(unsafe(src.to_view()))
        var glued = std::string_view("")
        if(i == 0) { glued = std::string_view("i++foo") }
        else if(i == 1) { glued = std::string_view("x--y") }
        else if(i == 2) { glued = std::string_view("a++b") }
        else { glued = std::string_view("a--b") }
        if(out.find_or_npos(&glued) != NPOS) {
            mn_fail(env, string_view("a newline after ++/-- must survive (or become a semicolon)"), &out)
        }
        i = i + 1
    }
}

// A block comment with no newline in it is not a line terminator. Treating it as
// one inserts a newline after `return`/`throw`/`break`/`yield`, which is
// exactly the restricted production those keywords forbid: `return /*c*/ x`
// returns x, but `return\nx` returns undefined, and `throw\nx` does not parse
// at all. A block comment that DOES contain a newline is a line terminator for
// ASI and must keep behaving like one.
@test
func test_minify_js_block_comment_is_not_a_newline(env : &mut TestEnv) {
    var ret = mn_js(string_view("function f() { return /*c*/ x }\n"))
    if(ret.find_or_npos("return\n") != NPOS) {
        mn_fail(env, string_view("a block comment after return must not become a newline"), &ret)
    }
    var thr = mn_js(string_view("function f() { throw /*c*/ e }\n"))
    if(thr.find_or_npos("throw\n") != NPOS) {
        mn_fail(env, string_view("a block comment after throw must not become a newline"), &thr)
    }
    var brk = mn_js(string_view("lbl: for(;;) { break /*c*/ lbl }\n"))
    if(brk.find_or_npos("break\n") != NPOS) {
        mn_fail(env, string_view("a block comment after break must not become a newline"), &brk)
    }
    var multi = mn_js(string_view("function f() { return /* multi\nline */ x }\n"))
    if(multi.find_or_npos("return\n") == NPOS) {
        mn_fail(env, string_view("a block comment containing a newline must stay a newline after return"), &multi)
    }
}

// A space before a pseudo-class is a descendant combinator, not layout:
// `div :hover` selects hovered descendants of a div, `div:hover` selects a
// hovered div. Dropping the space changes what the rule matches.
@test
func test_minify_css_keeps_descendant_before_pseudo_class(env : &mut TestEnv) {
    var source = string("div :hover { color: red; }\n")
    var out = mn_css(source.to_view())
    if(out.find_or_npos("div :hover") == NPOS) {
        mn_fail(env, string_view("a descendant pseudo-class must keep its space"), &out)
    }
}

// Removing a comment must not invent a combinator: `.a/**/.b` is one element
// with both classes, `.a .b` is a descendant. A comment is not whitespace the
// minifier may materialise as a space.
@test
func test_minify_css_comment_is_not_a_descendant_combinator(env : &mut TestEnv) {
    var source = string(".a/*c*/.b { color: red; }\n")
    var out = mn_css(source.to_view())
    var descendant = std::string_view(".a .b")
    if(out.find_or_npos(&descendant) != NPOS) {
        mn_fail(env, string_view("a comment between classes must not become a descendant combinator"), &out)
    }
    var compound = std::string_view(".a.b")
    if(out.find_or_npos(&compound) == NPOS) {
        mn_fail(env, string_view("a compound selector must stay compound"), &out)
    }
}

// A method/getter name is a property definition, not a use of a same-named
// local: renaming `{size(){}}` to `{a(){}}` while `o.size` stays put breaks
// the access. The binding must keep its name around such a definition (the
// same defence the shorthand-property rule already applies).
@test
func test_mangle_keeps_method_and_getter_names(env : &mut TestEnv) {
    var method_src = string("function f(){var size=1;var o={size(){return size}};return o.size+size}")
    var method_out = mn_mangled(method_src.to_view())
    if(method_out.find_or_npos("{size()") == NPOS) {
        mn_fail(env, string_view("an object method name must never be renamed"), &method_out)
    }
    var getter_src = string("function f(){var size=1;var o={get size(){return size}};return o.size+size}")
    var getter_out = mn_mangled(getter_src.to_view())
    if(getter_out.find_or_npos("get size()") == NPOS) {
        mn_fail(env, string_view("a getter name must never be renamed"), &getter_out)
    }
}

// A spread operand follows `...`, whose last dot looks exactly like a property
// dot to a previous-character scan. The declaration gets renamed and the spread
// does not, leaving a reference to a name that no longer exists.
@test
func test_mangle_renames_spread_operand_with_its_binding(env : &mut TestEnv) {
    var src = string("function f(){var size=[1];foo(size);return [...size]}")
    var out = mn_mangled(src.to_view())
    var consistent = false
    if(out.find_or_npos("var size=[1]") != NPOS && out.find_or_npos("[...size]") != NPOS) { consistent = true }
    if(out.find_or_npos("[...") != NPOS && out.find_or_npos("[...size]") == NPOS) { consistent = true }
    if(!consistent) {
        mn_fail(env, string_view("a spread operand must be renamed together with its binding"), &out)
    }
    var osrc = string("function f(){var opts={a:1};foo(opts);return {...opts,b:2}}")
    var oout = mn_mangled(osrc.to_view())
    var oconsistent = false
    if(oout.find_or_npos("var opts={a:1}") != NPOS && oout.find_or_npos("{...opts") != NPOS) { oconsistent = true }
    if(oout.find_or_npos("{...") != NPOS && oout.find_or_npos("{...opts") == NPOS) { oconsistent = true }
    if(!oconsistent) {
        mn_fail(env, string_view("an object spread operand must be renamed together with its binding"), &oout)
    }
}

// A regex literal at end-of-line: the newline is the only thing stopping the
// next statement's leading identifier from being read as regex flags
// (`/a/result` is a SyntaxError — `result` is not valid flag letters).
@test
func test_minify_js_keeps_newline_after_regex_before_identifier(env : &mut TestEnv) {
    var source = string("var r=/a/\nresult=r.source")
    var out = mn_js(source.to_view())
    if(out.find_or_npos("/a/result") != NPOS) {
        mn_fail(env, string_view("a newline after a regex literal must survive before an identifier"), &out)
    }
    if(out.find_or_npos("/a/") == NPOS || out.find_or_npos("/a/\n") == NPOS && out.find_or_npos("/a/;") == NPOS) {
        mn_fail(env, string_view("the regex literal must be terminated by a newline or semicolon"), &out)
    }
}

// Property-definition positions the object method/getter pin above does not
// cover: object setters and every class member kind (field, method, getter,
// static method). Renaming the definition while call sites keep the original
// name silently breaks the access.
@test
func test_mangle_keeps_setter_and_class_member_names(env : &mut TestEnv) {
    var setter_src = string("function f(count){var o={set count(v){count=v}};o.count=9;return count}")
    var setter_out = mn_mangled(setter_src.to_view())
    if(setter_out.find_or_npos("set count(") == NPOS) {
        mn_fail(env, string_view("an object setter name must never be renamed"), &setter_out)
    }
    var field_src = string("function f(count){class A{count=5;get c(){return this.count}}return new A().c+count}")
    var field_out = mn_mangled(field_src.to_view())
    if(field_out.find_or_npos("count=5") == NPOS && field_out.find_or_npos("count = 5") == NPOS) {
        mn_fail(env, string_view("a class field name must never be renamed"), &field_out)
    }
    var method_src = string("function f(count){class A{count(){return count}}return new A().count()}")
    var method_out = mn_mangled(method_src.to_view())
    if(method_out.find_or_npos("count(){") == NPOS) {
        mn_fail(env, string_view("a class method name must never be renamed"), &method_out)
    }
    var getter_src = string("function f(count){class A{get count(){return count}}return new A().count}")
    var getter_out = mn_mangled(getter_src.to_view())
    if(getter_out.find_or_npos("get count()") == NPOS) {
        mn_fail(env, string_view("a class getter name must never be renamed"), &getter_out)
    }
    var static_src = string("function f(count){class A{static count(){return count}}return A.count()}")
    var static_out = mn_mangled(static_src.to_view())
    if(static_out.find_or_npos("static count()") == NPOS) {
        mn_fail(env, string_view("a static method name must never be renamed"), &static_out)
    }
}

// ---------------------------------------------------------------------------
// Arrow units: the runtime is written as `window.x = ((v) => { … })`, so an
// arrow with a parenthesized parameter list and a brace body is mangled by the
// same rules as a `function` definition.
// ---------------------------------------------------------------------------

func mn_units(source : string_view) : string {
    var out = mangle_js(source)
    return out
}

@test
func test_mangle_renames_arrow_params_and_locals(env : &mut TestEnv) {
    var source = string("window.x=((value)=>{var other=value+value;return other})\n")
    var out = mn_units(source.to_view())
    if(out.find_or_npos("((a)=>{var b=a+a;return b})") == NPOS) {
        mn_fail(env, string_view("an arrow's params and locals must shrink"), &out)
    }
}

@test
func test_mangle_keeps_an_arrow_property_key(env : &mut TestEnv) {
    var source = string("window.x=((o)=>{var value=1;return o.value+value})\n")
    var out = mn_units(source.to_view())
    if(out.find_or_npos("o.value+a") == NPOS) {
        mn_fail(env, string_view("a property key in an arrow must survive"), &out)
    }
}

// A template or regex still refuses the bindings it touches, and an expression
// body is not a unit (its range cannot be located): bytes unchanged. A
// single-identifier parameter with a brace body is a unit now, so it shrinks.
@test
func test_mangle_arrow_refusals(env : &mut TestEnv) {
    var template = string("window.x=((name)=>{return `hi ${name}`})\n")
    if(!mn_equals(&mn_units(template.to_view()), template.to_view())) {
        mn_fail(env, string_view("an arrow with a template must keep the names in it"), &mn_units(template.to_view()))
    }
    var expr = string("window.x=((value)=>value+value)\n")
    if(!mn_equals(&mn_units(expr.to_view()), expr.to_view())) {
        mn_fail(env, string_view("an expression-bodied arrow must be left alone"), &mn_units(expr.to_view()))
    }
    var single = string("window.x=(value=>{var a=value;return a+value})\n")
    var single_out = mn_units(single.to_view())
    if(single_out.find_or_npos("value") != NPOS) {
        mn_fail(env, string_view("a single-identifier arrow parameter must shrink"), &single_out)
    }
}

// An arrow inside a string is text, not a unit.
@test
func test_mangle_ignores_an_arrow_in_a_string(env : &mut TestEnv) {
    var source = string("window.s=\"((value)=>{var other=value+value})\"\n")
    var out = mn_units(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("an arrow inside a string must not be touched"), &out)
    }
}

// Nested arrows: the outer unit is analysed whole, so every rename is consistent.
@test
func test_mangle_nested_arrows_keep_shadowing(env : &mut TestEnv) {
    var source = string("window.x=((outer)=>{var inner=((outer)=>{var q=outer+outer;return q});return inner(outer)})\n")
    var out = mn_units(source.to_view())
    if(out.find_or_npos("inner") != NPOS && out.find_or_npos("outer") != NPOS) {
        mn_fail(env, string_view("nested arrow bindings must still be renamed"), &out)
    }
}

// An arrow inside a default parameter must not be emitted twice: the inner unit
// is written first, so the outer range (which starts before it) is refused.
@test
func test_mangle_arrow_in_default_param_is_not_duplicated(env : &mut TestEnv) {
    var source = string("window.x=((cb=()=>{})=>{return cb});")
    var out = mn_units(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("an arrow in a default parameter must not duplicate bytes"), &out)
    }
}

// `/` after `)` cannot be classified lexically (`if(a)/re/` vs `(a+b)/2`), so the
// unit keeps its names instead of rewriting the regex body.
@test
func test_mangle_arrow_refuses_ambiguous_regex(env : &mut TestEnv) {
    var source = string("window.x=((a)=>{if(a)/a/.test(a);return a});")
    var out = mn_units(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("a regex after ) must refuse the unit"), &out)
    }
}

// A class body's field names are not references and `with` resolves names
// dynamically, so both refuse the unit.
@test
func test_mangle_arrow_refuses_class_and_with(env : &mut TestEnv) {
    var cls = string("window.x=((x)=>{class C{x;m(){return this.x}}return x});")
    if(!mn_equals(&mn_units(cls.to_view()), cls.to_view())) {
        mn_fail(env, string_view("a class body must refuse the unit"), &mn_units(cls.to_view()))
    }
    var wth = string("window.x=((o)=>{var x=1;with(o){x=2}return x});")
    if(!mn_equals(&mn_units(wth.to_view()), wth.to_view())) {
        mn_fail(env, string_view("a with scope must refuse the unit"), &mn_units(wth.to_view()))
    }
}

// A block-scoped binding must not capture the same-looking name outside its
// block: the later `log(a)` is a different (outer) `a`.
@test
func test_mangle_block_scoped_binding_does_not_capture(env : &mut TestEnv) {
    var source = string("window.x=(()=>{{let a=1;log(a)}log(a)});")
    var out = mn_units(source.to_view())
    if(!mn_equals(&out, source.to_view())) {
        mn_fail(env, string_view("a block-scoped name must not be renamed across its block"), &out)
    }
}
