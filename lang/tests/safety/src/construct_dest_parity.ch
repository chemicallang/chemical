using std::Result;
using std::string;
using std::vector;

internal func construct_dest_compile_run(env : &mut TestEnv, name : *char, ch_content : *char,
                                          disable : bool, out : &mut string) : int {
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
    var cfg = process::Command.new("")
    cfg.set_argv(&compile_args)
    cfg.timeout_ms(60000)
    if(disable) {
        cfg.env("CHEM_DISABLE_CONSTRUCT_IN_DEST", "1")
        cfg.env("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
        cfg.env("HOME", "/tmp")
    }
    var cr = cfg.output()
    if(cr is Result.Err) { return -1 }
    var Ok(cres) = cr else unsafe { unreachable }
    if(cres.exit_code() != 0) { return -2 }
    var run_path = string()
    var run_view = unsafe(std::string_view(unsafe(&raw exe_path[0]), unsafe(strlen(unsafe(&raw exe_path[0])))))
    run_path.append_view(&run_view)
    var run_args = vector<string>()
    run_args.push(run_path)
    return safety_run_command_capture(run_args, out)
}

@test
func construct_dest_rollback_toggle_parity(env : &mut TestEnv) {
    var ch = "@thread_local var drops : int = 0\n@thread_local var dsum : int = 0\nstruct R { var a : int; var b : int; @delete func delete(&self) { drops = drops + 1; dsum = dsum + self.a } }\nstruct Outer { var inner : R; var tag : int }\nvariant V { Empty() One(v : R) }\nfunc make_r(x : int) : R { return R { a : x, b : x + 1 } }\nfunc make_o(x : int) : Outer { return Outer { inner : R { a : x, b : x + 1 }, tag : x } }\nfunc consume(r : R) : int { return r.a + r.b }\nfunc pick(flag : bool) : R { var c = if(flag) make_r(4) else make_r(5); return c }\nfunc scoped(flag : bool) : int {\n    var o = make_o(1)\n    var v = V.One(make_r(2))\n    var p = pick(flag)\n    var s = consume(make_r(3))\n    if(o.inner.a != 1 || o.tag != 1 || p.a != 4 || s != 7) { return 1 }\n    if(v is V.One) { var One(rv) = v else return 2; if(rv.a != 2) { return 3 } } else { return 4 }\n    return 0\n}\npublic func main() : int {\n    var r = scoped(true)\n    if(r != 0) { return 100 + r }\n    if(drops != 4) { return 200 + drops }\n    if(dsum != 10) { return 300 + dsum }\n    return 0\n}\n"
    var out_on = string()
    var out_off = string()
    var rc_on = construct_dest_compile_run(env, "cdest_toggle_on", ch, false, &mut out_on)
    var rc_off = construct_dest_compile_run(env, "cdest_toggle_off", ch, true, &mut out_off)
    if(rc_on != 0 || rc_off != 0) {
        env.error("construct-in-destination enabled/disabled toggle parity failed")
    }
}
