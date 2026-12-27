// A1.27 audit-gated trusted wrapper runtime/compile safety tests.
using std::string;

@test
func trusted_wrapper_with_borrowed_mut_runs(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::with_borrowed_mut;\nfunc bump(view : &mut int) { *view = *view + 1 }\npublic func main() : int {\n    var x = 41\n    var r = with_borrowed_mut(&mut x, bump)\n    if(x != 42) { return 1 }\n    *r = *r + 1\n    if(x != 43) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "trusted_wrapper_with_borrowed_mut", ch, &mut out)
    if(rc != 0) {
        env.error("std::with_borrowed_mut audited wrapper did not compile/run")
    }
}

@test
func trusted_wrapper_unrelated_loans_usable(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::with_borrowed_mut;\nfunc bump(view : &mut int) { *view = *view + 1 }\npublic func main() : int {\n    var x = 10\n    var y = 20\n    var r = with_borrowed_mut(&mut x, bump)\n    var q = &mut y\n    *q = 30\n    if(x != 11 || y != 30) { return 1 }\n    *r = *r + 5\n    if(x != 16) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "trusted_wrapper_unrelated_loans", ch, &mut out)
    if(rc != 0) {
        env.error("unrelated loan should remain usable while wrapper return reference is live")
    }
}

@test
func trusted_wrapper_callback_runs_synchronously(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::with_borrowed_mut;\nfunc bump(view : &mut int) {\n    *view = *view * 2\n}\npublic func main() : int {\n    var x = 21\n    var r = with_borrowed_mut(&mut x, bump)\n    if(*r != 42) { return 1 }\n    if(x != 42) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "trusted_wrapper_callback_sync", ch, &mut out)
    if(rc != 0) {
        env.error("with_borrowed_mut did not invoke callback synchronously before returning")
    }
}
