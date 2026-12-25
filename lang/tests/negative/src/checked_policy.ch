// Compile-fail tests for the `@overflow(...)` policy annotation (P0.5).
// `@overflow(wrap)` / `@overflow(trap)` are functions-only, take exactly one
// argument, and reject unknown modes with stable diagnostics.

@test
func neg_overflow_annotation_on_struct_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@overflow(wrap)\nstruct S { var x : int }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "overflow_annotation_struct", ch, "@overflow can only be applied to a function")
}

@test
func neg_overflow_annotation_on_var_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@overflow(wrap)\nvar x : int = 0\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "overflow_annotation_var", ch, "@overflow can only be applied to a function")
}

@test
func neg_overflow_annotation_unknown_mode_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@overflow(fast)\nfunc f() : int { return 0 }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "overflow_annotation_unknown_mode", ch, "@overflow expects 'wrap' or 'trap'")
}

@test
func neg_overflow_annotation_missing_mode_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@overflow\nfunc f() : int { return 0 }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "overflow_annotation_missing_mode", ch, "@overflow expects exactly one argument")
}

@test
func neg_overflow_annotation_extra_argument_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@overflow(wrap, trap)\nfunc f() : int { return 0 }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "overflow_annotation_extra_arg", ch, "@overflow expects exactly one argument")
}

@test
func overflow_annotation_on_function_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@overflow(wrap)\nfunc f() : int { return 0 }\n@overflow(trap)\nfunc g() : int { return 0 }\npublic func main() : int { return f() + g() }\n"
    expect_compile_success(env, "overflow_annotation_ok", ch)
}
