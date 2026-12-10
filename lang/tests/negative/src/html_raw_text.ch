// #html raw-text elements: a <script> body is lexed as text (see
// `script_content_with_angle_brackets_is_preserved` in the html plugin suite),
// and a <style> body is raw text too — its `{` rules and `>` combinators are
// CSS, not Chemical value starts. A style block must compile.

@test
public func neg_html_style_body_is_raw_text(env : &mut TestEnv) {
    var ch = "func render(page : &mut HtmlPage) {\n    #html { <style>.a > .b { color: red; }</style> }\n}\npublic func main() : int {\n    var page = HtmlPage()\n    render(&mut page)\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "html_style_raw_text", ch, NEG_MOD_UNIVERSAL_HTML)
}
