// A1.22 opt-in `linear` type modifier + MIR must-consume negative tests.
// Every case compiles a complete source string and requires the stable
// SAFE-LINEAR diagnostic code from the compiler.

@test
func neg_linear_not_consumed_return(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\npublic func main() : int {\n    var l = L { x : 1 }\n    return 0\n}\n"
    expect_compile_error(env, "linear_not_consumed_return", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_branch_path_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\nfunc f(flag : bool) : int {\n    var l = L { x : 1 }\n    if(flag) { consume(l) }\n    return 0\n}\npublic func main() : int { return f(true) }\n"
    expect_compile_error(env, "linear_branch_path", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_error_path_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\nfunc f(err : bool) : int {\n    var l = L { x : 1 }\n    if(err) { return -1 }\n    return consume(l)\n}\npublic func main() : int { return f(false) }\n"
    expect_compile_error(env, "linear_error_path", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_loop_path_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\nfunc f(n : int) : int {\n    var l = L { x : 1 }\n    for(var i = 0; i < n; i++) {\n        if(i == 1) { return 0 }\n        if(i == 2) { consume(l) }\n    }\n    return consume(l)\n}\npublic func main() : int { return f(3) }\n"
    expect_compile_error(env, "linear_loop_path", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_loop_break_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\nfunc f() : int {\n    for(var i = 0; i < 4; i++) {\n        var l = L { x : i }\n        if(i == 2) { break }\n        consume(l)\n    }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error(env, "linear_loop_break", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_double_consume(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\npublic func main() : int {\n    var l = L { x : 1 }\n    var a = consume(l)\n    var b = consume(l)\n    return a + b\n}\n"
    expect_compile_error(env, "linear_double_consume", ch, "SAFE-LINEAR-002")
}

@test
func neg_linear_use_after_consume_field(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\npublic func main() : int {\n    var l = L { x : 1 }\n    var a = consume(l)\n    var b = l.x\n    return a + b\n}\n"
    expect_compile_error(env, "linear_use_after_consume", ch, "SAFE-LINEAR-002")
}

@test
func neg_linear_borrow_after_consume(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int; func get(&self) : int { return self.x } }\nfunc consume(l : L) : int { return l.x }\npublic func main() : int {\n    var l = L { x : 1 }\n    var a = consume(l)\n    var b = l.get()\n    return a + b\n}\n"
    expect_compile_error(env, "linear_borrow_after_consume", ch, "SAFE-LINEAR-002")
}

@test
func neg_linear_implicit_copy_double_move(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\npublic func main() : int {\n    var a = L { x : 1 }\n    var b = a\n    var c = a\n    return consume(b) + consume(c)\n}\n"
    expect_compile_error(env, "linear_implicit_copy_move", ch, "SAFE-LINEAR-002")
}

@test
func neg_linear_copy_impl_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nimpl Copy for L { }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "linear_copy_impl", ch, "SAFE-LINEAR-003", NEG_MOD_CORE)
}

@test
func neg_linear_container_vector_without_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::vector\nlinear struct L { var x : int }\npublic func main() : int {\n    var v = vector<L>()\n    v.push(L { x : 1 })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "linear_container_vector", ch, "SAFE-LINEAR-003", NEG_MOD_STD_CORE)
}

@test
func neg_linear_container_box_without_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Box\nlinear struct L { var x : int }\npublic func main() : int {\n    var b = Box.new(L { x : 1 })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "linear_container_box", ch, "SAFE-LINEAR-003", NEG_MOD_STD_CORE)
}

@test
func neg_linear_option_some_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option\nlinear struct L { var x : int }\npublic func main() : int {\n    var o = Option.Some<L>(L { x : 1 })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "linear_option_some_unconsumed", ch, "SAFE-LINEAR-001", NEG_MOD_STD_CORE)
}

@test
func neg_linear_option_branch_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option\nlinear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\nfunc f(flag : bool) : int {\n    var o = Option.Some<L>(L { x : 1 })\n    if(flag) {\n        var Some(v) = o else return 0\n        return consume(v)\n    }\n    return 0\n}\npublic func main() : int { return f(true) }\n"
    expect_compile_error_with_mod(env, "linear_option_branch", ch, "SAFE-LINEAR-001", NEG_MOD_STD_CORE)
}

@test
func neg_linear_option_payload_ignored(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option\nlinear struct L { var x : int }\npublic func main() : int {\n    var o = Option.Some<L>(L { x : 1 })\n    var Some(v) = o else return 1\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "linear_option_payload_ignored", ch, "SAFE-LINEAR-001", NEG_MOD_STD_CORE)
}

@test
func neg_linear_reassignment_leak(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\npublic func main() : int {\n    var l = L { x : 1 }\n    l = L { x : 2 }\n    return consume(l)\n}\n"
    expect_compile_error(env, "linear_reassignment_leak", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_inner_scope_unconsumed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\npublic func main() : int {\n    {\n        var l = L { x : 1 }\n    }\n    return 0\n}\n"
    expect_compile_error(env, "linear_inner_scope", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_raw_pointer_not_consumption(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc raw(p : *mut L) : int { return 0 }\npublic func main() : int {\n    var l = L { x : 1 }\n    var y = raw(&raw mut l)\n    return y\n}\n"
    expect_compile_error(env, "linear_raw_pointer", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_switch_branch_only(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear struct L { var x : int }\nfunc consume(l : L) : int { return l.x }\nfunc f(k : int) : int {\n    var l = L { x : 1 }\n    switch(k) {\n        0 => { return consume(l) }\n        default => { return 0 }\n    }\n}\npublic func main() : int { return f(0) }\n"
    expect_compile_error(env, "linear_switch_branch", ch, "SAFE-LINEAR-001")
}

@test
func neg_linear_parser_misuse(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear func bad() { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "linear_parser_misuse", ch, "SAFE-LINEAR-003")
}

@test
func neg_linear_enum_unsupported(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "linear enum E { A, B }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "linear_enum_unsupported", ch, "SAFE-LINEAR-003")
}
