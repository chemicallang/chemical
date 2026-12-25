// A1.4 check-elision / report / @checkfree positive tests.
// These drive the compiler binary as a subprocess (like checked_policy.ch) and
// inspect check-report / bce-report output plus runtime behavior.
using std::Result;
using std::string;
using std::vector;

internal func cf_run_capture(args : vector<string>, out : &mut string) : int {
    var cfg = process::Command.new("")
    cfg.set_argv(&args)
    cfg.timeout_ms(60000)
    var r = cfg.output()
    if(r is Result.Err) {
        return -1
    }
    var Ok(result) = r else unsafe { unreachable }
    var o = result.stdout_str()
    if(o is std::Option.Some) {
        var Some(view) = o else unsafe { unreachable }
        out.append_view(&view.to_view())
    }
    var e = result.stderr_str()
    if(e is std::Option.Some) {
        var Some(view2) = e else unsafe { unreachable }
        out.append_view(&view2.to_view())
    }
    var status = result.status()
    if(status.signaled()) {
        var sig = status.signal()
        var Some(no) = sig else unsafe { unreachable }
        return 128 + no
    }
    return result.exit_code()
}

internal func cf_compile(name : *char, ch_content : *char, profile : int,
                         check_report : bool, bce_report : bool, check_only : bool,
                         out : &mut string) : int {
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

    var args = vector<string>()
    args.push(compiler_path)
    args.push(module_path)
    args.push(string("--no-cache"))
    args.push(string("-o"))
    args.push(executable_path)
    if(profile == 1) {
        args.push(string("--mode"))
        args.push(string("release_fast"))
    } else if(profile == 2) {
        args.push(string("--checked-release"))
    }
    if(check_report) { args.push(string("--check-report")) }
    if(bce_report) { args.push(string("--bce-report")) }
    if(check_only) { args.push(string("--check")) }
    return cf_run_capture(args, out)
}

internal func cf_run(name : *char, out : &mut string) : int {
    var exe_path : [512]char
    unsafe { sprintf(unsafe(&raw mut exe_path[0]), "%s/%s/test.exe", SAFETY_WORK_DIR, name) }
    var run_path = string()
    var run_view = unsafe(std::string_view(unsafe(&raw exe_path[0]), unsafe(strlen(unsafe(&raw exe_path[0])))))
    run_path.append_view(&run_view)
    var args = vector<string>()
    args.push(run_path)
    return cf_run_capture(args, out)
}

@test
func checkfree_guarded_bounds_eliminated_and_runs(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc guarded_bounds(i : u32) : int {\n    var a : [5]int = [10, 20, 30, 40, 50]\n    if(i < 5u32) {\n        return a[i]\n    }\n    return 0\n}\npublic func main() : int { return guarded_bounds(2u32) - 30 }\n"
    var out = string()
    var rc = cf_compile("cf_guarded_bounds", ch, 0, true, true, false, &mut out)
    if(rc != 0) { env.error("guarded bounds @checkfree function failed to compile") }
    var view = out.to_view()
    var elim = std::string_view("check-report function=safety_test_guarded_bounds kind=bounds status=eliminated reason=proven-bounds")
    var bce = std::string_view("bce-report function=safety_test_guarded_bounds kind=bounds status=eliminated")
    var ev = std::string_view("evidence=index=[0,4],len=[5,5]")
    var sum = std::string_view("check-report summary total=1 eliminated=1 kept=0")
    if(!view.contains(&elim)) { env.error("bounds check was not reported eliminated") }
    if(!view.contains(&bce) || !view.contains(&ev)) { env.error("bce report missing bounds proof evidence") }
    if(!view.contains(&sum)) { env.error("check-report summary did not show zero kept for @checkfree") }
    var run_out = string()
    var run_rc = cf_run("cf_guarded_bounds", &mut run_out)
    if(run_rc != 0) { env.error("guarded bounds program produced wrong result") }
}

@test
func checkfree_induction_loops_bounds_eliminated(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc loop_bounds() : int {\n    var a : [5]int = [1, 2, 3, 4, 5]\n    var last = 0\n    for(var i = 0; i < 5; i++) {\n        last = a[i]\n    }\n    var j : u32 = 0u32\n    while(j < 5u32) {\n        last = a[j]\n        j++\n    }\n    return last\n}\npublic func main() : int { return loop_bounds() - 5 }\n"
    var out = string()
    var rc = cf_compile("cf_loop_bounds", ch, 0, true, false, false, &mut out)
    if(rc != 0) { env.error("loop induction bounds @checkfree function failed to compile") }
    var view = out.to_view()
    var line = std::string_view("check-report function=safety_test_loop_bounds kind=bounds status=eliminated reason=proven-bounds")
    if(!view.contains(&line)) { env.error("induction loop bounds checks were not eliminated") }
    var run_out = string()
    var run_rc = cf_run("cf_loop_bounds", &mut run_out)
    if(run_rc != 0) { env.error("induction loop bounds program produced wrong result") }
}

@test
func checkfree_guarded_signed_overflow_eliminated_checked_release(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc add_guard(x : i32) : i32 {\n    if(x > 0) {\n        if(x < 100) {\n            return x + 1\n        }\n    }\n    return 0\n}\n@checkfree\nfunc mul_guard(x : i32) : i32 {\n    if(x >= 0) {\n        if(x <= 100) {\n            return x * 2\n        }\n    }\n    return 0\n}\npublic func main() : int {\n    if(add_guard(5i32) != 6i32) { return 1 }\n    if(mul_guard(5i32) != 10i32) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = cf_compile("cf_guarded_overflow", ch, 2, true, true, false, &mut out)
    if(rc != 0) { env.error("guarded overflow @checkfree function failed under checked-release") }
    var view = out.to_view()
    var add_line = std::string_view("check-report function=safety_test_add_guard kind=overflow status=eliminated reason=proven-overflow-add")
    var mul_line = std::string_view("check-report function=safety_test_mul_guard kind=overflow status=eliminated reason=proven-overflow-mul")
    var ev = std::string_view("evidence=lhs=[1,99],rhs=[1,1],type=i32")
    if(!view.contains(&add_line)) { env.error("guarded signed add overflow check was not eliminated") }
    if(!view.contains(&mul_line)) { env.error("guarded signed mul overflow check was not eliminated") }
    if(!view.contains(&ev)) { env.error("bce report missing overflow operand range evidence") }
    var run_out = string()
    var run_rc = cf_run("cf_guarded_overflow", &mut run_out)
    if(run_rc != 0) { env.error("guarded overflow program produced wrong result") }
}

@test
func checkfree_div_rem_known_nonzero(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc div_const(x : int) : int {\n    return (x / 4) + (x % 3)\n}\n@checkfree\nfunc div_guard(x : int, y : int) : int {\n    if(y == 4) {\n        return x / y\n    }\n    return 0\n}\npublic func main() : int {\n    if(div_const(10) != 3) { return 1 }\n    if(div_guard(8, 4) != 2) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = cf_compile("cf_div_rem", ch, 0, true, false, false, &mut out)
    if(rc != 0) { env.error("div/rem @checkfree function failed to compile") }
    var view = out.to_view()
    var nz = std::string_view("kind=div-zero status=eliminated reason=proven-div-nonzero")
    var safe = std::string_view("kind=div-overflow status=eliminated reason=proven-div-safe")
    if(!view.contains(&nz)) { env.error("division by known nonzero was not eliminated") }
    if(!view.contains(&safe)) { env.error("signed division overflow check was not eliminated") }
    var run_out = string()
    var run_rc = cf_run("cf_div_rem", &mut run_out)
    if(run_rc != 0) { env.error("div/rem program produced wrong result") }
}

@test
func checkfree_shift_amount_in_range(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc sh_const(x : int) : int {\n    return x << 3\n}\n@checkfree\nfunc sh_guard(x : int, s : int) : int {\n    if(s >= 0) {\n        if(s < 32) {\n            return x << s\n        }\n    }\n    return 0\n}\npublic func main() : int {\n    if(sh_const(1) != 8) { return 1 }\n    if(sh_guard(2, 3) != 16) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = cf_compile("cf_shift_range", ch, 0, true, false, false, &mut out)
    if(rc != 0) { env.error("shift range @checkfree function failed to compile") }
    var view = out.to_view()
    var line = std::string_view("kind=shift status=eliminated reason=proven-shift-amount")
    if(!view.contains(&line)) { env.error("in-range shift checks were not eliminated") }
    var run_out = string()
    var run_rc = cf_run("cf_shift_range", &mut run_out)
    if(run_rc != 0) { env.error("shift range program produced wrong result") }
}

@test
func checkfree_constant_folded_and_no_checks(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc const_idx() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    return a[2] + a[3]\n}\n@checkfree\nfunc no_checks(x : int) : int {\n    return x\n}\npublic func main() : int {\n    if(const_idx() != 7) { return 1 }\n    if(no_checks(3) != 3) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = cf_compile("cf_const_no_checks", ch, 0, true, true, false, &mut out)
    if(rc != 0) { env.error("constant/no-check @checkfree functions failed to compile") }
    var view = out.to_view()
    var line = std::string_view("check-report function=safety_test_const_idx kind=bounds status=eliminated reason=proven-bounds")
    var absent = std::string_view("check-report function=safety_test_no_checks")
    if(!view.contains(&line)) { env.error("constant array index bounds check was not eliminated") }
    if(view.contains(&absent)) { env.error("function with no checks should not emit check lines") }
    var run_out = string()
    var run_rc = cf_run("cf_const_no_checks", &mut run_out)
    if(run_rc != 0) { env.error("constant/no-check program produced wrong result") }
}

@test
func checkfree_zero_check_summary_and_check_only(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc identity(x : int) : int {\n    return x\n}\npublic func main() : int { return identity(0) }\n"
    var out = string()
    var rc = cf_compile("cf_zero_checks", ch, 0, true, true, false, &mut out)
    if(rc != 0) { env.error("zero-check @checkfree function failed to compile") }
    var view = out.to_view()
    var sum = std::string_view("check-report summary total=0 eliminated=0 kept=0")
    var bsum = std::string_view("bce-report summary total=0 eliminated=0 kept=0")
    if(!view.contains(&sum) || !view.contains(&bsum)) {
        env.error("zero-check reports did not emit zero summaries")
    }
    var out2 = string()
    var rc2 = cf_compile("cf_zero_checks_check", ch, 0, true, false, true, &mut out2)
    if(rc2 != 0) { env.error("@checkfree function failed under --check") }
    var view2 = out2.to_view()
    if(!view2.contains(&sum)) { env.error("--check did not emit check report summary") }
}

@test
func checkfree_overflow_wrap_and_bounds(env : &mut TestEnv) {
    var ch = "@checkfree\n@overflow(wrap)\nfunc wrap_bounds(i : u32) : int {\n    var a : [5]int = [1, 2, 3, 4, 5]\n    var x : i32 = 2147483647i32\n    var y : i32 = x + 1\n    if(i < 5u32) {\n        return a[i] + (y & 0)\n    }\n    return 0\n}\npublic func main() : int { return wrap_bounds(2u32) - 3 }\n"
    var out = string()
    var rc = cf_compile("cf_wrap_bounds", ch, 2, true, true, false, &mut out)
    if(rc != 0) { env.error("@overflow(wrap) + @checkfree bounds function failed") }
    var view = out.to_view()
    var bounds = std::string_view("check-report function=safety_test_wrap_bounds kind=bounds status=eliminated reason=proven-bounds")
    var policy = std::string_view("check-report policy function=safety_test_wrap_bounds overflow=wrap skipped_overflow=2")
    if(!view.contains(&bounds)) { env.error("bounds check under @overflow(wrap) was not eliminated") }
    if(!view.contains(&policy)) { env.error("report did not honestly count wrap-skipped overflow checks") }
    var run_out = string()
    var run_rc = cf_run("cf_wrap_bounds", &mut run_out)
    if(run_rc != 0) { env.error("@overflow(wrap) bounds program produced wrong result") }
}

@test
func checkfree_elides_without_report_flags(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc guarded(i : u32) : int {\n    var a : [4]int = [5, 6, 7, 8]\n    if(i < 4u32) { return a[i] }\n    return 0\n}\npublic func main() : int { return guarded(1u32) - 6 }\n"
    var out = string()
    var rc = cf_compile("cf_elide_no_report", ch, 0, false, false, false, &mut out)
    if(rc != 0) { env.error("@checkfree did not elide provable bounds without report flags") }
    var run_out = string()
    if(cf_run("cf_elide_no_report", &mut run_out) != 0) {
        env.error("no-report @checkfree bounds program produced wrong result")
    }
    var ch2 = "@checkfree\nfunc add_guard(x : i32) : i32 {\n    if(x > 0) {\n        if(x < 100) { return x + 1 }\n    }\n    return 0\n}\npublic func main() : int { return (add_guard(5i32) - 6i32) as int }\n"
    var out2 = string()
    var rc2 = cf_compile("cf_elide_no_report_overflow", ch2, 2, false, false, false, &mut out2)
    if(rc2 != 0) { env.error("@checkfree checked-release overflow proof failed without report flags") }
    var run_out2 = string()
    if(cf_run("cf_elide_no_report_overflow", &mut run_out2) != 0) {
        env.error("no-report @checkfree overflow program produced wrong result")
    }
}

@test
func check_report_off_emits_no_lines(env : &mut TestEnv) {
    var ch = "@checkfree\nfunc guarded(i : u32) : int {\n    var a : [3]int = [1, 2, 3]\n    if(i < 3u32) { return a[i] }\n    return 0\n}\npublic func main() : int { return guarded(1u32) - 2 }\n"
    var out = string()
    var rc = cf_compile("cf_reports_off", ch, 0, false, false, false, &mut out)
    if(rc != 0) { env.error("report-off @checkfree function failed to compile") }
    var view = out.to_view()
    var cr = std::string_view("check-report")
    var bce = std::string_view("bce-report")
    if(view.contains(&cr) || view.contains(&bce)) {
        env.error("check/bce report emitted output while disabled")
    }
}

@test
func survivor_kept_and_traps_at_runtime(env : &mut TestEnv) {
    var ch = "func get_unchecked(i : int) : int {\n    var a : [3]int = [1, 2, 3]\n    return a[i]\n}\npublic func main() : int { return get_unchecked(3) }\n"
    var out = string()
    var rc = cf_compile("cf_survivor_kept", ch, 0, true, false, false, &mut out)
    if(rc != 0) { env.error("survivor parity program failed to compile") }
    var view = out.to_view()
    var kept = std::string_view("check-report function=safety_test_get_unchecked kind=bounds status=kept reason=kept-no-proof")
    var sum = std::string_view("check-report summary total=1 eliminated=0 kept=1")
    if(!view.contains(&kept)) { env.error("unprovable bounds check was not reported kept") }
    if(!view.contains(&sum)) { env.error("survivor summary did not count the kept check") }
    var run_out = string()
    var run_rc = cf_run("cf_survivor_kept", &mut run_out)
    if(run_rc == 0) { env.error("kept bounds check did not trap on an out-of-bounds access") }
}
