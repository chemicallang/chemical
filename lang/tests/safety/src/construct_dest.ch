// A1.11 construct-in-destination: destination-aware aggregate/variant/array/
// return/push lowering with exact drop/counter parity. Each test compiles a
// complete program with the active backend and asserts exact drop counts.

using std::string;

@test
func construct_dest_struct_returns_and_push_counts(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\n@thread_local var drops : int = 0\n@thread_local var dsum : int = 0\nstruct R {\n    var a : int\n    var b : int\n    var c : int\n    @delete func delete(&self) { drops = drops + 1; dsum = dsum + self.a }\n}\nstruct Outer { var inner : R; var tag : int }\nfunc make_r(x : int) : R { return R { a : x, b : x + 1, c : x + 2 } }\nfunc make_outer(x : int) : Outer { return Outer { inner : R { a : x, b : x + 1, c : x + 2 }, tag : x * 10 } }\nfunc take_r(r : R) : int { return r.a + r.b + r.c }\nfunc ret_local(x : int) : R { var r = make_r(x); return r }\nfunc scoped() : int {\n    var r1 = make_r(1)\n    var r2 = make_r(2)\n    var o = make_outer(3)\n    var s = take_r(make_r(4))\n    var r3 = ret_local(5)\n    var v = vector<R>()\n    v.push(make_r(6))\n    v.push(R { a : 7, b : 8, c : 9 })\n    if(r1.a != 1 || r2.b != 3 || o.inner.a != 3 || o.tag != 30 || s != 15 || r3.c != 7) { return 10 }\n    if(v.size() != 2) { return 11 }\n    return 0\n}\npublic func main() : int {\n    var r = scoped()\n    if(r != 0) { return 100 + r }\n    if(drops != 7) { return 200 + drops }\n    if(dsum != 28) { return 300 + dsum }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "cdest_struct_returns_push", ch, &mut out)
    if(rc != 0) {
        env.error("constructed struct/nested/return/push drops differed from exact expected counts")
    }
}

@test
func construct_dest_variant_if_switch_array_generic(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@thread_local var drops : int = 0\n@thread_local var dsum : int = 0\nstruct R { var a : int; var b : int; @delete func delete(&self) { drops = drops + 1; dsum = dsum + self.a } }\nvariant V { Empty() One(v : R) Two(x : int, r : R) }\nstruct Wrap<T> { var value : T; var tag : int }\nfunc make_r(x : int) : R { return R { a : x, b : x + 1 } }\nfunc make_v(x : int) : V { return V.One(make_r(x)) }\nfunc make_w(x : int) : Wrap<R> { return Wrap<R> { value : make_r(x), tag : x } }\nfunc make_arr(x : int) : [3]R { return [make_r(x), make_r(x + 1), make_r(x + 2)] }\nfunc scoped(flag : bool) : int {\n    var v = make_v(1)\n    var v2 = V.Two(3, make_r(2))\n    var w = make_w(4)\n    var arr = make_arr(5)\n    var c = if(flag) make_r(8) else make_r(9)\n    var q = switch(0) {\n        0 => make_r(20)\n        default => make_r(21)\n    }\n    if(v is V.One) { var One(rv) = v else return 1; if(rv.a != 1) { return 2 } } else { return 3 }\n    if(w.value.a != 4 || arr[0].a != 5 || arr[2].a != 7 || c.a != 8 || q.a != 20) { return 4 }\n    if(v2 is V.Two) { var Two(x2, r2) = v2 else return 5; if(x2 != 3 || r2.a != 2) { return 6 } } else { return 7 }\n    return 0\n}\npublic func main() : int {\n    var r = scoped(true)\n    if(r != 0) { return 100 + r }\n    if(drops != 8) { return 200 + drops }\n    if(dsum != 53) { return 300 + dsum }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "cdest_variant_if_switch", ch, &mut out)
    if(rc != 0) {
        env.error("variant/if/switch/array/generic construct-in-destination parity failed")
    }
}

@test
func construct_dest_box_named_drop_timing(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::Box;\n@thread_local var drops : int = 0\n@thread_local var dsum : int = 0\nstruct R { var a : int; var b : int; @delete func delete(&self) { drops = drops + 1; dsum = dsum + self.a } }\nstruct W { var a : R; var b : R }\n@no_drop struct ND { var r : R }\nfunc make_r(x : int) : R { return R { a : x, b : x + 1 } }\nfunc consume(r : R) : int { if(r.a != 7) { return 1 }; return 0 }\nfunc scoped() : int {\n    var d = R { a : 7, b : 8 }\n    if(drops != 0) { return 1 }\n    if(consume(d) != 0) { return 2 }\n    if(drops != 1 || dsum != 7) { return 3 }\n    var d2 = make_r(8)\n    d2 = make_r(9)\n    if(drops != 2 || dsum != 15) { return 4 }\n    {\n        var w = W { a : R { a : 10, b : 11 }, b : R { a : 12, b : 13 } }\n        var moved = w.a\n        if(moved.a != 10) { return 5 }\n    }\n    if(drops != 4 || dsum != 37) { return 6 }\n    {\n        var n = ND { r : R { a : 100, b : 101 } }\n        if(n.r.a != 100) { return 7 }\n    }\n    if(drops != 4 || dsum != 37) { return 8 }\n    var box = Box.new(make_r(14))\n    if(box.get().a != 14) { return 9 }\n    return 0\n}\npublic func main() : int {\n    var r = scoped()\n    if(r != 0) { return 100 + r }\n    if(drops != 6) { return 200 + drops }\n    if(dsum != 60) { return 300 + dsum }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "cdest_named_box_drops", ch, &mut out)
    if(rc != 0) {
        env.error("named-value move/reassign/partial-move/@no_drop/Box drop timing changed")
    }
}

@test
func construct_dest_named_return_move_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\n@thread_local var drops : int = 0\n@thread_local var dsum : int = 0\nstruct R { var a : int; var b : int; @delete func delete(&self) { drops = drops + 1; dsum = dsum + self.a } }\nfunc make_r(x : int) : R { return R { a : x, b : x + 1 } }\nfunc ret_named(x : int) : R {\n    var r = make_r(x)\n    return r\n}\nfunc scoped() : int {\n    var r1 = ret_named(1)\n    if(r1.a != 1 || drops != 0) { return 1 }\n    var v = vector<R>()\n    v.push(make_r(2))\n    v.push(Make3())\n    if(v.size() != 2) { return 2 }\n    return 0\n}\nfunc Make3() : R { return R { a : 3, b : 4 } }\npublic func main() : int {\n    var r = scoped()\n    if(r != 0) { return 100 + r }\n    if(drops != 3 || dsum != 6) { return 200 + drops }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "cdest_named_return_move", ch, &mut out)
    if(rc != 0) {
        env.error("return of named value / move-out construct-in-destination parity failed")
    }
}

@test
func construct_dest_manually_drop_unaffected(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::ManuallyDrop;\n@thread_local var drops : int = 0\nstruct R { var a : int; @delete func delete(&self) { drops = drops + 1 } }\nfunc make_r() : R { return R { a : 1 } }\npublic func main() : int {\n    {\n        var md = std::manually_drop<R>(make_r())\n        if(unsafe(md.as_ptr().a) != 1) { return 10 }\n    }\n    if(drops != 0) { return 1 }\n    {\n        var r = make_r()\n        if(r.a != 1) { return 2 }\n    }\n    if(drops != 1) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "cdest_manually_drop", ch, &mut out)
    if(rc != 0) {
        env.error("ManuallyDrop/@no_drop suppress drop semantics changed under construct-in-destination")
    }
}
