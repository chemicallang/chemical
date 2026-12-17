// Children emitted as client vnodes (see html_cbi append_static_child_vnodes).
// A pointer is only a vnode when it is a C string: the JS serializer writes
// every pointer with the char-pointer writer, so a `*u8` child used to be
// emitted as if it were text. It must take the `$__uni_html` fallback instead.

#universal PointerChildren(props) {
    return <div data-testid="pointer-children">{props.children}</div>
}

@test
public func universal_non_char_pointer_child_takes_the_fallback(env : &mut TestEnv) {
    var page = HtmlPage()
    var byte : u8 = 0
    var p = &raw mut byte
    #html {
        <PointerChildren>{p}</PointerChildren>
    }
    const js = page.getJs()
    if(has_sub(js, std::string_view("$__uni_html"))) {
        env.success("non-char pointer child uses the HTML fallback")
    } else {
        env.error("non-char pointer child was emitted as a vnode")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}
