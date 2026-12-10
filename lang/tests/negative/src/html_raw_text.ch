// #html raw-text elements: a <script> body is lexed as text (see
// `script_content_with_angle_brackets_is_preserved` in the html plugin suite),
// and a <style> body is raw text too — its `{` rules and `>` combinators are
// CSS, not Chemical value starts. A style block must compile.

@test
public func neg_html_style_body_is_raw_text(env : &mut TestEnv) {
    var ch = "func render(page : &mut HtmlPage) {\n    #html { <style>.a > .b { color: red; }</style> }\n}\npublic func main() : int {\n    var page = HtmlPage()\n    render(&mut page)\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "html_style_raw_text", ch, NEG_MOD_UNIVERSAL_HTML)
}

// Module import order must not change whether the program links. Importing
// `components` before the *_cbi plugin imports used to fail at link time
// with unresolved FutureHandle generic instantiations from core async,
// while the same module with components last linked fine.

@test
public func neg_import_order_components_first_links(env : &mut TestEnv) {
    var ch = "public func main() : int {\n    var site = web::Static.make(\"out\", \"app\", \"assets\")\n    var page = site.page(\"index.html\")\n    page.defaultUniversalSetup()\n    #globaljs {\n        console.log(\"hi\");\n    }\n    #html { <p>hello</p> }\n    if(!site.finish()) { return 1 }\n    return 0\n}\n"
    var mod = "module neg_test\nsource \".\"\nimport std\nimport page\nimport components\nimport html_cbi\nimport css_cbi\nimport js_cbi\nimport universal_cbi\nimport web\n"
    expect_compile_success_with_mod(env, "import_order_components_first", ch, mod)
}
