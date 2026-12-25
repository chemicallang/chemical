// P0.7 negative regression tests.

@test
func neg_float_exponent_missing_digits(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x : double = 1e+\n    return 0\n}\n"
    expect_compile_error(env, "p07_float_exp_missing_digits", ch, "expected")
}

@test
func neg_float_exponent_missing_second_digits(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x : double = 2.5E-\n    return 0\n}\n"
    expect_compile_error(env, "p07_float_exp_sign_only", ch, "expected")
}

@test
func neg_fixed_array_ref_wrong_length(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func need5(a : &[5]int) : int { return a[0] }\npublic func main() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    return need5(&a)\n}\n"
    expect_compile_error(env, "p07_fixed_array_ref_wrong_len", ch, "does not satisfy")
}

@test
func neg_fixed_array_mut_ref_immutable_write(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func bad(a : &[5]int) {\n    a[0] = 1\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "p07_fixed_array_ref_immutable_write", ch, "cannot assign")
}

@test
func neg_const_runtime_expression_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "var runtime_value = 7\nconst BAD = runtime_value * 2\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "p07_const_runtime_expression", ch, "cannot evaluate expression at runtime outside function body")
}
