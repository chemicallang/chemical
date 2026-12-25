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

@test
public func neg_import_order_components_last_links(env : &mut TestEnv) {
    var ch = "public func main() : int {\n    var site = web::Static.make(\"out\", \"app\", \"assets\")\n    var page = site.page(\"index.html\")\n    page.defaultUniversalSetup()\n    #globaljs {\n        console.log(\"hi\");\n    }\n    #html { <p>hello</p> }\n    if(!site.finish()) { return 1 }\n    return 0\n}\n"
    var mod = "module neg_test\nsource \".\"\nimport std\nimport page\nimport html_cbi\nimport css_cbi\nimport js_cbi\nimport universal_cbi\nimport web\nimport components\n"
    expect_compile_success_with_mod(env, "import_order_components_last", ch, mod)
}

// A Chemical-side helper called bare from a #universal (JS) body: SSR folds
// it, the emitted client JS calls an undefined name, and hydration replaces
// the section with the error fallback. The compiler knows the function is
// Chemical-side — this must be a compile diagnostic naming it, not silent
// client breakage.

@test
public func neg_chemical_call_in_universal_body_is_diagnosed(env : &mut TestEnv) {
    var ch = "func probe_chem_helper() : int { return 6 }\n#universal ProbeChemCall(props) {\n    var n = probe_chem_helper()\n    return <p>{n}</p>\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "chemical_call_in_universal", ch, "probe_chem_helper", NEG_MOD_UNIVERSAL)
}

@test
public func chemical_call_shadowed_by_js_local_is_allowed(env : &mut TestEnv) {
    var ch = "func probe_chem_helper() : int { return 6 }\n#universal ShadowedProbe(props) {\n    var probe_chem_helper = (x) => x + 1\n    var n = probe_chem_helper(1)\n    return <p>{n}</p>\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "chemical_call_shadowed", ch, NEG_MOD_UNIVERSAL)
}
