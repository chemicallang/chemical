// A1.9 local non-escaping closure analysis / stack capture optimization tests.
// Every program is compiled and run with the active backend compiler so TCC
// and LLVM parity exercises both the optimized stack path and the unchanged
// escaping `std::function`/generic `Fn` path.

using std::string;

@test
func closure_local_direct_calls_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Pair { var a : int; var b : int }\nfunc apply_local(f : std::function<() => int>) : int { return f() }\npublic func main() : int {\n    var x = 5\n    var f = |x|() => { return x + 1 }\n    var sum = 0\n    var i = 0\n    while(i < 5) {\n        sum = sum + f()\n        i = i + 1\n    }\n    if(sum != 30) { return 1 }\n    var p = Pair { a : 2, b : 3 }\n    var g = |p|() => { return p.a * p.b }\n    if(g() != 6) { return 2 }\n    if(g() != 6) { return 3 }\n    if(apply_local(|x|() => { return x + 10 }) != 15) { return 4 }\n    var y = 7\n    var h = |y|() => { return y * 2 }\n    if(apply_local(h) != 14) { return 5 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_local_calls", ch, &mut out)
    if(rc != 0) {
        env.error("non-escaping local closure direct calls / Copy capture parity failed")
    }
}

@test
func closure_local_destructor_timing(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@thread_local var drops : int = 0\nstruct Dropper {\n    var id : int\n    @delete func delete(&self) { drops = drops + self.id }\n}\nfunc scoped() : int {\n    var d = Dropper { id : 2 }\n    var f = |d|() => { return d.id * 10 }\n    if(f() != 20) { return 1 }\n    if(drops != 0) { return 2 }\n    if(f() != 20) { return 3 }\n    return 0\n}\npublic func main() : int {\n    var r = scoped()\n    if(r != 0) { return 100 + r }\n    if(drops != 2) { return 1 }\n    var d1 = Dropper { id : 3 }\n    var d2 = Dropper { id : 4 }\n    {\n        var f = |d1|() => { return d1.id }\n        if(f() != 3) { return 2 }\n        if(drops != 2) { return 3 }\n    }\n    if(drops != 5) { return 4 }\n    {\n        var g = |d2|() => { return d2.id }\n        if(g() != 4) { return 5 }\n        if(drops != 5) { return 6 }\n    }\n    if(drops != 9) { return 7 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_dtor_timing", ch, &mut out)
    if(rc != 0) {
        env.error("non-escaping closure destructor timing/count differed from existing path")
    }
}

@test
func closure_local_loop_stress_no_alias(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@thread_local var drops : int = 0\nstruct Dropper {\n    var id : int\n    @delete func delete(&self) { drops = drops + 1 }\n}\npublic func main() : int {\n    var total = 0\n    var i = 0\n    while(i < 5000) {\n        var c = |i|() => { return i + 1 }\n        if(c() != i + 1) { return 1 }\n        var d = Dropper { id : i }\n        var df = |d, i|() => { return d.id + i }\n        if(df() != i * 2) { return 2 }\n        total = total + c() - i\n        i = i + 1\n    }\n    if(total != 5000) { return 3 }\n    if(drops != 5000) { return 4 }\n    var a = 0\n    {\n        var x = 11\n        var f = |x|() => { return x }\n        a = f()\n    }\n    {\n        var x = 22\n        var g = |x|() => { return x }\n        if(g() != 22 || a != 11) { return 5 }\n    }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_loop_stress", ch, &mut out)
    if(rc != 0) {
        env.error("repeated-loop non-escaping closures aliased stale capture/lifetime")
    }
}

@test
func closure_local_borrowed_capture_unsafe(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "public func main() : int {\n    var x = 10\n    var r = 0\n    unsafe {\n        var f = |&mut x|() => { *x = *x + 5; return *x }\n        if(f() != 15) { return 1 }\n        if(f() != 20) { return 2 }\n        var g = |&x|() => { return *x + 1 }\n        r = g()\n    }\n    if(r != 21) { return 3 }\n    if(x != 20) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_borrowed_local", ch, &mut out)
    if(rc != 0) {
        env.error("local borrowed capture closure semantics changed under stack optimization")
    }
}

@test
func closure_thread_spawn_unchanged(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "public func main() : int {\n    var x = 41\n    var h = std::thread.spawn_closure(|x|() => { return x + 1 })\n    if(h.join() != 42) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_thread_spawn", ch, &mut out)
    if(rc != 0) {
        env.error("thread spawn_closure owned-capture behavior changed")
    }
}

@test
func closure_escaping_destructor_timing(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::Option;\n@thread_local var drops : int = 0\nstruct Dropper {\n    var id : int\n    @delete func delete(&self) { drops = drops + self.id }\n}\nfunc make_fn() : std::function<() => int> {\n    var d = Dropper { id : 3 }\n    return |d|() => { return d.id }\n}\nfunc <F> ident_fn(f : F) : F where F : core::ops::Fn<() => int> { return f }\nfunc take_fn(f : std::function<() => int>) : int { return f() }\nfunc use_escaped() : int {\n    var f = make_fn()\n    if(f() != 3) { return 1 }\n    if(drops != 0) { return 2 }\n    return 0\n}\npublic func main() : int {\n    var r = use_escaped()\n    if(r != 0) { return 100 + r }\n    if(drops != 3) { return 1 }\n    var x = 5\n    var f = |x|() => { return x + 1 }\n    var g = ident_fn(f)\n    if(g() != 6) { return 2 }\n    var y = 6\n    var h = |y|() => { return y + 1 }\n    var o = Option.Some(h)\n    var Some(q) = o else unsafe { unreachable }\n    if(q() != 7) { return 3 }\n    if(take_fn(|x|() => { return x + 2 }) != 7) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_escape_dtor", ch, &mut out)
    if(rc != 0) {
        env.error("escaping closure destructor timing/ownership changed")
    }
}

@test
func closure_local_aggregate_nested_dtor_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using namespace std;\n@thread_local var drops : int = 0;\nstruct Inner {\n    var id : int\n    @delete func delete(&self) { drops = drops + self.id }\n}\nstruct Outer {\n    var inner : Inner\n    var tag : int\n}\nfunc scoped(flag : bool) : int {\n    var o = Outer { inner : Inner { id : 3 }, tag : 4 }\n    var f = |o|() => { return o.inner.id * 10 + o.tag }\n    if(f() != 34) { return 1 }\n    if(flag) { return f() }\n    return f() + 1\n}\npublic func main() : int {\n    if(scoped(true) != 34) { return 1 }\n    if(drops != 3) { return 2 }\n    if(scoped(false) != 35) { return 3 }\n    if(drops != 6) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_aggregate_dtor", ch, &mut out)
    if(rc != 0) {
        env.error("aggregate/nested-struct capture destructor timing differed under stack optimization")
    }
}

@test
func closure_local_reassignment_alias_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using namespace std;\n@thread_local var drops : int = 0;\nstruct Dropper {\n    var id : int\n    @delete func delete(&self) { drops = drops + self.id }\n}\nfunc reassign() : int {\n    var d1 = Dropper { id : 2 }\n    var f = |d1|() => { return d1.id }\n    if(f() != 2) { return 1 }\n    var d2 = Dropper { id : 3 }\n    f = |d2|() => { return d2.id * 10 }\n    if(f() != 30) { return 2 }\n    if(drops != 2) { return 3 }\n    return 0\n}\nfunc alias() : int {\n    var d = Dropper { id : 7 }\n    var f = |d|() => { return d.id }\n    var g = f\n    if(g() != 7) { return 1 }\n    if(drops != 5) { return 2 }\n    return 0\n}\npublic func main() : int {\n    var r = reassign()\n    if(r != 0) { return 100 + r }\n    if(drops != 5) { return 1 }\n    r = alias()\n    if(r != 0) { return 200 + r }\n    if(drops != 12) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_reassign_alias", ch, &mut out)
    if(rc != 0) {
        env.error("closure reassignment/alias fallback semantics or drop timing changed")
    }
}

@test
func closure_local_unused_loop_continue_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using namespace std;\n@thread_local var drops : int = 0;\nstruct Dropper {\n    var id : int\n    @delete func delete(&self) { drops = drops + self.id }\n}\nfunc unused() : int {\n    var d = Dropper { id : 9 }\n    var f = |d|() => { return d.id }\n    return 0\n}\npublic func main() : int {\n    var sum = 0\n    var i = 0\n    while(i < 100) {\n        i = i + 1\n        if(i % 2 == 0) { continue }\n        var d = Dropper { id : 1 }\n        var f = |d|() => { return d.id }\n        sum = sum + f() * i\n        if(i >= 51) { break }\n    }\n    if(drops != 26) { return 100 + drops }\n    if(sum != 676) { return 200 + sum }\n    var r = unused()\n    if(r != 0) { return 3 }\n    if(drops != 35) { return 300 + drops }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_unused_continue", ch, &mut out)
    if(rc != 0) {
        env.error("unused closure or loop continue/break drop timing differed")
    }
}

@test
func closure_local_fn_once_drop_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using namespace std;\n@thread_local var drops : int = 0;\nstruct Dropper {\n    var id : int\n    @delete func delete(&self) { drops = drops + self.id }\n}\nfunc scoped() : int {\n    var d = Dropper { id : 3 }\n    var f : std::FnOnce<() => int> = |d|() => { return d.id * 10 }\n    if(f() != 30) { return 1 }\n    if(drops != 3) { return 2 }\n    return 0\n}\npublic func main() : int {\n    var r = scoped()\n    if(r != 0) { return 100 + r }\n    if(drops != 3) { return 200 + drops }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_fnonce_drop", ch, &mut out)
    if(rc != 0) {
        env.error("FnOnce closure stack drop-on-call semantics changed")
    }
}

@test
func closure_local_nested_closure_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using namespace std;\nfunc nested() : int {\n    var y = 4\n    var a = |y|() => { var b = |y|() => { return y + 2 }; return b() + 1 }\n    if(a() != 7) { return 1 }\n    var z = 5\n    var c = |z|() => { var d = |z|() => { return z * 2 }; return d() }\n    if(c() != 10) { return 2 }\n    return 0\n}\npublic func main() : int {\n    return nested()\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "a19_closure_nested", ch, &mut out)
    if(rc != 0) {
        env.error("nested closure fallback semantics changed under stack optimization")
    }
}
