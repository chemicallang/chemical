// A1.25 optional explicit call-site `move` / `mut` syntax acceptance.
// Negative/compile-fail tests: parser diagnostics for invalid or ambiguous
// marker placements use stable SAFE-CALLMODE-* codes; double moves and wrong
// modes continue to be rejected by the existing semantic rules unchanged.

@test
func neg_call_mode_marker_outside_var_init(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    var y = move x\n    return f(x)\n}\n"
    expect_compile_error(env, "call_mode_outside_var", ch, "SAFE-CALLMODE-001")
}

@test
func neg_call_mode_marker_outside_return(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    return mut x\n}\n"
    expect_compile_error(env, "call_mode_outside_return", ch, "SAFE-CALLMODE-001")
}

@test
func neg_call_mode_marker_mid_argument_expression(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f(1 + move x)\n}\n"
    expect_compile_error(env, "call_mode_mid_expr", ch, "SAFE-CALLMODE-001")
}

@test
func neg_call_mode_marker_parenthesized_argument(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f((move x))\n}\n"
    expect_compile_error(env, "call_mode_parenthesized", ch, "SAFE-CALLMODE-001")
}

@test
func neg_call_mode_marker_missing_expression(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f(move ; x)\n}\n"
    expect_compile_error(env, "call_mode_missing_expr", ch, "SAFE-CALLMODE-002")
}

@test
func neg_call_mode_combined_move_mut(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f(move mut x)\n}\n"
    expect_compile_error(env, "call_mode_move_mut", ch, "SAFE-CALLMODE-003")
}

@test
func neg_call_mode_combined_mut_move(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f(mut move x)\n}\n"
    expect_compile_error(env, "call_mode_mut_move", ch, "SAFE-CALLMODE-003")
}

@test
func neg_call_mode_double_move(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f(move move x)\n}\n"
    expect_compile_error(env, "call_mode_double_move", ch, "SAFE-CALLMODE-003")
}

@test
func neg_call_mode_double_mut(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var x = 1\n    return f(mut mut x)\n}\n"
    expect_compile_error(env, "call_mode_double_mut", ch, "SAFE-CALLMODE-003")
}

@test
func neg_call_mode_literal_target(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    return f(move 42)\n}\n"
    expect_compile_error(env, "call_mode_literal", ch, "SAFE-CALLMODE-004")
}

@test
func neg_call_mode_bool_literal_target(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : bool) : int { return 1 }\npublic func main() : int {\n    return f(mut true)\n}\n"
    expect_compile_error(env, "call_mode_bool_literal", ch, "SAFE-CALLMODE-004")
}

@test
func neg_call_mode_call_result_target(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func g() : int { return 1 }\nfunc f(x : int) : int { return x }\npublic func main() : int {\n    return f(move g())\n}\n"
    expect_compile_error(env, "call_mode_call_result", ch, "SAFE-CALLMODE-004")
}

@test
func neg_call_mode_reference_target(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : &mut int) : int { return 1 }\npublic func main() : int {\n    var x = 1\n    return f(move &mut x)\n}\n"
    expect_compile_error(env, "call_mode_reference_target", ch, "SAFE-CALLMODE-004")
}

@test
func neg_call_mode_ambiguous_mut_deref(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int) : int { return x }\npublic func main() : int {\n    var p = 1\n    return f(mut *p)\n}\n"
    expect_compile_error(env, "call_mode_ambiguous_mut_deref", ch, "SAFE-CALLMODE-004")
}

@test
func neg_call_mode_double_move_existing_rule(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete func delete(&self) { }\n}\nfunc consume(s : S) : int { return s.x }\npublic func main() : int {\n    var a = S { x : 1 }\n    var b = consume(move a)\n    var c = consume(move a)\n    return b + c\n}\n"
    expect_compile_error(env, "call_mode_double_move_rule", ch, "SAFE-MOVE-001")
}

@test
func neg_call_mode_wrong_mode_existing_rule(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete func delete(&self) { }\n}\nfunc take_mut(s : &mut S) : int { return s.x }\npublic func main() : int {\n    var s = S { x : 1 }\n    return take_mut(mut s)\n}\n"
    expect_compile_error(env, "call_mode_wrong_mode_rule", ch, "does not satisfy type '&mut S'")
}

@test
func call_modes_additive_plain_call_syntax_unchanged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func f(x : int, y : int) : int { return x * 10 + y }\npublic func main() : int {\n    var x = 1\n    var y = 2\n    if(f(x, y) != 12) { return 1 }\n    if(f(move x, mut y) != 12) { return 2 }\n    return 0\n}\n"
    expect_compile_success(env, "call_mode_plain_and_marked", ch)
}
