// ============================================================================
// web::App route patterns: a `{param}` segment must be there
// ============================================================================
// `{name}` captures ONE segment. A path that has no segment left — `/a` (or
// `/a/`, or `/` for `/{id}`) against `/a/{id}` — is not a match with an empty
// capture; it is no match at all. Answering it with `id=""` routes a bare
// collection URL into the item handler with an empty key instead of falling
// through to the next route or the 404.
//
// Run with ./scripts/test.sh --tcc --server
// ============================================================================
using std::Option;
using std::pair;
using std::string;
using std::string_view;
using std::vector;

func app_try_match(pattern : string_view, path : string_view,
                   params : &mut vector<pair<string, string>>) : bool {
    var p = pattern
    var q = path
    return web::match_route_pattern(&p, &q, params)
}

@test
public func APP_param_segment_must_exist(env : &mut TestEnv) {
    var params = vector<pair<string, string>>()
    if(app_try_match(string_view("/a/{id}"), string_view("/a/9"), &mut params)) {
        if(params.size() != 1u) {
            env.error("the control match should capture exactly one param")
            return
        }
        var only = params.get_ptr(0)
        var val = unsafe(only.second.to_view())
        if(!val.equals(&string_view("9"))) {
            env.error("the control match should capture id=9")
            return
        }
    } else {
        env.error("the control match /a/9 against /a/{id} should succeed")
        return
    }

    var missing = vector<pair<string, string>>()
    if(app_try_match(string_view("/a/{id}"), string_view("/a"), &mut missing)) {
        env.error("/a/{id} must not match /a with an empty capture")
        return
    }
    var missing_slash = vector<pair<string, string>>()
    if(app_try_match(string_view("/a/{id}"), string_view("/a/"), &mut missing_slash)) {
        env.error("/a/{id} must not match /a/ with an empty capture")
        return
    }
    var root = vector<pair<string, string>>()
    if(app_try_match(string_view("/{id}"), string_view("/"), &mut root)) {
        env.error("/{id} must not match / with an empty capture")
    }
}
