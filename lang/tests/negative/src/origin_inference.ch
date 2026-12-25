// A1.2 origin inference / @from diagnostics and inferred-origin safety tests.
// Stable codes: SAFE-ORIGIN-001..008 (annotation surface), SAFE-LIFE-* for
// inferred return-origin escapes/static misuse.

@test
func neg_origin_from_non_function(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nstruct S { var x : int }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_non_function", ch, "SAFE-ORIGIN-001")
}

@test
func neg_origin_from_invalid_argument(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(123)\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_invalid_argument", ch, "SAFE-ORIGIN-002")
}

@test
func neg_origin_from_invalid_argument_path(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x.y)\nfunc f(x : &int, y : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_invalid_argument_path", ch, "SAFE-ORIGIN-002")
}

@test
func neg_origin_from_unknown_name(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(missing)\nfunc f(x : &int, y : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_unknown_name", ch, "SAFE-ORIGIN-003")
}

@test
func neg_origin_from_duplicate_argument(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x, x)\nfunc f(x : &int, y : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_duplicate_argument", ch, "SAFE-ORIGIN-004")
}

@test
func neg_origin_from_duplicate_static(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(static, static)\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_duplicate_static", ch, "SAFE-ORIGIN-004")
}

@test
func neg_origin_from_empty_arguments(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from()\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_empty_arguments", ch, "SAFE-ORIGIN-005")
}

@test
func neg_origin_from_bare_annotation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_bare_annotation", ch, "SAFE-ORIGIN-005")
}

@test
func neg_origin_from_non_borrow_return(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc f(x : &int) : int { return *x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_non_borrow_return", ch, "SAFE-ORIGIN-006")
}

@test
func neg_origin_from_non_borrow_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc f(x : int, y : &int) : &int { return y }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_non_borrow_parameter", ch, "SAFE-ORIGIN-007")
}

@test
func neg_origin_from_duplicate_annotation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x) @from(x)\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_duplicate_annotation", ch, "SAFE-ORIGIN-008")
}

@test
func neg_origin_from_leading_and_trailing_duplicate(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc f(x : &int) : &int @from(x) { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_leading_trailing_dup", ch, "SAFE-ORIGIN-008")
}

@test
func neg_origin_inferred_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Default inferred union does not permit returning a reference to a local.
    var ch = "func bad(x : &int, y : &int) : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_inferred_local_escape", ch, "SAFE-LIFE-001")
}

@test
func neg_origin_from_static_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A static return origin still cannot point at function-local storage.
    var ch = "@from(static)\nfunc bad() : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_static_local_escape", ch, "does not satisfy the 'static lifetime")
}

@test
func neg_origin_from_static_does_not_widen_to_params(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // @from(static) narrows to static; returning a caller parameter does not
    // satisfy the static return origin.
    var ch = "@from(static)\nfunc bad(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_from_static_param_mismatch", ch, "SAFE-LIFE-004")
}

@test
func origin_inferred_and_from_compile_success(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func pick(x : &int, y : &int) : &int { return x }\n@from(x)\nfunc keep(x : &int, y : &int) : &int { return x }\nfunc trailing(x : &int, y : &int) : &int @from(y) { return y }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var r = pick(&a, &b)\n    var s = keep(&a, &b)\n    var t = trailing(&a, &b)\n    return *r + *s + *t - 4\n}\n"
    expect_compile_success(env, "origin_inferred_and_from_ok", ch)
}
