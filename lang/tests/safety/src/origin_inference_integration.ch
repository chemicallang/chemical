// A1.5 cross-feature origin-inference integration tests (positive/run).
// Covers cross-module calls, generics, dyn/interface borrows, async frames,
// closures, wrapper/aggregate types, and @from narrow/static origins.
using std::Result;
using std::string;
using std::vector;

internal func oi_compile_run_mod(env : &mut TestEnv, name : *char, mod_content : *char,
                                 ch_content : *char, out : &mut string) : int {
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
    safety_write_file(unsafe(&raw mut mod_path[0]), mod_content)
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
    var compile_rc = safety_run_command(compile_args)
    if(compile_rc != 0) {
        env.error("expected runtime test to compile")
        return -1
    }

    var run_path = string()
    var run_view = unsafe(std::string_view(unsafe(&raw exe_path[0]), unsafe(strlen(unsafe(&raw exe_path[0])))))
    run_path.append_view(&run_view)
    var run_args = vector<string>()
    run_args.push(run_path)
    return safety_run_command_capture(run_args, out)
}

internal func oi_compile_run_project(env : &mut TestEnv, name : *char,
                                     root_mod : *char, provider_mod : *char,
                                     provider_ch : *char, consumer_ch : *char,
                                     out : &mut string) : int {
    safety_init_work_dir()
    var root : [512]char
    var provider : [512]char
    var provider_src : [512]char
    var root_src : [512]char
    var root_mod_path : [512]char
    var provider_mod_path : [512]char
    var provider_ch_path : [512]char
    var consumer_ch_path : [512]char
    var exe_path : [512]char
    unsafe { sprintf(unsafe(&raw mut root[0]), "%s/%s", SAFETY_WORK_DIR, name) }
    unsafe { sprintf(unsafe(&raw mut provider[0]), "%s/provider", unsafe(&raw root[0])) }
    unsafe { sprintf(unsafe(&raw mut provider_src[0]), "%s/provider/src", unsafe(&raw root[0])) }
    unsafe { sprintf(unsafe(&raw mut root_src[0]), "%s/src", unsafe(&raw root[0])) }
    unsafe { mkdir(unsafe(&raw root[0]), 0o777 as uint) }
    unsafe { mkdir(unsafe(&raw provider[0]), 0o777 as uint) }
    unsafe { mkdir(unsafe(&raw provider_src[0]), 0o777 as uint) }
    unsafe { mkdir(unsafe(&raw root_src[0]), 0o777 as uint) }
    unsafe { sprintf(unsafe(&raw mut root_mod_path[0]), "%s/chemical.mod", unsafe(&raw root[0])) }
    unsafe { sprintf(unsafe(&raw mut provider_mod_path[0]), "%s/provider/chemical.mod", unsafe(&raw root[0])) }
    unsafe { sprintf(unsafe(&raw mut provider_ch_path[0]), "%s/provider/src/lib.ch", unsafe(&raw root[0])) }
    unsafe { sprintf(unsafe(&raw mut consumer_ch_path[0]), "%s/src/test.ch", unsafe(&raw root[0])) }
    unsafe { sprintf(unsafe(&raw mut exe_path[0]), "%s/test.exe", unsafe(&raw root[0])) }
    safety_write_file(unsafe(&raw mut root_mod_path[0]), root_mod)
    safety_write_file(unsafe(&raw mut provider_mod_path[0]), provider_mod)
    safety_write_file(unsafe(&raw mut provider_ch_path[0]), provider_ch)
    safety_write_file(unsafe(&raw mut consumer_ch_path[0]), consumer_ch)

    var compiler_path_buf : [1024]char
    unsafe { sprintf(unsafe(&raw mut compiler_path_buf[0]), "%s", intrinsics::get_compiler_path()) }
    var compiler_path = string()
    var compiler_view = unsafe(std::string_view(unsafe(&raw compiler_path_buf[0]), unsafe(strlen(unsafe(&raw compiler_path_buf[0])))))
    compiler_path.append_view(&compiler_view)
    var module_path = string()
    var module_view = unsafe(std::string_view(unsafe(&raw root_mod_path[0]), unsafe(strlen(unsafe(&raw root_mod_path[0])))))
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
    var compile_rc = safety_run_command(compile_args)
    if(compile_rc != 0) {
        env.error("expected cross-module origin test to compile")
        return -1
    }

    var run_path = string()
    var run_view = unsafe(std::string_view(unsafe(&raw exe_path[0]), unsafe(strlen(unsafe(&raw exe_path[0])))))
    run_path.append_view(&run_view)
    var run_args = vector<string>()
    run_args.push(run_path)
    return safety_run_command_capture(run_args, out)
}

@test
func origin_integration_cross_module_union_and_from(env : &mut TestEnv) {
    var provider = "public func pick_mod(x : &int, y : &int) : &int { return x }\n@from(x)\npublic func keep_mod(x : &mut int, y : &mut int) : &mut int { return x }\n"
    var consumer = "public func main() : int {\n    var a = 11\n    var b = 22\n    var r = pick_mod(&a, &b)\n    if(*r != 11 || a != 11 || b != 22) { return 1 }\n    var c = 5\n    var d = 6\n    var q = keep_mod(&mut c, &mut d)\n    var w = &mut d\n    *w = 9\n    *q = 7\n    if(c != 7 || d != 9) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = oi_compile_run_project(env, "oi_xmod_union_from",
        "module consumer\nsource \"src\"\nimport cstd\nimport std\nimport core\nimport \"./provider\"\n",
        "module provider\nsource \"src\"\nimport core\n", provider, consumer, &mut out)
    if(rc != 0) {
        env.error("cross-module inferred union/@from integration test did not compile/run")
    }
}

@test
func origin_integration_generics_holders_and_option(env : &mut TestEnv) {
    var mod = "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\n"

    var out = string()
    var ch = "using std::Option;\nusing std::vector;\nstruct Holder<T> {\n    var value : T\n    func get(&self) : &T { return &self.value }\n    func pick(&self, y : &T) : &T { return &self.value }\n}\nstruct G<'a, T> { var v : &'a T }\nfunc <T> pick_g(x : &T, y : &T) : &T { return x }\n@from(x)\nfunc <T> keep_g(x : &mut T, y : &mut T) : &mut T { return x }\nfunc <'a, T> get_g(x : &'a G<'a, T>) : &'a T { return x.v }\nfunc opt_first(x : &int, y : &int) : Option<&int> { return Option.Some(x) }\n@from(x)\nfunc opt_keep(x : &mut int, y : &mut int) : Option<&mut int> { return Option.Some(x) }\nfunc shorten(xs : &[int], ys : &[int]) : &[int] { return xs }\nfunc first_str(a : &str, b : &str) : &str { return a }\npublic func main() : int {\n    var h = Holder<int> { value : 5 }\n    if(*h.get() != 5) { return 1 }\n    var b = 6\n    if(*h.pick(&b) != 5) { return 2 }\n    var a = 7\n    if(*pick_g<int>(&a, &b) != 7) { return 3 }\n    var m = 10\n    var n = 20\n    var q = keep_g<int>(&mut m, &mut n)\n    var w = &mut n\n    *w = 21\n    *q = 11\n    if(m != 11 || n != 21) { return 4 }\n    var nv = 8\n    var g = G<int> { v : &nv }\n    if(*get_g<int>(&g) != 8) { return 5 }\n    var o = opt_first(&m, &n)\n    var Some(r) = o else unsafe { unreachable }\n    if(*r != 11) { return 6 }\n    var o2 = opt_keep(&mut m, &mut n)\n    var Some(r2) = o2 else unsafe { unreachable }\n    var z = &mut n\n    *z = 30\n    if(*r2 != 11 || n != 30) { return 7 }\n    var v = vector<int>()\n    v.push(3)\n    v.push(4)\n    var wv = vector<int>()\n    wv.push(9)\n    var sp = shorten(v.as_span(), wv.as_span())\n    if(sp.size() as int != 2 || sp[0] != 3) { return 8 }\n    var x : &str = \"abc\"\n    var y : &str = \"xy\"\n    if(first_str(x, y).size() as int != 3) { return 9 }\n    return 0\n}\n"
    var rc = oi_compile_run_mod(env, "oi_generics", mod, ch, &mut out)
    if(rc != 0) {
        env.error("generic/holder/Option/span/str origin integration test did not compile/run")
    }
}

@test
func origin_integration_dyn_interface_borrow(env : &mut TestEnv) {
    var mod = "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\n"
    var ch = "interface Getter { func get(&self) : &int }\nstruct Buf {\n    var v : int\n    func get(&self) : &int { return &self.v }\n}\nimpl Getter for Buf { func get(&self) : &int { return &self.v } }\nstruct View {\n    var p : &int\n    func get(&self) : &int { return self.p }\n}\nimpl Getter for View { func get(&self) : &int { return self.p } }\nfunc read_dyn(g : &dyn Getter) : &int { return g.get() }\npublic func main() : int {\n    var b = Buf { v : 7 }\n    var d : dyn Getter = dyn<Getter>(b)\n    var r = d.get()\n    if(*r != 7) { return 1 }\n    var s = read_dyn(&d)\n    if(*s != 7) { return 2 }\n    var x = 9\n    var v = View { p : &x }\n    var dv : dyn Getter = dyn<Getter>(v)\n    var q = dv.get()\n    if(*q != 9) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = oi_compile_run_mod(env, "oi_dyn", mod, ch, &mut out)
    if(rc != 0) {
        env.error("dyn interface borrow integration test did not compile/run")
    }
}

@test
func origin_integration_async_borrow_frame(env : &mut TestEnv) {
    var mod = "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\nimport async\n"
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'a> wrap(x : &'a int) : core::async::FutureHandle<'a, int> {\n    return work(x)\n}\npublic func main() : int {\n    var a = 41\n    var h = work(&a)\n    if(async::block_on<int>(h) != 41) { return 1 }\n    var b = 9\n    var h2 = wrap(&b)\n    if(async::block_on<int>(h2) != 9) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = oi_compile_run_mod(env, "oi_async", mod, ch, &mut out)
    if(rc != 0) {
        env.error("async FutureHandle borrow integration test did not compile/run")
    }
}

@test
func origin_integration_closure_value_and_std_function(env : &mut TestEnv) {
    var mod = "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\n"
    var ch = "func make_closure() : std::function<() => int> {\n    var x = 7\n    return |x|() => { return x + 1 }\n}\nfunc id_ref(x : &int) : &int { return x }\nfunc take(f : std::function<() => int>) : int { return f() }\npublic func main() : int {\n    var x = 5\n    var f = |x|() => { return x + 1 }\n    if(f() != 6) { return 1 }\n    var f2 = |x|() => { return x + 2 }\n    if(f2() != 7) { return 2 }\n    if(make_closure()() != 8) { return 3 }\n    if(take(|x|() => { return x + 3 }) != 8) { return 4 }\n    var g : for<'a> (v : &'a int) => &'a int = id_ref\n    var r = g(&x)\n    if(*r != 5) { return 5 }\n    return 0\n}\n"
    var out = string()
    var rc = oi_compile_run_mod(env, "oi_closures", mod, ch, &mut out)
    if(rc != 0) {
        env.error("closure/std::function integration test did not compile/run")
    }
}

@test
func origin_integration_wrappers_option_struct_array(env : &mut TestEnv) {
    var mod = "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\n"
    var ch = "using std::Option;\nstruct RefWrap { var r : &int }\nstruct ExplicitWrap<'a> { var r : &'a int }\nfunc make_wrap(x : &int) : RefWrap { return RefWrap { r : x } }\nfunc <'a> make_explicit(x : &'a int) : ExplicitWrap<'a> { return ExplicitWrap<'a> { r : x } }\nfunc pick_ref(x : &mut int, y : &mut int) : [2]&mut int { return [x, y] }\npublic func main() : int {\n    var x = 7\n    var w = make_wrap(&x)\n    if(*w.r != 7) { return 1 }\n    var ew = make_explicit(&x)\n    if(*ew.r != 7) { return 2 }\n    var o = Option.Some<std::Box<int>>(std::box(5))\n    var Some(b) = o else unsafe { unreachable }\n    if(b.into_inner() != 5) { return 3 }\n    var a = 1\n    var c = 2\n    var arr = pick_ref(&mut a, &mut c)\n    if(*arr[0] != 1 || *arr[1] != 2) { return 4 }\n    var peeled = Option.Some<&int>(&x)\n    var Some(p) = peeled else unsafe { unreachable }\n    if(*p != 7) { return 5 }\n    return 0\n}\n"
    var out = string()
    var rc = oi_compile_run_mod(env, "oi_wrappers", mod, ch, &mut out)
    if(rc != 0) {
        env.error("wrapper/aggregate origin integration test did not compile/run")
    }
}

@test
func origin_integration_from_static_literal_and_explicit(env : &mut TestEnv) {
    var mod = "module safety_test\nsource \".\"\nimport cstd\nimport std\nimport core\n"
    var ch = "@from(static)\nfunc literal_text() : &str { return \"hello\" }\n@from(x, static)\nfunc choose_str(x : &str, y : &str) : &str { if(x.size() > 0u) { return x } return \"fallback\" }\nfunc <'a> keep_life(x : &'a int, y : &int) : &'a int { return x }\nfunc <'a, 'b> bound_life(x : &'a int, y : &'b int) : &'b int where 'a : 'b { return y }\n@from(x)\nfunc keep_from(x : &mut int, y : &mut int) : &mut int { return x }\npublic func main() : int {\n    if(literal_text().size() as int != 5) { return 1 }\n    var sx : &str = \"abc\"\n    var sy : &str = \"xy\"\n    var r = choose_str(sx, sy)\n    if(r.size() as int != 3) { return 2 }\n    var empty : &str = \"\"\n    var s = choose_str(empty, sy)\n    if(s.size() as int != 8) { return 3 }\n    var a = 5\n    var b = 6\n    var k = keep_life(&a, &b)\n    if(*k != 5) { return 4 }\n    var w = bound_life(&a, &b)\n    if(*w != 6) { return 5 }\n    var m = 1\n    var n = 2\n    var q = keep_from(&mut m, &mut n)\n    var p = &mut n\n    *p = 9\n    *q = 7\n    if(m != 7 || n != 9) { return 6 }\n    return 0\n}\n"
    var out = string()
    var rc = oi_compile_run_mod(env, "oi_from_static", mod, ch, &mut out)
    if(rc != 0) {
        env.error("@from static/literal and explicit-lifetime compatibility test did not compile/run")
    }
}
