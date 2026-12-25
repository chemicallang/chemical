// Opt-in checked-release profile + `@overflow(wrap)` / `@overflow(trap)` policy
// tests (P0.5). These compile small modules with the same compiler binary that
// runs the suite and check the generated executable's exit status.
using std::Result;
using std::string;
using std::vector;

// profile: 0 = compiler default (debug_quick), 1 = release_fast,
//          2 = --checked-release.
internal func cp_compile_and_run(env : &mut TestEnv, name : *char, ch_content : *char,
                                 profile : int, out : &mut string) : int {
    safety_init_work_dir()
    var dir_path : [512]char
    var mod_path : [512]char
    var ch_path : [512]char
    var exe_path : [512]char
    unsafe { sprintf(unsafe(&raw mut dir_path[0]), "%s/%s", SAFETY_WORK_DIR, name) }
    unsafe { mkdir(unsafe(&raw dir_path[0]), 0o777 as uint) }
    unsafe { sprintf(unsafe(&raw mut mod_path[0]), "%s/chemical.mod", unsafe(&raw dir_path[0])) }
    unsafe { sprintf(unsafe(&raw mut ch_path[0]), "%s/test.ch", unsafe(&raw dir_path[0])) }
    unsafe { sprintf(unsafe(&raw mut exe_path[0]), "%s/test.exe", unsafe(&raw dir_path[0])) }
    safety_write_file(unsafe(&raw mut mod_path[0]), "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\n")
    safety_write_file(unsafe(&raw mut ch_path[0]), ch_content)

    var compiler_path_buf : [1024]char
    unsafe { sprintf(unsafe(&raw mut compiler_path_buf[0]), "%s", intrinsics::get_compiler_path()) }
    var compiler_path = string()
    var compiler_view = unsafe(std::string_view(unsafe(&raw compiler_path_buf[0]), unsafe(strlen(unsafe(&raw compiler_path_buf[0])))))
    compiler_path.append_view(&compiler_view)
    var module_path = string()
    var module_view = unsafe(std::string_view(unsafe(&raw mod_path[0]), unsafe(strlen(unsafe(&raw mod_path[0])))))
    module_path.append_view(&module_view)
    var executable_path = string()
    var executable_view = unsafe(std::string_view(unsafe(&raw exe_path[0]), unsafe(strlen(unsafe(&raw exe_path[0])))))
    executable_path.append_view(&executable_view)

    var compile_args = vector<string>()
    compile_args.push(compiler_path)
    compile_args.push(module_path)
    compile_args.push(string("--no-cache"))
    compile_args.push(string("-o"))
    compile_args.push(executable_path)
    if(profile == 1) {
        compile_args.push(string("--mode"))
        compile_args.push(string("release_fast"))
    } else if(profile == 2) {
        compile_args.push(string("--checked-release"))
    }
    var compile_rc = safety_run_command(compile_args)
    if(compile_rc != 0) {
        env.error("checked-policy test failed to compile")
        return -1000
    }

    var run_path = string()
    var run_view = unsafe(std::string_view(unsafe(&raw exe_path[0]), unsafe(strlen(unsafe(&raw exe_path[0])))))
    run_path.append_view(&run_view)
    var run_args = vector<string>()
    run_args.push(run_path)
    return safety_run_command_capture(run_args, out)
}

internal func cp_expect_trap(env : &mut TestEnv, name : *char, ch : *char, profile : int) {
    var out = string()
    var rc = cp_compile_and_run(env, name, ch, profile, &mut out)
    if(rc == -1000) { return }
    if(rc == 0) {
        env.error("expected checking profile to trap at runtime")
    }
}

internal func cp_expect_ok(env : &mut TestEnv, name : *char, ch : *char, profile : int) {
    var out = string()
    var rc = cp_compile_and_run(env, name, ch, profile, &mut out)
    if(rc == -1000) { return }
    if(rc != 0) {
        env.error("expected unchecked/wrapped program to exit 0")
    }
}

@test
func checked_release_traps_signed_add_sub_mul_neg(env : &mut TestEnv) {
    cp_expect_trap(env, "cp_add", "public func main() : int {\n    var a : i32 = 2147483647i32\n    a = a + 1\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_sub", "public func main() : int {\n    var a : i32 = -2147483648i32\n    a = a - 1\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_mul", "public func main() : int {\n    var a : i32 = 1073741824i32\n    a = a * 2\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_neg", "public func main() : int {\n    var a : i32 = -2147483648i32\n    var b = -a\n    return 0\n}\n", 2)
}

@test
func checked_release_traps_signed_compound_and_incdec(env : &mut TestEnv) {
    cp_expect_trap(env, "cp_add_assign", "public func main() : int {\n    var a : i32 = 2147483647i32\n    a += 1\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_sub_assign", "public func main() : int {\n    var a : i32 = -2147483648i32\n    a -= 1\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_mul_assign", "public func main() : int {\n    var a : i32 = 1073741824i32\n    a *= 2\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_inc", "public func main() : int {\n    var a : i32 = 2147483647i32\n    a++\n    return 0\n}\n", 2)
    cp_expect_trap(env, "cp_dec", "public func main() : int {\n    var a : i32 = -2147483648i32\n    a--\n    return 0\n}\n", 2)
}

@test
func checked_release_wraps_unsigned_and_keeps_float_int_saturation(env : &mut TestEnv) {
    var ch = "public func main() : int {\n    var u : u32 = 4294967295u32\n    u = u + 1u32\n    if(u != 0u32) { return 1 }\n    var z = 0.0\n    var nan = z / z\n    if((nan as int) != 0) { return 2 }\n    var big = 1000000000000000000000000000000000000000.0\n    if((big as int) != 2147483647) { return 3 }\n    return 0\n}\n"
    cp_expect_ok(env, "cp_unsigned_float", ch, 2)
}

@test
func default_and_release_fast_keep_wrapping_signed_arithmetic(env : &mut TestEnv) {
    var ch = "func ops() : int {\n    var a : i32 = 2147483647i32\n    a = a + 1\n    if(a != -2147483648i32) { return 1 }\n    var b : i32 = -2147483648i32\n    b = b - 1\n    if(b != 2147483647i32) { return 2 }\n    var c : i32 = 1073741824i32\n    c = c * 2\n    if(c != -2147483648i32) { return 3 }\n    var d : i32 = -2147483648i32\n    if((-d) != d) { return 4 }\n    var e : i32 = 2147483647i32\n    e += 1\n    if(e != -2147483648i32) { return 5 }\n    var f : i32 = -2147483648i32\n    f -= 1\n    if(f != 2147483647i32) { return 6 }\n    var g : i32 = 1073741824i32\n    g *= 2\n    if(g != -2147483648i32) { return 7 }\n    var h : i32 = 2147483647i32\n    h++\n    if(h != -2147483648i32) { return 8 }\n    var i : i32 = -2147483648i32\n    i--\n    if(i != 2147483647i32) { return 9 }\n    return 0\n}\npublic func main() : int { return ops() }\n"
    cp_expect_ok(env, "cp_default_wrap", ch, 0)
    cp_expect_ok(env, "cp_release_fast_wrap", ch, 1)
}

@test
func overflow_wrap_annotation_wraps_in_all_profiles(env : &mut TestEnv) {
    var ch = "@overflow(wrap)\nfunc ops() : int {\n    var a : i32 = 2147483647i32\n    a = a + 1\n    if(a != -2147483648i32) { return 1 }\n    var b : i32 = -2147483648i32\n    b = b - 1\n    if(b != 2147483647i32) { return 2 }\n    var c : i32 = 1073741824i32\n    c = c * 2\n    if(c != -2147483648i32) { return 3 }\n    var d : i32 = -2147483648i32\n    if((-d) != d) { return 4 }\n    var e : i32 = 2147483647i32\n    e += 1\n    if(e != -2147483648i32) { return 5 }\n    var f : i32 = -2147483648i32\n    f -= 1\n    if(f != 2147483647i32) { return 6 }\n    var g : i32 = 1073741824i32\n    g *= 2\n    if(g != -2147483648i32) { return 7 }\n    var h : i32 = 2147483647i32\n    h++\n    if(h != -2147483648i32) { return 8 }\n    var i : i32 = -2147483648i32\n    i--\n    if(i != 2147483647i32) { return 9 }\n    return 0\n}\npublic func main() : int { return ops() }\n"
    cp_expect_ok(env, "cp_wrap_default", ch, 0)
    cp_expect_ok(env, "cp_wrap_release_fast", ch, 1)
    cp_expect_ok(env, "cp_wrap_checked_release", ch, 2)
}

@test
func overflow_wrap_keeps_division_and_shift_traps(env : &mut TestEnv) {
    var div0 = "@overflow(wrap)\nfunc d() : int {\n    var z = 0\n    return 10 / z\n}\npublic func main() : int { return d() }\n"
    cp_expect_trap(env, "cp_wrap_div0_checked", div0, 2)
    cp_expect_trap(env, "cp_wrap_div0_release_fast", div0, 1)
    var min_div = "@overflow(wrap)\nfunc d() : int {\n    var a : i32 = -2147483648i32\n    var b : i32 = -1\n    return a / b\n}\npublic func main() : int { return d() }\n"
    cp_expect_trap(env, "cp_wrap_min_div", min_div, 2)
    var shift = "@overflow(wrap)\nfunc d() : int {\n    var s = 64\n    return 1 << s\n}\npublic func main() : int { return d() }\n"
    cp_expect_trap(env, "cp_wrap_shift", shift, 2)
}

@test
func checked_release_keeps_bounds_div_rem_shift_traps(env : &mut TestEnv) {
    cp_expect_trap(env, "cp_bounds", "public func main() : int {\n    var a : [3]int = [1, 2, 3]\n    var i = 3\n    return a[i]\n}\n", 2)
    cp_expect_trap(env, "cp_div0", "public func main() : int {\n    var z = 0\n    return 10 / z\n}\n", 2)
    cp_expect_trap(env, "cp_rem0", "public func main() : int {\n    var z = 0\n    return 10 % z\n}\n", 2)
    cp_expect_trap(env, "cp_min_div", "public func main() : int {\n    var a : i32 = -2147483648i32\n    var b : i32 = -1\n    return a / b\n}\n", 2)
    cp_expect_trap(env, "cp_shift", "public func main() : int {\n    var s = 64\n    return 1 << s\n}\n", 2)
}

@test
func overflow_trap_annotation_traps_in_release_fast(env : &mut TestEnv) {
    var ch = "@overflow(trap)\nfunc t() : i32 {\n    var a : i32 = 2147483647i32\n    a = a + 1\n    return a\n}\npublic func main() : int { return t() as int }\n"
    cp_expect_trap(env, "cp_trap_annotation", ch, 1)
}

@test
func overflow_wrap_string_argument_compiles_and_wraps(env : &mut TestEnv) {
    var ch = "@overflow(\"wrap\")\nfunc w() : i32 {\n    var a : i32 = 2147483647i32\n    a = a + 1\n    return a\n}\npublic func main() : int {\n    if(w() != -2147483648i32) { return 1 }\n    return 0\n}\n"
    cp_expect_ok(env, "cp_string_wrap", ch, 2)
}

// A lambda defined inside a `@overflow(wrap)` function inherits its lexical
// policy; the call to an unannotated sibling still traps under checked release.
@test
func overflow_wrap_is_lexical_for_nested_lambda(env : &mut TestEnv) {
    var ch = "@overflow(wrap)\nfunc make() : int {\n    var f : std::function<() => int> = ||() => {\n        var a : i32 = 2147483647i32\n        return (a + 1) as int\n    }\n    return f()\n}\npublic func main() : int {\n    if(make() != -2147483648) { return 1 }\n    return 0\n}\n"
    cp_expect_ok(env, "cp_lambda_wrap", ch, 2)
}
