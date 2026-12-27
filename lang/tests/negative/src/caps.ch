// A1.13 opt-in module capability manifest (`caps`) and static enforcement.
//
// Manifest parser codes:
//   SAFE-CAP-010  unknown capability name
//   SAFE-CAP-011  duplicate capability in the same block
//   SAFE-CAP-012  second caps block
//   SAFE-CAP-013  malformed caps syntax
// Enforcement codes:
//   SAFE-CAP-001  missing fs          SAFE-CAP-004  missing process
//   SAFE-CAP-002  missing net         SAFE-CAP-005  missing unsafe
//   SAFE-CAP-003  missing env         SAFE-CAP-006  missing ffi
//   SAFE-CAP-007  unproven indirect/dynamic call (needs all six)
//
// Absent caps must keep the old behaviour; declared `caps {}` is an empty
// grant set that rejects every restricted surface.

internal const CAP_MOD_EMPTY_STD = "module neg_test\nsource \".\"\nimport std\ncaps { }\n"
internal const CAP_MOD_FS = "module neg_test\nsource \".\"\nimport std\nimport fs\n"
internal const CAP_MOD_FS_EMPTY = "module neg_test\nsource \".\"\nimport std\nimport fs\ncaps { }\n"
internal const CAP_MOD_FS_GRANT = "module neg_test\nsource \".\"\nimport std\nimport fs\ncaps { fs }\n"
internal const CAP_MOD_NET_EMPTY = "module neg_test\nsource \".\"\nimport net\ncaps { }\n"
internal const CAP_MOD_NET_GRANT = "module neg_test\nsource \".\"\nimport net\ncaps { net }\n"
internal const CAP_MOD_ENV = "module neg_test\nsource \".\"\nimport std\nimport environment\n"
internal const CAP_MOD_ENV_EMPTY = "module neg_test\nsource \".\"\nimport std\nimport environment\ncaps { }\n"
internal const CAP_MOD_ENV_GRANT = "module neg_test\nsource \".\"\nimport std\nimport environment\ncaps { env }\n"
internal const CAP_MOD_PROC_EMPTY = "module neg_test\nsource \".\"\nimport process\ncaps { }\n"
internal const CAP_MOD_PROC_GRANT = "module neg_test\nsource \".\"\nimport process\ncaps { process }\n"
internal const CAP_MOD_ALL = "module neg_test\nsource \".\"\nimport std\ncaps { fs, net, env, process, unsafe, ffi }\n"

internal func caps_expect_fixture(env : &mut TestEnv, name : *char, fixture_dir : *char,
                                  expected_sub : *char, expect_success : bool) {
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
        var extra : char[512]
        sprintf(unsafe(&raw mut extra[0]), " --build-dir %s/build",
                unsafe(&raw out_dir[0]))

        var rc = run_compiler_capture(unsafe(&raw mut mod_path[0]),
                                      unsafe(&raw mut out_path[0]),
                                      unsafe(&raw mut g_neg_capture_buf[0]),
                                      NEG_CAPTURE_BUF_SIZE, "", unsafe(&raw extra[0]))
        var out_view = unsafe(&raw g_neg_capture_buf[0])
        if(expect_success) {
            if(rc != 0) {
                env.error("expected fixture compiler success but it failed")
                neg_debug_print(name, out_view)
            }
        } else {
            var has_error = string_contains(out_view, "error:") ||
                            string_contains(out_view, "error[")
            var has_sub = string_contains(out_view, expected_sub)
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
        }
        cleanup_test_dir(NEG_WORK_DIR, name)
    }
}

// ── manifest grammar ───────────────────────────────────────────────────────

@test
func caps_manifest_empty_multiline_and_order_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "caps_manifest_empty", ch, CAP_MOD_EMPTY_STD)
    var multiline = "module neg_test\ncaps {\n fs,\n net\n env, process, unsafe, ffi,\n}\nsource \".\"\nimport std\n"
    expect_compile_success_with_mod(env, "caps_manifest_multiline", ch, multiline)
    var after_source = "module neg_test\nsource \".\";\nimport std\ncaps { fs };\n"
    expect_compile_success_with_mod(env, "caps_manifest_after_source", ch, after_source)
}

@test
func caps_manifest_unknown_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    var mod = "module neg_test\nsource \".\"\ncaps { foo }\n"
    expect_compile_error_with_mod(env, "caps_manifest_unknown", ch, "SAFE-CAP-010", mod)
}

@test
func caps_manifest_duplicate_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    var mod = "module neg_test\nsource \".\"\ncaps { fs, fs }\n"
    expect_compile_error_with_mod(env, "caps_manifest_dup", ch, "SAFE-CAP-011", mod)
}

@test
func caps_manifest_second_block_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    var mod = "module neg_test\nsource \".\"\ncaps { fs }\ncaps { net }\n"
    expect_compile_error_with_mod(env, "caps_manifest_second", ch, "SAFE-CAP-012", mod)
}

@test
func caps_manifest_malformed_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    var missing_brace = "module neg_test\nsource \".\"\ncaps fs\n"
    expect_compile_error_with_mod(env, "caps_manifest_no_brace", ch, "SAFE-CAP-013", missing_brace)
    var string_value = "module neg_test\nsource \".\"\ncaps { \"fs\" }\n"
    expect_compile_error_with_mod(env, "caps_manifest_string", ch, "SAFE-CAP-013", string_value)
    var stray_comma = "module neg_test\nsource \".\"\ncaps { , }\n"
    expect_compile_error_with_mod(env, "caps_manifest_comma", ch, "SAFE-CAP-013", stray_comma)
}

@test
func caps_manifest_option_caps_still_unknown(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    var mod = "module neg_test\nsource \".\"\noption caps = true\n"
    expect_compile_error_with_mod(env, "caps_option_unknown", ch, "unknown option 'caps'", mod)
}

@test
func caps_manifest_c_files_without_ffi_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    var mod = "module neg_test\nsource \".\"\ncaps { }\nlink c \"helper.c\"\n"
    expect_compile_error_with_mod(env, "caps_cfile_nofor", ch, "SAFE-CAP-006", mod)
}

// ── absent / empty / grants ────────────────────────────────────────────────

@test
func caps_uncapped_module_unchanged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern func c_abs(x : int) : int\npublic func main() : int {\n    unsafe { }\n    var e = fs::io_error(fs::FsError.NotFound())\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "caps_uncapped_ok", ch, CAP_MOD_FS)
}

@test
func caps_empty_rejects_fs_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var e = fs::io_error(fs::FsError.NotFound())\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_fs_missing", ch, "SAFE-CAP-001", CAP_MOD_FS_EMPTY)
    expect_compile_success_with_mod(env, "caps_fs_granted", ch, CAP_MOD_FS_GRANT)
}

@test
func caps_empty_rejects_net_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    net::raw::set_recv_timeout(0 as net::raw::Socket, 0, 0)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_net_missing", ch, "SAFE-CAP-002", CAP_MOD_NET_EMPTY)
    expect_compile_success_with_mod(env, "caps_net_granted", ch, CAP_MOD_NET_GRANT)
}

@test
func caps_empty_rejects_env_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = environment::get(\"HOME\")\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_env_missing", ch, "SAFE-CAP-003", CAP_MOD_ENV_EMPTY)
    expect_compile_success_with_mod(env, "caps_env_granted", ch, CAP_MOD_ENV_GRANT)
}

@test
func caps_empty_rejects_std_get_env_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = std::get_env(\"HOME\")\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_getenv_missing", ch, "SAFE-CAP-003", CAP_MOD_EMPTY_STD)
    expect_compile_success_with_mod(env, "caps_getenv_granted", ch,
        "module neg_test\nsource \".\"\nimport std\ncaps { env }\n")
}

@test
func caps_empty_rejects_process_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p = process::current_pid()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_proc_missing", ch, "SAFE-CAP-004", CAP_MOD_PROC_EMPTY)
    expect_compile_success_with_mod(env, "caps_proc_granted", ch, CAP_MOD_PROC_GRANT)
}

// ── unsafe / raw pointers / FFI ────────────────────────────────────────────

@test
func caps_empty_rejects_unsafe_block_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    unsafe { }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_unsafe_block", ch, "SAFE-CAP-005", CAP_MOD_EMPTY_STD)
    expect_compile_success_with_mod(env, "caps_unsafe_block_ok", ch,
        "module neg_test\nsource \".\"\nimport std\ncaps { unsafe }\n")
}

@test
func caps_empty_rejects_unsafe_expr_and_raw_addr(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var expr = "public func main() : int {\n    var x = 1\n    var y = unsafe(x)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_unsafe_expr", expr, "SAFE-CAP-005", CAP_MOD_EMPTY_STD)
    var raw = "public func main() : int {\n    var x = 1\n    var p = &raw mut x\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_raw_addr", raw, "SAFE-CAP-005", CAP_MOD_EMPTY_STD)
}

@test
func caps_empty_rejects_raw_pointers_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder { var p : *char }\npublic func main() : int {\n    var p : *mut int = null\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_raw_ptr", ch, "SAFE-CAP-005", CAP_MOD_EMPTY_STD)
    expect_compile_success_with_mod(env, "caps_raw_ptr_ok", ch,
        "module neg_test\nsource \".\"\nimport std\ncaps { unsafe }\n")
}

@test
func caps_empty_rejects_unsafe_function_and_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 7 }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "caps_unsafe_fn", ch, "SAFE-CAP-005", CAP_MOD_EMPTY_STD)
    expect_compile_success_with_mod(env, "caps_unsafe_fn_ok", ch,
        "module neg_test\nsource \".\"\nimport std\ncaps { unsafe }\n")
}

@test
func caps_empty_rejects_extern_decl_and_ffi_grant_allows(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern func c_abs(x : int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "caps_extern_decl", ch, "SAFE-CAP-006", CAP_MOD_EMPTY_STD)
    expect_compile_success_with_mod(env, "caps_extern_decl_ok", ch,
        "module neg_test\nsource \".\"\nimport std\ncaps { ffi }\n")
    var var_ch = "@extern var errno : int\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "caps_extern_var", var_ch, "SAFE-CAP-006", CAP_MOD_EMPTY_STD)
}

@test
func caps_extern_unsafe_needs_both_ffi_and_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern unsafe func c_raw(x : int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "caps_extern_unsafe_nofor",
        ch, "SAFE-CAP-006", "module neg_test\nsource \".\"\nimport std\ncaps { unsafe }\n")
    expect_compile_error_with_mod(env, "caps_extern_unsafe_nounsafe",
        ch, "SAFE-CAP-005", "module neg_test\nsource \".\"\nimport std\ncaps { ffi }\n")
    expect_compile_success_with_mod(env, "caps_extern_unsafe_ok",
        ch, "module neg_test\nsource \".\"\nimport std\ncaps { ffi, unsafe }\n")
}

@test
func caps_pointer_cast_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var p = x as *char\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "caps_ptr_cast", ch, "SAFE-CAP-005", CAP_MOD_EMPTY_STD)
    expect_compile_success_with_mod(env, "caps_ptr_cast_ok", ch,
        "module neg_test\nsource \".\"\nimport std\ncaps { unsafe }\n")
}

// ── indirect / dynamic calls and generics ──────────────────────────────────

@test
func caps_indirect_call_rejected_unless_all_caps(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func helper() : int { return 1 }\npublic func main() : int {\n    var fp : () => int = helper\n    return fp()\n}\n"
    expect_compile_error_with_mod(env, "caps_indirect", ch, "SAFE-CAP-007", CAP_MOD_FS_GRANT)
    expect_compile_success_with_mod(env, "caps_indirect_all", ch, CAP_MOD_ALL)
}

@test
func caps_dynamic_dispatch_rejected_unless_all_caps(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show { func show(&self) : int }\nstruct S { var n : int }\nimpl Show for S { func show(&self) : int { return self.n } }\npublic func main() : int {\n    var s = S { n : 1 }\n    var d : dyn Show = dyn<Show>(s)\n    return d.show() - 1\n}\n"
    expect_compile_error_with_mod(env, "caps_dynamic", ch, "SAFE-CAP-007",
        "module neg_test\nsource \".\"\nimport core\ncaps { }\n")
    expect_compile_success_with_mod(env, "caps_dynamic_all", ch,
        "module neg_test\nsource \".\"\nimport core\ncaps { fs, net, env, process, unsafe, ffi }\n")
}

@test
func caps_generic_master_checked_in_defining_module(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> bad(x : T) : int {\n    var e = fs::io_error(fs::FsError.NotFound())\n    return 0\n}\npublic func main() : int { return bad<int>(0) }\n"
    expect_compile_error_with_mod(env, "caps_generic_master", ch, "SAFE-CAP-001", CAP_MOD_FS_EMPTY)
}

// ── dependency policy (direct module path) ─────────────────────────────────

@test
func caps_uncapped_dependency_fixture_ok(env : &mut TestEnv) {
    caps_expect_fixture(env, "caps_dep_uncapped_fixture",
                        "caps_dep_uncapped", "", true)
}

@test
func caps_capped_dependency_fixture_enforced(env : &mut TestEnv) {
    caps_expect_fixture(env, "caps_dep_enforced_fixture",
                        "caps_dep_enforced", "SAFE-CAP-001", false)
}
