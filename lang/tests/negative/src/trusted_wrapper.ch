// A1.27 audit-gated trusted wrappers, @noescape/@returns_scope annotations,
// and body escape-contract negative tests.
//
// Stable diagnostics:
//   SAFE-TRUSTED-001  @trusted_wrapper declaration is not in the committed allowlist
//   SAFE-TRUSTED-002  structural / annotation validation failure
//   SAFE-TRUSTED-003  body returns/stores/captures/casts/forwards a classified parameter
//   SAFE-TRUSTED-004  @trusted_wrapper on a public signature containing a raw pointer
//   SAFE-UNSAFE-002   an unsafe function/wrapper still requires an unsafe block
//   SAFE-ORIGIN-009   existing A1.1/A1.2 return-origin contract (unchanged)

internal func trusted_fixture_expect_error(env : &mut TestEnv, name : *char,
                                           fixture_dir : *char,
                                           expected_sub : *char) {
    unsafe {
        mkdir(NEG_WORK_DIR, 0o777 as uint)
        var mod_path : char[1024]
        sprintf(unsafe(&raw mut mod_path[0]),
                "lang/tests/negative_fixtures/%s/chemical.mod", fixture_dir)
        var out_dir : char[512]
        sprintf(unsafe(&raw mut out_dir[0]), "%s/%s", NEG_WORK_DIR, name)
        mkdir(unsafe(&raw out_dir[0]), 0o777 as uint)
        var out_path : char[512]
        sprintf(unsafe(&raw mut out_path[0]), "%s/out.exe", unsafe(&raw out_dir[0]))

        var rc = run_compiler_capture(unsafe(&raw mut mod_path[0]),
                                      unsafe(&raw mut out_path[0]),
                                      unsafe(&raw mut g_neg_capture_buf[0]),
                                      NEG_CAPTURE_BUF_SIZE)
        var out_view = unsafe(&raw g_neg_capture_buf[0])
        var has_error = string_contains(out_view, "error:") ||
                        string_contains(out_view, "error[")
        var has_sub = if(unsafe(strlen(expected_sub)) == 0) true
                      else string_contains(out_view, expected_sub)
        if(rc == 0) {
            env.error("expected fixture compiler failure but it succeeded")
            neg_debug_print(name, out_view)
        } else if(!has_error) {
            env.error("expected compiler error but did not find one")
            neg_debug_print(name, out_view)
        } else if(!has_sub) {
            env.error("expected error substring not found in output")
            neg_debug_print(name, out_view)
        }
        cleanup_test_dir(NEG_WORK_DIR, name)
    }
}

@test
func neg_trusted_wrapper_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\nfunc f(x : int) : int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_unlisted", ch, "SAFE-TRUSTED-001")
}

@test
func neg_trusted_wrapper_public_raw_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(p)\npublic func f(p : *mut int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_public_raw_unlisted", ch, "SAFE-TRUSTED-004")
}

@test
func neg_trusted_wrapper_with_args(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper(x)\nfunc f(x : int) : int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_with_args", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_duplicate_marker(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@trusted_wrapper\nfunc f(x : int) : int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_duplicate_marker", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_malformed_argument(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(123)\nfunc f(x : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_malformed", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_without_trusted_wrapper(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@noescape(x)\nfunc f(x : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_untrusted", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_unknown_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(missing)\nfunc f(x : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_unknown", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_duplicate_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x, x)\nfunc f(x : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_dup", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_repeated_annotation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x)\n@noescape(y)\nfunc f(x : &int, y : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_repeated_ann", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_returns_scope_conflict(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x)\n@returns_scope(x)\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_conflict", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_missing_classification(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x)\nfunc f(x : &int, y : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_missing_classification", ch, "SAFE-TRUSTED-002")
}

@test
func neg_noescape_ineligible_scalar(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x)\nfunc f(x : int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_noescape_scalar", ch, "SAFE-TRUSTED-002")
}

@test
func neg_returns_scope_without_borrow_return(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@returns_scope(x)\nfunc f(x : &int) : int { return *x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_returns_scope_non_borrow_ret", ch, "SAFE-TRUSTED-002")
}

@test
func neg_returns_scope_on_non_borrow_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@returns_scope(x)\nfunc f(x : *mut int) : &int { return *x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_returns_scope_non_borrow_param", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_from_conflict(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@from(x)\n@noescape(x)\nfunc f(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_from_conflict", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_extern(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern\n@trusted_wrapper\n@noescape(x)\nfunc f(x : &int)\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_extern", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_variadic(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x)\nfunc f(x : &int...) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_variadic", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_async(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(x)\nasync func f(x : &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_async", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_method(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    @trusted_wrapper\n    @noescape(x)\n    func f(x : &int) { }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_method", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_callback_returns_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@trusted_wrapper\n@noescape(cb)\nfunc f(cb : (x : &mut int) => &int) { }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "tw_cb_returns_borrow", ch, "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_fixture_public_raw(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_public_raw_check",
                                 "trusted_wrapper_public_raw",
                                 "SAFE-TRUSTED-004")
}

@test
func neg_trusted_wrapper_fixture_escape(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_escape_check",
                                 "trusted_wrapper_escape",
                                 "SAFE-TRUSTED-003")
}

@test
func neg_trusted_wrapper_fixture_store(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_store_check",
                                 "trusted_wrapper_store",
                                 "SAFE-TRUSTED-003")
}

@test
func neg_trusted_wrapper_fixture_cast(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_cast_check",
                                 "trusted_wrapper_cast",
                                 "SAFE-TRUSTED-003")
}

@test
func neg_trusted_wrapper_fixture_untrusted_call(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_untrusted_call_check",
                                 "trusted_wrapper_untrusted_call",
                                 "SAFE-TRUSTED-003")
}

@test
func neg_trusted_wrapper_fixture_bodyless(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_bodyless_check",
                                 "trusted_wrapper_bodyless",
                                 "SAFE-TRUSTED-002")
}

@test
func neg_trusted_wrapper_fixture_unsafe_still_requires_unsafe(env : &mut TestEnv) {
    trusted_fixture_expect_error(env, "tw_fixture_unsafe_check",
                                 "trusted_wrapper_unsafe",
                                 "SAFE-UNSAFE-002")
}

@test
func positive_trusted_wrapper_public_api_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::with_borrowed_mut;\nfunc bump(view : &mut int) { *view = *view + 1 }\npublic func main() : int {\n    var x = 40\n    var r = with_borrowed_mut(&mut x, bump)\n    return *r - 41\n}\n"
    expect_compile_success_with_mod(env, "tw_public_api_ok", ch, NEG_MOD_STD_CORE)
}

@test
func neg_trusted_wrapper_returns_scope_loan_conflicts(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The returned reference is tied to `state` by @returns_scope(state), so
    // mutating `x` while the result is still live must conflict.
    var ch = "using std::with_borrowed_mut;\nfunc bump(view : &mut int) { *view = *view + 1 }\npublic func main() : int {\n    var x = 41\n    var r = with_borrowed_mut(&mut x, bump)\n    var q = &mut x\n    *q = 9\n    return *r\n}\n"
    expect_compile_error_with_mod(env, "tw_returns_scope_conflict", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}
