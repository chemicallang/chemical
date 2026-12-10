using namespace std;

// ---------------------------------------------------------------------------
// Serving path normalization: `normalize_request_path` is the one mapping
// every served build agrees on (StaticSite.respond, Bundle.respond).
//
// Dot segments and empty segments are not artifact names: `/./about` and
// `/about//` are the same route as `/about` once a browser or proxy has
// collapsed them, and a percent-encoded `..` is a traversal attempt whether
// or not it is spelled with literal dots. The function's own contract is
// that "" means "must not be served (a traversal attempt)".
// ---------------------------------------------------------------------------

func sv_fail(env : &mut TestEnv, what : string_view) {
    unsafe(test_env::ffi::log_cstr(env, LogType.Error, what.data(), 0, 0))
}

@test
public func test_bundle_responds_to_dot_and_empty_segments(env : &mut TestEnv) {
    var bundle = Bundle.make()
    bundle.add(string_view("index.html"), string_view("<h1>home</h1>"), string_view("text/html"), false)
    bundle.add(string_view("about/index.html"), string_view("<h1>about</h1>"), string_view("text/html"), false)
    var plain = bundle.respond(string_view("/about"))
    if(plain.status != 200) {
        sv_fail(env, string_view("/about should resolve to about/index.html"))
    }
    var dotted = bundle.respond(string_view("/./about"))
    if(dotted.status != 200) {
        sv_fail(env, string_view("/./about should resolve like /about"))
    }
    var doubles = bundle.respond(string_view("/about//"))
    if(doubles.status != 200) {
        sv_fail(env, string_view("/about// should resolve like /about/"))
    }
}

@test
public func test_normalize_rejects_encoded_traversal(env : &mut TestEnv) {
    var a = normalize_request_path(string_view("/%2e%2e/secret"))
    if(!a.empty()) {
        sv_fail(env, string_view("a percent-encoded .. segment must be refused"))
    }
    var b = normalize_request_path(string_view("/about/%2E%2E/secret"))
    if(!b.empty()) {
        sv_fail(env, string_view("an uppercase percent-encoded .. segment must be refused"))
    }
    var c = normalize_request_path(string_view("/about/../secret"))
    if(!c.empty()) {
        sv_fail(env, string_view("a literal .. segment must be refused"))
    }
}
