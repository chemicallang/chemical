// A1.9 closure escape-path acceptance and borrow-rule regression tests.
// Escaping closures through std::function, generic Fn identity, unconstrained
// generic identity, Option.Some and struct fields must stay accepted and
// behave exactly as before (no stack optimization, no rejection). Borrow and
// unsafe diagnostics stay unchanged.

@test
func neg_closures_escaping_paths_compile_and_run(env : &mut TestEnv) {
    var ch = "using std::Option;\nstruct Holder { var f : std::function<() => int> }\nfunc <F> ident_fn(f : F) : F where F : core::ops::Fn<() => int> { return f }\nfunc <T> ident_any(x : T) : T { return x }\nfunc take(f : std::function<() => int>) : int { return f() }\nfunc make_capture() : std::function<() => int> {\n    var x = 7\n    var a = 1\n    var b = 2\n    var c = 3\n    return |x|() => { return x + 1 }\n}\nfunc clobber(a : int, b : int, c : int) : int {\n    var p = a + 11\n    var q = b + 22\n    var r = c + 33\n    return p + q + r\n}\npublic func main() : int {\n    var e = make_capture()\n    var junk = clobber(1, 2, 3)\n    if(junk != 72) { return 1 }\n    if(e() != 8) { return 2 }\n    if(take(make_capture()) != 8) { return 3 }\n    var h = Holder { f : make_capture() }\n    if(h.f() != 8) { return 4 }\n    var x = 5\n    var f = |x|() => { return x + 1 }\n    var g = ident_fn(f)\n    if(g() != 6) { return 5 }\n    var y = 4\n    var h2 = |y|() => { return y + 2 }\n    var z = ident_any(h2)\n    if(z() != 6) { return 6 }\n    var w = 9\n    var p = |w|() => { return w + 1 }\n    var o = Option.Some(p)\n    var Some(q) = o else unsafe { unreachable }\n    if(q() != 10) { return 7 }\n    return 0\n}\n"
    expect_compile_and_exit(env, "closure_escape_paths_ok", ch, NEG_MOD_STD_CORE, 0)
}

@test
func neg_closures_borrow_rules_unchanged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var safe_ref = "public func main() : int {\n    var x = 5\n    var f = |&x|() => { return *x + 1 }\n    return f()\n}\n"
    expect_compile_error_with_mod(env, "closure_by_ref_safe", safe_ref, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
    var escaped_ref = "func make() : std::function<() => int> {\n    var x = 7\n    return |&x|() => { return *x }\n}\npublic func main() : int { return make()() }\n"
    expect_compile_error_with_mod(env, "closure_escape_local_ref", escaped_ref, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
    var spawn_ref = "public func main() : int {\n    var x = 5\n    unsafe {\n        var h = std::thread.spawn_closure(|&x|() => { return *x })\n        return h.join()\n    }\n}\n"
    expect_compile_error_with_mod(env, "closure_spawn_borrowed", spawn_ref, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
    // Unoptimized escape shapes keep their existing diagnostics: boxing a
    // capturing lambda directly was already rejected before A1.9 and remains
    // rejected (no new rejection, no silent stack-escape acceptance).
    var boxed = "public func main() : int {\n    var x = 5\n    var b = std::box(|x|() => { return x + 1 })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "closure_boxed_capture", boxed, "lambda function type is not capturing", NEG_MOD_STD_CORE)
}
