// A1.22 opt-in `linear` type modifier + MIR must-consume analysis.
// Positive runtime tests: every program compiles on the active backend and
// executes with exact expected consumption counts. No std type is retagged.

using std::string;

@test
func linear_struct_consume_every_path(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@thread_local var consumed : int = 0\nlinear struct L {\n    var id : int\n    func take(self) : int { consumed = consumed + 1; return self.id }\n}\nfunc consume(l : L) : int { consumed = consumed + 1; return l.id }\nfunc branch(flag : bool) : int {\n    var l = L { id : 1 }\n    if(flag) { return l.take() } else { return consume(l) }\n}\nfunc reassign() : int {\n    var l = L { id : 2 }\n    var a = consume(l)\n    l = L { id : 3 }\n    var b = l.take()\n    return a + b - 5\n}\nfunc loop_paths() : int {\n    var sum = 0\n    for(var i = 0; i < 3; i++) {\n        var l = L { id : i }\n        if(i == 1) { sum = sum + consume(l); continue }\n        sum = sum + l.take()\n    }\n    return sum - 3\n}\nfunc err_path(err : bool) : int {\n    var l = L { id : 4 }\n    if(err) { var v = consume(l); return -v }\n    return consume(l)\n}\npublic func main() : int {\n    if(branch(true) != 1) { return 1 }\n    if(branch(false) != 1) { return 2 }\n    if(reassign() != 0) { return 3 }\n    if(loop_paths() != 0) { return 4 }\n    if(err_path(false) != 4) { return 5 }\n    if(err_path(true) != -4) { return 6 }\n    if(consumed != 9) { return 7 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "linear_struct_paths", ch, &mut out)
    if(rc != 0) {
        env.error("linear struct must-consume across branches/loops/error path failed")
    }
}

@test
func linear_option_and_generic_pass_through(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::Option;\n@thread_local var consumed : int = 0\nlinear struct L { var id : int }\nfunc consume(l : L) : int { consumed = consumed + 1; return l.id }\nfunc <T> ident(x : T) : T { return x }\nfunc some() : int {\n    var o = Option.Some<L>(L { id : 10 })\n    var Some(v) = o else return 99\n    return consume(v) - 10\n}\nfunc none() : int {\n    var o = Option.None<L>()\n    if(o is Option.Some) { return 98 }\n    return 0\n}\nfunc generic_pass() : int {\n    var l = L { id : 12 }\n    var m = ident<L>(l)\n    return consume(m) - 12\n}\npublic func main() : int {\n    if(some() != 0) { return 1 }\n    if(none() != 0) { return 2 }\n    if(generic_pass() != 0) { return 3 }\n    if(consumed != 2) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "linear_option_generic", ch, &mut out)
    if(rc != 0) {
        env.error("Option<linear T> Some/None or generic pass-through failed")
    }
}

@test
func linear_variant_union_generic_layout_and_contextual_keyword(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@thread_local var consumed : int = 0\nlinear struct L { var id : int }\nlinear variant V { A(x : int) B() }\nlinear union U { var a : int; var b : char }\nlinear struct Wrap<T> { var value : T }\nstruct S { var linear : int }\n@packed struct PackedN { var a : char; var b : int; var c : char }\n@packed linear struct Packed { var a : char; var b : int; var c : char }\nfunc linear_func(linear : int) : int { return linear + 1 }\nfunc consume_v(v : V) : int { consumed = consumed + 1; var A(x) = v else return 0; return x }\nfunc consume_u(u : U) : int { consumed = consumed + 1; unsafe { return u.a } }\nfunc consume_w(w : Wrap<int>) : int { consumed = consumed + 1; return w.value }\npublic func main() : int {\n    var v = V.A(5)\n    if(consume_v(v) != 5) { return 1 }\n    var u : U\n    unsafe { u.a = 7 }\n    if(consume_u(u) != 7) { return 2 }\n    var w = Wrap<int> { value : 9 }\n    if(consume_w(w) != 9) { return 3 }\n    var linear = 3\n    var s = S { linear : 4 }\n    if(linear_func(linear) + s.linear != 8) { return 4 }\n    if(sizeof(Packed) != 6 || alignof(Packed) != 1) { return 5 }\n    if(sizeof(Packed) != sizeof(PackedN) || alignof(Packed) != alignof(PackedN)) { return 7 }\n    if(consumed != 3) { return 6 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "linear_variant_union_syntax", ch, &mut out)
    if(rc != 0) {
        env.error("linear variant/union/generic/parser-context positive test failed")
    }
}
