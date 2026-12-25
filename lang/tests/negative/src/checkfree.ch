// A1.4 `@checkfree` compile-fail soundness / rule tests.
// Stable diagnostics: SAFE-CHECKFREE-001 (placement/arguments),
// SAFE-CHECKFREE-002 (unsafe function/body), SAFE-CHECKFREE-003 (survivor).

internal func cf_expect_error_extra(env : &mut TestEnv, name : *char, ch_content : *char,
                                    expected_sub : *char, extra_args : *char) {
    unsafe {
        setup_test_files(NEG_WORK_DIR, name, NEG_MOD, ch_content)

        var mod_path : char[512]
        unsafe { sprintf(unsafe(&raw mut mod_path[0]), "%s/%s/chemical.mod", NEG_WORK_DIR, name) }
        var out_path : char[512]
        unsafe { sprintf(unsafe(&raw mut out_path[0]), "%s/%s/out.exe", NEG_WORK_DIR, name) }

        var rc = run_compiler_capture(unsafe(&raw mod_path[0]), unsafe(&raw out_path[0]),
                                      unsafe(&raw mut g_neg_capture_buf[0]),
                                      NEG_CAPTURE_BUF_SIZE, "", extra_args)

        var out_view = unsafe(&raw g_neg_capture_buf[0])
        var has_error = string_contains(out_view, "error:") || string_contains(out_view, "error[")
        var has_sub = if(unsafe(strlen(expected_sub)) == 0) true
                      else string_contains(out_view, expected_sub)

        if(rc == 0) {
            env.error("expected compiler to fail but it succeeded")
            neg_debug_print(name, unsafe(&raw g_neg_capture_buf[0]))
        } else if(!has_error) {
            env.error("expected compiler error but did not find one")
            neg_debug_print(name, unsafe(&raw g_neg_capture_buf[0]))
        } else if(!has_sub) {
            env.error("expected error substring not found in output")
            neg_debug_print(name, unsafe(&raw g_neg_capture_buf[0]))
        }

        cleanup_test_dir(NEG_WORK_DIR, name)
    }
}

@test
func neg_checkfree_unprovable_bounds(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nfunc f(i : u32) : int {\n    var a : [3]int = [1, 2, 3]\n    return a[i]\n}\npublic func main() : int { return f(1u32) }\n"
    cf_expect_error_extra(env, "checkfree_bounds", ch, "SAFE-CHECKFREE-003", "")
}

@test
func neg_checkfree_unprovable_overflow_checked_release(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nfunc f(x : i32) : i32 {\n    return x + 1\n}\npublic func main() : i32 { return f(1i32) }\n"
    cf_expect_error_extra(env, "checkfree_overflow", ch, "SAFE-CHECKFREE-003", " --checked-release")
    var loop_ch = "@checkfree\nfunc loop_add(n : i32) : i32 {\n    var s : i32 = 0\n    var i : i32 = 0\n    while(i < n) {\n        s = s + i\n        i = i + 1\n    }\n    return s\n}\npublic func main() : i32 { return loop_add(3i32) }\n"
    cf_expect_error_extra(env, "checkfree_overflow_loop", loop_ch, "SAFE-CHECKFREE-003", " --checked-release")
}

@test
func neg_checkfree_unprovable_div(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nfunc f(x : int, y : int) : int {\n    return x / y\n}\npublic func main() : int { return f(8, 2) }\n"
    cf_expect_error_extra(env, "checkfree_div_zero", ch, "SAFE-CHECKFREE-003", "")
}

@test
func neg_checkfree_unprovable_shift(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nfunc f(x : int, s : int) : int {\n    return x << s\n}\npublic func main() : int { return f(1, 2) }\n"
    cf_expect_error_extra(env, "checkfree_shift", ch, "SAFE-CHECKFREE-003", "")
}

@test
func neg_checkfree_unsafe_function(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nunsafe func f(x : int) : int {\n    return x\n}\npublic func main() : int { return 0 }\n"
    cf_expect_error_extra(env, "checkfree_unsafe_fn", ch, "SAFE-CHECKFREE-002", "")
}

@test
func neg_checkfree_unsafe_block(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nfunc f(x : int) : int {\n    var p = unsafe(&raw mut x)\n    return unsafe(*p)\n}\npublic func main() : int { return f(0) }\n"
    cf_expect_error_extra(env, "checkfree_unsafe_body", ch, "SAFE-CHECKFREE-002", "")
}

@test
func neg_checkfree_non_function(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nvar x : int = 1\npublic func main() : int { return 0 }\n"
    cf_expect_error_extra(env, "checkfree_non_function", ch, "SAFE-CHECKFREE-001", "")
    var ch2 = "@checkfree\nstruct S { var x : int }\npublic func main() : int { return 0 }\n"
    cf_expect_error_extra(env, "checkfree_on_struct", ch2, "SAFE-CHECKFREE-001", "")
}

@test
func neg_checkfree_annotation_arguments(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree(1)\nfunc f(x : int) : int { return x }\npublic func main() : int { return f(0) }\n"
    cf_expect_error_extra(env, "checkfree_args", ch, "SAFE-CHECKFREE-001", "")
}

@test
func neg_checkfree_enforced_in_check_only(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@checkfree\nfunc f(i : u32) : int {\n    var a : [3]int = [1, 2, 3]\n    return a[i]\n}\npublic func main() : int { return f(1u32) }\n"
    cf_expect_error_extra(env, "checkfree_check_only", ch, "SAFE-CHECKFREE-003", " --check")
}
